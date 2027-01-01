; fullchess.asm -- FullChess, two players, x86 16-bit (boot sector or DOS .COM).
;   Rules: all piece moves, legality (no move may leave or put your own king in check),
;   castling with all its conditions, en passant, promotion to queen/knight/bishop/rook,
;   checkmate and stalemate. Own code; credits and the parts that still follow Toledo
;   Atomchess (board page, setup loop shape, frame newline) are listed in docs/comparison.md.
;   Input: only a-h (either case) and 1-8 can name a square; whatever else is typed, no other key
;   can stand for one, so a wrong key never plays a move. A move is 5 keys, two squares and Enter;
;   with -DLINE it is a line that Enter ends. Promotion: the 5th key (-DLINE: the 5th character)
;   picks the piece: N knight, R rook, B bishop (either case), anything else a queen.
;
;   nasm -f bin [-Dboot] [options] fullchess.asm -o x.bin     (without -Dboot: DOS .COM)
;     -Dboot   : org 0x7C00, BIOS I/O, sets up segments and stack, halts at game end (jmp $),
;                padded to 510 bytes + 0x55AA signature (nasm errors out if code exceeds 510)
;     -Dbios   : .COM, but I/O through BIOS (int 10h/16h)
;     -DLIGHT  : no game-end indicator; at mate/stalemate no input is accepted (game freezes)
;     -DREDRAW : (only with -DLIGHT, without -DLINE) board is redrawn after every input
;     -DFIFTY  : automatic draw after 50 moves = 100 plies (-DPLIES=150: 75 moves); with LIGHT no
;                '=' is shown: after the 100th ply no move is accepted, as at mate or stalemate
;     -DFLIP   : board rotates 180 degrees when Black is to move (input stays absolute)
;   Extras, each can be left out by dropping its flag (docs/GERI-DONUS.tr.md lists the sizes):
;     -DLINE   : line editing: type freely until Enter, Backspace takes back one character
;     -DERASE  : (with -DLINE) the character taken back also disappears from the screen
;     -DCODES  : the result is W# (White won), B# (Black won), SM (stalemate) or 50 (50-move draw)
;                instead of # (mate) and = (draw)
;   Built versions (build.sh), the smallest and the largest; sizes, boot code / .COM:
;     fullchess-light (-DLIGHT) 346/330, fullchess (-DFIFTY -DFLIP -DLINE -DERASE -DCODES) 418/398;
;     fullchess without the three extras (-DFIFTY -DFLIP) 402/380. Other combinations build too.
;   Piece codes of the built versions: K1 R2 P3 B4 N5 Q6 (other builds: B2 P3 R4 N5 Q6, king 0x11); colour
;   0x20, pawn 0x80 (the sign bit), white pawn mark 0x10; a piece that has not moved yet carries a flag:
;   pawn and rook 0x40, king 0x48 (the other way round with -DLIGHT -DLINE). A frame square holds its own
;   address & 0x88.
;   Techniques: the typed text is not turned into squares, every legal move is compared with it; row 0
;   of the board is the 1st rank, so a square splits into file and rank with one aam 16; the start-up
;   code fills and sets up the memory downwards, so the board needs no pointer of its own; the eight
;   codes of the back rank are stored nowhere: a small generator (aam splits a number into quotient and
;   remainder, the remainder gives the code, both are mixed into the next number) yields them one after
;   the other and ends its own loop, with constants found by a computer search; display
;   splits colour/type with aam 0x20 and puts the colour back as the lower-case bit with aad 0x20; one
;   descriptor byte per piece (30 * (number of directions - 1) + distance of its direction list from the
;   descriptor table; 31 in fchess.com) split by one aam; some descriptors lie inside the direction lists,
;   as steps that always leave the board, and the first ones are bytes of the start-up code: the jump
;   that ends it and the displacement of the loop before it; target square
;   stepped in DL (DH = board page); one test of the direction byte tells a pawn's single step (odd
;   parity), double step (zero) and diagonal apart; the square behind a pawn's target is emptied without
;   asking whether the move is en passant: a capture turns that address into an unused memory page
;   first, and any move but a double step turns it into something that is no square, before it is kept
;   (in BP) as the en passant square; the capture test keeps colour and type only: own pieces, the frame
;   and empty squares come out below 0xF9, the king is exactly 0xF9, any other piece is above it; a
;   reply that can take the king does not return to its caller, it jumps to the code that takes the
;   move back; the first legal move changes the return address of the scan, so a scan without one
;   returns to the code for mate and stalemate, which tells them apart by trying a move that moves
;   nothing; castling starts from one addition that turns "king that has not moved, going to an odd
;   file" into "rook that has not moved", and ends with the overflow flag of a finished scan; the letter
;   table runs into the first bytes of the code behind it, which serve as the entries for the frame and
;   for a king that has not moved (the letter K is a byte of a constant there), and its last two letters
;   are harmless instructions on which a short jump lands; the display itself takes the copy from which
;   every tried move is taken back, with the letter table as its base address; the 50-move
;   counter lies outside that copy and is touched only by a move that is played; the ret for tries in the
;   reply scan is a byte of an address constant; das, one byte, stands in for "is AL zero?": with both
;   carries clear it keeps a zero and makes none; in fullchess-light (boot) a typed key is echoed by
;   the last instructions of the board display: the overflow flag tells the two apart; there the program
;   also lies at offset 0x1F00, so the page byte of the direction pointer is the mask that tells a
;   pawn's steps apart; in the .COM builds one address constant is chosen so that its two bytes are the
;   popa / ret that ends a try, and in fclite.com the direction pointer a finished scan leaves behind
;   (page 1) is the number of the DOS call that reads a key.
;   The comments below are in Turkish; docs/DEVLOG.tr.md has the full development record.
;   Labels try.ok and pkey are used by tools/perft.py (they cost no bytes).
        cpu 286
