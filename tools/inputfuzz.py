#!/usr/bin/env python3
"""Keyboard robustness test: what happens when the player types wrong, too few or too many keys.

Random key streams mix
  - well-formed attempts (file letter a-h in either case, digit 1-8, twice, then a 5th key: Enter, a
    promotion letter or any other key), legal and illegal;
  - stray keys, also inside an attempt: other letters and digits, punctuation, Space, Backspace, Esc,
    Tab, Enter, numeric-keypad digits, arrow and function keys (AL = 0 / E0), Ctrl+letter, the
    Alt+numpad codes;
  - short attempts (one key missing).
A model of the input says which move the keys spell; python-chess says whether it is legal.

Builds that read 5 keys per move (all but -DLINE). Checked at every key:
  1. the key is echoed, every key counts;
  2. after 5 keys the move they spell is played if it is legal, with the promotion piece of the 5th
     key, and nothing else is: a key that is not a-h / 1-8 where one is expected never stands for a
     square. (vs computer: the reply on screen must be a legal one.)
  3. recovery rule of docs/how-to-play.md: after 1-4 stray keys, typing the move and, while it is not played,
     one extra Enter before typing it again lines the count up within 4 extra Enters.

Builds with line editing (-DLINE; environment LINE=1). Lines are typed with mistakes that Backspace
takes back, with junk lines in between and Backspace on an empty line. Checked:
  4. at Enter, the move is played exactly when the first four characters left on the line spell a
     legal one (the 5th picks the promotion piece), and the board stays as it is otherwise;
  5. the row on the screen shows what was typed; with ERASE=1 (-DERASE) a character taken back is
     gone from it;
  6. recovery: stray keys followed by as many Backspaces, or by Enter, leave nothing behind.

usage: inputfuzz.py PROG [games] [seed] [--boot]
environment, as for fuzz.py: BOARDSRC=screen, FLIP=1, FIFTY=n, LIGHT=1, ALPHA=br; BOT=1 for the
vs-computer program; LINE=1, ERASE=1 for a build with these flags"""
import os, random, sys
import chess
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from run16 import run, scan_code, RUNS
import fuzz
from fuzz import engine_board, expected, LINE

BOT = os.environ.get('BOT') == '1'
ERASE = os.environ.get('ERASE') == '1'
MAXINSN = int(os.environ.get('MAXINSN', 3_000_000_000))
PIECE_OF = {'N': chess.KNIGHT, 'R': chess.ROOK, 'B': chess.BISHOP}
KINDS = ('abcdefghABCDEFGH', '12345678') * 2
KEYPAD = {'0': 0x52, '1': 0x4F, '2': 0x50, '3': 0x51, '4': 0x4B, '5': 0x4C, '6': 0x4D, '7': 0x47, '8': 0x48, '9': 0x49}
STRAY = ([(ord(c), scan_code(ord(c))) for c in 'ijklmopqstuvwxyzIJKLMOPQSTUVWXYZ90-=[];\',./`\\ ']
         + [(8, 0x0E), (0x1B, 0x01), (9, 0x0F), (0x0D, 0x1C)]                 # Backspace Esc Tab Enter
         + [(ord(c), s) for c, s in KEYPAD.items()]                          # numeric keypad digits
         + [(0, 0x48), (0xE0, 0x50), (0, 0x4B), (0xE0, 0x4D), (0, 0x3B)]     # arrows, F1
         + [(0xB0, 0), (0xC1, 0), (0xFF, 0)]                                 # Alt+numpad codes
         + [(i, scan_code(0x60 + i)) for i in (1, 3, 5, 14, 17, 18, 24, 26)])  # Ctrl+letter


def code(k): return k[0] if isinstance(k, tuple) else ord(k)


def ended(b):
    """Mate or stalemate only (python-chess also ends a game on fivefold repetition)."""
    return b.is_checkmate() or b.is_stalemate()


def spelled(b, text):
    """The legal move that the characters spell in position b, or None."""
    s = [chr(c) for c in text]
    if len(s) < 4 or not all(c in k for c, k in zip(s, KINDS)): return None
    f, t = (chess.parse_square(s[i].lower() + s[i + 1]) for i in (0, 2))
    if f == t: return None
    m = chess.Move(f, t)
    p = b.piece_at(f)
    if p and p.piece_type == chess.PAWN and chess.square_rank(t) in (0, 7):
        k5 = chr(text[4] & 0xDF) if len(text) > 4 else '\r'
        m.promotion = PIECE_OF.get(k5, chess.QUEEN)
    return m if not fuzz.game_over(b) and m in b.legal_moves else None


