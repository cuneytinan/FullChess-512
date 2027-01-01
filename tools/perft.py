#!/usr/bin/env python3
"""Perft for FullChess: counts the tree of legal moves produced by the program's OWN move
generator (the real machine code, run under Unicorn) and compares it with the published perft
numbers of the six standard test positions (plus Position 4 mirrored, Black to move).

How it works
  The source is assembled with NASM (same flags as build.sh) together with a symbol map.
  For every node of the tree the position is written into the program's memory (board page,
  en passant square, castling = not-moved flags) and the program's `root` scan is called with the
  side to move in CX. The scan tries every candidate move; each time a move passes the legality
  test, execution reaches the label `try.ok`, where the board holds the position after that
  move. The tool copies that position and uses it as a child node: so the program itself
  computes en passant captures, castling rook moves and promotions.
  Promotions: legality does not depend on the piece chosen, so leaf counts multiply by 4; where
  child positions are needed, the scan is repeated with the N, R and B keys in the promotion
  key slot (`pkey`), so all four pieces come from the program's own promotion code.
  In the 3-ply version two bytes of the test for the deepest level are changed in the emulator's memory, so that the
  scan only asks whether a move is legal and does not search for an answer when Black moves (it would take hours).
  --verify D additionally compares, at every node above depth D, the full list of child
  positions (pieces, castling rights, e.p. square) with python-chess.

What the source must provide (labels cost no bytes)
  SIRACL   if defined (two players), CX = side to move; if not (computer), CH = side and CL as below
  root     entry of the move scan (CH = side to move: 0 White, BLACK Black; CL = 0, or the threshold
           of the 1-ply version: only moves capturing exactly that value are tried)
  try.bot  (1 ply) the jump that plays the computer's first legal move
  ROW1     row of the 1st rank in the board page: 0 or 7
  try.ok   reached when a tried move is legal, with the stack as right after try's pusha
  pkey     byte holding the last promotion key (upper-case letter)
  board, ledger, enp, save (and best for the vs-computer source); piece constants
  PAWN ROOK BISHOP KING KNIGHT QUEEN BLACK KSTART RSTART PSTART FRONT, and WPAWN or BPAWN for a mark on the pawns of one side.
  The 16-wide board page is assumed: 8 board and 8 frame columns, ranks upwards or downwards (ROW1). A frame
  square holds FRONT, or, when FRONT is 0x88, its own address & 0x88.

usage: perft.py SOURCE.asm [NASM -D flags] [--depth N] [--verify D] [--pos 1,2,3,4,4m,5,6]
                [--same-as FILE]   (also check that FILE is byte-identical to this build)
exit status 0 = every count (and every verified child list) correct."""
import os, re, subprocess, sys, tempfile, time

import chess
from unicorn import Uc, UC_ARCH_X86, UC_MODE_16, UC_HOOK_CODE, UcError
from unicorn.x86_const import (UC_X86_REG_CS, UC_X86_REG_DS, UC_X86_REG_ES, UC_X86_REG_SS,
                               UC_X86_REG_SP, UC_X86_REG_CX, UC_X86_REG_BP, UC_X86_REG_IP,
                               UC_X86_REG_EFLAGS)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from run16 import fast_copy

POSITIONS = {   # name: (FEN, [perft d1, d2, d3, d4])
    '1':  ('rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1', [20, 400, 8902, 197281]),
    '2':  ('r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1', [48, 2039, 97862, 4085603]),
    '3':  ('8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1', [14, 191, 2812, 43238]),
    '4':  ('r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1', [6, 264, 9467, 422333]),
    '4m': ('r2q1rk1/pP1p2pp/Q4n2/bbp1p3/Np6/1B3NBn/pPPP1PPP/R3K2R b KQ - 0 1', [6, 264, 9467, 422333]),
    '5':  ('rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8', [44, 1486, 62379, 2103487]),
    '6':  ('r4rk1/1pp1qppp/p1np1n2/2b1p1B1/2B1P1b1/P1NP1N2/1PP1QPPP/R4RK1 w - - 0 10', [46, 2079, 89890, 3894594]),
}
STOP = 0x0600                    # return address of the scan: emulation stops here
STACK = 0xCC00                   # free memory; the typed text is looked up right above it. A build whose backup page is
STACK2 = 0xCE00                  # there gets the other one
PROMO_KEYS = {  # piece -> code in the promotion key slot: the upper-case letter
    chess.QUEEN: 0x0D, chess.KNIGHT: ord('N'), chess.ROOK: ord('R'), chess.BISHOP: ord('B')}


