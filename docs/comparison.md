# FullChess and the other small chess programs

[← README](../README.md)

## Why "full"

Most famous tiny chess programs play a simplified game. They leave out castling, en passant or
promotion, or let you make moves that are not legal in chess. Their authors say so openly; it is how
they get so small. FullChess asks a different question: **how small can a program be if it drops none
of the rules of movement?** The yardstick is FIDE's *Laws of Chess*, Articles 3.1–3.9 (moves,
including castling, en passant, promotion and moving into check) and Article 5 (checkmate,
stalemate).

| Program | Size | Platform | Castling | En passant | Promotion choice | Rejects illegal moves¹ | Ends on mate / stalemate |
|---|---|---|---|---|---|---|---|
| **FullChess** | **346–418 B** | boot sector | ✓ | ✓ | ✓² | ✓ | ✓³ |
| AttoChess (2026) | 272 B | DOS | ✗ | ✗ | ✗ no promotion | ✗ | ✗ |
| LeanChess | 288 B | DOS / BIOS | ✗ | ✗ | ✗ no promotion | ✗ | ✗ |
| Toledo Atomchess | 326–392 B | boot sector | ✗ | ✗ | ✗ no promotion | ✗ | ? |
| Super Micro Chess "mini" | 455 B | DOS | ✗ | ✗ | ✗ queen only | ? | ? |
| BootChess (2015) | 487 B | boot sector | ✗ | ✗ | ✗ queen only | ✗ king may move into check | ? |
| Super Micro Chess "full FIDE" | 583 B | DOS | ✓ | ✓ | ✓ | ? | ? |
| Toledo Atomchess Reloaded | 779 B | 2 boot sectors | ✓ | ✓ | ✗ queen only | ✓ | ? |

¹ Every move that breaks FIDE Article 3 is refused, including moves that leave your own king in check.
² The computer promotes to a queen; in the DOS versions to the piece you chose last.
³ `fullchess` shows `W#`, `B#`, `SM` or `50`; the other versions just stop (see [Limitations](how-to-play.md#limitations)).
? = not documented by the author. Features as documented by each author, checked on 19 November 2026.

Outside x86, ChesSkelet (ZX Spectrum) holds the Guinness record for the smallest chess program
(354 bytes, 2022; later 269 bytes); it does not implement all the rules. 1K ZX Chess (ZX81, 672 bytes,
1982–83) has no castling, promotion or en passant.

**As far as we know, FullChess is the smallest x86 chess program that implements FIDE's rules of
movement in full and fits in one 512-byte boot sector.** Every chess program under 512 bytes we know
of plays a simplified game.

## Shorter tricks we leave out

We checked the other x86 chess programs under 1 KB for tricks that would make FullChess shorter. We do
not use them, so that the code stays our own; this is what they would save.

| Program | Trick | Effect on FullChess |
|---|---|---|
| Toledo Atomchess (326–392 B) | Pawn moves told apart by their place in the direction list (`inc`/`cmp`/`dec` flag trick) | **1 byte** shorter in the computer versions (measured on 1 January 2027, with a counter that goes down by two); no gain found in the two-player ones |
| Toledo Atomchess | Stepping with the square in AX: `xchg ax,di` / `add al,[bx]` / `xchg ax,di` | **1 byte** shorter in the computer versions (measured) |
| Toledo Atomchess | Letter table holding "letter − piece code" | about 1 byte with the old piece codes; does not fit the mark on one side's pawns |
| Toledo Atomchess | Piece selection with `cmp`/`sbb`; square input with `imul`/`lea` | not shorter |
| LeanChess (288 B), AttoChess (272 B) | Letters computed with an `add`, if the bishop is shown as `O` | a few bytes, with a non-standard letter; not measured |
| LeanChess, AttoChess | Only half of the directions stored, the rest negated | a few bytes; not measured |
| ChessLin (2016) | Direction lists that share bytes (bishop −15, −17 = white pawn's first two) | up to **3 bytes** shorter, depending on the version (measured on 1 January 2027; our own table search keeps finding it, we leave it out) |
| ChessLin (2016) | Typed square turned into a board address with `sub ax,'a1'` / `aad 16` | nothing any more: no version turns the typed text into squares now, every legal move is compared with the text instead |
| ChessLin (2016) | The way back, for printing its move: square turned into two characters with `aam 16` / `add ax` | **1 byte** shorter in `fullchess-cpu`, **2** in its DOS program, used for that comparison (measured on 1 January 2027) |
| ChessLin (2016) | Back rank packed into a 32-bit constant, FPU stores to clear memory | needs a 386 and an FPU; FullChess targets a 286 |
| BootChess (487 B), Atomchess Reloaded (779 B) | Different designs | nothing we found would help |
| Super Micro Chess (455 / 583 B) | Only executables and a C version are published | no assembly source to compare |

The rows with that date were measured on the code of 1 January 2027; the other rows on earlier code of December 2026,
they were not measured again.

## Credits

- **Óscar Toledo G., [Toledo Atomchess](https://nanochess.org/chess6.html)** (© 2015–2019). FullChess
  started from Atomchess's design and keeps these ideas from it: the 16-wide board page next to
  `0x8000`, where the sign of the address ends the loops, frame squares that start a new row in the printout, the shape
  of the set-up loop and the order of the pawn directions. The code is our own: a check on 1 January 2027
  (`tools/overlap.py`) against every Atomchess build finds no run of four or more identical
  instructions in any version; the longest identical byte run is 5 bytes. The sources of BootChess,
  ChessLin, LeanChess and AttoChess share no such run either.
- **BootChess** (2015), by Olivier Poudade, already marks a pawn that has moved; FullChess marks the king, rooks and
  pawns that have not, with code of its own.
- The rule set was inspired by level L1 of [FideLite](https://github.com/cuneytinan/FideLite); FullChess is an
  independent project.
- Testing: [python-chess](https://python-chess.readthedocs.io/), [Unicorn](https://www.unicorn-engine.org/);
  in-browser running: [v86](https://copy.sh/v86/).

Comparison sources: [BootChess](https://www.chessprogramming.org/BootChess) ·
[Atomchess](https://nanochess.org/chess6.html) · [toledo-atomchess](https://github.com/nanochess/toledo-atomchess) ·
[Super Micro Chess](https://smmax.sourceforge.net/) · [LeanChess](https://leanchess.github.io/) ·
[AttoChess](https://nicholas-afk.github.io/AttoChess/) ·
[ChessLin and BootChess source](https://github.com/Alex-PaulinePoudade/Chess) ·
[1K ZX Chess](https://en.wikipedia.org/wiki/1K_ZX_Chess) ·
[ChesSkelet](https://hackaday.com/2019/03/28/writing-a-very-tiny-chess-program) ·
[Guinness record](https://www.guinnessworldrecords.com/world-records/598436-smallest-chess-computer-programme) ·
[FIDE Laws of Chess](https://rcc.fide.com/?p=842)
