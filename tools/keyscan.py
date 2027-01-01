#!/usr/bin/env python3
"""Every two-key input, typed into the real program: only a1-h8 may stand for a square.

Scan codes are random (a key must be judged by its character alone), so shifted digits, keypad
digits, Ctrl and Alt codes are all covered.

The typed text is compared with every legal move, so the test plays: "k1 k2 t 4 Enter" for all pairs
and each target file t = a..h, and "e 2 k1 k2 Enter" for all pairs. The board may change only when
the text is a legal pawn move. In the 1-ply version only the threshold of quiet moves is run.
usage: keyscan.py PROG [--boot] [--row1=0|7] [--1ply] [--quick]
  --row1   row of the 1st rank in the board page (0 two players, 7 against the computer)
  --quick  one target file (e) instead of eight"""
import sys, os, random
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from unicorn import Uc, UC_ARCH_X86, UC_MODE_16, UC_HOOK_INTR, UC_HOOK_CODE
from unicorn.x86_const import *
from run16 import fast_copy

SEG = (UC_X86_REG_CS, UC_X86_REG_DS, UC_X86_REG_ES, UC_X86_REG_SS)
REG = (UC_X86_REG_AX, UC_X86_REG_BX, UC_X86_REG_CX, UC_X86_REG_DX, UC_X86_REG_SI, UC_X86_REG_DI,
       UC_X86_REG_BP, UC_X86_REG_SP, UC_X86_REG_IP, UC_X86_REG_EFLAGS)
LETTERS = {ord(c): 'abcdefgh'.index(c.lower()) for c in 'abcdefghABCDEFGH'}
PAGE = 0x7F00 if '--row1=7' in sys.argv else 0x8000       # the board: offset in the program's data segment
TOP = 0x18000                                             # memory put back before every text


class Machine:
    """The program, stopped at its first key request; type() starts from there every time."""
    def __init__(self, path, boot):
        mu = self.mu = Uc(UC_ARCH_X86, UC_MODE_16)
        mu.mem_map(0, 0x110000)
        self.low = base = 0x7C00 if boot else 0x100
        self.code = open(path, 'rb').read()
        mu.mem_write(base, self.code)
        for r in SEG: mu.reg_write(r, 0)
        mu.reg_write(UC_X86_REG_SP, 0xFFFE)
        self.keys, self.rng = [], random.Random(1)
        mu.hook_add(UC_HOOK_INTR, self.intr)
        if os.environ.get('SLOWCOPY') != '1': fast_copy(mu, base, self.code)
        mu.emu_start(base, 0xFFFFF, count=200_000_000)
        self.mem = bytes(mu.mem_read(0, TOP))
        self.top = base + len(self.code)
        self.code = self.mem[base:self.top]               # as it is now: the program may have written into itself
        self.page = (mu.reg_read(UC_X86_REG_DS) << 4) + PAGE
        self.regs = [mu.reg_read(r) for r in REG]
        self.start = self.board()

    def board(self):
        return bytes(self.mu.mem_read(self.page, 0x78))

    def quiet_only(self):
        """1 ply: after the five keys the program tries the thresholds 255..0; start at 0 (quiet moves)."""
        i = self.mem.find(b'\xfe\xc9', self.low)          # dec cl
        assert i > 0 and self.mem.find(b'\xfe\xc9', i + 1, self.low + 0x200) < 0
        def hook(uc, addr, size, _):
            if uc.reg_read(UC_X86_REG_CX) == 0: uc.reg_write(UC_X86_REG_CX, 1)
        self.mu.hook_add(UC_HOOK_CODE, hook, begin=i, end=i)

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
        mu.mem_write(0, self.mem[:self.low])
        mu.mem_write(self.top, self.mem[self.top:])
        if mu.mem_read(self.low, len(self.code)) != self.code: mu.mem_write(self.low, self.code)   # rarely (slow)
        for r, v in zip(REG, self.regs): mu.reg_write(r, v)
        self.keys = list(keys)
        ip = self.regs[8]
        assert self.mem[ip - 2] == 0xCD                   # the INT was already entered: go back to it
        mu.emu_start(ip - 2, 0xFFFFF, count=80_000_000)
        return self.board()


def scan(m, files):
    """Play the texts and look at the board."""
    bad, n = [], 0
    for k1 in range(256):
        for k2 in range(256):
            for t in files:
                n += 1
                want = LETTERS.get(k1) == t - 97 and k2 == ord('2')
                if (m.type([k1, k2, t, ord('4'), 13]) != m.start) != want: bad.append((k1, k2, 'from'))
            n += 1
            want = LETTERS.get(k1) == 4 and k2 in b'34'
            if (m.type([ord('e'), ord('2'), k1, k2, 13]) != m.start) != want: bad.append((k1, k2, 'to'))
    return n, bad


if __name__ == '__main__':
    m = Machine(sys.argv[1], '--boot' in sys.argv)
    if '--1ply' in sys.argv: m.quiet_only()
    n, bad = scan(m, b'e' if '--quick' in sys.argv else b'abcdefgh')
    show = lambda k: chr(k) if 32 < k < 127 else hex(k)
    print(f'{n} inputs, {len(bad)} wrong' + (': ' + ' '.join(f'{show(a)}{show(b)}({w})' for a, b, w in bad[:12]) if bad else ''))
    sys.exit(1 if bad else 0)