def assemble(src, flags, workdir):
    """Assemble SOURCE with FLAGS; return (code bytes, symbol table)."""
    wrap = os.path.join(workdir, 'wrap.asm')
    mapf = os.path.join(workdir, 'out.map')
    out = os.path.join(workdir, 'out.bin')
    with open(wrap, 'w') as f:
        f.write(f'[map symbols {mapf}]\n%include "{os.path.abspath(src)}"\n')
    subprocess.run(['nasm', '-f', 'bin', *flags, wrap, '-o', out], check=True)
    syms = {}
    for line in open(mapf):
        m = re.match(r'^([0-9A-F]+)\s+([0-9A-F]+\s+)?([A-Za-z_.][\w.]*)\s*$', line.strip())
        if m:
            syms[m.group(3)] = int(m.group(2) or m.group(1), 16)
    return open(out, 'rb').read(), syms


class Engine:
    """The program's move generator, driven one position at a time."""

    def __init__(self, src, flags):
        self.flags = flags
        with tempfile.TemporaryDirectory() as d:
            self.code, s = assemble(src, flags, d)
        self.s = s
        self.mode = 'boot' if ('-Dboot' in flags or '-Dbios' in flags) else 'dos'
        self.cpu = 'best' in s                           # vs-computer source (keeps a best score)
        ply = [f for f in flags if f.startswith('-DPLY=')]
        self.ply = int(ply[0].split('=')[1]) if ply else (2 if self.cpu else 0)
        self.code_of = {chess.PAWN: s['PAWN'], chess.KNIGHT: s['KNIGHT'], chess.BISHOP: s['BISHOP'],
                        chess.ROOK: s['ROOK'], chess.QUEEN: s['QUEEN'], chess.KING: s['KING']}
        self.type_of = {v & 7: k for k, v in self.code_of.items()}
        self.BLACK, self.FRONT = s['BLACK'], s['FRONT']
        self.KSTART, self.RSTART = s.get('KSTART', s.get('UNMOVED')), s.get('RSTART', s.get('UNMOVED'))
        self.BPAWN, self.WPAWN = s.get('BPAWN', 0), s.get('WPAWN', 0)      # mark on the pawns of one side
        self.PSTART = s.get('PSTART', 0)                 # flag of a pawn that has not moved yet
        self.board, self.ledger, self.enp = s['board'], s['ledger'], s['enp']
        self.flip = 0 if s['ROW1'] else 7                # row of the board page = 7 - rank, or rank (^ 7)
        self.base = self.board - self.ledger             # offset of the board inside a snapshot
        self.span = self.base + 0x100                    # a snapshot: the ledger and the board page
        self.lin = s.get('DSEG', 0) << 4                 # linear address of the data segment
        self.epreg = 'EPREG' in s                        # the e.p. square lives in BP (a snapshot keeps it at enp)
        mu = self.mu = Uc(UC_ARCH_X86, UC_MODE_16)
        mu.mem_map(0, 0x110000)
        mu.mem_write(self.lin + s['ORIGIN'], self.code)
        for r in (UC_X86_REG_DS, UC_X86_REG_ES, UC_X86_REG_SS):
            mu.reg_write(r, self.lin >> 4)
        mu.reg_write(UC_X86_REG_CS, 0)
        if 'try.bot' in s:                               # 1 ply: the jump that plays Black's first legal move at once;
            mu.mem_write(self.lin + s['try.bot'], b'\x90\x90')      # the scan has to go on, so NOP it
        if self.cpu and self.ply >= 2:                   # the replies are leaves for both sides (the program looks deeper
            t = self.lin + s['try']                      # when Black moves, too slow here): "test bp,cx / jnz" becomes
            assert bytes(mu.mem_read(t, 3)) == b'\x85\xcd\x75'             # "test bp,bp / jns"
            mu.mem_write(t, b'\x85\xed\x79')
        self.found = []
        self.stack = STACK2 if s['save'] < STACK + 8 and s['save'] + 0x100 > STACK - 0x80 else STACK
        self.top_sp = self.stack - 2 - 2 - 16            # return slot, call try, pusha
        self.stop = s.get('over.v', STOP)                # a legal move changes the scan's return address to over.v
        mu.hook_add(UC_HOOK_CODE, self._legal, begin=self.lin + s['try.ok'], end=self.lin + s['try.ok'])
        if os.environ.get('SLOWCOPY') != '1': fast_copy(mu, self.lin + s['ORIGIN'], self.code)

    def _legal(self, uc, addr, size, user):
        sp = uc.reg_read(UC_X86_REG_SP)
        if sp != self.top_sp:                            # a deeper search level (vs-computer, PLY >= 3)
            return
        frame = uc.mem_read(self.lin + sp, 4)
        frm, to = frame[0], frame[2]                     # low bytes of the saved DI / SI
        snap = bytearray(uc.mem_read(self.lin + self.ledger, self.span))
        if self.epreg:
            o = self.enp - self.ledger
            snap[o:o + 2] = uc.reg_read(UC_X86_REG_BP).to_bytes(2, 'little')
        self.found.append((bytes(snap), frm, to))

    def frame(self, a):
        """The byte the program's fill loop leaves at address a."""
        return 0 if not a & 0x88 else (a | 8 if self.cpu else a) & self.FRONT

    def row(self, sq):
        return 7 - chess.square_rank(sq) ^ self.flip

    # --- positions -------------------------------------------------------------------------
    def encode(self, board):
        """python-chess Board -> (snapshot bytes, side code)."""
        mem = bytearray(self.span)
        for i in range(self.span):
            a = (self.ledger + i) & 0xFF
            mem[i] = self.frame(a)
        for sq, p in board.piece_map().items():
            v = self.code_of[p.piece_type]
            if p.color == chess.BLACK:
                v |= self.BLACK
            if p.piece_type == chess.PAWN:
                v |= self.WPAWN if p.color else self.BPAWN
                if chess.square_rank(sq) == (1 if p.color else 6): v |= self.PSTART
            mem[self.base + self.row(sq) * 16 + chess.square_file(sq)] = v
        def unmoved(sq, flag):
            mem[self.base + self.row(sq) * 16 + chess.square_file(sq)] |= flag
        cr = board.castling_rights
        for color, ksq, rooks in ((chess.WHITE, chess.E1, (chess.H1, chess.A1)),
                                  (chess.BLACK, chess.E8, (chess.H8, chess.A8))):
            for r in rooks:
                if cr & chess.BB_SQUARES[r]:
                    unmoved(ksq, self.KSTART); unmoved(r, self.RSTART)
        if board.ep_square is not None:
            sq = self.board + self.row(board.ep_square) * 16 + chess.square_file(board.ep_square)
            o = self.enp - self.ledger
            mem[o], mem[o + 1] = sq & 0xFF, sq >> 8
        return bytes(mem), (self.BLACK if board.turn == chess.BLACK else 0)

    def key(self, snap, side):
        """Snapshot -> comparable key: (placement FEN, castling, e.p. square, side to move)."""
        rows = []
        b = self.base
        for r in range(8):
            row, empty = '', 0
            for c in range(8):
                v = snap[b + (r ^ self.flip) * 16 + c]
                if v == 0:
                    empty += 1; continue
                if empty: row += str(empty); empty = 0
                t = self.type_of.get(v & 7)
                ch = chess.piece_symbol(t) if t else '?'
                row += ch if v & self.BLACK else ch.upper()
            rows.append(row + (str(empty) if empty else ''))
        def um(r, c, code):
            v = snap[b + (r ^ self.flip) * 16 + c]
            flag = self.KSTART if code == self.code_of[chess.KING] else self.RSTART
            return (v & ~self.BLACK & 0xFF) == (code | flag) and ((v & self.BLACK) != 0) == (r == 0)
        K, R = self.code_of[chess.KING], self.code_of[chess.ROOK]
        cast = ''
        if um(7, 4, K):
            cast += 'K' if um(7, 7, R) else ''
            cast += 'Q' if um(7, 0, R) else ''
        if um(0, 4, K):
            cast += 'k' if um(0, 7, R) else ''
            cast += 'q' if um(0, 0, R) else ''
        o = self.enp - self.ledger
        e = snap[o] | snap[o + 1] << 8
        ep = None
        if (e >> 8) == (self.board >> 8) and (e & 0x88) == 0 and (e >> 4 & 7) in (2, 5):      # only there can a pawn take
            ep = chess.square(e & 7, 7 - ((e >> 4 & 7) ^ self.flip))
        return ('/'.join(rows), cast or '-', ep, side)

    # --- the scan ----------------------------------------------------------------------------
    def scan(self, snap, side, promo=chess.QUEEN):
        """Run the program's scan on a position; return [(child snapshot, from, to)]."""
        mu, s = self.mu, self.s
        thr = self.values() if self.cpu and self.ply == 1 else [0]     # CL: search layer, or the threshold (1 ply)
        lin, o = self.lin, self.enp - self.ledger
        ep = snap[o] | snap[o + 1] << 8
        if self.epreg:                                   # not in memory: the program has frame squares there
            snap = snap[:o] + bytes([self.frame(self.enp), self.frame(self.enp + 1)]) + snap[o + 2:]
        mu.mem_write(lin + self.ledger, snap)
        bp = s['save']                                   # 1 ply and two players: the backup; from 2 plies on also
        mu.mem_write(lin + bp, snap)                     # the human's level buffer (its children are leaves)
        if self.cpu and self.ply >= 2:
            mu.mem_write(lin + bp, b'\x7f\x7f')                # best = +0x7F7F: nothing recorded
            mu.mem_write(lin + self.ledger, bytes([s['main.a'] & 0xFF]))       # the first score of the levels below: the
                                                         # program has the return address of its root scan here
        self.found = []
        for cl in thr:
            mu.mem_write(lin + self.stack - 2, self.stop.to_bytes(2, 'little') + bytes(5))      # no typed text ...
            mu.mem_write(lin + s['pkey'], bytes([PROMO_KEYS[promo]]))                    # ... but the promotion key (it may be the 5th byte)
            mu.reg_write(UC_X86_REG_SP, self.stack - 2)
            mu.reg_write(UC_X86_REG_CX, side if 'SIRACL' in s else side << 8 | cl)
            mu.reg_write(UC_X86_REG_BP, bp if self.cpu and self.ply >= 2 else ep if self.epreg else self.ledger)
            mu.reg_write(UC_X86_REG_EFLAGS, 0x0002)      # DF = 0
            try:
                mu.emu_start(lin + s['root'], self.stop, timeout=5_000_000)
            except UcError as e:
                raise RuntimeError(f'emulation error {e} at {mu.reg_read(UC_X86_REG_IP):#06x}')
            if mu.reg_read(UC_X86_REG_IP) != self.stop:
                raise RuntimeError(f'scan did not return (hang?) at {mu.reg_read(UC_X86_REG_IP):#06x}')
        # A direction may stand twice in a piece's list (harmless: the same move is just tried again): count it once.
        # (The e.p. word is left out of the comparison: without a double step it points into the table of directions.)
        once = {}
        for c in self.found:
            once.setdefault((c[0][:o] + c[0][o + 2:], c[1], c[2]), c)
        return list(once.values())

    def values(self):
        """1 ply: the thresholds at which some move is tried (quiet 0 and one per captured piece). The program
        goes through all 256; the rest try nothing, which is checked here on the published positions."""
        if not hasattr(self, 'thr'):
            seen = set()
            self.thr = [0]
            for fen, _ in POSITIONS.values():
                board = chess.Board(fen)
                snap, side = self.encode(board)
                # the other side too, unless it could take the king (the program never scans such a position)
                for sd in (side,) if board.is_check() else (side, side ^ self.BLACK):
                    for t in range(256):
                        self.thr = [t]
                        if self.scan(snap, sd): seen.add(t)
            self.thr = sorted(seen)
        return self.thr

    def is_promo(self, snap, frm, to):
        return (snap[self.base + frm] & 7) == (self.code_of[chess.PAWN] & 7) and (to >> 4) in (0, 7)

    def children(self, snap, side):
        """All legal children, promotions expanded to the four pieces by the program itself."""
        out = self.scan(snap, side)
        if any(self.is_promo(snap, f, t) for _, f, t in out):
            for piece in (chess.KNIGHT, chess.ROOK, chess.BISHOP):
                out += [c for c in self.scan(snap, side, piece) if self.is_promo(snap, c[1], c[2])]
        return out

    def count(self, snap, side):
        out = self.scan(snap, side)
        return len(out) + 3 * sum(self.is_promo(snap, f, t) for _, f, t in out)


