# Building, changing and testing FullChess

[← README](../README.md)

## Building

```
bash build.sh      # needs nasm; rebuilds the four .bin files and bin/, prints sizes
nasm -f bin [-Dboot] <flags> src/fullchess.asm -o x.bin     # one version by hand (no -Dboot: .COM)
```

```
fullchess-light   src/fullchess.asm       -DLIGHT
fullchess         src/fullchess.asm       -DFIFTY -DFLIP -DLINE -DERASE -DCODES
fullchess-cpu     src/fullchess-cpu.asm   -DPLY=1
fullchess-cpu3    src/fullchess-cpu.asm   -DPLY=3
```

Other combinations build too but are not prebuilt (boot / DOS bytes):
- **The extras of `fullchess`** can be dropped one by one: without the wipe of a character taken back
  (`-DERASE`) 462/440, with the results as `#` and `=` (no `-DCODES`) 458/435, without both 448/426,
  without line editing as well (`-DFIFTY -DFLIP`, 5 keys per move like the other three) 436/416. How to
  go back to that, step by step (in Turkish): [`GERI-DONUS.tr.md`](GERI-DONUS.tr.md).
- **Two players**, 5 keys per move: result and flip without the 50-move rule `-DFLIP` 421/400; 50-move rule
  only `-DLIGHT -DFIFTY` 407/388; flip only `-DLIGHT -DFLIP` 399/379; result only (no flags) 413/392;
  board redrawn after every attempt `-DLIGHT -DREDRAW` 391/371. Line editing in the smallest version
  `-DLIGHT -DLINE -DERASE` 415/392. 75-move rule `-DPLIES=150` (same size; the code is still `50`).
- **Computer:** 2 plies `-DPLY=2` and 4 plies `-DPLY=4`, both 461/440, the same as 3 plies. 4 plies are slow on an old
  machine: about 20 seconds a move on a 286, 7 on a 386 (worked out from instruction timings, not measured).

### Making your own version

Every feature is a flag, so a version is one line in `build.sh`: name, output folder, DOS name, source, flags.

| Flag | Source | What it does |
|---|---|---|
| `-DLIGHT` | `fullchess.asm` | no result at the end: at mate or stalemate the game simply takes no more moves |
| `-DFIFTY` | `fullchess.asm` | automatic draw after 50 moves without a capture or pawn move (`-DPLIES=150`: 75 moves) |
| `-DFLIP` | `fullchess.asm` | the board turns around when Black is to move |
| `-DLINE` | `fullchess.asm` | line editing: type until Enter, Backspace takes back one character |
| `-DERASE` | `fullchess.asm`, with `-DLINE` | the character taken back also disappears from the screen |
| `-DCODES` | `fullchess.asm` | result as `W#` `B#` `SM` `50` instead of `#` and `=` |
| `-DREDRAW` | `fullchess.asm`, with `-DLIGHT`, without `-DLINE` | the board is redrawn after every attempt |
| `-DPLY=1` … `-DPLY=4` | `fullchess-cpu.asm` | how many plies the computer looks ahead |

The protection against wrong keys has no flag: it is always there. A boot sector has room for 510 bytes; NASM stops
with an error when a version is larger. After any change run `python3 tools/check.py`: it reads the flags from
`build.sh` and tests what they build.

### Making it smaller

Edit `src/`, run `python3 tools/check.py`, read the size column.
- All versions come from two sources with `%ifdef` options, so a byte saved in one version can break
  another; `check.py` builds and tests them all.
- The direction lists must stay in one 256-byte page with their descriptor table.
- The test tools need the labels `try.ok` and `pkey`, in the computer source also `try.bot` and `try.oq`. They cost no bytes.
- A few bytes of the descriptor tables do two jobs (a descriptor that is also a step in a direction list). If a change
  breaks such a match, NASM stops with `TIMES value -1 is negative` on the line that checks it; lay the table out again
  with `tools/search/tablo.py`.
- `tools/search/` has the brute-force searches behind several instruction sequences;
  `tools/overlap.py` measures identical machine code against another program.
- Tricks from other programs are left out on purpose: see
  [Shorter tricks we leave out](comparison.md#shorter-tricks-we-leave-out).

## Testing

```
pip install unicorn chess
python3 tools/check.py          # quick: every version, about 1 minute on 2 cores
python3 tools/check.py full     # everything, perft to depth 4: about an hour and a half on 2 cores
```

`tools/check.py` rebuilds every version, compares the sizes with `tools/sizes.txt`, warns when NASM
quietly turns a short jump into a 5-byte pair, and runs every test on the boot sectors and the DOS
programs, with [python-chess](https://python-chess.readthedocs.io/) as referee. The programs run in
`tools/run16.py`, a 16-bit PC emulator on [Unicorn](https://www.unicorn-engine.org/) with BIOS and
DOS services; boot sectors start with random register values.

- `perft.py` — counts the legal-move tree of the program's own move generator on the standard perft
  positions and compares it with the published numbers; every child position is checked down to
  depth 2.
- `targeted.py` — hand-made cases: castling under every condition, en passant, every promotion, mate,
  stalemate, moving into check.
- `fuzz.py`, `botfuzz.py` — random games with illegal attempts mixed in; every computer move must be
  legal.
- `inputfuzz.py`, `promokeys.py`, `botpromo.py` — wrong keys, Backspace, missing keys, line editing and
  the row on the screen, every promotion key, the computer's promotion.
- `keyscan.py` — every two-key input (256 × 256 codes) as the *from* and as the *to* square of a move that is typed and
  played; only a1–h8 may count as a square.
- `edge/` — 61 tricky positions played end to end, the whole state compared with python-chess after
  every attempt; perft on them; the 50-move rule played out, also from the very first move.
- `qboot.py`, `qplay.py` — on a real BIOS (QEMU + SeaBIOS): boot an image and take a screenshot; play random games and
  check the screen after every move.

**Last full run (31 December 2026): 0 failures.** Outputs are kept in [`TEST_RESULTS.txt`](../TEST_RESULTS.txt); `test.sh` is the
older long regression with fixed seeds.
