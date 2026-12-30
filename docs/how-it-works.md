# How FullChess works

[← README](../README.md)

- **Board:** a 16-wide board in one 256-byte page. Columns and rows 8–15 are a frame, so a step off the board
  needs no bounds check, and loops stop when the sign bit of the address changes. This page layout comes from Óscar
  Toledo's Atomchess. Against the computer the page is at `0x7F00` and loops run up to `0x8000`. In the two-player
  versions it is at `0x8000`, its first row is the 1st rank, and loops run down until the address drops below `0x8000`.
- **Piece selection:** one descriptor byte per piece type, `28 × directions + offset of its direction
  list`; `aam 28` splits it into both in one instruction.
- **Stepping:** the target square is in DX (DH = board page, DL = square), so `add dl,[bx]` wraps
  inside the page. One test of the direction byte (`test byte [bx],0x1f`) tells a pawn's moves apart: odd
  parity = single step, zero = double step, anything else = diagonal.
- **Pieces that have not moved** carry a flag, cleared by their first move: for the king and the rooks it
  is the right to castle, for a pawn the right to the double step.
- **Capture test:** 10 or 11 bytes sort the target into "go to the next direction" (own piece, frame, empty
  square), enemy king or enemy piece.
  - *Two players:* only colour and type are kept (`and al,0x27`), so a frame square needs no value of its own: the loop
    that clears the memory stores every address `& 0x88`, which is zero on the board and never zero off it. Everything
    but an enemy piece is then below `0x21`, and the king, the largest type, gives a carry in the next addition.
  - *Against the computer:* both answers are read from the overflow flag. What is left in the register is the value of
    the captured piece; in `fullchess-cpu3` three more bytes (`sub al,11` / `aaa`) turn it into 1/3/3/5/11. The piece
    codes, the flags and the constants were found together by exhaustive search.
- **Sliding on:** in the two-player versions a captured piece comes out with a bit set that a sliding piece does not
  have, so `or al,[di]` / `and al,0x42` asks "empty target and sliding piece?" in one go. The computer versions do the
  same with their own bits.
- **Legality by trying:** each candidate move is played on the board and all replies are scanned; if one can capture
  the king, the move is illegal. The position then comes back from a copy. The same scan answers "in check?".
- **Castling** has no generator of its own: when the king's first step is legal and the king has
  never moved, the squares up to its unmoved rook must be empty and the king not in check; then the
  rook is put on the crossed square and the second step is tried as an ordinary move. One `adc` does most of
  the checking: it turns "king that has not moved, going to an odd file" into "rook that has not moved",
  and every other piece into a value that never stands on the board. A scan that runs to its end leaves the overflow
  flag set; that is the signal to try the second step.
- **En passant square and 50-move counter** are saved and restored with the position, so a rejected
  attempt undoes them automatically.
- **Mate/stalemate:** legal moves are counted while matching your input; with none, the program checks
  whether the king is attacked. The side to move is in CH, so one `loop` picks the winner's letter.
- **Typed text** is never turned into squares. Each legal move is compared with it: `aam 16` splits the square of the
  move into file and rank, and one subtraction checks both against the two characters. Nothing but a move's own spelling
  can match, so wrong keys need no test of their own.
- **Typed move:** the legal move that matches the input falls straight into the main loop; nothing is unwound.
- **Line editing** (`fullchess`): keys go to a buffer in a page of its own, indexed by BL alone, so no
  number of keys can leave it.
- **Display:** `aam 0x20` splits a square into colour and piece type, `aad 0x20` puts the colour back
  as the lower-case bit. The board flip XORs square addresses with `0x77`.
- **The computer's move is never stored:**
  - `fullchess-cpu` repeats the scan with a threshold that falls from 255 to 0 and tries only the captures worth exactly
    that much; quiet moves, worth 0, come last. The first legal move it meets is the best one and is played on the spot.
  - `fullchess-cpu3` finds the best score in a first scan, then scans again and plays the first move that reaches it. The
    scores of one level are all even or all odd, and the best one is kept one too high, so nothing can equal it until the
    main loop takes that 1 away.
- **Looking ahead** (`fullchess-cpu3`): the reply scan that checks legality also finds the opponent's best answer.
  Score = value captured − value of that answer, over 3 plies.
- **Search level in BP:** every level has its own copy of the position, with the best score of that level in front of it.
  BP points to it and grows by a constant per level. Past `0xFFFF` it starts again from a small number, so its sign bit is
  0 there, and that says "deepest level, only look at captures". No level counter is needed, and 2, 3 and 4 plies take the
  same number of bytes.
- **Promotion table in the start-up code:** the first bytes of the programs double as the table of the letters B, N and
  R. In the two-player versions `inc dx` is the letter B and `mov cx,0x524e` holds N and R, while the same number says how
  much memory to clear. The place of the match is the piece code itself. The computer versions do this with their own
  codes.
- **Bytes with two jobs:** a descriptor can also be a step in a direction list (`28 × 8 + 18` = −14 as a signed byte), and
  the letter table runs on into whatever follows it: a byte there with its top bit set starts a new line of the board.

Inline comments in `src/` are in Turkish. The full development record (every byte gained or lost,
dead ends, bugs, test numbers) is in Turkish in [`DEVLOG.tr.md`](DEVLOG.tr.md).
