#!/usr/bin/env python3
"""Every two-key input, typed into the real program: only a1-h8 may stand for a square.

Scan codes are random (a key must be judged by its character alone), so shifted digits, keypad
digits, Ctrl and Alt codes are all covered.

Builds that read 5 keys per move: all 256 x 256 pairs of key codes are typed as the from square and
as the to square of a move. When the program asks for the next key, the two squares it has read are
looked up in its memory (their place is found with the move e2e4): they must be that very square for
a1-h8 (either case of the letter) and no square of the board for any other pair.

Builds with line editing (-DLINE): the text is compared with every legal move, so the test plays:
"k1 k2 t 4 Enter" for all pairs and each target file t = a..h, and "e 2 k1 k2 Enter" for all pairs.
The board may change only when the text is a legal pawn move.
usage: keyscan.py PROG [--boot] [--line]"""
import sys, os, random, struct
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from unicorn import Uc, UC_ARCH_X86, UC_MODE_16, UC_HOOK_INTR
from unicorn.x86_const import *

SEG = (UC_X86_REG_CS, UC_X86_REG_DS, UC_X86_REG_ES, UC_X86_REG_SS)
REG = (UC_X86_REG_AX, UC_X86_REG_BX, UC_X86_REG_CX, UC_X86_REG_DX, UC_X86_REG_SI, UC_X86_REG_DI,
       UC_X86_REG_BP, UC_X86_REG_SP, UC_X86_REG_IP, UC_X86_REG_EFLAGS)
LETTERS = {ord(c): 'abcdefgh'.index(c.lower()) for c in 'abcdefghABCDEFGH'}
DIGITS = {ord(c): int(c) - 1 for c in '12345678'}


class Machine:
    """The program, stopped at its first key request; type() starts from there every time."""
    def __init__(self, path, boot):
        mu = self.mu = Uc(UC_ARCH_X86, UC_MODE_16)
        mu.mem_map(0, 0x110000)
        self.low = base = 0x7C00 if boot else 0x100
        mu.mem_write(base, open(path, 'rb').read())
        for r in SEG: mu.reg_write(r, 0)
        mu.reg_write(UC_X86_REG_SP, 0xFFFE)
        self.keys, self.rng = [], random.Random(1)
        mu.hook_add(UC_HOOK_INTR, self.intr)
        mu.emu_start(base, 0xFFFFF, count=200_000_000)
        self.mem = bytes(mu.mem_read(0, 0x10000))
        self.regs = [mu.reg_read(r) for r in REG]
        self.start = self.board()

    def board(self):
        return bytes(self.mu.mem_read(0x7F00, 0x78))

    def intr(self, uc, n, _):
        ah = uc.reg_read(UC_X86_REG_AX) >> 8
        if n == 0x16 or n == 0x21:
            if not self.keys:                             # stop on the INT itself, to resume from here
                uc.emu_stop(); return
            k = self.keys.pop(0)
            uc.reg_write(UC_X86_REG_AX, (self.rng.randrange(256) if n == 0x16 else ah) << 8 | k)

    def type(self, keys):
        """From the first key request: type the keys, stop when the program asks for more."""
        mu = self.mu
        mu.mem_write(self.low, self.mem[self.low:])
        for r, v in zip(REG, self.regs): mu.reg_write(r, v)
        self.keys = list(keys)
        ip = self.regs[8]
        assert self.mem[ip - 2] == 0xCD                   # the INT was already entered: go back to it
        mu.emu_start(ip - 2, 0xFFFFF, count=80_000_000)
        return self.board()


def scan_squares(m):
    """Builds that read 5 keys: look at the two squares in memory at the 5th key request."""
    word = lambda c, r: 0x7F00 + 16 * (7 - r) + c
    m.type(b'e2e4')
    mem = bytes(m.mu.mem_read(0x8000, 0x8000))
    at = 0x8000 + mem.index(struct.pack('<HH', word(4, 3), word(4, 1)))      # [to][from]
    assert mem.count(struct.pack('<HH', word(4, 3), word(4, 1))) == 1
    bad = []
    for first in (True, False):
        for k1 in range(256):
            for k2 in range(256):
                m.type(bytes([k1, k2]) + b'e4' if first else b'e2' + bytes([k1, k2]))
                v = struct.unpack('<H', m.mu.mem_read(at + 2 * first, 2))[0]
                on_board = v >> 8 == 0x7F and not v & 0x88
                want = word(LETTERS[k1], DIGITS[k2]) if k1 in LETTERS and k2 in DIGITS else None
                if (v if on_board else None) != want: bad.append((k1, k2, 'from' if first else 'to'))
    return 2 * 65536, bad


def scan_line(m):
    """Line editing: play the lines and look at the board."""
    bad, n = [], 0
    for k1 in range(256):
        for k2 in range(256):
            for t in b'abcdefgh':
                n += 1
                want = LETTERS.get(k1) == t - 97 and k2 == ord('2')
                if (m.type([k1, k2, t, ord('4'), 13]) != m.start) != want: bad.append((k1, k2, 'from'))
            n += 1
            want = LETTERS.get(k1) == 4 and k2 in b'34'
            if (m.type([ord('e'), ord('2'), k1, k2, 13]) != m.start) != want: bad.append((k1, k2, 'to'))
    return n, bad


if __name__ == '__main__':
    m = Machine(sys.argv[1], '--boot' in sys.argv)
    n, bad = (scan_line if '--line' in sys.argv else scan_squares)(m)
    show = lambda k: chr(k) if 32 < k < 127 else hex(k)
    print(f'{n} inputs, {len(bad)} wrong' + (': ' + ' '.join(f'{show(a)}{show(b)}({w})' for a, b, w in bad[:12]) if bad else ''))
    sys.exit(1 if bad else 0)
