# How FullChess works

[← README](../README.md)

- **Board:** a 16-wide board in one 256-byte page at `0x7F00`. Columns and rows 8–15 are a frame, so
  a step off the board needs no bounds check; loops stop when the address reaches `0x8000` (the sign
  bit). This page layout comes from Óscar Toledo's Atomchess.
- **Piece selection:** one descriptor byte per piece type, `28 × directions + offset of its direction
  list`; `aam 28` splits it into both in one instruction.
- **Stepping:** the target square is in DX (DH = board page, DL = square), so `add dl,[bx]` wraps
  inside the page (the 3-ply computer adds the step as a 16-bit number). Pawn moves are told apart by the direction byte: odd = diagonal, ±32 = double
  step.
- **Capture test:** 10–12 bytes sort the target into own piece or frame, enemy king or enemy piece.
  The piece codes and the constants were found together by exhaustive search; the two-player test
  reads the answers from the parity flag, the computer's from the overflow and carry flags. In the
  two-player versions and `fullchess-cpu` a captured piece comes out with bit 6 set, which no piece
  byte has, so one `or al,[si]` then asks "empty target and sliding piece?" at once.
- **Legality by trying:** each candidate move is played on a copy of the position and all replies
  are scanned; if one can capture the king, the move is illegal. The same scan answers "in check?".
- **Castling** has no generator of its own: when the king's first step is legal and the king has
  never moved, the squares up to its unmoved rook must be empty and the king not in check; then the
  rook is put on the crossed square and the second step is tried as an ordinary move.
- **En passant square and 50-move counter** are saved and restored with the position, so a rejected
  attempt undoes them automatically.
- **Mate/stalemate:** legal moves are counted while matching your input; with none, the program checks
  whether the king is attacked. The side to move is in CH, so one `loop` picks the winner's letter.
- **Squares from keys:** `aad 0xF0` computes file − 16 × rank in one instruction.
- **Wrong keys:** file and rank are checked together (`test ax,0xf8f8`); a pair that is not a1–h8 becomes a
  frame square, which no move starts from or goes to.
- **Line editing** (`fullchess`): keys go to a buffer in a page of its own, indexed by BL alone, so no
  number of keys can leave it. The text is never turned into squares: each legal move is compared with
  it, so nothing but a move's own spelling can match, and no check is needed.
- **Display:** `aam 0x20` splits a square into colour and piece type, `aad 0x20` puts the colour back
  as the lower-case bit. The board flip XORs square addresses with `0x77`.
- **Computer:** the reply scan that checks legality also finds the opponent's most valuable capture.
  Score = value captured − that, over 1 or 3 plies. The first scan records the best move, a second
  identical scan plays it. In `fullchess-cpu3` the values 1/3/3/5/11 take 3 more bytes after the
  capture test (`sbb al,11` / `aaa`) instead of a table.
- **Search level in BP:** in `fullchess-cpu3` BP holds the address of the level's position backup,
  above `0x8000`; every level adds a constant, and when the sum passes `0x10000` BP turns positive:
  the deepest level, where BP collects the best capture instead. No level counter is needed.
- **Promotion table in the start-up code:** the first bytes of the boot sectors double as the table
  of the letters R, B and N (`mov cx,0x4252` / `dec si` / `cld`; `dec si` is the letter N); the match
  position is the piece code itself. The computer versions do the same with their own codes.
- **Typed move:** the legal move that matches the input falls straight into the main loop; nothing is
  unwound. Where a move is 5 keys, its squares are pushed on the stack.

Inline comments in `src/` are in Turkish. The full development record (every byte gained or lost,
dead ends, bugs, test numbers) is in Turkish in [`DEVLOG.tr.md`](DEVLOG.tr.md).
