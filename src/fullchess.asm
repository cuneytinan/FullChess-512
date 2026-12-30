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
;     fullchess-light (-DLIGHT) 391/371, fullchess (-DFIFTY -DFLIP -DLINE -DERASE -DCODES) 468/449;
;     fullchess without the three extras (-DFIFTY -DFLIP) 436/416. Other combinations build too.
;   Piece codes: B1 P2 N3 R4 Q5 K6, colour 0x20, white pawn mark 0x10; a piece that has not moved yet
;   carries a flag: king 0x40, rook and pawn 0x80. A frame square holds its own address & 0x88.
;   Techniques: the typed text is not turned into squares, every legal move is compared with it; row 0
;   of the board is the 1st rank, so a square splits into file and rank with one aam 16; display splits
;   colour/type with aam 0x20 and puts the colour back as the lower-case bit with aad 0x20; one
;   descriptor byte per piece (28*directions + distance of its direction list from the descriptor
;   table) split by aam 28; the king's descriptor is at the same time the -14 of the knight's list;
;   target square stepped in DL (DH = board page); one test of the direction byte tells a pawn's single
;   step (odd parity), double step (zero) and diagonal apart; the capture test keeps colour and type
;   only (and 0x27): own pieces, the frame and empty squares all come out below 0x21 and go to the next
;   direction, the king is the largest type and gives a carry in one more addition, any other piece
;   comes out with bit 6 set, so one or/and tells "empty square and sliding piece" apart; castling
;   starts from one addition that turns "king that has not moved, going to an odd file" into "rook that
;   has not moved", and ends with the overflow flag of a finished scan.
;   The comments below are in Turkish; docs/DEVLOG.tr.md has the full development record.
;   Labels try.ok and pkey are used by tools/perft.py (they cost no bytes).
        cpu 286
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
%ifdef boot
%define bios
ORIGIN  equ 0x7c00              ; BIOS, açılış sektörünü 0000:7C00 adresine yükler
%else
ORIGIN  equ 0x100               ; DOS .COM programları 0x100'den başlar
%endif
        org ORIGIN

; --- Taş kodları ------------------------------------------------------------------------------
; Bir karedeki bayt: alt 3 bit taşın türü, 0x20 rengi (siyah), 0x40 ya da 0x80 "hiç oynamadı" işareti.
; Kodlar bilerek seçildi: kayan taşların (fil 1, kale 4, vezir 5) 1. biti 0, ötekilerin 1; piyonun (2)
; 0. ve 2. bitleri 0. Böylece "kayar mı" ve "piyon mu" soruları tek bir test. Şah en büyük tür: alma
; testi (cap) onu böyle ayırıyor. Sıra da serbest değil: terfi tablosu (ptab) 1, 3 ve 4'ü harflere, 5'i
; vezire bağlıyor. Hiçbir taşta 0x08 yok: ekranda satır sonunu çerçevenin o biti veriyor (main).
BISHOP  equ 1
PAWN    equ 2
KNIGHT  equ 3
ROOK    equ 4
QUEEN   equ 5
KING    equ 6
BLACK   equ 0x20                ; renk biti: ekranda küçük harfe çevirme biti de budur
WPAWN   equ 0x10                ; beyaz piyonlara ek işaret: kendi yön listelerini alsınlar diye.
                                ; Tür bitleri yine PAWN; ekran, piyon ve kayma testleri farkı görmez.
