#!/usr/bin/env python3
"""Promotion with every key (two-player builds). Plays 1.a4 b5 2.axb5 a6 3.bxa6 Bb7 4.axb7 Nc6 5.bxa8=?
once for every key code 0x00..0xFF as the 5th key, and checks that the pawn always becomes
a legal piece (queen, rook, bishop or knight): n/N knight, r/R rook, b/B bishop, every other key queen
(boot sector and DOS alike). LINE=1 (-DLINE): Enter follows the key; the Backspace key takes the "8"
back instead, so nothing may be played.
usage: promokeys.py image [--boot]"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from unicorn.x86_const import UC_X86_REG_DS
from run16 import run

PRE = 'a2a4\rb7b5\ra4b5\ra7a6\rb5a6\rc8b7\ra6b7\rb8c6\r'
BOARD = 0x8000                                      # row 0 = 1st rank; offset in the program's data segment
LINE = os.environ.get('LINE') == '1'
def want(c):
    if LINE and c == 8: return None
    return {'N': 'N', 'R': 'R', 'B': 'B'}.get(chr(c & 0xDF), 'Q')   # harf, buyuk/kucuk fark etmez

def promote(img, code, boot):
    seq = list(PRE + 'b7a8') + [chr(code)] + ['\r'] * LINE
    st = {}
    def prov(uc):
        board = (uc.reg_read(UC_X86_REG_DS) << 4) + BOARD
        if 'codes' not in st:                      # piece codes of this build, from the back rank R N B Q
            row = uc.mem_read(board, 4)
            st['codes'] = {row[i] & 7: 'RNBQ'[i] for i in range(4)}
        if seq: return seq.pop(0)
        st['a8'] = uc.mem_read(board + 0x70, 1)[0]
        st['b7'] = uc.mem_read(board + 0x61, 1)[0]
        return None
    run(img, prov, boot)
    v = st.get('a8', 0)
    ok = st.get('b7') == 0 and not (v & 0xF8) and v in st['codes']
    return (st['codes'][v] if ok else None), v

img = sys.argv[1]; boot = '--boot' in sys.argv
codes = list(range(256))
bad = []
for c in codes:
    p, v = promote(img, c, boot)
    if p != want(c):
        bad.append(f'{c:#04x}->{v:#04x}')
print(f'{len(codes)} keys, {len(bad)} failing' + (': ' + ' '.join(bad[:10]) if bad else ''))
sys.exit(1 if bad else 0)
