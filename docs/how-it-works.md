# How FullChess works

[← README](../README.md)

- **Board:** a 16-wide board in one 256-byte page. Columns and rows 8–15 are a frame, so a step off the board
  needs no bounds check, and loops stop when the sign bit of the address changes. This page layout comes from Óscar
  Toledo's Atomchess. Against the computer the page is at `0x7F00` and loops run up to `0x8000`. In the two-player
  versions it is at `0x8000`, its first row is the 1st rank, and loops run down until the address drops below `0x8000`.
- **Setting up the back rank:** the eight codes of rook, knight, bishop, king, queen, bishop, knight, rook are not
  written down anywhere, a tiny number generator makes them. `aam 12` splits a number into quotient and remainder; the
  remainder plus a constant is the code of the next piece, and `aad` and `xor` mix quotient and code into the next
  number. A computer search found constants for which three things hold at once: all eight codes come out right, the
  first number is the one the memory-clearing loop leaves behind, and the sequence ends the loop by itself. (The
  computer versions have constants of their own.)
- **Piece selection:** one descriptor byte per piece type, `30 × (directions − 1) + offset of its direction
  list`; `aam 30` splits it into both in one instruction. (The factor is 29 to 31, as the layout of the table needs it.)
- **Stepping:** the target square is in DX (DH = board page, DL = square), so `add dl,[bx]` wraps
  inside the page. One test of the direction byte (`test byte [bx],0x1f`) tells a pawn's moves apart: odd
  parity = single step, zero = double step, anything else = diagonal. `fullchess-light.bin` places itself at offset
  `0x1F00`, so that BH, the page of the table, is the mask and the test is a byte shorter.
- **Pieces that have not moved** carry a flag, cleared by their first move: for the king and the rooks it
  is the right to castle, for a pawn the right to the double step.
- **Capture test:** an `xor` with the side to move, `or al,0xd8` and `cmp al,0xf9` sort the target into "go to the next
  direction" (own piece, frame, empty square: below `0xF9`), enemy king (the smallest type, exactly `0xF9`) or enemy piece
  (above it). Every bit but colour and type is set to 1 first, so flags, marks and the frame's own value do not matter. In the
  two-player versions a frame square needs no value of its own: the loop that clears the memory stores every address
  `& 0x88`, which is zero on the board and never zero off it. In `fullchess-cpu3` six more bytes (`add al,al` / `daa` /
  `daa` / `or al,2`) turn the type of the captured piece into twice its value: 2, 6, 6, 10, 22.
- **Sliding on:** a captured piece comes out with a bit set that a sliding piece does not have, so `or al,[di]` /
  `and al,0x11` asks "empty target and sliding piece?" in one go. The computer versions do the same with their own bits.
- **Legality by trying:** each candidate move is played on the board and all replies are scanned; if one can capture
  the king, the move is illegal. The position then comes back from a copy. The same scan answers "in check?". A reply that
  can take the king does not even return to its caller: it jumps straight to the code that brings the position back.
- **Castling** has no generator of its own: when the king's first step is legal and the king has
  never moved, the squares up to its unmoved rook must be empty and the king not in check; then the
  rook is put on the crossed square and the second step is tried as an ordinary move. One `adc` does most of
  the checking: it turns "king that has not moved, going to an odd file" into "rook that has not moved",
  and every other piece into a value that never stands on the board. A scan that runs to its end leaves the overflow
  flag set; that is the signal to try the second step.
- **En passant** needs no test of its own when a move is played: the square behind a pawn's target is always emptied. A
  normal capture turns that address into a memory page nobody uses first; for a plain step the square is empty anyway.
- **En passant square:** it is kept in BP, so it comes back with the other registers when an attempt is undone. (In
  `fullchess-cpu3` it lies in memory and comes back with the position.) The 50-move counter is touched only by a move that
  is really played.
- **Mate/stalemate** (`fullchess`): the scan is called as if there were no legal move; the first legal one changes its
  return address on the stack. Without one the scan returns to the code for the end of the game, which tries a move that
  moves nothing: if that is illegal too, it is mate. The side to move is in CX, so one `jcxz` picks the winner's letter.
