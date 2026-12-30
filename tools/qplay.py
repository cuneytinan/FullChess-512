#!/usr/bin/env python3
"""Plays a random game on a real BIOS (QEMU + SeaBIOS) and checks the screen after every move.

The keys go in through the QEMU monitor, the board is read back from the text screen (0xB8000) and compared with
python-chess. Against the computer its answer must be a legal move.
usage: qplay.py image.bin [--moves N] [--seed S] [--cpu] [--line]      (needs qemu-system-i386, pip install chess)
  --cpu   the program plays Black
  --line  fullchess.bin: Enter after a promotion letter too, 50-move rule"""
import os, random, re, socket, subprocess, sys, tempfile, time
import chess

img = sys.argv[1]
opt = lambda name, d: int(sys.argv[sys.argv.index(name) + 1]) if name in sys.argv else d
moves, rng = opt('--moves', 60), random.Random(opt('--seed', 1))
cpu, line = '--cpu' in sys.argv, '--line' in sys.argv

work = tempfile.mkdtemp(prefix='qplay_')
floppy, sock = f'{work}/floppy.img', f'{work}/mon.sock'
data = open(img, 'rb').read()
open(floppy, 'wb').write(data + bytes(1474560 - len(data)))
q = subprocess.Popen(['qemu-system-i386', '-m', '4', '-drive', f'file={floppy},format=raw,if=floppy', '-boot', 'a',
                      '-display', 'none', '-vga', 'std', '-monitor', f'unix:{sock},server,nowait'],
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
while not os.path.exists(sock): time.sleep(0.05)
mon = socket.socket(socket.AF_UNIX); mon.connect(sock)


def cmd(c):
    """One monitor command; returns its output."""
    if c: mon.sendall((c + '\n').encode())
    out = b''
    while not out.endswith(b'(qemu) '): out += mon.recv(65536)
    return out.decode(errors='replace')


def screen():
    """The last complete board on the screen: 8 rows, or None."""
    v = [int(x, 16) for l in cmd('xp /2000hx 0xb8000').splitlines() if ': 0x' in l for x in l.split(':')[1].split()]
    rows = [''.join(chr(c & 255) for c in v[r * 80:r * 80 + 80]).rstrip(' \0') for r in range(25)]
    for end in range(25, 7, -1):
        if all(re.fullmatch('[.PNBRQKpnbrqk]{8}', x) for x in rows[end - 8:end]): return rows[end - 8:end]


def shown(b):
    """What the screen should show for a position, either way round (fullchess turns the board)."""
    rows = [''.join((lambda p: p.symbol() if p else '.')(b.piece_at(chess.square(f, r))) for f in range(8)) for r in range(7, -1, -1)]
    return rows, [x[::-1] for x in rows[::-1]]


def over(b):
    """The ends the programs know; a repeated position goes on."""
    return b.is_checkmate() or b.is_stalemate() or line and b.halfmove_clock >= 100


def wait(positions, s=20):
    """Wait until the screen shows one of the positions; return it."""
    t = time.time()
    while time.time() - t < s:
        now = screen()
        for b in positions:
            if now in shown(b): return b
        time.sleep(0.02)
    raise SystemExit(f'{img}: WRONG SCREEN\n' + '\n'.join(now or ['no board']) + '\nexpected one of:\n' + '\n'.join(b.fen() for b in positions[:3]))


cmd('')
board = wait([chess.Board()])
seen = dict.fromkeys(('castling', 'en passant', 'promotion', 'capture'), 0)
try:
    while len(board.move_stack) < moves and not over(board):
        legal = list(board.legal_moves)
        special = [m for m in legal if board.is_castling(m) or board.is_en_passant(m) or m.promotion]
        m = rng.choice(special) if special and rng.random() < 0.7 else rng.choice(legal)
        for k, hit in (('castling', board.is_castling(m)), ('en passant', board.is_en_passant(m)),
                       ('promotion', bool(m.promotion)), ('capture', board.is_capture(m))): seen[k] += hit
        last = {None: 'ret', chess.QUEEN: 'ret'}.get(m.promotion, chess.piece_symbol(m.promotion or 1))
        for k in [*m.uci()[:4], *([last] if last != 'ret' else []), *(['ret'] if line or last == 'ret' else [])]: cmd('sendkey ' + k + ' 10')
        board.push(m)
        if cpu and not over(board):
            after = []
            for r in board.legal_moves:
                b = board.copy(); b.push(r); after.append(b)
            board = wait(after, 60)
        else: board = wait([board])
    print(f'{os.path.basename(img)}: {len(board.move_stack)} half-moves, every screen right; ' + ', '.join(f'{k} {n}' for k, n in seen.items())
          + ('; ended by ' + ('mate' if board.is_checkmate() else 'stalemate' if board.is_stalemate() else 'the 50-move rule') if over(board) else ''))
finally:
    q.kill(); q.wait()