%ifndef PLIES
%define PLIES 100               ; 50 hamle = 100 yarım hamle (75 hamle kuralı için -DPLIES=150)
%endif
%ifdef REDRAW
%ifdef LINE
%error "REDRAW ile LINE birlikte kullanilamaz"
%endif
%endif
%ifdef ERASE
%ifndef LINE
%error "ERASE yalniz LINE ile kullanilir"
%endif
%define PAIR                    ; iki karakteri birden yazan disp2 gerekiyor
%endif
%ifdef CODES
%ifndef LIGHT
%define PAIR
%endif
%endif
%ifdef LIGHT
%ifndef FIFTY
%define EPBP                    ; geçerken alma karesi BP'de durur (sayaç yok, BP boş)
%endif
%endif
; KISAYEDEK (yalnız bütün ekleriyle fullchess, açılış sektörü): çizimde konum yedeği iki baytla yazılır: mov [bx+si],al
; (BX = chars, SI kareden 1 ileride). Yedek, tahta sayfasıyla aynı hizada ve doldurmanın içinde olmalı: harf tablosunun
; yeri ile veri bölütü buna göre seçildi. Tutmazsa nasm en sonda durur.
%ifdef boot
%ifdef FIFTY
%ifdef FLIP
%ifdef ERASE
%ifdef CODES
%ifndef LIGHT
%if PLIES < 127
%define KISAYEDEK
%endif
%endif
%endif
%endif
%endif
%endif
%endif
%ifndef boot
%ifndef bios
%ifndef LIGHT
%ifdef FIFTY
%ifdef FLIP
%ifdef ERASE
%ifdef CODES
%if PLIES < 127
%define TAMDOS                  ; fchess.com
%endif
%endif
%endif
%endif
%endif
%endif
%endif
%endif
%ifdef KISAYEDEK
DSEG    equ 0x07c0              ; veri bölütü: program 0. adresten başlar (ORIGIN = 0)
%elifdef EPBP
%ifdef boot
DSEG    equ 0x05d0              ; veri bölütü: program 0x1F00'dan başlar, BH = 0x1F olsun diye (bkz. pawn)
%define BHMASKE
%else
DSEG    equ 0
%endif
%else
DSEG    equ 0
%endif
%ifdef boot
%define bios
ORIGIN  equ 0x7c00-DSEG*16      ; BIOS, açılış sektörünü 0000:7C00 adresine yükler
%else
ORIGIN  equ 0x100               ; DOS .COM programları 0x100'den başlar
%endif
; TAMKORU: display bütün yazmaçları korur (disp2 ve satır düzenleme için).
%ifdef PAIR
%define TAMKORU
%elifdef LINE
%define TAMKORU
%endif
%ifdef PAIR
%ifdef bios
%define PAIRB                   ; disp2 var: satır sonu da onunla daha kısa
%elifdef ERASE
%ifdef CODES
%ifndef LIGHT
%define PAIRB                   ; DOS'ta (int 0x29) disp2 ancak üç yerden çağrılınca kısa: çizim, silme, sonuç
%define PAIRD
%endif
%endif
%endif
%endif
; SATIRICI: ekrana yazan alt program yok (display): iki int 0x10 yeterli. BP yığında korunur.
%ifdef EPBP
%ifdef bios
%ifndef TAMKORU
%define SATIRICI
; YANKI: tuşların yankısı da çizimin .c satırından geçer (main'e bakın).
%ifndef FLIP
%ifndef REDRAW
%define YANKI
%endif
%endif
%endif
%endif
%endif
; POPARET (yalnız .COM): try'ın sonundaki "popa / ret" (61 C3) ayrıca yazılmaz, değeri 0xC361 seçilen bir adres
; sabitinin içine dönülür. (Açılış sektöründe olmaz: BIOS'un CS'i 0 da 0x07C0 da olabilir, kodun adresi belli değil.)
%ifdef EPBP
%ifndef LINE
%define TAB30
%endif
%endif
%ifndef boot
%ifdef EPBP
%ifndef LINE
%ifndef YANKI
%define POPARET yiginbas        ; mov sp,SPTOP
%endif
%endif
%elifdef TAMDOS
%define TAB31
%define BPRPLY                  ; "mov bp,bx" rply'de (over ile over.v'nin adresleri tutsun diye)
%define POPARET try.hi-1        ; mov al,[pkey]
%endif
%endif
SIRACL  equ 1                   ; (test araçları için: sıra CL'de, katman CH'de)
; Aynı boydaki iki yerleşim: adresler (tablonun ilk iki baytı) ve kısa atlamalar tutsun diye biri ya da öbürü.
;   TRYTEST: "cevap katmanında hamle oynanmaz" denetimi try'ın başında, tablodaki boş bayta (ret) atlar; "mov bp,bx"
;            rply'de.
;   ONSOZ  : denetim üreteçte (move); boş hamlenin "mov si,di"si ve "mov bp,bx" try'da, '50' yazısı taramanın sonunda.
; ORTAK20: tablonun son baytı (beyaz piyonun çift adımı, 32 = 0x20) aynı zamanda try'ın ilk baytı: 20 ED = and ch,ch.
; Tabloda boş bayt kalmaz; "cevap katmanında hamle oynanmaz" denetiminin atladığı ret (C3) bir sabitin içindedir
; (DONBAYT).
%ifdef EPBP
%ifndef LINE
%define ORTAK20
%endif
%elifdef TAMDOS
%define ORTAK20
%define SONUC50
%define KISAYAMA                ; "yasal hamle var" yaması 3 bayt (bkz. .ok)
%define SAYAC80
%elifdef KISAYEDEK
%define ORTAK20
%define KISAYAMA                ; aynısı; over ile over.v'nin adresleri için başka parçalar yer değiştiriyor (SEKTOR)
%define SEKTOR
%define TAB30
%endif
%ifdef ORTAK20
%define TRYTEST
%elifdef EPBP
%define TRYTEST
%elifndef LIGHT
%ifdef FIFTY
%ifdef bios
%define TRYTEST
%endif
%endif
%ifndef TRYTEST
%define ONSOZ
%endif
%endif
        org ORIGIN