- **Typed text** is never turned into squares. Each legal move is compared with it: `aam 16` splits the square of the
  move into file and rank, and one subtraction checks both against the two characters. Nothing but a move's own spelling
  can match, so wrong keys need no test of their own.
- **Typed move:** the legal move that matches the input falls straight into the main loop; nothing is unwound.
- **Line editing** (`fullchess`): keys go to a buffer that starts right above the stack; DI is both the place to write
  and the length. Whenever DI falls below the start (Backspace on an empty line, or the end of the memory reached), the line
  starts over, so no number of keys can leave the buffer.
- **Is the target empty?** For a pawn's step one byte asks that: `das` instead of `test al,al`. With both carry flags
  clear it turns zero, and only zero, into "zero flag set" and leaves the zero as it is. After a `test` the half carry is
  undefined on paper; the [captured runs](https://github.com/SingleStepTests) of a real 286 and a real 386 show it clear
  every time.
- **Display:** `aam 0x20` splits a square into colour and piece type, `aad 0x20` puts the colour back
  as the lower-case bit. The board flip XORs square addresses with `0x77`.
- **The computer's move is never stored:**
  - `fullchess-cpu` repeats the scan with a threshold that falls from 254 to 0 and tries only the captures worth exactly
    that much; quiet moves, worth 0, come last. The first legal move it meets is the best one and is played on the spot.
  - `fullchess-cpu3` finds the best score in a first scan, then scans again and plays the first move that reaches it. The
    scores of one level are all even or all odd, and the best one is kept one too high, so nothing can equal it until the
    main loop takes that 1 away.
- **Looking ahead** (`fullchess-cpu3`): the reply scan that checks legality also finds the opponent's best answer.
  Score = value captured − value of that answer, over 3 plies.
- **Search level in BP:** every level has its own copy of the position, with the best score of that level in front of it.
  BP points to it and changes by a constant per level. One bit of BP, tested together with the side to move, says "deepest
  level, only look at captures". No level counter is needed.
- **Promotion table in the start-up code:** the first bytes of the programs double as the table of the letters B, N and
  R. In the two-player versions `push dx` is the letter R and `mov cx,0x4e42` holds B and N, while the same number says how
  much memory to clear. The place of the match is the piece code itself. The computer versions do this with their own
  codes.
- **Bytes with two jobs:**
  - The first descriptors are bytes of the code itself. In the two-player versions they are the two bytes of the jump that
    ends the start-up code; in `fullchess-light` and `fullchess.bin` the displacement of the set-up loop before it is the
    king's. Against the computer the table follows the jump that closes the main loop, and the displacement of that jump is
    the king's descriptor.
  - A descriptor can also stand in the middle of a direction list, as a step that always leaves the board, or be a real
    step of it (`29 × 8 + 9` = −15 as a signed byte). The pawns' lists share no bytes with the bishop's: that saving is
    known from another program, see [Shorter tricks we leave out](comparison.md#shorter-tricks-we-leave-out).
  - In the two-player versions the white pawn's double step, 32, is the first byte of the code behind the table (`and
    ch,ch`, which asks "is this the reply scan?").
  - The letter table runs on into whatever follows it: a byte there with its top bit set starts a new line of the board,
    another one is the letter of a king or a rook that has not moved. In the two-player versions its last two letters, N
    and Q, are run as well: as instructions (`dec si`, `push cx`) they cancel out with the `pop ax` behind them, and a
    short jump reaches them where it would not reach the code after them.
  - In three of the DOS programs one address is chosen so that its two bytes are the instructions `popa` and `ret`, and the
    program returns into the middle of that number.
  - In `fclite.com` and `fcvscpu3.com` the number of the DOS call that reads a key, 1, is the page of the direction table:
    a finished scan leaves it in BH.

Inline comments in `src/` are in Turkish. The full development record (every byte gained or lost,
dead ends, bugs, test numbers) is in Turkish in [`DEVLOG.tr.md`](DEVLOG.tr.md).
