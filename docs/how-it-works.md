# How FullChess works

[← README](../README.md)

- **Board:** a 16-wide board in one 256-byte page at `0x7F00`. Columns and rows 8–15 are a frame, so
  a step off the board needs no bounds check; loops stop when the address reaches `0x8000` (the sign
  bit). This page layout comes from Óscar Toledo's Atomchess.
- **Piece selection:** one descriptor byte per piece type, `28 × directions + offset of its direction
  list`; `aam 28` splits it into both in one instruction.
- **Stepping:** the target square is in DX (DH = board page, DL = square), so `add dl,[bx]` wraps
  inside the page. One test of the direction byte (`test byte [bx],0x1f`) tells a pawn's moves apart: odd
  parity = single step, zero = double step, anything else = diagonal.
- **Pieces that have not moved** carry a flag, cleared by their first move: for the king and the rooks it
  is the right to castle, for a pawn the right to the double step.
- **Capture test:** 10–14 bytes sort the target into "go to the next direction" (own piece, frame, empty
  square), enemy king or enemy piece. The piece codes, the flags and the constants were found together by
  exhaustive search. The two-player test uses `das` twice, so that only the king comes out positive; the
  computer's reads both answers from the overflow flag. In the two-player versions and `fullchess-cpu` a
  captured piece comes out with a bit set that a sliding piece does not have, so one `or al,[si]` then asks
  "empty target and sliding piece?" at once.
- **Legality by trying:** each candidate move is played on a copy of the position and all replies
  are scanned; if one can capture the king, the move is illegal. The same scan answers "in check?".
- **Castling** has no generator of its own: when the king's first step is legal and the king has
  never moved, the squares up to its unmoved rook must be empty and the king not in check; then the
  rook is put on the crossed square and the second step is tried as an ordinary move. One `adc` does most of
  the checking: it turns "king that has not moved, going to an odd file" into "rook that has not moved",
  and every other piece into a value that never stands on the board.
- **En passant square and 50-move counter** are saved and restored with the position, so a rejected
  attempt undoes them automatically.
- **Mate/stalemate:** legal moves are counted while matching your input; with none, the program checks
  whether the king is attacked. The side to move is in CH, so one `loop` picks the winner's letter.
- **Typed text, two players:** it is never turned into squares. Each legal move is compared with it, so
  nothing but a move's own spelling can match, and no check is needed.
- **Squares from keys, computer versions:** `aad 0xF0` computes file − 16 × rank in one instruction. File and
  rank are checked together (`test ax,0xf8f8`); a pair that is not a1–h8 becomes a frame square, which no
  move starts from or goes to.
- **Line editing** (`fullchess`): keys go to a buffer in a page of its own, indexed by BL alone, so no
  number of keys can leave it.
- **Display:** `aam 0x20` splits a square into colour and piece type, `aad 0x20` puts the colour back
  as the lower-case bit. The board flip XORs square addresses with `0x77`.
- **Computer:** the reply scan that checks legality also finds the opponent's most valuable capture.
  Score = value captured − that, over 1 or 3 plies. The first scan records the best move, a second
  identical scan plays it. In `fullchess-cpu3` the values 1/3/3/5/11 take 3 more bytes after the
  capture test (`sub al,11` / `aaa`) instead of a table.
- **Search level in BP:** in `fullchess-cpu3` BP holds the address of the level's position backup,
  above `0x8000`; every level adds a constant, and the deepest level comes out at exactly `0x10000`, so BP
  is 0 there and collects the best capture instead. No level counter is needed.
- **Promotion table in the start-up code:** the first bytes of the programs double as the table of the
  letters B, N and R (`mov cx,0x4e42` / `push dx` / `cld`; `push dx` is the letter R); the match position is
  the piece code itself. The computer versions do the same with their own codes.
- **Typed move:** the legal move that matches the input falls straight into the main loop; nothing is
  unwound. Against the computer the typed squares are pushed on the stack.
- **Bytes with two jobs:** in a few places the distance byte of a jump is also the first byte of what follows
  it (`pusha`, `call`, the first rook of the set-up table), and two unused table entries hold a program's last
  two bytes. NASM stops with an error if a later change breaks such a match.

Inline comments in `src/` are in Turkish. The full development record (every byte gained or lost,
dead ends, bugs, test numbers) is in Turkish in [`DEVLOG.tr.md`](DEVLOG.tr.md).