def settle(b, st, text, eb):
    """The keys of one attempt are in: compare the board on screen with what they spell."""
    m = spelled(b, text)
    name = ''.join(chr(c) for c in text[:12])
    if m is None:
        st['rejected'] += 1
        if eb != expected(b): st['err'] = f'attempt {name!r} changed the board (fen {b.fen()})'
        return
    st['promo'] += bool(m.promotion); st['played'] += 1
    b.push(m)
    if not BOT or ended(b):
        if expected(b) != eb: st['err'] = f'attempt {name!r}: wrong board after it (fen {b.fen()})'
        return
    for r in list(b.legal_moves):
        b.push(r)
        if expected(b) == eb: return
        b.pop()
    st['err'] = f'attempt {name!r}: no legal reply gives the board on screen (fen {b.fen()})'


def attempt_keys(b, rng):
    """The keys of one well-formed attempt, legal or not."""
    legal = list(b.legal_moves)
    if legal and rng.random() < 0.6:
        m = fuzz.biased_choice(b, rng)                              # castling, e.p., promotion, captures
    else:
        near = [y for y in b.pseudo_legal_moves if not b.is_legal(y)]    # into check, pinned, ...
        m = rng.choice(near) if near and rng.random() < 0.6 else chess.Move(rng.randrange(64), rng.randrange(64))
    ks = []
    for sq in (m.from_square, m.to_square):
        f, r = chess.square_name(sq)
        ks += [f.upper() if rng.random() < 0.3 else f, r]
    if m.promotion: k5 = rng.choice({chess.KNIGHT: 'nN', chess.ROOK: 'rR', chess.BISHOP: 'bB'}.get(m.promotion, '\rqQ 5'))
    else: k5 = '\r' if rng.random() < 0.8 else rng.choice('qx 7N')
    return ks + [k5]


def finish(st, b, text, mu, reason, whole):
    """The program stopped by itself: the last attempt must have ended the game."""
    if st['err'] or st['over']: return
    if whole and (reason == 'exit' or 'limit' in reason):
        settle(b, st, text, engine_board(mu))
        if not st['err'] and not fuzz.game_over(b):
            st['err'] = f'program stopped ({reason}) although the game is not over (fen {b.fen()})'
    else:
        st['err'] = f'program stopped asking for keys: {reason}'


def new_state(): return {'err': None, 'played': 0, 'rejected': 0, 'stray': 0, 'promo': 0, 'erased': 0, 'over': False}


def game_keys(path, boot, rng, attempts):
    """One game against a build that reads 5 keys per move."""
    b = chess.Board(); st = new_state()
    q, acc = [], []; last = [None, 0]; n = [0]

    def new_keys():
        if acc and rng.random() < 0.8: return ['\r'] * (5 - len(acc))      # line the count up again
        if rng.random() < 0.8:
            ks = attempt_keys(b, rng)
            if rng.random() < 0.15: del ks[rng.randrange(5)]
            if rng.random() < 0.3:
                for _ in range(rng.randint(1, 4)): ks.insert(rng.randrange(len(ks)), rng.choice(STRAY)); st['stray'] += 1
            elif rng.random() < 0.2: ks[rng.randrange(4)] = rng.choice(STRAY); st['stray'] += 1
            return ks
        st['stray'] += 1
        return [rng.choice(STRAY + [(ord(c), scan_code(ord(c))) for c in 'abcdefgh12345678']) for _ in range(rng.randint(1, 6))]

    def provider(uc):
        if st['err']: return None
        out = RUNS[id(uc)]
        if last[0] is not None and out[last[1]:last[1] + 1] != [chr(last[0])]:
            st['err'] = f'key {last[0]:#x}: echo {out[last[1]:][:3]!r}'; return None
        if len(acc) == 5:
            settle(b, st, acc, engine_board(uc)); acc.clear(); n[0] += 1
            if st['err']: return None
            if fuzz.game_over(b) or (BOT and not any(b.legal_moves)) or n[0] >= attempts:
                st['over'] = True; return None
        if not q: q.extend(new_keys())
        k = q.pop(0); acc.append(code(k)); last[:] = code(k), len(out)
        return k

    out, reason, mu = run(path, provider, boot, max_insn=MAXINSN)
    finish(st, b, acc, mu, reason, len(acc) == 5)
    return st


class Row:
    """The input row of a text screen: BIOS and DOS only move the cursor on Backspace and CR."""
    def __init__(self): self.c, self.x = {}, 0
    def put(self, ch):
        if ch == '\r': self.x = 0
        elif ch == '\n': self.c, self.x = {}, self.x
        elif ch == '\b': self.x = max(0, self.x - 1)
        else: self.c[self.x] = ch; self.x += 1
    def text(self): return ''.join(self.c.get(i, ' ') for i in range(max(self.c, default=-1) + 1))