def chess_children(board):
    out = []
    for m in board.legal_moves:
        board.push(m)
        out.append(((board.board_fen(), board.castling_xfen(), board.ep_square,
                     'b' if board.turn == chess.BLACK else 'w'), m))
        board.pop()
    return out


class Perft:
    def __init__(self, eng, verify):
        self.e, self.verify, self.errors = eng, verify, []

    def node(self, snap, side, board, depth, level):
        e = self.e
        if depth == 1 and level >= self.verify:
            return e.count(snap, side)
        kids = e.children(snap, side)
        nside = side ^ e.BLACK
        if level < self.verify:
            mine = sorted((e.key(k, 'b' if nside else 'w'), k) for k, _, _ in kids)
            ref = sorted(chess_children(board), key=lambda x: x[0])
            if [k for k, _ in mine] != [k for k, _ in ref]:
                mk, rk = [k for k, _ in mine], [k for k, _ in ref]
                extra = [k for k in mk if k not in rk]
                missing = [m.uci() for k, m in ref if k not in mk]
                self.errors.append(f'{board.fen()}: extra children {extra[:3]}, missing moves {missing[:6]}')
                return -1
            if depth == 1:
                return len(kids)
            total = 0
            for (k, snapk), (_, m) in zip(mine, ref):
                board.push(m)
                total += self.node(snapk, nside, board, depth - 1, level + 1)
                board.pop()
                if self.errors: return -1
            return total
        if depth == 1:
            return len(kids)
        return sum(self.node(k, nside, None, depth - 1, level + 1) for k, _, _ in kids)