; --- Taş kodları ------------------------------------------------------------------------------
; Bir karedeki bayt: alt 3 bit taşın türü, 0x20 rengi (siyah), 0x80 piyon (işaret biti), 0x08 ya da 0x40 "hiç
; oynamadı" işareti, 0x10 bir rengin piyonlarında ek işaret (tanım tablosundaki yeri ayrı olsun diye).
; Şah en küçük tür (1): alma testi (cap) onu böyle ayırıyor. Kayan taşların (kale, fil, vezir) 0. biti 0, öbürlerinin 1.
; Sıra da serbest değil: terfi tablosu (ptab) harfleri kodlara, bulunmayan her tuşu vezire bağlıyor.
; Hangi sıranın hangi yapıda kullanıldığını yön tablosu belirliyor: her yapının boyu başka, en kısa tablo da öyle.
;   KALE2 (fullchess-light, fullchess): Ş1 K2 P3 F4 A5 V6
;   öbür derlemeler                   : Ş11 F2 P3 K4 A5 V6 (şahta da 0x10)
%ifdef TAB30
%define KALE2
%elifdef TAB31
%define KALE2
%endif
PAWN    equ 0x83                ; işaret biti: piyon (öbür bitleri türü)
KNIGHT  equ 5
%ifdef KALE2
BISHOP  equ 4
ROOK    equ 2
%define KING1
%else
BISHOP  equ 2
ROOK    equ 4
%endif
QUEEN   equ 6
%ifdef KING1
KING    equ 1
%else
KING    equ 0x11
%endif
BLACK   equ 0x20                ; renk biti: ekranda küçük harfe çevirme biti de budur
BPAWN   equ 0
WPAWN   equ 0x10                ; beyaz piyonlara ek işaret: kendi yön listelerini alsınlar diye.
; "Hiç oynamadı" işaretleri ilk hamlede silinir; şahınkiyle kaleninki aynı olamaz (try.u'daki toplama).
%ifdef KALE2
%elifdef EPBP
%define KALE12
%endif
%ifdef KALE12
KSTART  equ 0x40
RSTART  equ 0x48                ; ekranda türü 12 olur: chars'ın [12]. harfi 'R'
%else
KSTART  equ 0x48                ; ekranda türü 9 olur: chars'ın [9]. harfi 'K' (oradaki komutun bir sabitinin baytı)
RSTART  equ 0x40
%endif
PSTART  equ 0x40
TASBIT  equ 0x37                ; kodun taramada kullanılan bitleri: renk, 0x10, tür. Çerçeve de boş kare gibi 0 olur
OYNADI  equ 0xb7                ; try'da silinmeyenler: "hiç oynamadı" işaretleri dışında hepsi
; Çerçeve karesinin (tahtanın dışı) ayrı bir değeri yok, kendi adresinin 3. ve 7. bitini tutar: 0x08,
; 0x80 ya da 0x88. Hiçbiri 0 değil ve türü 0: ne boş kare ne taş sayılır.
FRONT   equ 0x88                ; o iki bitin maskesi (test araçları da buradan okur)

; --- Bellek haritası -----------------------------------------------------------------------------
; Tahta 0x8000 sayfasında, 16 sütun genişliğinde: satır 0-7 x sütun 0-7 gerçek kareler (satır 0 =
; 1. yatay, sütun 0 = a), sütun 8-15 ve satır 8-15 çerçeve. Bir adım yalnız alt bayta eklenir (DL), bu
; yüzden tahtadan taşan her adım bir çerçeve karesine düşer: sınır kontrolü gerekmez. Tahta tersten
; (yukarıdan aşağı) taranır ve çizilir: adres 0x8000'in altına inince işaret biti 0 olur, döngü biter.
board   equ 0x8000
ROW1    equ 0                   ; 1. yatayın satırı (test araçları için)
ledger  equ board               ; yedeklenen bölgenin başı: yalnız tahta
EPREG   equ 1                   ; (test araçları için: geçerken alma karesi BP'de)
hm      equ board-1             ; FIFTY: yarım hamle sayacı. Her tarama DI'yi burada bırakır.
%ifdef SAYAC80
HM0     equ 0x80+PLIES          ; sayaç buradan aşağı sayar, 0x80'de 50 hamle dolar (DH ile karşılaştırılır)
%else
HM0     equ 0xff                ; sayaç FF'den aşağı sayar
%endif
enp     equ board+0x7a          ; (yalnız test araçları için)
; hm yedeklenen bölgenin dışında ve yalnız oynanan hamlede değişir: denemelerin geri alınması ona dokunmaz. Geçerken
; alma için atlanan kare BP'de: popa eskisini geri getirir.
; Konum yedeği: çizim sırasında alınır, her hamle denemesinden sonra buradan geri yüklenir. Doldurmanın içinde durur:
; çizim yalnız kareleri yedekler, çerçeve doldurmadan kalır (bunun için tahtayla aynı hizada olmalı).
%ifdef EPBP
%define YEDEK8                  ; çizimde [bx+si]'ye yakın (BX = chars)
%ifdef boot
save    equ 0xa000
%else
save    equ 0x8200              ; (geri yüklemenin yazdığı son bayt 0x8152)
%endif
%ifdef KALE12
GERI    equ -0xae               ; geri yükleme tahtanın 0xAE bayt önünden: save+GERI'nin düşük baytı 'R' (bkz. chars)
%else
GERI    equ -0xb5               ; geri yükleme tahtanın 0xB5 bayt önünden: ledger+GERI'nin düşük baytı 'K' (bkz. chars)
%endif
%else
GERI    equ 0                   ; geri yükleme tam tahtanın başından (hemen önünde hm var); uzunluğu try.u'da
%ifdef KISAYEDEK
save    equ board+chars-start+ORIGIN+1                  ; 0x8100: iki baytla yazılır (BX = chars, SI kareden 1 ileride)
%elifdef TAMDOS
save    equ 0x8200              ; çizimde [bx+si]'ye yakın (BX = chars)
%else
save    equ 0xcd00
%endif
%endif
; Yazılan metin (BUF) yığının başladığı yerin (SPTOP) hemen üstünde: try onu SP'ye göre bulur.
%ifdef LINE
%ifdef SEKTOR
SPTOP   equ 0xc300              ; düşük baytı 0 (satir'a bakın); pkey'in yüksek baytı C3 = ret (bkz. ORTAK20)
%elifdef TAMDOS
SPTOP   equ 0xc35d              ; pkey = 0xC361: baytları 61 C3 = popa, ret (bkz. POPARET)
%else
SPTOP   equ 0xcc00              ; düşük baytı 0 (satir'a bakın)
%endif
BUF     equ SPTOP               ; yazılan satır: açılıştaki doldurmanın içinde; böylece ilk taramada eski bir hamle
                                ; kalmış olamaz
%elifdef YANKI
SPTOP   equ 0x4400              ; pkey 0xC3FF olsun diye: yüksek baytı C3 = ret (bkz. ORTAK20)
BUF     equ 0x8000+SPTOP-5      ; yazılan 5 karakter: tampon dolunca DI = 0x8000 + SP; açılıştaki doldurmanın içinde
%elifdef LIGHT
BUF     equ 0xfffb              ; yazılan 5 karakter belleğin en sonunda: tampon dolunca DI = 0 olur
%ifdef EPBP
SPTOP   equ 0xc361              ; 61 C3 = popa, ret (bkz. POPARET)
%else
SPTOP   equ BUF
%endif
%else
BUF     equ 0xcc00
SPTOP   equ BUF
%endif
TRYSP   equ SPTOP-20
                                ; kök katmanda try'ın içinde SP (call root, call try, pusha)
pkey    equ BUF+4               ; 5. karakter: terfi harfi ya da Enter

%define SETUPDI board+7         ; doldurmadan sonra DI: 1. yatayın h sütunu
; Boşa yazılan sayfalar (try'da piyon almaları). Program, yazı ve yedek bunların dışında; 0xC2 yığının çok altında, boş:
;   fullchess.bin  0x80 | alınan taşın kodu: 0x82, 0x84-0x86, 0x93, 0xA2-0xA6, 0xC2, 0xC4-0xC6, 0xD3, 0xE2-0xE6
;   öbür üçü       0x80 - kod: 0x1A-0x1E, 0x3A-0x3E, 0x5A-0x5E, 0x7A-0x7E, 0x9D, 0xAD, 0xDD, 0xED
;                  (fullchess-light.bin'in kendisi 0x1F ve 0x20 sayfalarında, yedeği 0xA0'da)

%macro putc 0                   ; AL'deki karakteri ekrana yaz
%ifdef SATIRICI
        mov ah,0x0e
        int 0x10
%elifdef bios
        call display
%else
        int 0x29
%endif
%endmacro

%macro putc2 0                  ; AL'yi, sonra AH'yi ekrana yaz (yalnız PAIR varken)
%ifdef PAIRB
        call disp2
%else
        int 0x29
        xchg al,ah
        int 0x29
%endif
%endmacro

; Tanım ve yön tabloları tek 256 baytlık sayfada olmalı; açılış kodunun hemen arkasında duruyorlar. Taş tanımı:
; BOLEN * (yön sayısı - 1) + yön listesinin tanim'den uzaklığı (< BOLEN); aam BOLEN ikisini tek komutta ayırır. Kodu k
; olan taşın tanımı tanim+k-1'de (şahı 0x11 olan derlemelerde 1 numaralı kod taramada yok). Piyonların yön listeleri
; filinkiyle bayt paylaşmaz: bu kısaltma başka bir programdan biliniyor, bilerek dışarıda bırakıldı
; (docs/comparison.md).
;
; ORTUK: açılışın sonundaki kısa atlamanın kaç baytı aynı zamanda tablonun ilk baytları. TAB30 ve TAB31 tablolar'da
; anlatılıyor;
; öbürlerinde 71 68 = jno sifir -> 2: fil = 33*3+14, 3: siyah piyon = 33*3+5 (OF = 0: setup'taki or'dan).
%define ORTUK 0
%define UZAK
%ifdef EPBP
%define ORTUK 2
%define UZAK word               ; aradaki boy tabloya uysun diye try'daki uzaklık hep 16 bit
%elifdef FIFTY
%ifndef LIGHT
%define ORTUK 2
%endif
%endif
%ifdef TAB30
BOLEN   equ 30
%elifdef TAB31
BOLEN   equ 31
%elif ORTUK == 2
BOLEN   equ 33
%else
BOLEN   equ 31
%endif
; Çizim: kareyi yedekle (SI kareden 1 ileride). YEDEK8: BX = chars, uzaklık bir bayta sığar.
%macro YEDEKLE 0
%ifdef YEDEK8
        mov bx,chars            ; (her turda: DOS'un int 0x29'u BX'i bozabilir)
        mov [byte bx+si+save-board-1-(chars-start+ORIGIN)],al
%else
        mov [si+save-board-1],al
%endif
%endmacro
; --- Arka sıra ----------------------------------------------------------------------------------
; URETEC (fullchess-light, fullchess): arka sıranın sekiz kodu (h'den a'ya kale at fil şah vezir fil at kale) hiçbir
; yerde yazılı durmaz, hesaplanır. Küçük bir rastgele sayı üreteci gibi: aam sayıyı bölüm (AH) ve kalana (AL) ayırır,
; kalan ile bir sabit taşın kodunu verir; sonra bölüm ile kod karıştırılır, bir sonraki turun sayısı çıkar. İlk sayı
; doldurmadan kalan AX = 0x8008. Sabitler bilgisayarla arandı: sekiz kod da tutsun, ilk sayı ayrıca yazılmasın, döngü
; sayaçsız bitsin. Son komut AX'i DI ile de karıştırır; DI 0x8000'in altına inince sonucun işaret biti 0 olur, döngü
; biter. At, fil ve vezir de "hiç oynamadı" işaretiyle (0x40) dizilir: ilk hamlede silinir, arada hiçbir yerde sorulmaz.
; nasm diziyi derlerken bir kez yürütüp denetler. Öbür derlemelerde sekiz kod tabloda durur (initial).
%ifdef TAB30
%define URETEC
%elifdef TAMDOS
%define URETEC
%endif
%macro ilkdizi 0
%ifndef URETEC
initial:                        ; arka sıra (kurulumdan sonra okunmaz)
        db ROOK|RSTART,KNIGHT,BISHOP,QUEEN,KING|KSTART,BISHOP,KNIGHT,ROOK|RSTART
%endif
%endmacro
%ifdef URETEC
%define SONBEYAZ                ; önce siyah taş yazılır, AL'de beyazın kodu kalır
URT_1   equ 0x7b
URT_2   equ 0xf4
URT_3   equ 12
URT_4   equ 0x42
%endif
%macro uretec_denetle 8
%assign ax_ 0x8008
%assign di_ board+7
%rep 8
%assign al_ (ax_ & 255) ^ URT_2
%assign ah_ al_ / URT_3
%assign al_ ((al_ % URT_3) + URT_4) & 255
%if al_ != (%1)
%error "arka sira ureteci tutmuyor"
%endif
%assign di_ di_-1
%assign ax_ ((al_ + ah_ * URT_1) & 255) ^ di_
%if (ax_ >> 15) != (di_ >> 15)
%error "kurulum dongusu yanlis yerde bitiyor"
%endif
%rotate 1
%endrep
%endmacro
%macro tablolar 0
%ifdef TAB31
tanim   equ $-2
%else
tanim   equ $-1-ORTUK
%endif
%ifdef TAB30
        ; tanim = js setup'ın uzaklık baytı (E6), ardından jno'nun iki baytı: 1 (şah) = 30*7+sah-tanim, 2 (kale) =
        ; 30*3+rookd-tanim, 3 (siyah piyon) = 30*3+pawnb-tanim
        db 30*3+bishd-tanim     ; 4: fil
        db 30*7+disp-tanim      ; 5: at
        db 30*7+bishd-tanim     ; 6: vezir: bishd + rookd, 8 yön art arda
%ifdef SEKTOR
disp:   db -33,-31,-18,-14,14,18,31,33
pawnb:  db -15,-17,-16,-32      ; piyon yönleri: iki çapraz, tek adım, çift adım (bu sırayla)
%else
pawnb:  db -15,-17,-16,-32      ; piyon yönleri: iki çapraz, tek adım, çift adım (bu sırayla)
disp:   db -33,-31,-18,-14,14,18,31,33
%endif
        db 30*3+pawnw-tanim     ; 0x13: beyaz piyon
bishd:  db 15
sah:    db 17,-15,-17           ; şahın 8 yönü buradan başlar (sonuncusu rookd'nin arkasındaki 15)
rookd:  db 1,-1,16,-16
        db 15
pawnw:  db 15,17,16             ; dördüncüsü (32) try'ın ilk baytı
SONTAB  equ $
        times -((30*7+sah-tanim != ((setup-setupson)&255)) || (30*3+rookd-tanim != 0x71) || (rookd+4-tanim != 27)) db 0
        times -((pawnw-tanim != 28) || (bishd-1-tanim != (PAWN|WPAWN)-0x81)) db 0
%elifdef TAB31
        ; (tanim = jcxz'nin iki baytı: 1 (şah) = 31*7+rookd-tanim, 2 (kale) = 31*3+rookd-tanim)
        db 31*3+pawnb-tanim     ; 3: siyah piyon
        db 31*3+bishd-tanim     ; 4: fil
        db 31*7+disp-tanim      ; 5: at
        db 31*7+rookd-tanim     ; 6: vezir
pawnb:  db -15,-17,-16,-32      ; piyon yönleri: iki çapraz, tek adım, çift adım (bu sırayla)
rookd:  db 1,-1,16,-16          ; şah ve vezir: rookd + bishd, 8 yön art arda
bishd:  db 15,17,-15,-17
        db 31*3+pawnw-tanim     ; 0x13: beyaz piyon
disp:   db -33,-31,-18,-14,14,18,31,33
pawnw:  db 15,17,16             ; dördüncüsü (32) try'ın ilk baytı
SONTAB  equ $
        times -((31*7+rookd-tanim != 0xe3) || (bishd+4-tanim != (PAWN|WPAWN)-0x81)) db 0
%elif ORTUK == 2
        db 33*3+rookd-tanim     ; 4: kale
        db 33*7+disp-tanim      ; 5: at
pawnb:  db -15,-17,-16,-32      ; piyon yönleri: iki çapraz, tek adım, çift adım (bu sırayla)
                                ; -15 = 0xF1 = 33*7+rookd-tanim aynı zamanda 6'nın (vezir) ve 0x11'in (şah) tanımı
        ret                     ; (tabloda boş kalan bayt; bkz. try)
rookd:  db 1,-1,16,-16          ; şah ve vezir: rookd + bishd, 8 yön art arda
bishd:  db 15,17,-15,-17        ; -15 = 0xF1 = 33*7+rookd-tanim aynı zamanda 0x11'in tanımı: şah
        db 33*3+pawnw-tanim     ; 0x13: beyaz piyon
disp:   db -31,33,31,18,14,-14,-18,-33
pawnw:  db 15,17,16,32
SONTAB  equ $-1
        times -((33*7+rookd-tanim != 0xf1) || (33*3+bishd-tanim != 0x71) || (rookd-tanim != 10)) db 0
        times -((bishd+2-tanim != KING-1) || (bishd+4-tanim != (PAWN|WPAWN)-0x81)) db 0
%else
        db 31*3+bishd-tanim     ; 2: fil
        db 31*3+pawnb-tanim     ; 3: siyah piyon
        db 31*3+rookd-tanim     ; 4: kale
        db 31*7+disp-tanim      ; 5: at
        db 31*7+rookd-tanim     ; 6: vezir
disp:   db -31,33,31,18,14,-14,-18,-33
pawnb:  db -17,-15,-16,-32      ; piyon yönleri: iki çapraz, tek adım, çift adım (bu sırayla)
                                ; -16 = 0xF0 = 31*7+rookd-tanim aynı zamanda 0x11'in tanımı: şah
        db 31*3+pawnw-tanim     ; 0x13: beyaz piyon
pawnw:  db 15,17,16,32
rookd:  db 1,-1,16,-16          ; şah ve vezir: rookd + bishd, 8 yön art arda
bishd:  db 15,17,-15,-17
SONTAB  equ $-1
        times -((31*7+rookd-tanim != 0xf0) || (pawnb+2-tanim != KING-1) || (pawnw-1-tanim != (PAWN|WPAWN)-0x81)) db 0
%endif
        times -(((tanim+1-start)^(SONTAB-start))>>8) db 0 ; tablo aynı sayfada olmalı
%endmacro
%macro ekran 0
display:                        ; AL'yi yaz. BIOS CX, DX, SI ve DI'yi korur; ötekiler satır düzenlemede ve
%ifdef TAMKORU                  ; disp2'de de gerekiyor: orada hepsi saklanır
        pusha
%else
        push bp                 ; bazı BIOS'lar ekranı kaydırırken BP'yi bozar
%endif
        mov ah,0x0e             ; (BH, 286 ve üstü bütün makinelerin BIOS'unda etkisiz: yazı etkin sayfaya gider)
        int 0x10
%ifdef TAMKORU
        popa
%else
        pop bp
%endif
        ret
%endmacro

; Çizimin satır sonu ve iki karakter birden yazan disp2 (yalnız PAIRB varken).
%macro satirsonu 0
%ifdef SEKTOR
nl:     jns display             ; çizim: SF = 0 ise AL bir harf
%elifdef KISAYAMA
nl      equ $-1                 ; ilk baytı (E3 = jcxz) bir önceki komutun, jmp short satir'ın uzaklık baytı
        db nl.w-$-1             ; jcxz .w: çizim döngüsünün gövdesi. Sıra siyahtaysa tahta 180 derece döner:
        xor si,byte 0x77        ; kare (r,c) -> (7-r,7-c); çerçeve yine çerçeveye düşer
nl.w:   inc di                  ; sıradaki kare
        lodsb
        mov [byte bx+si+save-board-1-(chars-start+ORIGIN)],al   ; konum yedeği (BX = chars)
        and al,0x2f             ; renk, tür ve çerçevenin 0x08'i
        aam 0x20                ; AH = renk (0/1), AL = tür (çerçevede AH = 0, AL = 8)
        xlatb                   ; büyük harf
        aad 0x20                ; AL += 0x20 * AH: siyah küçük harf olur; çerçevede işaret biti 1
        jns display             ; çizim: SF = 0 ise AL bir harf
%else
nl:     jns display             ; çizim: SF = 0 ise AL bir harf
%endif
%ifdef FLIP
        add di,byte -0x19       ; çerçeve: bir alt yatayın başına (sonraki inc di ile), LF ve CR
%else
        add si,byte -0x19       ; çerçeve: bir alt yatayın başına (SI bir artmışken), LF ve CR
%endif
        mov ax,0x0d0a
disp2:                          ; AL'yi, sonra AH'yi yaz (ikincisi aşağı düşerek)
%ifdef bios
        call display
        xchg al,ah
        ekran
%else
        int 0x29
        xchg al,ah
display:
        int 0x29
        ret
%endif
%endmacro

; Giriş: yazıyı oku, chk'ye (kök taramaya) dön.
%macro girdi 0
%ifdef LINE
        ; Satır düzenleme (LINE): tuşlar Enter'a kadar tamponda birikir, Backspace son karakteri siler.
        ; Tampon yığının başladığı yerden bölütün sonuna kadar: DI bölütün sonundan başa dönerse satır baştan başlar,
        ; hiçbir tuş dizisi dışına taşamaz.
satir:  mov di,sp               ; DI = SPTOP: ilk karakterin yeri
.l:
%ifdef bios
        mov ah,0
        int 0x16
        call display            ; oku ve yankıla
%else
        mov ah,1
        int 0x21
%endif
        stosb
%ifdef SEKTOR
        cmp al,8
        jne chk0                ; Enter mı? (sorusu main'de, taramanın önünde)
%else
        cmp al,0x0d
        je chk                  ; Enter: satırı dene
        cmp al,8
        jne .t
%endif
%ifdef ERASE
%ifdef PAIRB
        mov ax,0x0820           ; Backspace yankılanınca imleç geri geldi: boşluk bas, yine geri al
        call disp2
%else
        mov al,0x20
        int 0x29
        mov al,8
        int 0x29
%endif
%endif
        dec di                  ; Backspace'in kendisi
        dec di                  ; ve sildiği karakter
.t:     cmp di,sp
        jae .l
        jmp short satir         ; satır başıydı: silinecek bir şey yok (ya da tamponun sonu)
%else
        ; Giriş: her deneme 5 tuş; yazı olduğu gibi tampona konur, hamlelerle try'da karşılaştırılır.
%ifdef YANKI
        cmp di,sp               ; DI yazının içindeyse OF = 1 (0x8000 ile 0x8000 + SP arası)
        jo .k                   ; sıradaki tuş
        ; Yazı bitti (DI = 0x8000 + SP) ya da çizim bitti (DI = 0x7FFF). İkincisinde tarama eski yazıyla yapılır,
        ; zararsız: oynanmış hamlenin çıkış karesi artık boş. (Açılışta yazı yerinde doldurma var.)
        call root               ; bütün hamleleri dene; girilen hamle oynanırsa try main'e düşer. Dönerse OF = 1
        mov di,BUF
.k:     mov ah,0
        int 0x16
        stosb
        jmp short main.c        ; yankısı çizimin sonundan geçer: OF hâlâ 1, .l'ye dönülmez
%else
%ifndef bios
%ifndef REDRAW
%define GIRBX                   ; BX yön tablosunu gösteriyor (giriş hep taramadan sonra), tablo 1. sayfada: BH = 1
%endif
%endif
giris:
%ifdef LIGHT
%ifdef GIRBX
        ; Çizimden sonra tarama eski yazıyla yapılır, zararsız: oynanmış hamlenin çıkış karesi artık boş (açılışta yazı
        ; yerinde hamle yok).
        call root               ; bütün hamleleri dene; girilen hamle oynanırsa try main'e düşer
%endif
%endif
%ifdef EPBP
        mov di,BUF
%else
        mov di,sp
%endif
%ifdef GIRBX
        xchg ax,bx              ; AH = 1 (oku ve yankıla); DOS yalnız AL'yi değiştirir, AH beş tuşta da 1 kalır
%endif
.k:
%ifdef bios
        mov ah,0
        int 0x16
        stosb
        putc                    ; oku, sakla ve yankıla
%else
%ifndef GIRBX
        mov ah,1
%endif
        int 0x21
        stosb
%endif
%ifdef LIGHT
        test di,di
        jnz .k
%ifdef GIRBX
        jmp giris
%else
        call root               ; bütün hamleleri dene; girilen hamle oynanırsa try main'e düşer
%ifdef REDRAW
        jmp main                ; oynansın ya da reddedilsin, tahta yeniden çizilir
%else
        jmp giris
%endif
%endif
%else
        cmp di,BUF+5
        jne .k
        jmp chk
%endif
%endif
%endif
%endmacro

start:
ptab    equ start               ; terfi tablosu açılış kodunda
        ; Terfi tablosu açılış kodunun kendi baytlarında duruyor (bu kod yalnız bir kez çalışır): ptab = start, kodu k
        ; olan taşın harfi k-1 numaralı baytta. Bekçi (6'nın, vezirin yeri) açılış bittikten sonra her terfide 5.
        ; karakterle ezilir. LO(ptab) = 0 olduğu için arama bitince DI'nin alt baytı doğrudan taşın kodudur.
        ;   KALE2      : FD 'R' B9 'B' 'N' xx
        ;   öbürleri   : FD 'B' B9 'R' 'N' xx
        ; Harf olmayan baytların (FD, B9) 5. biti 1: büyük harfe çevrilmiş hiçbir tuş onlara eşit olamaz.
        std                     ; açılışta her şey yukarıdan aşağı yazılır
%ifdef KALE2
DOLGU   equ 0x4e42
        push dx                 ; 52 = 'R' (değeri önemsiz)
        mov cx,DOLGU            ; 'B', 'N'; aynı zamanda doldurma sayısı
%else
DOLGU   equ 0x4e52
        inc dx                  ; 42 = 'B' (değeri önemsiz)
        mov cx,DOLGU            ; 'R', 'N'; aynı zamanda doldurma sayısı
%endif
%ifdef boot
%if DSEG
        push word DSEG          ; BIOS, DS/ES/SS/SP için bir şey garanti etmez: DS = ES = DSEG
%else
        push byte 0             ; BIOS, DS/ES/SS/SP için bir şey garanti etmez: DS = ES = 0
%endif
        pop ds                  ; (SS:SP main'in başında kurulur; o ana kadar BIOS'un yığını kullanılır)
        push ds
        pop es
%endif
        mov di,SETUPDI+DOLGU
        ; Doldurma: her bayta kendi adresinin 3. ve 7. biti. İkisi de 0 ise tahta karesi (boş), değilse çerçeve.
fill:   mov ax,di
        and al,0x88
        stosb
%ifdef TAB30
%ifdef boot
        xchg ax,bp              ; son iki turda AX aynı (0x8008): BP de o olur, tahta karesi değil: geçerken alma yok
%endif
%endif
        loop fill
        ; Taşları diz: arka sıralar (bkz. URETEC), piyonlar ikinci sıralara; h sütunundan a'ya.
%ifdef URETEC
        uretec_denetle ROOK|RSTART,KNIGHT|0x40,BISHOP|0x40,KING|KSTART,QUEEN|0x40,BISHOP|0x40,KNIGHT|0x40,ROOK|RSTART
setup:  xor al,URT_2
        aam URT_3               ; AH = bölüm, AL = kalan
        add al,URT_4|BLACK      ; AL = siyah taşın kodu
%else
        mov si,initial+7
        mov cl,8
setup:  lodsb
%endif
%ifdef SONBEYAZ
        mov [di+0x70],al        ; siyah taş, 8. yatay (satır 7)
        mov byte [di+0x60],PAWN|BLACK|BPAWN|PSTART      ; siyah piyon, 7. yatay
        mov byte [di+0x10],PAWN|WPAWN|PSTART    ; beyaz piyon, 2. yatay
        xor al,BLACK
        stosb                   ; beyaz taş, 1. yatay (satır 0)
        aad URT_1               ; AL = beyaz taşın kodu + bölüm * sabit, AH = 0
        xor ax,di               ; işaret biti DI'ninki
        js setup                ; (uzaklık baytı, E6, aynı zamanda şahın tanımı: bkz. TAB30)
setupson:
%else
        stosb                   ; beyaz taş, 1. yatay (satır 0)
        mov byte [di+0x11],PAWN|WPAWN|PSTART    ; beyaz piyon, 2. yatay
        or al,BLACK
        mov [di+0x71],al        ; siyah taş, 8. yatay (satır 7)
        mov byte [di+0x61],PAWN|BLACK|BPAWN|PSTART      ; siyah piyon, 7. yatay
%ifndef EPBP
%ifndef FIFTY
        mov [di],cl             ; son turda DI = 0x7FFF, CL = 1: boş hamlenin karesi 0 kalmasın (bkz. over)
%endif
%endif
        loop setup
%endif
%ifndef TAB30                   ; (TAB30'da atlama js setup'ın hemen arkasında: BP doldurmada, yön inilen yerde)
%ifdef boot
        xchg ax,bp              ; BP = 0x7Fxx ya da 0x80xx: ilk hamlede hiçbir beyaz piyonun varamayacağı bir yer
%endif                          ; (DOS'ta gerekmez: program BP = 09xx ile başlar, orası da tahtada değil)
        cld                     ; bundan sonra dize komutları ileri yönde
%endif
%ifdef FIFTY
%define ILKGIRIS sifir
%ifdef CODES
%ifdef ONSOZ
%define SONUC50
%endif
%endif
%else
%define ILKGIRIS main
%endif
%ifdef TAB30                    ; (OF = CF = 0: setup'taki xor) aradaki try'ın üstünden atla (iki baytı da tanım)
%ifdef SEKTOR
        jno short sifir
%else
        jno short try.tur       ; oradaki jc etkisiz, main'e düşer
%endif
%elifdef TAB31
        jcxz ILKGIRIS           ; (CX = 0) aradaki try'ın üstünden atla (iki baytı tablonun da başı)
%elif ORTUK == 2
        jno short ILKGIRIS      ; try'ın başı arada duruyor, onun üstünden atla (iki baytı tablonun da başı)
%else
        jmp short ILKGIRIS
%endif

        tablolar
%ifdef EPBP
%ifndef ORTAK20
        ilkdizi
%endif
%endif

        ; try: bir hamleyi bütün etkileriyle oynar (geçerken alma, terfi, 50 hamle sayacı),
        ; sonra rakibin bütün cevaplarını tarar. Rakip şahı alabiliyorsa hamle geçersizdir.
        ; Hamle geçerliyse kök taramanın dönüş adresini değiştirir; girilen hamleyse (BUF'taki yazı) tahtada
        ; bırakır ve doğrudan aşağıdaki main'e düşer: bu yüzden try'ın başı main'in hemen önünde.
        ; Girdi: DI = çıkış karesi, SI = DX = varış karesi, AH = yön sayacı, BX = yön işaretçisi,
        ; CX = oynayan taraf (CL: 0 beyaz, 0x20 siyah; CH = 0). Çıkış: OF = 1 ise rok hazırlandı. (İçeride rply'nin
        ; ZF = 1'i: geçersiz.)
%ifdef ONSOZ
bos:    mov si,di               ; boş hamle (bkz. over): try'ın önsözü
%endif
try:
%ifdef ORTAK20
        db 0x20,0xed            ; and ch,ch: cevap katmanı: hamle oynanmaz, yalnız şah alma aranır (OF = 0 ile dön)
        jnz DONBAYT             ; (0x20 = 32: beyaz piyonun son yönü)
%elifdef TRYTEST
        test ch,ch              ; cevap katmanı: hamle oynanmaz, yalnız şah alma aranır (OF = 0 ile dön)
        jnz tanim+9             ; tablodaki ret
%endif
        pusha
        salc                    ; AL = 0: yukarıdaki (ya da çağrıdan hemen önceki) katman testi CF'yi 0 yaptı
        xchg al,[di]            ; taşı al, çıkış karesini boşalt (DI artık serbest)
        and al,OYNADI           ; taş artık oynamış sayılır: işareti silinir
        jns .np                 ; piyon değil: BX yön tablosunu gösteriyor, kare değil (enp'ye zararsız)
        ; BX = varışın gerisindeki kare (beyazda -16, siyahta +16). Toplama 16 bit: siyah 1. yataya varınca da sayfa
        ; tahtanınki olur (0x7FFx + 0x20).
        lea bx,[si-0x10]
        add bx,cx
%ifdef TAMDOS
        sub bh,[si]             ; hedef boşsa BX değişmez; doluysa sayfası değişir (kullanılmayan bir sayfaya düşer)
%elifdef FIFTY
        or bh,[si]              ; hedef boşsa BX değişmez; doluysa sayfası değişir (kullanılmayan bir sayfaya
                                ; düşer). Hep eksi kalır: sayaç buna bakar
%elifdef YEDEK8
        sub bh,[si]             ; hedef boşsa BX değişmez; doluysa sayfası değişir (kullanılmayan bir sayfaya düşer)
%else
        add bh,[si]             ; (aynısı, yukarı doğru: aşağıdaki sayfalarda açılış sektörünün kendisi var)
%endif
        mov [bx],ch             ; geçerken alınan piyonu kaldır (CH = 0). Düz adımda o kare zaten boş; almada boşa yazar
        ; AH 0 ise bu yön çift adımdı (piyon listesinin son yönü): BX atlanan kare kalır. Öbürlerinde sayfası değişir:
        ; kare değil.
%ifdef TAMDOS
        or bh,ah                ; (sayfa 0x80 yalnız çift adımda kalır; almasız hamlede hep eksi: sayaç buna bakar)
%elifdef YEDEK8
        sub bh,ah
%else
        add bh,ah
%endif
        sub dl,[si+0x18]        ; son satır mı? Bir ilerideki satırın çerçeve karesi 7. satırdan bakınca 0x88,
                                ; öbürlerinden 0x08: fark yalnız 0. ve 7. satırda eksi (siyah 0.'a, beyaz 7.'ye varır)
        jns .nq
        ; Terfi: son tuşun kodu ptab'da aranır; bulunamazsa sondaki bekçiye (kendisine) çarpar.
%if ORIGIN == 0
        xor di,di               ; ptab = 0
%else
        mov di,ptab
%endif
        mov al,[pkey]
.hi     equ $-1                 ; pkey'in yüksek baytı
        and al,0xdf             ; büyük harfe çevir
        mov [di+5],al           ; bekçi = 5. karakter
.p:     scasb
        jne .p
        xchg ax,di              ; AL = eşleşmenin bir sonrasının alt baytı = taş kodu
        or al,cl                ; rengi ekle
.nq:
.np:
%ifdef BPRPLY
%elifdef ORTAK20
        mov bp,bx               ; geçerken alma karesi (popa eskisini geri getirir)
%elifndef TRYTEST
        mov bp,bx               ; geçerken alma karesi (popa eskisini geri getirir)
%endif
        call rply               ; taşı varışa koy, cevapları tara. Rakip şahımızı alabiliyorsa dönülmez: try.k
.ok:    mov si,sp               ; SI = pusha çerçevesi: [si] = çıkış (DI), [si+2] = varış (SI)
%ifndef LIGHT
        ; Yasal hamle var: kök tarama over'a değil over.v'ye dönsün.
%ifdef KISAYAMA
        or [si+SPTOP-2-TRYSP],al        ; AL: cevap taramasının sonundaki harf ('5' ya da 'S'). Adresler buna göre: over
                                        ; bu harfle or'lanınca over.v olur
%else
        mov byte [si+SPTOP-2-TRYSP],(over.v-start)&255
%endif
%endif
        ; Girilen hamle bu mu? Yazı kareye çevrilmez: denenen hamlenin kareleri yazıyla karşılaştırılır.
        ; Böylece a1-h8 dışındaki hiçbir yazı bir hamleye eşit çıkamaz, ayrıca denetim gerekmez.
.c:     lodsw                   ; önce çıkış, sonra varış
        aam 16                  ; AH = yatay (0..7), AL = sütun (0..7)
        sub ax,[UZAK si+BUF-TRYSP-2]    ; yazının aynı karesi; doğruysa -0x3141 ('1','A') ya da -0x3161 ('1','a')
        or al,0x20              ; ikisi yalnız 5. bitte ayrılır: büyük/küçük harf fark etmez
        xor ax,-0x3141          ; eşit değilse try.u'ya ZF = 0 ("geçerli") ile gidilir
        jnz .h
        shr ch,1                ; CH = 1 (rply): ilk turda CF = 1, ikinci turda CF = 0; sonunda CH = 0
.tur:   jc .c
        ; Eşleşti: hamle tahtada kalır ve main'e düşülür. CL artık rakip (sıra ona geçti), CH = 0: CX yalnız sıra
        ; (0: beyaz).
%ifdef FIFTY
%ifdef LIGHT
        ; Sonuç göstergesi yokken 50 hamle: sayaç dolduysa hiçbir hamle oynanmaz (oyun mat ya da
        ; pattaki gibi donar). Konum try.u'da yedekten geri gelir (ZF = 1: geçersiz sayılır).
        cmp byte [di],(HM0-PLIES)&255
        je .h
%endif
        ; 50 hamle sayacı (DI = 0x7FFF = hm: rply'nin taraması orada bitti) yalnız burada, oynanan hamlede değişir.
        ; Çerçevede [si+9] = CH = 0, [si+10] = AL: almada FA..FE, öbürlerinde 0. Piyon hamlesinde BP eksi (kare ya da
        ; kaydırılmış kare), taş hamlesinde yön tablosunu gösterir: artı.
        or [si+9],bp            ; SF = 1: alma ya da piyon hamlesi
        jns say
%ifdef SAYAC80
sifir:  mov byte [di],HM0+1     ; (Açılış da buraya atlar: sayacın ilk değeri)
%else
sifir:
%ifdef TAB30
        cld                     ; (açılış için)
%endif
        mov [di],ch             ; CH = 0. (Açılış da buraya atlar: sayacın ilk değeri)
%endif
say:    dec byte [di]           ; sıfırlanınca FF, sonra aşağı
%endif
%ifdef TAB30
%ifndef SEKTOR
        cld                     ; (açılış için: oradan da buraya gelinir)
%endif
%endif
main:
%ifdef boot
        push ds                 ; SS = DS; bir sonraki komut SP'yi kurana kadar kesme gelmez
        pop ss
%endif
        mov sp,SPTOP            ; yığını boşalt (oynanan hamlenin çerçeveleri artık gereksiz)
yiginbas equ $-2
%ifdef ORTAK20
%ifdef TAB31
DONBAYT equ try.hi              ; pkey'in C3 baytı (ret)
%elifdef SEKTOR
DONBAYT equ try.hi              ; pkey'in C3 baytı (ret)
%elifdef YANKI
DONBAYT equ try.hi              ; pkey'in C3 baytı (ret)
%else
DONBAYT equ yiginbas+1          ; SPTOP'un C3 baytı (ret)
%endif
%endif
%ifdef FLIP
        mov di,board+0x88       ; çizim DI ile (display DI'ye dokunmaz): 8. yataydan aşağı. Tahtanın üstündeki
.l:     mov si,di               ; bir çerçeve karesiyle (yeni satır) başlar
%ifndef TAMDOS
        jcxz .w                 ; sıra siyahtaysa tahta 180 derece döner:
        xor si,byte 0x77        ; kare (r,c) -> (7-r,7-c); çerçeve yine çerçeveye düşer
.w:
%endif
%ifdef SEKTOR
        mov bx,chars
        lodsb
        mov [bx+si],al          ; konum yedeği (bkz. KISAYEDEK)
        and al,0x2f             ; renk, tür ve çerçevenin 0x08'i
        aam 0x20                ; AH = renk (0/1), AL = tür (çerçevede AH = 0, AL = 8)
        xlatb                   ; büyük harf
        aad 0x20                ; AL += 0x20 * AH: siyah küçük harf olur; çerçevede işaret biti 1
        call nl                 ; harfi bas; çerçevede satır sonu
%elifdef KISAYAMA
        mov bx,chars            ; (her turda: DOS'un int 0x29'u BX'i bozabilir)
        call nl                 ; kareyi yedekle ve bas (gövdesi orada: over ile over.v'nin adresleri için, bkz. .ok)
%else
        lodsb
        YEDEKLE
%endif
%else
        mov si,board+0x88       ; çizim SI ile (display SI'ye dokunmaz): 8. yataydan aşağı. Tahtanın üstündeki
.l:     lodsb                   ; bir çerçeve karesiyle (yeni satır) başlar
        YEDEKLE
%endif
%ifndef KISAYAMA
        ; Harf: renk ile türü ayır, türün büyük harfini al, rengi küçük harf biti olarak geri ekle.
        and al,0x2f             ; renk, tür ve çerçevenin 0x08'i
        aam 0x20                ; AH = renk (0/1), AL = tür (çerçevede AH = 0, AL = 8)
%ifndef KISAYEDEK
%ifndef YEDEK8
        mov bx,chars            ; (her turda: DOS'un int 0x29'u BX'i bozabilir)
%endif
%endif
        xlatb                   ; büyük harf
        aad 0x20                ; AL += 0x20 * AH: siyah küçük harf olur; çerçevede işaret biti 1
%ifdef PAIRB
        call nl                 ; harfi bas; çerçevede satır sonu (bkz. disp2'nin önü)
%else
        jns .c
%ifdef FLIP
        add di,byte -0x19       ; çerçeve: bir alt yatayın başına, satır sonu bas
%else
        add si,byte -0x19       ; çerçeve: bir alt yatayın başına (SI bir artmışken), satır sonu bas
%endif
%ifdef SATIRICI
        mov ax,0x0e0d           ; önce CR: ekran yalnız LF'de kayar, o da aşağıdaki korumalı satırdan geçer
        int 0x10
        mov al,0x0a
%else
        mov al,0x0a
        putc
        mov al,0x0d
%endif
.c:
%ifdef SATIRICI
        push bp                 ; bazı BIOS'lar ekranı kaydırırken BP'yi bozar
        putc
        pop bp
%else
        putc
%endif
%endif
%endif
%ifdef TAMDOS
        jno .l                  ; (inc di nl'de) 1. yataydan sonra add di 0x8000'in altına iner: OF = 1, tahta bitti
%elifdef FLIP
        inc di
        js .l                   ; 1. yataydan sonra DI = 0x7FF0: tahta bitti
%else
        jno .l                  ; 1. yataydan sonra add si 0x8000'in altına iner (OF = 1), SI = 0x7FF0: tahta bitti
%endif
%ifdef LINE
%define CHKLI
%elifndef LIGHT
%define CHKLI
%endif
%ifdef CHKLI
%ifdef SEKTOR
chk0:   cmp al,0x0d             ; çizim CR ile biter: hemen taranır. Yazarken de buraya gelinir: Enter mı?
        jne satir.t
%endif
chk:
        call root               ; bütün hamleleri dene; girilen hamle oynanırsa try main'e düşer
%endif
%ifdef LIGHT
        girdi                   ; (sayaç yok; hamle kalmadıysa hiçbir giriş kabul edilmez)
%else
        ; Yasal hamle yok: mat mı pat mı? "Boş hamle" (sayacın karesinden yine oraya) denenir: şah tehdit altındaysa o
        ; da geçersizdir (ZF = 1). Sayaç 0 olmadığından try.w'deki yürüyüş orada biter; yazı da bu kareye eşit çıkamaz.
%ifdef ONSOZ
over:   call bos                ; tarama bitince DI = 0x7FFF = hm
%else
over:   mov si,di               ; tarama bitince DI = 0x7FFF = hm
        call try
%endif
%ifdef CODES
%ifndef SEKTOR
        mov ax,'SM'             ; pat
%endif                          ; (SEKTOR: AX taramanın sonundan 'SM'; try geri getirir)
        jnz .p
        mov ax,'B#'             ; CX = sıradaki taraf: 0 ise beyaz mat oldu, siyah kazandı
        jcxz .p
        mov al,'W'
%ifdef PAIRD
.p:     push byte 0             ; disp2'den CS:0000'a dönülür: orada DOS'un int 0x20'si var
        jmp short disp2
%ifndef KISAYAMA
        satirsonu
%endif
%else
.p:     putc2
%endif
%else
        mov al,'='              ; pat (50 hamlede de '=')
        jnz .p
        mov al,'#'              ; mat
.p:     putc
%endif
%ifdef boot
        jmp $                   ; dönülecek işletim sistemi yok: burada dur
%elifndef PAIRD
        int 0x20                ; DOS'a dön (yığın derin olabilir: ret kullanılamaz)
%endif
%ifdef TAMDOS
over.v  equ $-1                 ; yasal hamle var. İlk baytı (38 = cmp r/m8,r8) jmp short disp2'nin uzaklık baytı
%else
over.v:                         ; yasal hamle var
%endif
%ifdef FIFTY
%ifndef CODES
        mov al,'='
%elifndef SONUC50
        mov ax,'50'
%endif
%ifdef TAMDOS
        db 0x35                 ; cmp [di],dh: tarama bitince DI = 0x7FFF = hm, DH = 0x80
%else
        cmp byte [di+hm-(board-1)],(HM0-PLIES)&255      ; tarama bitince DI = 0x7FFF = hm
%endif
        je over.p                 ; 50 hamle doldu (mat yukarıda önce soruldu)
%endif
        girdi
%ifndef SEKTOR
%ifdef KISAYAMA
        satirsonu
%endif
%endif
%endif
        ; try'ın devamı: konumu yedekten geri yükle, sonra rok fırsatına bak.
; chars: türden harf. Devamı arkasındaki komutların baytları: [8]'in işaret biti 1 (çerçeve: satır sonu); hiç oynamamış
; şah ya da kalenin harfi: fullchess-light'ta [12] = 'R' (save+GERI'nin düşük baytı), öbürlerinde [9] = 'K' (mov
; ch,'K').
%ifdef KALE2
chars:  db '.KRPB'
%else
chars:  db '.KBPR'
%endif
try.h:  db 'NQ'                 ; komut olarak dec si, push cx: arkasındaki pop ax ile birlikte etkisiz. try'daki
                                ; kısa atlama try.u'ya yetişmediği için buraya geliyor
try.k:  pop ax                  ; şah alınabiliyor (ZF = 1): rply'nin dönüş adresini at
%ifdef EPBP
try.u:  mov di,ledger+GERI
        mov si,save+GERI
        mov ch,2                ; en az 512 bayt (fazlası çerçeve ve boş bellek, zararsız)
%else
%ifdef TAMDOS
try.u:  mov cx,0x014b           ; 331 bayt ('K' = 0x4B): ilk 128'i tahta, fazlası boş belleğe yazılır (zararsız)
        mov di,board
        mov si,save
%elifdef SEKTOR
try.u:  mov cx,0x004b           ; 75 kelime ('K' = 0x4B): ilk 64'ü tahta, fazlası çerçeve (zararsız)
        mov di,board
        mov si,save
%else
try.u:  mov ch,'K'              ; 0x4B00 bayt: ilk 128'i tahta, fazlası boş belleğe yazılır (zararsız, yalnız yavaş)
        mov si,save
        mov di,board
%endif
%endif
%ifdef SEKTOR
        rep movsw               ; tahtanın 0-7. satırları geri gelir
%else
        rep movsb               ; tahtanın 0-7. satırları geri gelir
%endif
        popa
%ifdef POPARET
        jz nsq.r                ; geçersiz hamle: rok da olamaz
%else
        jz try.r                ; geçersiz hamle: rok da olamaz
%endif
        ; Rok için ayrı bir hamle üretici yok. Hiç oynamamış şah yasal bir ilk adım attıysa
        ; (örneğin e1-f1), aynı yönde şahtan kaleye kadar bütün kareler boş mu, uçta hiç
        ; oynamamış kendi kalemiz mi ve şah şu an tehdit altında değil mi diye bakılır.
        ; Hepsi tamamsa kale şahın geçtiği kareye konur ve OF = 1 ile dönülür: üretici aynı
        ; yönde bir adım daha atar ve şahın ikinci adımını (e1-g1) sıradan bir hamle gibi dener.
        pusha                   ; üretecin yazmaçları (AL, BX, AH, DX) try.no'da geri gelir
        shr dl,1                ; CF = varış sütununun tekliği (DL = varış): şahın ilk adımı d ya da f, tek
        mov al,[di]             ; oynayan taş
        adc al,(ROOK|RSTART)-(KING|KSTART)-1    ; hiç oynamamış şah + tek sütun -> hiç oynamamış kale (rengiyle).
                                ; Bütün öbür taş/sütun çiftlerinde tahtada hiç bulunmayan bir değer çıkar
        xchg bx,di              ; BX = şahın karesi, DI = yön işaretçisi
try.w:  add bl,[di]             ; aynı yönde yürü (sayfa içinde, üreteçteki gibi sarar)
        cmp [bx],ch             ; boş mu? (try içinde CH = 0)
        je try.w
%ifdef POPARET
        push word POPARET       ; bundan sonraki ret popa / ret'e döner
%endif
        xor al,[bx]             ; yürüyüşün sonunda hiç oynamamış kendi kalemiz mi? (xor: OF = 0)
%ifdef POPARET
        jnz nsq.r               ; değil
%else
        jnz try.no
%endif
        xchg al,[bx]            ; kaleyi kaldır; rply onu şahın geçtiği kareye koyar (şahın şu an tehdit altında olup
                                ; olmaması değişmez)
        ; Şah şu an tehdit altında mı? Değilse tarama sona varır: son dec di'den OF = 1.
%ifndef POPARET
        call rply
try.no: popa
try.r:  ret
%endif

        ; rply: rakibin cevap katmanı. Tarafı (CL) çevirir, CH = 1 yapar (bu katmanda hamle
        ; oynanmaz, yalnız şah alma aranır) ve root'a düşer.
rply:   mov [si],al             ; taşı varışa koy (rokta kaleyi şahın geçtiği kareye)
%ifdef BPRPLY
        mov bp,bx               ; geçerken alma karesi (popa eskisini geri getirir; rok denetiminde zararsız)
%elifdef TRYTEST
%ifndef ORTAK20
        mov bp,bx               ; geçerken alma karesi (popa eskisini geri getirir)
%endif
%endif
        xor cx,0x100|BLACK      ; CH her rply çağrısında 0 -> 1
        ; root/play: CL tarafının bütün taşlarının bütün hamlelerini üretir.
        ; Kök katmanında (CH = 0) her hamle try ile denenir; cevap katmanında (CH = 1)
        ; rakip şahı alabilen bir hamle bulunursa ZF = 1 ile hemen dönülür.
root:
play:   mov di,board+0x77       ; h8'den a1'e
sq:     mov al,[di]
        and al,TASBIT           ; oynamadı işaretini at
        xor al,cl               ; kendi taşımızda renk biti 0 olur
        dec ax
        cmp al,(PAWN|0x10)&TASBIT
        jnc nsq                 ; kendi taşımız değil (kendi taşları: kod - 1)
        mov bx,tanim
        xlatb                   ; AL = taşın tanımı
        aam BOLEN               ; AH = yön sayısı - 1 (3 ya da 7), AL = listenin tanim'den uzaklığı
        add bl,al               ; BX = yön listesi
dir:    mov dx,di               ; DH = tahta sayfası, DL = kare
step:   add dl,[bx]             ; sonraki kare (sayfa içinde sarar: taşan adım çerçeveye düşer)
        mov si,dx
        mov al,[si]
        cmp [di],ch             ; piyon mu? (işaret biti)
        jns pawn.np
%ifdef BHMASKE
pawn:   test [bx],bh            ; piyon (BH = 0x1F, tablonun sayfası): +-16 tek adım (eşlik tek), +-32 çift adım
                                ; (sonuç 0), öbürleri çapraz
%else
pawn:   test byte [bx],0x1f     ; piyon: +-16 tek adım (eşlik tek), +-32 çift adım (sonuç 0), öbürleri çapraz
%endif
        jpo nsq.s
        jz nsq.w
        cmp si,bp               ; çapraz: geçerken alma karesiyse hedef boştur (AL = 0), aşağıda move'a gider;
        jne cap                 ; değilse yalnız rakip taşı alınabilir (boş kareyi cap geri çevirir)
.np:    test al,al
        jz move                 ; boş kareye hamle
        ; Hedefte bir şey var: rakip taşı mı, kendi taşımız mı, çerçeve mi, rakip şahı mı?
cap:    xor al,cl               ; rakip taşında renk biti 1 kalır, kendi taşımızda 0 olur
        or al,0xd8              ; yalnız renk ve tür kalır. Kendi taşı D9..DE, boş kare ve çerçeve D8 ya da F8
        cmp al,0xf8|(KING&7)    ; rakip şah F9 (en küçük tür), öbür rakip taşları FA..FE
        jc next
        jz try.k                ; rakip şahı alınabiliyor: önceki hamle geçersiz (ZF = 1, OF = 0)
move:
%ifndef TRYTEST
        test ch,ch
        jnz cont                ; cevap katmanı: hamle oynanmaz, yalnız şah alma aranır
%endif
        call try
        jo step                 ; rok hazırlandı: şahın ikinci adımı (öbür bütün dönüşlerde OF = 0)
cont:   or al,[di]              ; boş hedefte AL = 0: AL = taş; alınan taşta 4. bit 1 (0xFA..0xFE)
        and al,0x11             ; kayan taşların (2, 4, 6) 0. ve 4. bitleri 0
        jz step                 ; boş hedef ve kayan taş: aynı yönde devam
next:   inc bx                  ; sıradaki yön
        dec ah
        jns dir
        ; Yönler bitince buraya düşülür: AL sıfır olmadığı için aşağıdaki iki test etkisizdir.
nsq.w:  cmp [di],ch             ; çift adım: piyon hiç oynamamış mı? (oynamışta 1 olan bitler çift sayıda: 93, A3)
        jpe nsq
nsq.s:  das                     ; test al,al'nin bir bayt kısası: AF = CF = 0 iken yalnız AL = 0'da ZF = 1 olur, AL 0
                                ; kalır. (Yukarıdaki test'ten sonra AF, Intel'in belgesinde tanımsız; gerçek 286 ve
                                ; 386'da ölçüldü: hep 0. Bkz. docs/DEVLOG.tr.md)
        jz move                 ; ileri adım: hedef boşsa hamle; doluysa kalan yönler de ileri, bitir
nsq:    dec di                  ; sıradaki kare
        js sq
%ifdef SONUC50
        mov ax,'50'             ; (yalnız over.v için; bütün öbür dönüşlerde AX önemsiz)
%elifdef SEKTOR
        mov ax,'SM'             ; (over ile .ok için; öbür dönüşlerde önemsiz)
%endif
.r:     ret                     ; tarama bitti: ZF = 0, OF = 1 (0x8000'den 0x7FFF'ye)

%ifndef EPBP
%ifndef SEKTOR
        ilkdizi
%endif
%endif
%ifdef bios
%ifdef PAIR
        satirsonu
%elifndef SATIRICI
        ekran
%endif
%endif
        ; Tabloyla örtüşen atlama baytı tanıma uymuyorsa, tablo beklenen sayfada değilse ya da over ile over.v aynı
        ; sayfada değilse nasm burada durur.
%ifdef BHMASKE
        times -(((SONTAB-start+ORIGIN)>>8) != 0x1f) db 0        ; bkz. pawn
%endif
%ifdef GIRBX
        times -(((SONTAB-start+ORIGIN)>>8) != 1) db 0           ; bkz. giris
%endif
%ifdef TAB30
%ifdef SEKTOR
        times -(BOLEN*3+pawnb-tanim != sifir-tanim-3) db 0
%else
        times -(BOLEN*3+pawnb-tanim != try.tur-tanim-3) db 0
%endif
%elifdef TAB31
        times -(BOLEN*3+rookd-tanim != ILKGIRIS-tanim-2) db 0
%elif ORTUK == 2
        times -(BOLEN*3+pawnb-tanim != ILKGIRIS-tanim-3) db 0
%endif
%ifdef SAYAC80
        times -(HM0-PLIES != 0x80) db 0
%endif
%ifdef TAMDOS                   ; iki komuta ortak baytlar tutuyor mu
        times -(((disp2-over.v-1) != 0x38) || ((satir-nl-1) != -0x1d)) db 0
%endif
%ifdef SEKTOR
        times -((((over-start)|('SM' & 255)) ^ (over.v-start)) & 255) db 0      ; bkz. .ok'taki or
%elifdef KISAYAMA
        times -((((over-start)|('50' & 255)) ^ (over.v-start)) & 255) db 0      ; bkz. .ok'taki or
%endif
%ifndef LIGHT
        times -(((over-start)^(over.v-start))>>8) db 0
%endif
%ifdef KISAYEDEK
        times -((chars-start+ORIGIN+1) != 0x100) db 0           ; save = 0x8100
%endif
%ifdef boot
        times 510-($-$$) db 0   ; kod 510 baytı aşarsa nasm burada hata verir
        dw 0xaa55               ; açılış imzası
%endif