def game_line(path, boot, rng, attempts):
    """One game against a build with line editing."""
    b = chess.Board(); st = new_state()
    q = []; text = []; done = [None]; n = [0]
    row, seen, want = Row(), [0], Row()

    def new_line():
        x = rng.random()
        if x < 0.75: ks = attempt_keys(b, rng); ks = ks if ks[4] != '\r' else ks[:4]
        else: ks = [rng.choice('abcdefgh12345678xq9 ') for _ in range(rng.randint(0, 40 if rng.random() < .9 else 120))]
        p = 0.15 if rng.random() < 0.6 else 0; res = []
        for k in ks:
            while rng.random() < p:                                  # a mistake, taken back
                bad = [rng.choice([s for s in STRAY if s[0] not in (8, 13)]) for _ in range(rng.randint(1, 3))]
                res += bad + ['\b'] * len(bad); st['stray'] += len(bad)
            res.append(k)
        if rng.random() < 0.1: res = ['\b'] * rng.randint(1, 3) + res        # nothing to take back
        return res + ['\r']

    def provider(uc):
        if st['err']: return None
        out = RUNS[id(uc)]
        for ch in out[seen[0]:]: row.put(ch)
        seen[0] = len(out)
        if done[0] is not None:                                      # Enter was typed
            before = expected(b)
            settle(b, st, done[0], engine_board(uc)); done[0] = None; n[0] += 1
            if st['err']: return None
            if expected(b) != before: want.c = {}                    # board redrawn: empty row
            if fuzz.game_over(b) or n[0] >= attempts: st['over'] = True; return None
        if max(want.c, default=0) < 70 and row.text().rstrip() != want.text().rstrip():
            st['err'] = f'row on screen {row.text()!r}, expected {want.text()!r}'; return None
        if not q: q.extend(new_line())
        k = q.pop(0); c = code(k)
        want.put(chr(c))
        if c == 13: done[0] = list(text); text.clear()
        elif c == 8:
            st['erased'] += bool(text)
            if text: text.pop()
            if ERASE: want.c[want.x] = ' '
        else: text.append(c)
        return k

    out, reason, mu = run(path, provider, boot, max_insn=MAXINSN)
    finish(st, b, done[0] or [], mu, reason, done[0] is not None)
    return st


def recovery(path, boot):
    """The rules in docs/how-to-play.md for getting back in step after stray keys."""
    errs, total = [], 0
    start = chess.Board()
    after = start.copy(); after.push_uci('e2e4')
    good = {expected(after)}
    if BOT:
        good = set()
        for r in list(after.legal_moves): after.push(r); good.add(expected(after)); after.pop()
    for k in range(1, 5):
        for stray in ('\r', '\b', 'x', ' ', '9'):
            for undo in ([['\b'] * k, ['\r']] if LINE else [[]]):
                plan = [stray] * k + undo + list('e2e4\r')
                st = {'extra': 0, 'result': None}; total += 1

                def provider(uc):
                    if plan: return plan.pop(0)
                    eb = engine_board(uc)               # what the player sees after typing the move
                    if eb in good: st['result'] = 'ok'; return None
                    if eb != expected(start): st['result'] = 'another move was played'; return None
                    if st['extra'] >= (0 if LINE else 4):
                        st['result'] = f'e2e4 not played after {st["extra"]} extra Enters'; return None
                    st['extra'] += 1
                    plan.extend('\re2e4\r')
                    return plan.pop(0)
                run(path, provider, boot)
                if st['result'] != 'ok': errs.append(f'{k} x {stray!r} {undo}: {st["result"]}')
    return errs, total


def main(path, games, seed, boot):
    rng = random.Random(seed)
    fails, tot = 0, {k: 0 for k in ('played', 'rejected', 'stray', 'erased', 'promo')}
    for g in range(games):
        st = (game_line if LINE else game_keys)(path, boot, rng, rng.choice([40, 80, 150]))
        for k in tot: tot[k] += st[k]
        if st['err']:
            fails += 1
            print(f'game {g}: {st["err"]}')
            if fails >= 3: break
    rec, total = recovery(path, boot)
    for e in rec: print('recovery', e)
    print(f'{games} games, {fails} failing; recovery {total - len(rec)}/{total} ok; '
          + ', '.join(f'{k}={v}' for k, v in tot.items()))
    return fails + len(rec)


if __name__ == '__main__':
    a = [x for x in sys.argv[1:] if not x.startswith('--')]
    sys.exit(1 if main(a[0], int(a[1]) if len(a) > 1 else 10, int(a[2]) if len(a) > 2 else 1,
                       '--boot' in sys.argv) else 0)
