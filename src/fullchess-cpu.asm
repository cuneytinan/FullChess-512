; fullchess-cpu.asm -- FullChess, human (White) vs computer (Black), x86 16-bit (boot or DOS .COM).
;   Same rules as fullchess.asm: legality, castling (all conditions), en passant, promotion choice.
;   The human's moves are fully checked; the computer uses the same generator, so it always
;   plays legal moves. No game-end indicator: if the computer has no move (mate/stalemate) the
;   program spins in an idle loop; if the human has no move, no input is accepted.
;   The computer only counts material. At 1 ply only the order of the values matters: pawn, knight,
;   bishop, rook, queen. At 3 plies the values are P1 N3 B3 R5 Q11. Rules and evaluation are
;   interleaved: the opponent-reply scan done for legality also collects the opponent's most
;   valuable capture. Promotion: the human's 5th key picks the piece (N knight, R rook, B bishop
;   in either case, any other key a queen). In the boot sector the computer always promotes to a
;   queen; in the .COM to the piece of the human's last 5th key (normally a queen).
;
;   Input: 5 keys, two squares and Enter; only a-h (either case) and 1-8 can name a square, so a
;   wrong key never plays a move.
;
;   nasm -f bin [-Dboot] -DPLY=n fullchess-cpu.asm -o x.bin     (no -Dboot: .COM)
;     -DPLY=1 : value of the piece captured
;     -DPLY=3 : captured - max over replies (their capture - my best capture)
;     -Dboot / -Dbios : as in fullchess.asm
;   Sizes, boot code / .COM (build.sh): fullchess-cpu (-DPLY=1) 364/343, fullchess-cpu3
;     (-DPLY=3) 408/395.
;   Piece codes: K1 P2 N3 B4 R5 Q6; colour 0x20, pawn 0x80 (the sign bit), black pawn mark 0x10,
;   frame 0x08 beside the board, 0x88 behind it; a piece that has not moved yet carries a flag: king and
;   pawn 0x40, rook 0x48.
;   Techniques, besides those of fullchess.asm: the typed text lies at 0x8000, where the display and
;   every finished scan leave DI, so no code sets a pointer to it. The computer's move is never
;   stored. At 1 ply the scan is repeated with a falling threshold (CL) and only captures worth
;   exactly the threshold are tried: the first legal one is played. At 3 plies the first pass finds
;   the best score and the next one plays the first move that reaches it: all scores of a node have the
;   same parity and the best is kept one higher, so no move can equal it before the main loop has
;   taken that 1 away. Every search level has a buffer of its own, addressed by BP: its best score
;   and the copy of its position. The best score starts as the low byte of the return address of the
;   root scan (the first word of the stack is the first word copied), which is below every real score.
;   Two daa turn the doubled type of a captured piece into twice its value (2 6 6 10 22). A finished
;   scan ends on frame squares and so leaves the side to move minus 1 in AL: the main loop and the
;   1-ply try read from it whose turn it was. The back rank comes from a generator, as in fullchess.asm,
;   here from a to h and with constants of its own. The descriptor table follows the jump that closes the
;   main loop: the displacement of that jump is at the same time the descriptor of the king. In the 3-ply
;   boot sector a typed key is echoed by the instructions of the board display. In the 3-ply .COM the
;   copied region reaches just past the typed text, so the 5th key also ends up behind the reach of the
;   computer's buffers, and the direction pointer a finished scan leaves behind (page 1) is the number of
;   the DOS call that reads a key. At 1 ply the display takes the copy from which every tried move is taken
;   back, with the letter table as its base.
;   The comments below are in Turkish; docs/DEVLOG.tr.md has the full development record.
;   Labels try.ok, try.bot, main.s, main.a and pkey are used by the test tools (they cost no bytes).
%ifndef PLY
%define PLY 3
%endif
%if PLY != 1 && PLY != 3
%error PLY 1 ya da 3 olmali
%endif
        cpu 286
%if PLY == 1
EPREG   equ 1                   ; (test araçları için) geçerken alma karesi BP'de durur
%endif
%ifdef boot
%define bios
%if PLY == 1
ORIGIN  equ 0x100               ; konum yedeğinin yeri buna bağlı (bkz. save); tablo da tek sayfada kalıyor
%else
ORIGIN  equ 0
%endif
DSEG    equ 0x07c0-ORIGIN/16    ; BIOS, açılış sektörünü 0000:7C00 = 07C0:0000 adresine yükler
%else
ORIGIN  equ 0x100               ; DOS .COM programları 0x100'den başlar
%endif
        org ORIGIN