; Hiç oynamamış taş işaretleri (ilk hamlede silinir). Üçü öyle seçildi ki rok testi tek toplama olsun
; (try.u'ya bakın); piyonunki aynı zamanda çift adım izni: işaret biti (0x80) olmalı (nsq.w).
KSTART  equ 0x40                ; şah
RSTART  equ 0x80                ; kale
PSTART  equ 0x80                ; piyon
TASBIT  equ 0x37                ; işaretler atılınca kalan: renk, 0x10, tür. Çerçeve de boş kare gibi 0 olur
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
ledger  equ board-0x10          ; tahtanın önündeki 16 bayt: oyunun küçük durum değişkenleri
hm      equ board-1             ; FIFTY: yarım hamle sayacı
HM0     equ 0                   ; sayacın başlangıç değeri (test araçları için)
enp     equ hm-2                ; geçerken alma için atlanan kare (2 bayt)
; enp ve hm, yedeklenen bölgede (ledger) durur: geçersiz bir deneme konumu geri yükleyince
; onlar da kendiliğinden eski değerlerine döner.
%ifndef PLIES
PLIES   equ 100                 ; 50 hamle = 100 yarım hamle (75 hamle kuralı için -DPLIES=150)
%endif
save    equ 0x8200              ; konum yedeği: her hamle denemesinden sonra buradan geri yüklenir
; Yazılan metin (BUF) yığının başladığı yerin (SPTOP) hemen üstünde: try onu SP'ye göre bulur.
%ifdef LINE
BUF     equ 0x9000              ; yazılan satır: sayfa başında (düşük baytı 0) ve açılıştaki doldurmanın
                                ; içinde; böylece ilk taramada eski bir hamle kalmış olamaz
SPTOP   equ BUF-2
%elifdef LIGHT
BUF     equ 0xfffb              ; yazılan 5 karakter belleğin en sonunda: tampon dolunca DI = 0 olur
SPTOP   equ BUF
%else
BUF     equ 0x8ffe
SPTOP   equ BUF
%endif
TRYSP   equ SPTOP-20            ; kök katmanda try'ın içinde SP (call root, call try, pusha)
pkey    equ BUF+4               ; 5. karakter: terfi harfi ya da Enter
%define TEK(x) ((0x6996 >> (((x) ^ ((x) >> 4)) & 15)) & 1)      ; x'in alt baytındaki 1'lerin sayısı tek mi

%ifdef PAIR
%define TAMKORU
%elifdef LINE
%define TAMKORU
%endif
%ifdef PAIR
%ifdef bios
%define PAIRB                   ; disp2 var: satır sonu da onunla daha kısa
%endif
%endif

; LIGHT'ta BP boş: tarama sırasında ledger'ı gösterir, enp ona göre bir bayt kısa adreslenir. (Öbür
; derlemelerde BP yasal hamle sayacı.) Her taramadan önce kurulur: bazı BIOS'lar ekranı kaydırırken BP'yi bozar.
%ifdef LIGHT
%define ENP bp+enp-ledger
%else
%define ENP enp
%endif

%macro putc 0                   ; AL'deki karakteri ekrana yaz
%ifdef bios
        call display
%else
        int 0x29
%endif
%endmacro

%macro putc2 0                  ; AL'yi, sonra AH'yi ekrana yaz (yalnız PAIR varken)
%ifdef bios
        call disp2
%else
        int 0x29
        xchg al,ah
        int 0x29
%endif
%endmacro

; Tanım ve yön tabloları tek 256 baytlık sayfada olmalı. LIGHT onları sona koyar: orada dolgu gerekmiyor.
%ifdef LIGHT
%define TABLOSONDA
%endif
%macro tablolar 0
ptab    equ start               ; terfi tablosu açılış kodunda (start'a bakın)
initial:                        ; arka sıra (kurulumdan sonra okunmaz)
        db ROOK|RSTART,KNIGHT,BISHOP,QUEEN,KING|KSTART,BISHOP,KNIGHT,ROOK|RSTART
%ifndef boot
        times (((((($-$$)+7)&255)+29)>>8))*((256-((($-$$)+7)&255))&255) db 0 ; DOS: desc..pawnb (30 bayt) tek sayfada
%endif
chars:  db '.BPNRQK'            ; türden harf; [8] = desc'in ikinci baytı (0x8A): işaret biti 1, satır sonu
        ; Taş tanımı: 28 * yön sayısı + yön listesinin desc'ten uzaklığı (< 28).
        ; aam 28 ikisini tek komutta ayırır: AH = yön sayısı, AL = uzaklık. Taşın kodu k ise tanımı k. bayt.
        ; Vezir ile şahın tanımı aynı: 28*8 + 18 = 0xF2, yani -14. Şahınki at listesinin ilk elemanı.
desc:   db 28*4+bishd-desc      ; 1: fil
        db 28*4+pawnb-desc      ; 2: siyah piyon
        db 28*8+disp-desc       ; 3: at
        db 28*4+rookd-desc      ; 4: kale
        db 28*8+rookd-desc      ; 5: vezir
disp:   db -14,33,31,18,14,-18,-31,-33  ; -14 = 6: şah
pawnw:  db 15,17,16,32          ; piyon yönleri: iki çapraz, tek adım, çift adım (bu sırayla)
        db 28*4+pawnw-desc      ; 18: beyaz piyon (PAWN|WPAWN)
rookd:  db 1,-1,16,-16          ; şah ve vezir: rookd + bishd, 8 yön art arda
bishd:  db 15,17,-17,-15
pawnb:  db -17,-15,-16,-32
        times -((28*8+rookd-desc != 0xf2) || (disp-desc != KING-1) || (rookd-1-desc != (PAWN|WPAWN)-1)) db 0
        times -(28*4+pawnb-desc < 0x80) db 0    ; chars[8]: satır sonunun işaret biti
        times -(((desc-start)^(pawnb+3-start))>>8) db 0 ; desc..pawnb aynı sayfada olmalı
%endmacro

start:
        ; Terfi tablosu açılış kodunun kendi baytlarında duruyor (bu kod yalnız bir kez çalışır):
        ; [42 B9 4E 52 xx] -> ptab = start. Baytlar 'B', B9 (piyonun yeri: 5. biti 1, büyük harfe çevrilmiş
        ; hiçbir tuş ona eşit olamaz), 'N', 'R' ve bekçi (açılış bittikten sonra her terfide 5. karakterle
        ; ezilir). LO(ptab) = 0 olduğu için arama bitince DI'nin alt baytı doğrudan taşın kodudur:
        ; 1 fil, 3 at, 4 kale, 5 vezir. (DOS'ta da aynı: start = 0x100.)
        inc dx                  ; 42 = 'B' (değeri önemsiz)
        mov cx,0x524e           ; 'N', 'R'; aynı zamanda doldurma sayısı
        cld                     ; dize komutları ileri yönde
%ifdef boot
        push byte 0             ; BIOS, DS/ES/SS/SP için bir şey garanti etmez: DS = ES = 0
        pop ds                  ; (SS:SP main'in başında kurulur; o ana kadar BIOS'un yığını kullanılır)
        push ds
        pop es
%ifdef FIFTY
        mov di,board-0x16       ; 0x7FEA..0xD237 doldurulur; son bayt 0: AL = 0 kalır (aşağıda hm'ye)
%else
        mov di,ledger           ; 0x7FF0..0xD23D doldurulur
%endif
%elifdef FIFTY
        mov di,board-0x16
%else
        mov di,cx               ; DOS: 0x524E..0xA49B doldurulur (program bunun altında)
%endif
        ; Doldurma: her bayta kendi adresinin 3. ve 7. biti. İkisi de 0 ise tahta karesi (boş), değilse çerçeve.
fill:   mov ax,di
        and al,0x88
        stosb
        loop fill
        ; Taşları diz: arka sıralar initial tablosundan, piyonlar ikinci sıralara.
%ifdef FIFTY
        mov di,hm               ; 50 hamle sayacı 0'dan başlar; DI = board olarak çıkar
        stosb
%else
        mov di,board
%endif
        mov si,initial
        mov cl,8
setup:  lodsb
        stosb                   ; beyaz taş, 1. yatay (satır 0)
        mov byte [di+0x0f],PAWN|WPAWN|PSTART    ; beyaz piyon, 2. yatay
        or al,BLACK
        mov [di+0x6f],al        ; siyah taş, 8. yatay (satır 7)
        mov byte [di+0x5f],PAWN|BLACK|PSTART    ; siyah piyon, 7. yatay
        loop setup
        jmp short main          ; try'ın başı arada duruyor, onun üstünden atla

        ; try: bir hamleyi bütün etkileriyle oynar (geçerken alma, terfi, 50 hamle sayacı),
        ; sonra rakibin bütün cevaplarını tarar. Rakip şahı alabiliyorsa hamle geçersizdir.
        ; Hamle geçerliyse yasal hamle sayacını artırır; girilen hamleyse (BUF'taki yazı) tahtada
        ; bırakır ve doğrudan aşağıdaki main'e düşer: bu yüzden try'ın başı main'in hemen önünde.
        ; Girdi: DI = çıkış karesi, SI = DX = varış karesi, AH = yön sayacı, BX = yön işaretçisi,
        ; CH = oynayan taraf, CL = 0. Çıkış: CF = 1 geçersiz; OF = 1 ise rok hazırlandı.
try:    pusha
        salc                    ; AL = 0: çağrıdan hemen önceki test cl,cl CF'yi 0 yaptı
        xchg al,[di]            ; taşı al, çıkış karesini boşalt (DI artık serbest)
        and al,TASBIT           ; taş artık oynamış sayılır: işareti silinir
        test al,5               ; piyon mu?
        jnz .np                 ; değil: BX yön tablosunu gösteriyor, kare değil (enp'ye zararsız)
        mov bx,si
        xor bl,0x10             ; varışın bir satır gerisi/ilerisi (satır numarasının 0. biti)
        cmp si,[ENP]            ; geçerken alma mı?
        jne .ne
        mov [bx],cl             ; alınan piyonu kaldır (try içinde CL = 0)
.ne:    shr ah,1                ; AH 1 idiyse bu yön çift adımdı (piyon listesinin son yönü): ZF = CF = 1
        jz .pp                  ; çift adım: BX atlanan kare, enp'ye yazılır
        lea dx,[si+0x10]        ; son satır mı? beyazda 0x70+16, siyahta 16-32: ikisi de 0x80 ve üstü
        sub dl,ch
        jns .nq
        ; Terfi: son tuşun kodu ptab'da aranır; bulunamazsa sondaki bekçiye (kendisine) çarpar.
        mov di,ptab
        mov al,[pkey]
        and al,0xdf             ; büyük harfe çevir
        mov [di+4],al           ; bekçi = 5. karakter
.p:     scasb
        jne .p
        xchg ax,di              ; AL = eşleşmenin bir sonrasının alt baytı = taş kodu
        or al,ch                ; rengi ekle
.nq:    add bh,bh               ; BX artık bir kare değil (0x00xx): "geçerken alma yok"; CF = 1
.pp:                            ; piyon hamlesi: CF = 1, 50 hamle sayacı sıfırlanacak
.np:
%ifdef FIFTY
        mov di,hm               ; (CF korunur)
        mov [di+enp-hm],bx
        xchg [si],al            ; taşı varışa koy; AL = alınan taş (0: boş kare)
        adc al,0xff             ; CF = alma var ya da piyon hamlesi (taşlar buraya CF = 0 ile gelir)
        salc                    ; AL = CF ? 0xFF : 0
%ifdef LIGHT
        ; Sonuç göstergesi yokken 50 hamle: sayaç dolduysa hiçbir hamle oynanmaz (oyun mat ya da
        ; pattaki gibi donar). Konum try.u'da yedekten geri gelir; CF = 0 olsa da rok denemesi
        ; ikinci adımda yine buraya takılır.
        cmp byte [di],PLIES
        je .u
%endif
        or [di],al              ; sıfırlama dalsız: alma ya da piyon hamlesinde önce 0xFF,
        inc byte [di]           ; sonra 0; öbürlerinde yalnız bir artar
%else
        mov [ENP],bx
        mov [si],al             ; taşı varışa koy
%endif
        call rply               ; rakip şahımızı alabiliyor mu? (CF = 1: hamle geçersiz)
        jc .u
.ok:    mov si,sp               ; SI = pusha çerçevesi: [si] = çıkış (DI), [si+2] = varış (SI)
        ; Girilen hamle bu mu? Yazı kareye çevrilmez: denenen hamlenin kareleri yazıyla karşılaştırılır.
        ; Böylece a1-h8 dışındaki hiçbir yazı bir hamleye eşit çıkamaz, ayrıca denetim gerekmez.
.c:     lodsw                   ; önce çıkış, sonra varış
        aam 16                  ; AH = yatay (0..7), AL = sütun (0..7)
        sub ax,[si+BUF-TRYSP-2] ; yazının aynı karesi; doğruysa -0x3141 ('1','A') ya da -0x3161 ('1','a')
        or al,0x20              ; ikisi yalnız 5. bitte ayrılır: büyük/küçük harf fark etmez
        xor ax,-0x3141          ; CF = 0 olur: eşit değilse try.u'ya "geçerli" olarak gidilir
        jnz .u
        test si,si
        jpo .c                  ; (düşük baytın eşliği: ilk turdan sonra tek, ikinciden sonra çift)
        times -((TEK(TRYSP+2) != 1) || (TEK(TRYSP+4) != 0)) db 0        ; BUF'ın adresi buna uymuyorsa nasm durur
        ; Eşleşti: hamle tahtada kalır ve main'e düşülür. CH artık rakip (sıra ona geçti),
        ; CL = 1; aşağıdaki yedek döngüsü onu yine 0'a getirir.
%ifdef FLIP
        dec cx                  ; CL = 0: CX artık yalnız sıra (0: beyaz)
%endif
main:
%ifdef boot
        push ds                 ; SS = 0; bir sonraki komut SP'yi kurana kadar kesme gelmez
        pop ss
%endif
        mov sp,SPTOP            ; yığını boşalt (oynanan hamlenin çerçeveleri artık gereksiz)
        mov si,board+0x88       ; çizim SI ile (display SI'ye dokunmaz): 8. yataydan aşağı. Tahtanın üstündeki
.l:                             ; bir çerçeve karesiyle (yeni satır) başlar
%ifdef FLIP
        mov bx,si
        jcxz .w                 ; sıra siyahtaysa tahta 180 derece döner:
        xor bl,0x77             ; kare (r,c) -> (7-r,7-c); çerçeve yine çerçeveye düşer
.w:     mov al,[bx]
%else
        mov al,[si]
%endif
        ; Harf: renk ile türü ayır, türün büyük harfini al, rengi küçük harf biti olarak geri ekle.
        and al,0x2f             ; renk, tür ve çerçevenin 0x08'i
        aam 0x20                ; AH = renk (0/1), AL = tür (çerçevede AH = 0, AL = 8)
        mov bx,chars
        xlatb                   ; büyük harf
        aad 0x20                ; AL += 0x20 * AH: siyah küçük harf olur; çerçevede işaret biti 1
        jns .c
        add si,byte -0x19       ; çerçeve: bir alt yatayın başına (aşağıdaki inc ile), satır sonu bas
%ifdef PAIRB
        mov ax,0x0d0a
        putc2                   ; LF, CR; AL = CR kalır, .c onu bir kez daha basar (zararsız)
%else
        mov al,0x0a
        putc
        mov al,0x0d
%endif
.c:     putc
        inc si
        js .l                   ; 1. yataydan sonra SI = 0x7FF0: tahta bitti
        ; Konum yedeği: ledger ve tahta sayfası save'e. SI çizimden 0x7FF0 = ledger ile çıkar.
        mov di,save
.b:     movsw                   ; 255 ya da 256 kelime (256 bayt yeterdi, fazlası zararsız)
        inc cl                  ; CL 0 ya da 1'den (eşleşme çıkışı) yine 0'a: CH korunur
        jnz .b
%if BUF != 0xfffb
chk:
%ifdef LIGHT
        mov bp,ledger
%endif
        call root               ; bütün hamleleri dene; girilen hamle oynanırsa try main'e düşer
%endif
%ifndef LIGHT
        dec bp                  ; yasal hamle sayısı 0 idiyse -1 olur
        js over                 ; hiç yasal hamle yok: mat ya da pat
%ifdef FIFTY
%ifdef CODES
        mov ax,'50'
%endif
        cmp byte [di+hm-(board-1)],PLIES        ; tarama bitince DI = 0x7FFF = hm
        je over.p               ; 50 hamle doldu (mat yukarıda önce soruldu)
%endif
%endif                          ; LIGHT: sayaç yok; hamle kalmadıysa hiçbir giriş kabul edilmez
%ifdef LINE
        ; Satır düzenleme (LINE): tuşlar Enter'a kadar tamponda birikir, Backspace son karakteri siler.
        ; BL tek başına artıp azaldığı için tampon kendi sayfasında döner: hiçbir tuş dizisi dışına taşamaz.
satir:  mov bx,BUF+0xff         ; BL = FF: ilk inc onu 0 yapar
.i:     inc bl
.l:
%ifdef bios
        mov ah,0
        int 0x16
        call display            ; oku ve yankıla
%else
        mov ah,1
        int 0x21
%endif
        mov [bx],al
        cmp al,0x0d
        je chk                  ; Enter: satırı dene
        cmp al,8
        jne .i
%ifdef ERASE
        mov ax,0x0820           ; Backspace yankılanınca imleç geri geldi: boşluk bas, yine geri al
        putc2
%endif
        dec bl
        jns .l
        jmp short .i            ; satır başıydı: silinecek bir şey yok, BL yine 0
%else
        ; Giriş: her deneme 5 tuş; yazı olduğu gibi tampona konur, hamlelerle try'da karşılaştırılır.
giris:  mov di,sp
.k:
%ifdef bios
        mov ah,0
        int 0x16
        stosb
        call display            ; oku, sakla ve yankıla
%else
        mov ah,1
        int 0x21
        stosb
%endif
%ifdef LIGHT
        test di,di
        jnz .k
        mov bp,ledger
        call root               ; bütün hamleleri dene; girilen hamle oynanırsa try main'e düşer
%ifdef REDRAW
        jmp main                ; oynansın ya da reddedilsin, tahta yeniden çizilir
%else
        jmp giris
%endif
%else
        cmp di,BUF+5
        jne .k
        jmp chk
%endif
%endif
        ; try'ın devamı: konumu yedekten geri yükle, sonra rok fırsatına bak.
try.u:  mov si,save
%ifdef LIGHT
        mov di,bp               ; ledger
%else
        mov di,ledger
%endif
        mov ch,1                ; CX = 256 ya da 257 (fazlası çerçeve, zararsız)
        rep movsb               ; ledger ve tahtanın 0-7. satırları geri gelir
        popa
        jc try.r                ; geçersiz hamle: rok da olamaz
%ifndef LIGHT
        inc bp                  ; yasal hamle sayacı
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
        mov ah,[bx]             ; AH = bu yönün adımı
        mov bx,di               ; BX = şahın karesi
try.w:  add bl,ah               ; aynı yönde yürü (sayfa içinde, üreteçteki gibi sarar)
        cmp [bx],cl             ; boş mu? (try içinde CL = 0)
        je try.w
        xor al,[bx]             ; yürüyüşün sonunda hiç oynamamış kendi kalemiz mi? (xor: OF = 0)
        jnz try.no
        xchg al,[bx]            ; kaleyi kaldır
        mov [si],al             ; şahın geçtiği kareye koy (şahın şu an tehdit altında olup olmaması değişmez)
        call rply               ; şah şu an tehdit altında mı? Değilse tarama sona varır: son dec di'den OF = 1
        jc try.u                ; altında: konumu geri yükle, geçersiz gibi dön (CF = 1, OF = 0)
try.no: popa
try.r:  ret
%ifndef LIGHT
over:   call rply               ; sırası gelen tarafın şahı tehdit altında mı? (CF = 1: mat)
%ifdef CODES
        mov ax,'SM'             ; pat
        jnc .p
        mov ax,'B#'             ; siyah kazandı (rply sonrası CH = kazanan taraf, CL = 1)
        loop .p
        mov al,'W'              ; CX 0 oldu (CH = 0): beyaz kazandı
.p:     putc2
%else
.p:     salc                    ; AL = CF ? 0xFF : 0
        and al,'#'-'='
        add al,'='              ; mat '#', pat ya da 50 hamle '='
        putc
%endif
%ifdef boot
        jmp $                   ; dönülecek işletim sistemi yok: burada dur
%else
        int 0x20                ; DOS'a dön (yığın derin olabilir: ret kullanılamaz)
%endif
%endif

%ifndef TABLOSONDA
        tablolar
%endif

        ; rply: rakibin cevap katmanı. Tarafı çevirir, CL = 1 yapar (bu katmanda try
        ; çağrılmaz, yalnız şah alma aranır) ve root'a düşer.
rply:   xor ch,BLACK
        inc cx                  ; CL her rply çağrısında 0 -> 1 (CH'ye taşma olmaz)
        ; root/play: CH tarafının bütün taşlarının bütün hamlelerini üretir.
        ; Kök katmanında (CL = 0) her hamle try ile denenir; cevap katmanında (CL = 1)
        ; rakip şahı alabilen bir hamle bulunursa CF = 1 ile hemen dönülür.
root:
%ifndef LIGHT
        xor bp,bp               ; yasal hamle sayacı
%endif
play:   mov di,board+0x77       ; h8'den a1'e
sq:     mov al,[di]
        and al,TASBIT           ; oynamadı işaretini at
        xor al,ch               ; kendi taşımızda renk biti 0 olur
        dec ax
        cmp al,PAWN|WPAWN
        jnc nsq                 ; kendi taşımız değil (kendi taşları: 0 F, 1 P, 2 A, 3 K, 4 V, 5 Ş, 17 beyaz piyon)
        mov bx,desc
        xlatb                   ; AL = taşın tanımı
        aam 28                  ; AH = yön sayısı (4 ya da 8), AL = listenin desc'ten uzaklığı
        add bl,al               ; BX = yön listesi
dir:    mov dx,di               ; DH = tahta sayfası, DL = kare
step:   add dl,[bx]             ; sonraki kare (sayfa içinde sarar: taşan adım çerçeveye düşer)
        mov si,dx
        mov al,[si]
        test byte [di],5        ; piyon mu? (yalnız piyonda 0. ve 2. bitler 0)
        jnz pawn.np
pawn:   test byte [bx],0x1f     ; piyon: +-16 tek adım (eşlik tek), +-32 çift adım (sonuç 0), öbürleri çapraz
        jpo nsq.s
        jz nsq.w
        cmp si,[ENP]            ; çapraz: geçerken alma karesiyse hedef boştur (AL = 0), aşağıda move'a gider;
        jne cap                 ; değilse yalnız rakip taşı alınabilir (boş kareyi cap geri çevirir)
.np:    test al,al
        jz move                 ; boş kareye hamle
        ; Hedefte bir şey var: rakip taşı mı, kendi taşımız mı, çerçeve mi, rakip şahı mı?
cap:    xor al,ch               ; rakip taşında renk biti 1 kalır, kendi taşımızda 0 olur
        and al,0x27             ; yalnız renk ve tür: çerçevenin ve boş karenin türü 0, işaretler gider
        sub al,0x21             ; rakip taşında tür - 1 (0..5); kendi taşı, çerçeve, boş kare: CF = 1
        jc next
        add al,0x100-(KING-1)   ; şah en büyük tür: yalnız onda taşar. Öbürlerinde 0xFB..0xFF
        jc nsq.r                ; rakip şahı alınabiliyor: CF = 1, OF = 0 (önceki hamle geçersiz)
move:   test cl,cl
        jnz cont                ; cevap katmanı: hamle oynanmaz, yalnız şah alma aranır
        call try
        jo step                 ; rok hazırlandı: şahın ikinci adımı (öbür bütün dönüşlerde OF = 0)
cont:   or al,[di]              ; boş hedefte AL = 0: AL = taş; alınan taşta 6. bit 1 (0xFB..0xFF)
        and al,0x42             ; kayan taşların 1. biti 0 (fil 1, kale 4, vezir 5), 0x40 işareti yalnız şahta
        jz step                 ; boş hedef ve kayan taş: aynı yönde devam
next:   inc bx                  ; sıradaki yön
        dec ah
        jnz dir
        ; Yönler bitince buraya düşülür: AL sıfır olmadığı için aşağıdaki iki test etkisizdir.
nsq.w:  cmp [di],cl             ; çift adım: piyon hiç oynamamış mı (işaret biti)?
        jns nsq
nsq.s:  test al,al              ; ileri adım: hedef boşsa hamle; doluysa kalan yönler de ileri, bitir
        jz move
nsq:    dec di                  ; sıradaki kare
        js sq
.r:     ret                     ; tarama bitti: CF = 0, OF = 1 (0x8000'den 0x7FFF'ye)

%ifdef TABLOSONDA
        tablolar
%endif

%ifdef bios
%ifdef PAIR
disp2:  call display            ; AL'yi, sonra AH'yi yaz (ikincisi aşağı düşerek)
        xchg al,ah
%endif
display:                        ; AL'yi yaz. BIOS CX, DX, SI ve DI'yi korur; ötekiler satır düzenlemede ve
%ifdef TAMKORU                  ; disp2'de de gerekiyor: orada hepsi saklanır
        pusha
%endif
        mov bh,0
        mov ah,0x0e
        int 0x10
%ifdef TAMKORU
        popa
%endif
        ret
%endif
%ifdef boot
        times 510-($-$$) db 0   ; kod 510 baytı aşarsa nasm burada hata verir
        dw 0xaa55               ; açılış imzası
%endif
