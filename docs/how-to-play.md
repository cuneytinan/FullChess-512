# How to play FullChess

[← README](../README.md)

## The four versions

| Version | Opponent | 50-move rule | Result shown, board flips | Line editing | Boot sector | DOS `.com` (in `bin/`) |
|---|---|---|---|---|---|---|
| **`fullchess-light.bin`** | a second player | – | – | – | **346 B** | 330 B `fclite.com` |
| **`fullchess.bin`** | a second player | ✓ | ✓ | ✓ | **418 B** | 398 B `fchess.com` |
| **`fullchess-cpu.bin`** | the computer, 1 ply | – | – | – | **364 B** | 343 B `fcvscpu.com` |
| **`fullchess-cpu3.bin`** | the computer, 3 plies | – | – | – | **408 B** | 395 B `fcvscpu3.com` |

**In all four, only moves typed as two squares (a1–h8) are ever played, plus an optional promotion
letter.** No other key can stand for a square; any other input is refused and leaves the board
unchanged.

What the columns mean:
- **Opponent:** two players at one keyboard, or you (White) against the computer. The computer counts
  material only: 1 ply (it takes the most valuable piece it can: queen, rook, bishop, knight, pawn),
  or 3 plies with values close to the standard ones, 1/3/3/5/11.
- **50-move rule:** the game is drawn automatically after 50 moves without a capture or pawn move.
- **Result shown, board flips:** the game ends with `W#` (checkmate, White won), `B#` (checkmate, Black
  won), `SM` (stalemate) or `50` (50-move draw), and the board turns around when Black is to move.
  Without this, the game simply stops at its end.
- **Line editing:** type freely until Enter; Backspace takes back one character, on the screen too.
  Without this, a move is always 5 keys and nothing can be taken back (see [Typing moves](#typing-moves)).
- **Sizes:** bytes of code in the boot sector (at most 510, then the `55 AA` signature) and the size
  of the DOS program.

## Typing moves

- Type a move as *from* and *to* squares, then Enter: `e2e4⏎`. Castle by moving the king: `e1g1⏎`.
- The board is 8 text rows: `.` empty, `PNBRQK` White, `pnbrqk` Black, rank 8 on top (in `fullchess`
  it turns around for Black; the coordinates you type are always the same).
- An illegal move is silently ignored; type it again.
- Against the computer you play White. From a 486 on it answers within about half a second. On a 386 `fullchess-cpu`
  needs less than a second and `fullchess-cpu3` up to two, on a 286 about two seconds and up to five and a half (worked
  out from instruction timings, not measured).

**In `fullchess`** you type a line and Enter plays it:
- **Made a typo?** Backspace takes back one character.
- **Promote** by adding the piece letter: `e7e8n⏎` gives a knight. **N**, **R**, **B** (either case) give
  knight, rook, bishop; anything else, or nothing, gives a queen.
- **The end:** `W#` White has mated, `B#` Black has mated, `SM` stalemate, `50` draw by the 50-move rule.

**In `fullchess-light`, `fullchess-cpu` and `fullchess-cpu3`** a move is exactly **5 keys**: four for the
two squares, then Enter.
- **Promote** by pressing the piece letter instead of Enter: `e7e8` then `n` gives a knight. The letters
  are the same.
- **Made a typo?** There is no line editing here, and Backspace counts as a key like any other. Fill the
  attempt up to 5 keys with Enter (it will be refused), then type the move again. A wrong key can never
  stand for a square.
- **Lost count?** Type the move. If the board is not redrawn, press Enter once more and try again; at
  most 4 extra tries line the count up.

## Running

- **Browser, nothing to install:** https://copy.sh/v86/ → *Floppy disk image* → pick any `.bin`
  → *Start*.
- **QEMU:** `qemu-system-i386 -fda bin/fullchess.img`
- **DOSBox / DOS:** run any `.com` in `bin/`, e.g. `fchess.com`.
- **Real hardware:** write the `.bin` to the first sector of a floppy or USB stick (`dd`, RaWrite).
  Not tried yet.

Files: `.bin` is the 512-byte boot sector itself; `.img` is the same sector padded to a 1.44 MB
floppy image; `.com` is the DOS program built from the same source.

## Limitations

- **No repetition or dead-position draws.** FullChess covers the rules of movement and
  checkmate/stalemate, not every draw rule.
- **The 50-move draw is automatic** (FIDE makes it a claim; `-DPLIES=150` gives the automatic
  75-move rule). Only `fullchess` has it.
- **No result shown against the computer:** at mate or stalemate the game just stops.
- **The computer is weak by design:** material only. In the DOS versions it promotes to the piece you
  chose last (normally the queen); in the boot sector always to a queen. The 3-ply version counts "no legal
  reply" as a big gain, so it may steer into stalemate.
- **Line editing only in `fullchess`** (see [Typing moves](#typing-moves)). An illegal move gives no message.
- **Not yet tried on real hardware.**