; Tanım ve yön tablosunun yeri: ana döngünün sonundaki jmp'ın hemen arkası (jmp'ın uzaklık baytı şahın tanımı) ya da
; kodun en sonu (taramanın son ret'i şahın tanımı). Uzaklık hangi değerse tablo ona göre: TAB_EF, TAB_E9, TAB_EC,
; TAB_D4; TAB_C3.
%if PLY == 1
%ifdef boot
%define TAB_E9
%elifdef bios
%define TAB_C3
%else
%define TAB_EF
%endif
%elifdef bios
%define TAB_D4
%else
%define TAB_EC
%endif
KING    equ 1
PAWN    equ 0x82                ; işaret biti: piyon (öbür bitleri türü)
KNIGHT  equ 3
BISHOP  equ 4
ROOK    equ 5
QUEEN   equ 6
BLACK   equ 0x20
BPAWN   equ 0x10                ; siyah piyonlara ek işaret: kendi yön listelerini alsınlar diye
KSTART  equ 0x40
RSTART  equ 0x48                ; şahınkiyle aynı olamaz (try.u'daki toplama); ekranda türü 13: chars'ın [13]. harfi
PSTART  equ 0x40
; Çerçeve karesi: türü yok; ekranda satır sonu (0x08 biti). Tahtanın arkasındaki satırlarda (8-15) 0x88, yanındaki
; sütunlarda 0x08: piyonun son satıra vardığı bu farktan anlaşılır (bkz. try).
FRONT   equ 0x88
TASBIT  equ 0x37                ; kodun taramada kullanılan bitleri: renk, 0x10, tür. Çerçeve de boş kare gibi 0 olur
OYNADI  equ 0xb7                ; try'da silinmeyenler: "hiç oynamadı" işaretleri dışında hepsi

board   equ 0x7f00
ROW1    equ 7                   ; 1. yatayın satırı (test araçları için)
%if PLY == 1
ledger  equ board               ; yedeklenen bölgenin başı
enp     equ board+0x8a          ; (yalnız test araçları için)
; Konum yedeği (save) açılıştaki doldurmanın içinde, tahtayla aynı hizada: çizim yalnız kareleri yedekler, çerçeve
; doldurmadan kalır. Çizimde [bx+si+uzaklık] ile yazılır (BX = chars, SI kareden 1 ileride): uzaklık bir bayta sığar.
; Geri yükleme tahtanın GERI kadar önünden başlar, (GERIB << 8) + 0xFF bayt sürer (try.u'da CL = 0xFF): tahtanın sekiz
; satırını kaplar, arkasına ve yazıya (YAZI) dokunmaz; öndeki baytlar boş bellek. save+GERI'nin yüksek baytı 'R' (bkz.
; chars).
save    equ 0x8100
GERIB   equ 0x2e
GERI    equ 0x7f80-(GERIB<<8)-0x100-board
%define YIGINBP 2               ; main'in push bp'si (DOS'ta yalnız .c'deki eşlik testi için)
%ifdef boot
SPTOP   equ 0                   ; yığın bölütün en sonundan (0xFFFE) aşağı iner
%define SPSIFIR
%else
; 0xC361'in baytları 61 C3 = popa, ret: "mov sp,SPTOP"un sabiti (yiginbas) try'ın sonu olarak da kullanılır. (Açılış
; sektöründe olmaz: BIOS'un CS'i 0 da 0x07C0 da olabilir, kodun adresi belli değil.)
SPTOP   equ 0xc361
%define POPARET yiginbas
%endif
%else
; Her arama seviyesinin kendi tamponu var; seviyeyi BP'nin kendisi söyler: BP = tamponun adresi. rply her
; seviyede LEVEL ekler: bilgisayarda kök 8000, insanın cevabı 70xx, yaprak 6xxx; insanda kök 8005 (yazının hemen
; arkası), yaprak 70xx. Yaprak: sıra siyahta (CX = 0x2000) ve BP'nin 13. biti 1; insanın sırasında ilk cevap
; katmanı yapraktır, yalnız yasallık denenir (hızlı). Tampon: [best: 8 bit][bir bayt][konum], 512 bayt.
save    equ 0x8005              ; insanın kök tamponu
%ifdef boot
%define BPKEY                   ; bilgisayar hep vezire çıkar (bkz. try)
SPTOP   equ board-8             ; yığının başladığı yer: çizimin ilk karesi (bkz. main)
enp     equ SPTOP+2             ; geçerken alma için atlanan kare
%else
enp     equ 0x7e7e              ; geçerken alma için atlanan kare
; DOS: bilgisayar da insanın son 5. tuşunun taşına çıkar. Yazı bilgisayarın kök tamponunun altında kalıp silinir; bu
; yüzden yedeklenen bölge 0x8004'e kadar uzuyor: 5. karakterin insanın kök tamponundaki kopyası (pkey) 0x81FF'in
; arkasına düşer, bilgisayarın hiçbir tamponu oraya ulaşmaz.
SPTOP   equ 0x7e08
%define PKEY2
pkey    equ save+YAZI+4-ledger  ; 0x8203
%endif
ledger  equ SPTOP-2             ; yedeklenen bölgenin başı: yığının ilk kelimesi = main.a'nın adresi. Düşük baytı her
                                ; seviyede best'in ilk değeri: bütün gerçek puanların altında
GERI    equ enp-ledger          ; geri yükleme buradan başlar
LEVEL   equ 0xf000+((GERI-'R')&0xff)    ; toplama hep taşar (bkz. node); GERI-LEVEL'in düşük baytı 'R' (bkz. chars)
%endif
best    equ save                ; (test araçları için ad)
%ifndef YIGINBP
%define YIGINBP 0
%endif
YAZI    equ board+0x100         ; yazılan 5 karakter: çizim de tarama da DI'yi burada bırakır
TRYSP   equ SPTOP-20-YIGINBP    ; kök katmanda try'ın içinde SP (call root, call try, pusha)
%ifndef PKEY2
pkey    equ YAZI+4              ; 5. karakter: terfi harfi ya da Enter
%endif
%define TEK(x) ((0x6996 >> (((x) ^ ((x) >> 4)) & 15)) & 1)      ; x'in alt baytındaki 1'lerin sayısı tek mi

; Yön listesini paylaşan taşlar yalnız şah, vezir, kale ve fil. Piyonların listeleri filinkiyle bayt paylaşmaz: bu
; kısaltma başka bir programdan biliniyor, bilerek dışarıda bırakıldı (docs/comparison.md).
; Taş tanımı: BOL * (yön sayısı - 1) + yön listesinin desc'ten uzaklığı (< BOL); aam BOL ikisini tek komutta ayırır.
; Kodu k olan taşın tanımı k-1 numaralı bayt: 1 şah, 2 beyaz piyon, 3 at, 4 fil, 5 kale, 6 vezir, 0x12 siyah piyon.
; Piyon listeleri: iki çapraz, tek adım, çift adım (bu sırayla); araya giren zararsız bayt hep tahtanın dışına düşer.
%macro tanimlar 0
desc    equ $-1                 ; 1 (şah): hemen önceki bayt
%ifdef TAB_EF                   ; EF = 31*7+rookd-desc = jmp short .s'nin uzaklığı
BOL     equ 31
        db BOL*3+pawnw-desc,BOL*7+disp-desc,BOL*3+bishd-desc,BOL*3+rookd-desc
pawnw:  db -17                  ; aynı zamanda 6'nın (vezir) tanımı
        db -15,-16,-32
disp:   db -33,-31,-18,-14,14,18,31,33
        db BOL*3+pawnb-desc     ; 0x12: siyah piyon
pawnb:  db 15,17,16,32
rookd:  db 1,-1,16,-16          ; şah ve vezir: rookd + bishd, 8 yön art arda
bishd:  db 15,17,-15,-17
        times -((BOL*7+rookd-desc != 0xef) || (pawnw-desc != QUEEN-1)) db 0
SAH_    equ 0xef
%elifdef TAB_E9                 ; E9 = 30*7+rookd-desc = ana döngünün sonundaki jmp'ın uzaklığı
BOL     equ 30
        db BOL*3+pawnw-desc,BOL*7+disp-desc,BOL*3+bishd-desc,BOL*3+rookd-desc,BOL*7+rookd-desc
disp:   db -33,-31,-18,-14,14,18,31,33
pawnb:  db 15,17,16
        db BOL*4+pawnb-desc     ; 0x12: siyah piyon; kendi listesinde 0x86: zararsız
        db 32
pawnw:  db -15,-17,-16,-32
rookd:  db 1,-1,16,-16          ; şah ve vezir: rookd + bishd, 8 yön art arda
bishd:  db 15,17,-15,-17
        times -(BOL*7+rookd-desc != 0xe9) db 0
SAH_    equ 0xe9
%elifdef TAB_EC                 ; EC = 31*7+rookd-desc = ana döngünün sonundaki jmp'ın uzaklığı
BOL     equ 31
        db BOL*3+pawnw-desc,BOL*7+disp-desc,BOL*3+bishd-desc,BOL*3+rookd-desc,BOL*7+rookd-desc
disp:   db -33,-31,-18,-14,14,18,31,33
pawnb:  db 15,17,16
        db BOL*4+pawnb-desc     ; 0x12: siyah piyon; kendi listesinde 0x8A: zararsız
        db 32
rookd:  db 1,-1,16,-16          ; şah ve vezir: rookd + bishd, 8 yön art arda
bishd:  db 15,17,-15,-17
pawnw:  db -15,-17,-16,-32
        times -((BOL*7+rookd-desc != 0xec) || (((desc-start+ORIGIN)>>8) != 1)) db 0
SAH_    equ 0xec
%elifdef TAB_D4                 ; D4 = 29*7+rookd-desc = ana döngünün sonundaki jmp'ın uzaklığı
BOL     equ 29
        db BOL*3+pawnw-desc,BOL*7+disp-desc,BOL*3+bishd-desc,BOL*3+rookd-desc
pawnw:  db -15                  ; aynı zamanda 6'nın (vezir) tanımı: 29*8+rookd-desc (dokuzuncu yön 0x85: zararsız)
        db -17,-16,-32
rookd:  db 1,-1,16,-16          ; şah ve vezir: rookd + bishd, 8 yön art arda
bishd:  db 15,17,-15,-17
pawnb:  db BOL*4+pawnb-desc     ; 0x12: siyah piyon; kendi listesinin başında 0x85: zararsız
        db 15,17,16,32
disp:   db -33,-31,-18,-14,14,18,31,33
        times -((BOL*7+rookd-desc != 0xd4) || (BOL*8+rookd-desc != 0xf1) || (pawnw-desc != QUEEN-1)) db 0
SAH_    equ 0xd4
%else                           ; C3 = 27*7+rookd-desc = ret
BOL     equ 27
        db BOL*3+pawnw-desc,BOL*7+disp-desc,BOL*3+bishd-desc,BOL*3+rookd-desc,BOL*7+rookd-desc
rookd:  db 1,-1,16,-16          ; şah ve vezir: rookd + bishd, 8 yön art arda
bishd:  db 15,17,-15,-17
        db 0                    ; (boş: 0x12'nin yeri tutsun diye)
pawnb:  db 15,17
        db BOL*4+pawnb-desc     ; 0x12: siyah piyon; kendi listesinde 0x7B: zararsız
        db 16,32
pawnw:  db -15,-17,-16,-32
disp:   db -33,-31,-18,-14,14,18,31,33
        times -(BOL*7+rookd-desc != 0xc3) db 0
SAH_    equ 0xc3
%endif
SONTAB  equ $-1
%endmacro

; Arka sıranın üreteci (bkz. setup): sabitler ve derleme sırasındaki denetim (nasm diziyi bir kez yürütür).
URT_1   equ 0x79
URT_2   equ 9
URT_3   equ 0x45
URT_4   equ 0x3c
URT_5   equ 0x36
%macro uretec_denetle 8
%assign ax_ 0xff00 | FRONT
%rep 8
%assign al_ ax_ & 255 & URT_1
%assign ah_ al_ / URT_2
%assign al_ (al_ % URT_2) ^ URT_3
%if al_ != (%1)
%error "arka sira ureteci tutmuyor"
%endif
%rotate 1
%assign al_ ((al_ | BLACK) + ah_ * URT_4) & 255
%assign ax_ (al_ + URT_5) & 255
%assign of_ ((al_ ^ ax_) & (URT_5 ^ ax_)) >> 7 & 1
%assign tur_ tur_+1
%if ((ax_ >> 7) ^ of_) != (tur_ == 8)
%error "kurulum dongusu yanlis yerde bitiyor"
%endif
%endrep
%endmacro
%assign tur_ 0
start:
        ; FC B9 [4E 42 52 xx]: 3 at, 4 fil, 5 kale, 6 vezir (terfi harfleri, bkz. try). İlk iki baytın 5. biti 1: büyük
        ; harfe çevrilmiş hiçbir tuş onlara eşit olamaz.
ptab    equ start+2
        cld
        mov cx,0x424e           ; 'N', 'B'; aynı zamanda doldurma sayısı
        push dx                 ; 52 = 'R' (değeri önemsiz; yığın main'de yeniden kurulur)
%ifdef boot
        push word DSEG
        pop ds                  ; (SS:SP main'in başında kurulur; o ana kadar BIOS'un yığını kullanılır)
        push ds
        pop es
%endif
        mov di,cx               ; 0x424E..0x849B doldurulur (program bunun altında)
        ; Doldurma: adresin 3. ya da 7. biti 1 ise çerçeve, değilse boş kare (0).
fill:   mov ax,di
        cbw                     ; AH = 7. bit ? 0xFF : 0
        or al,ah
        and al,FRONT
        stosb
        loop fill
        ; Taşları diz, a sütunundan h'ye. Arka sıranın sekiz kodu (kale at fil vezir şah fil at kale) hiçbir yerde
        ; yazılı durmaz, hesaplanır (fullchess.asm'deki üreteç gibi): aam sayıyı bölüm (AH) ve kalana (AL) ayırır, kalan
        ; ^ URT_3 taşın kodudur; sonra bölüm ile kod karıştırılır, bir sonraki turun sayısı çıkar. Sabitler bilgisayarla
        ; arandı: sekiz kod da tutsun, ilk sayı doldurmadan kalan AX = 0xFF88 olsun, döngü sayaçsız bitsin. At, fil ve
        ; vezir de "hiç oynamadı" işaretiyle (0x40) dizilir: ilk hamlede silinir, arada hiçbir yerde sorulmaz.
        mov di,board
        uretec_denetle ROOK|RSTART,KNIGHT|0x40,BISHOP|0x40,QUEEN|0x40,KING|KSTART,BISHOP|0x40,KNIGHT|0x40,ROOK|RSTART
setup:  and al,URT_1
        aam URT_2               ; AH = bölüm, AL = kalan
        xor al,URT_3            ; AL = beyaz taşın kodu
        mov [di+0x70],al        ; beyaz taş, 1. yatay
        or al,BLACK
        stosb                   ; siyah taş, 8. yatay
        mov byte [di+0x0f],PAWN|BLACK|BPAWN|PSTART        ; siyah piyon, 7. yatay
        mov byte [di+0x5f],PAWN|PSTART                  ; beyaz piyon, 2. yatay
        aad URT_4               ; AL = siyah taşın kodu + bölüm * sabit, AH = 0
        add al,URT_5
        jge setup               ; yalnız sekizinci turda eksi
%if PLY == 1
%ifdef boot
        xchg ax,bp              ; BP bir tahta karesi değil (AX = 0x00xx): geçerken alma yok
%endif                          ; (DOS'ta gerekmez: program BP = 09xx ile başlar, orası da tahtada değil)
%endif
        jmp short main          ; try'ın başı arada duruyor, onun üstünden atla

%if PLY > 1
yaprak: cmp al,[bp]             ; yaprakta hamle oynanmaz, en değerli alma aranır (OF = 0 kalır)
        jle .r
        mov [bp],al
.r:     ret
try:    test bp,cx              ; yaprak: sıra siyahta (CX = 0x2000) ve BP'nin 13. biti 1 (kök 80xx'te 0)
        jnz yaprak
        pusha
%else
try:    pusha
%endif
        salc                    ; AL = 0: çağrıdan hemen önceki karşılaştırma CF'yi 0 yaptı
        xchg al,[di]            ; taşı al, çıkış karesini boşalt (DI artık serbest)
        and al,OYNADI           ; taş artık oynamış sayılır: işareti silinir
        jns .np                 ; piyon değil: BX yön tablosunu gösteriyor, kare değil (enp'ye zararsız)
        lea bx,[si+0x10]        ; BX = varışın gerisindeki kare (beyazda +16, siyahta -16)
        sub bl,ch
        sub bh,[si]             ; hedef boşsa BX değişmez; doluysa sayfası değişir (kullanılmayan bir sayfaya düşer)
        mov [bx],cl             ; geçerken alınan piyonu kaldır (CL = 0). Düz adımda o kare zaten boş; almada boşa yazar
        sub bh,ah               ; AH 0 ise çift adım: BX atlanan kare kalır; öbürlerinde sayfası değişir: kare değil
        sub dl,[si+0x18]        ; son satır mı? Bir ilerideki satırın çerçeve karesi 7. satırdan bakınca 0x88,
                                ; öbürlerinden 0x08: fark yalnız 0. ve 7. satırda eksi (beyaz 0.'a, siyah 7.'ye varır)
        jns .nq
        ; Terfi: 5. karakter ptab'da aranır; bulunamazsa sondaki bekçiye (kendisine) çarpar: vezir.
%if ORIGIN == 0
        xor di,di               ; (ptab = 2; FC ve B9 büyük harfe çevrilmiş hiçbir tuşa eşit olamaz)
%else
        mov di,start
%endif
%ifdef BPKEY
        mov al,[bp-1]           ; insanda 5. karakter; bilgisayarda çerçeve ya da doldurmadan kalan bayt: hep vezir
%else
        mov al,[pkey]           ; 5. karakter (1 derinlik boot: insanın hamlesinden sonra silinir, bilgisayar hep vezir)
%endif
        and al,0xdf             ; büyük harfe çevir
        mov [di+5],al
.p:     scasb
        jne .p
        xchg ax,di              ; AL = eşleşmenin bir sonrasının alt baytı
        or al,ch                ; rengi ekle
.nq:
.np:
%if PLY > 1
        mov [enp],bx            ; geçerken alma için atlanan kare
%else
        mov bp,bx               ; geçerken alma için atlanan kare (popa eskisini geri getirir)
%endif
        call rply               ; taşı varışa koy, cevapları tara. Rakip şahımızı alabiliyorsa dönülmez: try.k
%if PLY == 1
.ok:    inc ax                  ; biten taramadan AL = CH - 1 kalır (son kareler çerçeve); CH = rakip: AL 0 ya da 0x20
.bot:   jpe main                ; 0: bilgisayar; eşik değerindeki ilk yasal hamle oynanır
        mov si,sp               ; SI = pusha çerçevesi: [si] = çıkış (DI), [si+2] = varış (SI)
%else
        ; BP alt seviyenin tamponunda kaldı: [bp] = rakibin en iyisi.
        mov si,sp               ; SI = pusha çerçevesi: [si] = çıkış (DI), [si+2] = varış (SI)
        mov al,[si+14]          ; aldığımız taşın değeri (çerçevedeki AL)
        mov di,[si+4]           ; kendi seviyemizin tamponu (çerçevedeki BP)
.ok:    sub al,[bp]             ; puan
        cmp al,[di]
        je main                 ; en iyiye eşit: yalnız 2. geçişte olabilir, oyna
        jl .c
        inc ax
        stosb
%endif
.c:     lodsb                   ; önce çıkış, sonra varış (sayfa baytı aşağıdaki inc si ile atlanır)
        xor al,0x70             ; satır 0 = 8. yatay
        aam 16                  ; AH = yatay (0..7), AL = sütun (0..7)
%if PLY == 1
        sub ax,[di]             ; yazının aynı karesi (tarama DI = YAZI bıraktı); doğruysa -0x3141 ('1','A') ya da
        scasw                   ; -0x3161 ('1','a'). scasw yalnız DI'yi 2 artırmak için
%else
        sub ax,[si+YAZI-TRYSP-1] ; yazının aynı karesi; doğruysa -0x3141 ('1','A') ya da -0x3161 ('1','a')
%endif
        or al,0x20              ; ikisi yalnız 5. bitte ayrılır: büyük/küçük harf fark etmez
        xor ax,-0x3141          ; CF = 0 olur: eşit değilse try.u'ya "geçerli" (ZF = 0) olarak gidilir
        jnz .u
        inc si
%if TEK(TRYSP+2)
        jpo .c                  ; (düşük baytın eşliği: ilk turdan sonra tek, ikinciden sonra çift)
%else
        jpe .c                  ; (düşük baytın eşliği: ilk turdan sonra çift, ikinciden sonra tek)
%endif
        times -(TEK(TRYSP+2) == TEK(TRYSP+4)) db 0      ; SPTOP buna uymuyorsa nasm durur
        ; Eşleşti: hamle tahtada kalır ve main'e düşülür. CH artık rakip.
%if PLY == 1
%ifdef boot
        stosb                   ; AL = 0, DI = pkey: 5. karakteri sil
%endif
%endif
main:
%ifdef boot
        push ds                 ; SS = DS; bir sonraki komut SP'yi kurana kadar kesme gelmez
        pop ss
%endif
%ifdef SPSIFIR
        xor sp,sp               ; yığını boşalt (oynanan hamlenin çerçeveleri artık gereksiz)
%else
        mov sp,SPTOP            ; yığını boşalt (oynanan hamlenin çerçeveleri artık gereksiz)
yiginbas equ $-2
%endif
%if PLY == 1
        push bp                 ; bazı BIOS'lar ekranı kaydırırken BP'yi bozar
%endif
%if PLY == 1
        mov si,board-8          ; çizim SI ile; tahtadan önceki bir çerçeve karesiyle (yeni satır) başlar
.l:     lodsb
        mov bx,chars
        mov [byte bx+si+save-board-1-(chars-start+ORIGIN)],al   ; konum yedeği (bkz. save)
%else
%if SPTOP == board-8
        mov di,sp               ; çizim DI ile; tahtadan önceki bir çerçeve karesiyle (yeni satır) başlar
%else
        mov di,board-8          ; çizim DI ile; tahtadan önceki bir çerçeve karesiyle (yeni satır) başlar
%endif
.l:     mov al,[di]
%endif
        and al,0x2f             ; renk, tür ve 0x08 (çerçeve, hiç oynamamış şah)
        aam 0x20                ; AH = renk (0/1), AL = tür (çerçevede 8, hiç oynamamış şahta 9)
%if PLY > 1
        mov bx,chars
%endif
        xlatb                   ; büyük harf
        aad 0x20                ; AL += 0x20 * AH: siyah küçük harf olur; çerçevede işaret biti 1
.tus:   jns .c
%if PLY == 1
        add si,byte 7           ; çerçeve: satırın kalan 7 çerçeve karesini atla, satır sonu bas
%else
        sub di,byte -7          ; (add değil: CF = 1 olsun, bkz. node)
%endif
%ifdef bios
        mov ax,0x0e0d
        int 0x10
        mov al,0x0a
.c:     mov ah,0x0e
        int 0x10
%else
        mov al,0x0d
        int 0x29
        mov al,0x0a
.c:     int 0x29
%endif
%if PLY == 1
        jns .l                  ; add si 0x8000'e ulaşınca (işaret biti 1) dur; harflerde aad'den SF = 0
.s:
%ifdef bios
        pop bp
        push bp
%endif
        call root               ; dönerse hamle oynanmadı (oynanırsa try main'e düşer)
        inc cx
        loop .s                 ; CX 0 değilse atla (CX değişmez): bilgisayar ya da eşik henüz 0 değil
        mov cl,5                ; insan, tur bitti: 5 tuş, iki kare ve terfi harfi ya da Enter (DI = YAZI)
.k:
%ifdef bios
        mov ah,0
        int 0x16
        stosb
        mov ah,0x0e
        int 0x10                ; oku, sakla ve yankıla
%else
        mov ah,1
        int 0x21
        stosb
%endif
        loop .k
        jmp short .s
%ifndef TAB_C3
        tanimlar
%endif
%else
        inc di
        jns .l                  ; çizim: DI 0x8000'e ulaşana kadar
%ifdef bios
        jo .n                   ; çizim bitti (0x7FFF'ten 0x8000'e: OF = 1)
        loop .k                 ; bir tuş yankılandı: sıradaki
%endif
.n:     mov bp,di               ; kök tamponu: çizimden sonra 0x8000, yazıdan sonra hemen arkası
.g:     call node               ; CF = 1: yedek + 1. geçiş: en iyi puanı best'e yazar. CF = 0: yalnız tarama
.a:                             ; tarama DI = 0x8000 ile biter: bilgisayarın kök tamponu (insanda boş yer)
        dec byte [di]
        das                     ; biten taramadan AL = CH - 1 kalır (son kareler çerçeve): insanda FF (CF = 1),
        jnc .g                  ; bilgisayarda 1F (CF = 0): en iyi puanı 1 azaltıp yeniden tara
%ifdef bios
        mov cl,10               ; 5 tuş (DI = YAZI): iki kare ve terfi harfi ya da Enter. Tuş başına 2: dec cx, loop
.k:     mov ah,0
        int 0x16
        mov [di],al
        dec cx                  ; SF = 0
        jmp short .tus          ; oradaki jns atlar: yankısı çizimin sonundan geçer
        tanimlar
%else
        mov cl,5                ; 5 tuş (DI = YAZI): iki kare ve terfi harfi ya da Enter
        xchg ax,bx              ; AH = 1 (oku ve yankıla): tarama BX'i yön tablosunda bıraktı, tablo 1. sayfada
.k:     int 0x21                ; (TAB_EC'nin denetimi). DOS yalnız AL'yi değiştirir, AH beş tuşta da 1 kalır
        stosb
        loop .k
        jmp short .n
        tanimlar
%endif
        times -((((main.a-start)&255) < 0x98) || (((main.a-start)&255) > 0xd2)) db 0
%endif

%if PLY == 1
chars:  db '.KPNBRQ'            ; türden harf. Devamı arkasındaki komutların baytları: [8] = BF (mov di), işaret biti
                                ; 1: çerçeve, satır sonu; [13] = 'R': hiç oynamamış kale (save+GERI'nin yüksek baytı)
try.k:  pop ax                  ; şah alınabiliyor (ZF = 1): rply'nin dönüş adresini at
try.u:  mov di,ledger+GERI
        mov si,save+GERI
%else
chars:  db '.KPNBRQ'            ; türden harf. Devamı arkasındaki komutların baytları: [8] = BF (mov di), işaret biti
                                ; 1: çerçeve, satır sonu; [13] = 'R': hiç oynamamış kale (GERI-LEVEL'in düşük baytı)
try.k:  pop ax                  ; şah alınabiliyor (ZF = 1): rply'nin dönüş adresini at
try.u:  mov di,ledger+GERI
        lea si,[bp+GERI-LEVEL]  ; kendi seviyemizin tamponu (BP bir alttakinde)
%endif
%if PLY == 1
        mov ch,GERIB
%else
        mov ch,1                ; en az 256 bayt (fazlası çerçeve, zararsız)
%endif
        rep movsb
        popa
%ifdef POPARET
        jz nsq.r                ; geçersiz hamle: rok da olamaz
%else
        jz try.r                ; geçersiz hamle: rok da olamaz
%endif
        pusha                   ; üretecin yazmaçları try.no'da geri gelir
        shr dl,1                ; CF = varış sütununun tekliği (DL = varış)
        mov al,[di]             ; oynayan taş (kendi taşımız olduğu belli)
        adc al,((ROOK|RSTART)-(KING|KSTART)-1) & 0xff
        xchg bx,di              ; BX = şahın karesi, DI = yön işaretçisi
try.w:  add bl,[di]             ; aynı yönde yürü (sayfa içinde, üreteçteki gibi sarar)
        cmp [bx],cl             ; boş mu? (CL = 0; almada ilk kare zaten dolu)
        je try.w
        xor al,[bx]             ; yürüyüşün sonunda hiç oynamamış kendi kalemiz mi? (xor: OF = 0)
%ifdef POPARET
        jnz POPARET             ; değil: popa / ret
%else
        jnz try.no
%endif
        xchg al,[bx]            ; kaleyi kaldır (rply onu şahın geçtiği kareye koyar)
        ; Şah şu an tehdit altında mı? Değilse tarama sona varır: son inc di'den OF = 1.
%ifdef POPARET
        push word POPARET       ; taramadan popa / ret'e dönülür; rply hemen aşağıda
%else
        call rply
try.no: popa
try.r:  ret
%endif

rply:   mov [si],al             ; taşı varışa koy (rokta kaleyi şahın geçtiği kareye)
%if PLY == 1
        xor ch,BLACK            ; taraf döner
        mov cl,0                ; root'ta 0xFF olur: hiçbir hamlenin değeri değil (cevap katmanında hamle denenmez).
                                ; Hamle oynanırsa CL böyle kalır: main'in ilk eşiği FE
%else
        xor ch,BLACK
        add bp,LEVEL            ; sonraki seviyenin tamponu; dönüşte de orada kalır (try [bp]'yi okur). CF = 1 olur
node:   jnc root                ; CF = 0: yalnız tara
        mov di,bp               ; konumu BP tamponuna yedekle, sonra tara
        mov si,ledger
.b:     movsw
        inc cl                  ; 256 kelime; CL yine 0 olur, CH korunur
        jnz .b
%endif
root:
%if PLY == 1
        dec cl                  ; sıradaki eşik (CL: başta 0, oynanan hamleden sonra 0xFF, tuşlardan sonra 0)
%endif
play:   mov di,board
sq:     mov al,[di]
        and al,TASBIT           ; oynamadı işaretini at
        xor al,ch               ; kendi taşımızda renk biti 0 olur
        dec ax
        cmp al,(PAWN|0x10)&TASBIT
        jnc nsq                 ; kendi taşımız değil (kendi taşları: kod - 1)
        mov bx,desc
        xlatb                   ; AL = taşın tanımı
        aam BOL                 ; AH = yön sayısı - 1 (3 ya da 7), AL = listenin desc'ten uzaklığı
        add bl,al               ; BX = yön listesi
dir:    mov dx,di               ; DX = imleç: DH = tahta sayfası, DL = kare
step:   add dl,[bx]             ; sonraki kare (sayfa içinde sarar: taşan adım çerçeveye düşer)
        mov si,dx
        mov al,[si]
        cmp [di],ch             ; piyon mu? (işaret biti; kendi taşımız: CH çıkınca yalnız rengi gider)
        jns pawn.np
pawn:   test byte [bx],0x1f     ; piyon: +-16 tek adım (eşlik tek), +-32 çift adım (sonuç 0), öbürleri çapraz
        jpo nsq.s
        jz nsq.w
%if PLY == 1
        cmp si,bp
%else
        cmp si,[bp+enp-ledger]
%endif
        jne cap                 ; değilse yalnız rakip taşı alınabilir (boş kareyi cap geri çevirir)
.np:    test al,al
        jz move                 ; boş kareye hamle
cap:    xor al,ch               ; rakip taşında renk biti 1 kalır, kendi taşımızda 0 olur
        or al,0xd8              ; yalnız renk ve tür kalır. Kendi taşı D9..DE, boş kare ve çerçeve D8 ya da F8
%if PLY == 1
        cmp al,0xf8|(KING&7)        ; rakip şah F9 (en küçük tür), öbür rakip taşları FA..FE
%else
        sub al,0xf8|(KING&7)        ; rakip şah 0 (en küçük tür), öbür rakip taşları 1..5
%endif
        jc next
        jz try.k                ; rakip şahı alınabiliyor: önceki hamle geçersiz (ZF = 1, OF = 0)
%if PLY == 1
move:   cmp al,cl               ; değeri tam eşik kadar olan hamleler denenir (sessiz hamle: 0)
        jne cont
        call try
        jo step                 ; rok hazırlandı: şahın ikinci adımı (öbür bütün dönüşlerde OF = 0)
cont:
%else
        add al,al               ; 2 4 6 8 0A
        daa                     ; 2 4 6 8 10
        daa                     ; 2 4 6 8 16
        or al,2                 ; 2 6 6 A 16 = 2 * (1 3 3 5 11)
move:   call try
        jo step                 ; rok hazırlandı: şahın ikinci adımı (öbür bütün dönüşlerde OF = 0)
cont:
        neg al                  ; alınan taşta işaret biti 1 olur
%endif
        or al,[di]              ; boş hedef ve kayan taş (2. bit) ise aynı yönde devam; alınan taşta işaret biti 1
        test al,0x84            ; (AL sıfır kalmaz, bkz. nsq.w)
        jg step
next:   inc bx                  ; sıradaki yön
        dec ah
        jns dir
        ; Yönler bitince buraya düşülür: AL sıfır olmadığı için aşağıdaki iki test etkisizdir.
nsq.w:  cmp [di],ah             ; çift adım: piyon hiç oynamamış mı? (AH = 0; oynamışta 1 olan bitler çift sayıda: 82,
                                ; B2)
        jpe nsq
nsq.s:  das                     ; test al,al'nin bir bayt kısası: AF = CF = 0 iken yalnız AL = 0'da ZF = 1 olur, AL 0
                                ; kalır. (Yukarıdaki test'ten sonra AF, Intel'in belgesinde tanımsız; gerçek 286 ve
                                ; 386'da ölçüldü: hep 0. Bkz. docs/DEVLOG.tr.md)
        jz move                 ; ileri adım: hedef boşsa hamle; doluysa kalan yönler de ileri, bitir
nsq:    inc di                  ; sıradaki kare
        jns sq
.r:     ret                     ; tarama bitti: ZF = 0, OF = 1 (0x7FFF'ten 0x8000'e)
%ifdef TAB_C3
        tanimlar
%endif
        ; Tablonun önündeki bayt şahın tanımı mı, tablo tek sayfada mı?
%ifndef TAB_C3
%if PLY == 1
        times -(((main.s-desc-1)&255) != SAH_) db 0
%elifdef bios
        times -(((main.tus-desc-1)&255) != SAH_) db 0
%else
        times -(((main.n-desc-1)&255) != SAH_) db 0
%endif
%endif
        times -((((desc)-start+ORIGIN)^(SONTAB-start+ORIGIN))>>8) db 0
%ifdef boot
        times 510-($-$$) db 0   ; kod 510 baytı aşarsa nasm burada hata verir
        dw 0xaa55               ; açılış imzası
%endif