def run(src, flags, depth, verify, names, same_as=None, quiet=False):
    eng = Engine(src, flags)
    fails = 0
    if same_as and open(same_as, 'rb').read()[:len(eng.code)] != eng.code:
        print(f'{same_as}: differs from a fresh build of {src} {" ".join(flags)}')
        fails += 1
    for name in names:
        fen, ref = POSITIONS[name]
        board = chess.Board(fen)
        snap, side = eng.encode(board)
        for d in range(1, depth + 1):
            p = Perft(eng, verify)
            t = time.time()
            try:
                n = p.node(snap, side, board.copy(), d, 0)
            except RuntimeError as ex:
                print(f'pos {name:2} d{d}: {ex}'); fails += 1; break
            ok = n == ref[d - 1] and not p.errors
            if not quiet or not ok:
                print(f'pos {name:2} d{d}: {n:>8} {"ok" if ok else "WRONG, expected " + str(ref[d - 1])}'
                      f'  ({time.time() - t:.1f} s)')
            for err in p.errors[:3]:
                print('   ', err)
            if not ok:
                fails += 1
                if not p.errors and verify < d:
                    print('    (finding the first wrong node: run again with --verify', d, ')')
                break
    return fails


def main(argv):
    depth, verify, names, same_as, quiet = 4, 2, list(POSITIONS), None, False
    args, flags, src = list(argv), [], None
    while args:
        a = args.pop(0)
        if a == '--depth': depth = int(args.pop(0))
        elif a == '--verify': verify = int(args.pop(0))
        elif a == '--pos': names = args.pop(0).split(',')
        elif a == '--same-as': same_as = args.pop(0)
        elif a == '--quiet': quiet = True
        elif a.startswith('-'): flags.append(a)
        else: src = a
    if not src:
        print(__doc__); return 2
    t = time.time()
    fails = run(src, flags, depth, verify, names, same_as, quiet)
    print(f'perft d{depth} (verified to d{min(verify, depth)}), {len(names)} positions: '
          f'{fails} failing  [{time.time() - t:.0f} s]')
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
