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
;     fullchess-light (-DLIGHT) 406/387, fullchess (-DFIFTY -DFLIP -DLINE -DERASE -DCODES) 476/457;
;     fullchess without the three extras (-DFIFTY -DFLIP) 447/425. Other combinations build too.
;   Piece codes: P1 B2 N3 R4 K5 Q6, colour 0x20, white pawn mark 0x08, frame 0xFF; a piece that has
;   not moved yet carries a flag: king and pawn 0x80, rook 0x10.
;   Techniques: the typed text is not turned into squares, every legal move is compared with it;
;   display splits colour/type with aam 0x20 and puts the colour back as the lower-case bit with
;   aad 0x20; one descriptor byte per piece (28*directions + distance of its direction list from the
;   descriptor table) split by aam 28; target square stepped in DL (DH = board page); one test of the
;   direction byte tells a pawn's single step (odd parity), double step (zero) and diagonal apart;
;   the capture test (shl/cmp/das/das, two jumps) sends own pieces, the frame and empty squares to
;   the next direction, finds the king and gives any other piece a value with bit 7 set, so one
;   or/and tells "empty square and sliding piece" apart; castling starts from one addition that turns
;   "king that has not moved, going to an odd file" into "rook that has not moved". The constants,
;   piece codes and flags were found together by an exhaustive search (tools/search).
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
; Bir karedeki bayt: alt 3 bit taşın türü, 0x20 rengi (siyah), 0x80 ya da 0x10 "hiç oynamadı" işareti.
; Kodlar bilerek seçildi: kayan taşların (fil 2, kale 4, vezir 6) 0. biti 0, ötekilerin 1; piyonun (1)
; 1. ve 2. bitleri 0. Böylece "kayar mı" ve "piyon mu" soruları tek bir test. Sıra da serbest değil:
; terfi tablosu (ptab) 2-4 arasını harflere, 6'yı vezire bağlıyor; alma testi (cap) bu dizilimde en kısa.
PAWN    equ 1
BISHOP  equ 2
KNIGHT  equ 3
ROOK    equ 4
KING    equ 5
QUEEN   equ 6
FRONT   equ 0xff                ; çerçeve karesi (tahtanın dışı); alt 3 biti 7, ekranda satır sonu
BLACK   equ 0x20                ; renk biti: ekranda küçük harfe çevirme biti de budur
WPAWN   equ 0x08                ; beyaz piyonlara ek işaret: kendi yön listelerini alsınlar diye.
                                ; Tür bitleri yine PAWN; ekran, piyon ve kayma testleri farkı görmez.
; Hiç oynamamış taş işaretleri (ilk hamlede silinir). Üçü öyle seçildi ki rok testi tek toplama olsun
; (try.u'ya bakın); piyonunki aynı zamanda çift adım izni ve işaret bitini (0x80) içeriyor.
KSTART  equ 0x80                ; şah
RSTART  equ 0x10                ; kale
PSTART  equ 0x80                ; piyon
TASBIT  equ 0x6f                ; işaretler atılınca kalan: renk, beyaz piyon işareti, tür

; --- Bellek haritası -----------------------------------------------------------------------------
; Tahta 0x7F00 sayfasında, 16 sütun genişliğinde: satır 0-7 x sütun 0-7 gerçek kareler
; (satır 0 = 8. yatay), sütun 8-15 ve satır 8-15 çerçeve. Bir adım yalnız alt bayta eklenir
; (DL), bu yüzden tahtadan taşan her adım bir çerçeve karesine düşer: sınır kontrolü gerekmez.
board   equ 0x7f00
ledger  equ board-0x80          ; tahtanın önündeki 128 bayt: oyunun küçük durum değişkenleri
enp     equ ledger+1            ; geçerken alma için atlanan kare (2 bayt)
hm      equ ledger              ; FIFTY: yarım hamle sayacı, FRONT'tan (0xFF) başlayıp sayar
; enp ve hm, yedeklenen bölgede (ledger) durur: geçersiz bir deneme konumu geri yükleyince
; onlar da kendiliğinden eski değerlerine döner.
%ifndef PLIES
PLIES   equ 100                 ; 50 hamle = 100 yarım hamle (75 hamle kuralı için -DPLIES=150)
%endif
save    equ 0x8000              ; konum yedeği: her hamle denemesinden sonra buradan geri yüklenir
%ifdef LINE
BUF     equ 0xc000              ; yazılan satır: sayfa başında (düşük baytı 0) ve açılıştaki doldurmanın
                                ; içinde; böylece ilk taramada eski bir hamle kalmış olamaz
%elifdef LIGHT
BUF     equ 0xfffb              ; yazılan 5 karakter belleğin en sonunda: tampon dolunca DI = 0 olur
%else
BUF     equ 0xc000
%endif
pkey    equ BUF+4               ; 5. karakter: terfi harfi ya da Enter
%define LO(x) (((x)-start) & 255)
%define TP   ((((desc)-start)+ORIGIN)>>8)        ; taş tanımları ve yön listelerinin sayfası

%ifdef PAIR
%ifdef bios
%define PAIRB                   ; disp2 var: satır sonu da onunla daha kısa
%endif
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

; Açılışın sonundaki "jmp short main"in uzaklığı 0x60 olunca, uzaklık baytı atlanan kodun ilk baytı
; (pusha = 0x60) ile aynı bayt olabiliyor. fullchess'te bu try'ın kendisi; light'ın try'ı 9 bayt kısa,
; oraya 9 baytlık display konuyor. Öbür derlemelerde olağan jmp kullanılır.
%ifndef LIGHT
%ifdef FIFTY
%ifdef FLIP
%define ATLA60
%endif
%endif
%elifdef bios
%ifndef FIFTY
%ifndef FLIP
%ifndef PAIR
%define ATLA60
%define DISPLAYBASTA
%endif
%endif
%endif
%endif
%macro ekranayaz 0
display:                        ; AL'yi yaz; bütün yazmaçlar korunur
        pusha
        mov bh,0
        mov ah,0x0e
        int 0x10
        popa
        ret
%endmacro

; Tablolar kodun iki yerinden birinde durabiliyor (aşağıda "tablolar").
%ifdef LIGHT
%ifdef boot
%define CIKISTABLODA            ; try'ın son iki baytı (popa / ret) taş tanımlarındaki boş iki bayta sığıyor
%else
%define TABLOSONDA              ; DOS: burada sayfa sınırına denk gelirdi, sonda dolgusuz sığıyor
%endif
%endif
%macro tablolar 0
ptab    equ start+1             ; terfi tablosu açılış kodunda (yukarıya bakın)
initial:                        ; arka sıra. İlk baytı (0x14) aynı zamanda öndeki jmp'nin uzaklığı
        db ROOK|RSTART,KNIGHT,BISHOP,QUEEN,KING|KSTART,BISHOP,KNIGHT,ROOK|RSTART
%ifndef boot
        times (((((($-$$)+7)&255)+32)>>8))*((256-((($-$$)+7)&255))&255) db 0 ; DOS: desc..disp (33 bayt) tek sayfada
%endif
chars:  db '.PBNRKQ'            ; türden harf; [7] = desc'in ilk baytı (0x85): çerçevede +0x20 ile işaret biti 1
        ; Taş tanımı: 28 * yön sayısı + yön listesinin desc'ten uzaklığı (< 28).
        ; aam 28 ikisini tek komutta ayırır: AH = yön sayısı, AL = uzaklık.
desc:   db 28*4+pawnb-desc      ; 1 siyah piyon
        db 28*4+bishd-desc      ; 2 fil
        db 28*8+disp-desc       ; 3 at
        db 28*4+rookd-desc      ; 4 kale
        db 28*8+rookd-desc      ; 5 şah
        db 28*8+rookd-desc      ; 6 vezir
        ; 7, 8: bu kodlar tahtada yok; boş kalan iki bayta sığan son iş burada (yukarıdaki db 0xeb'ler)
bosluk:
%ifdef TABLOSONDA
        db 0,0
%else
%ifdef CIKISTABLODA
try.no: popa                    ; try'ın çıkışı
try.r:  ret
%elifdef boot
        jmp $                   ; dönülecek işletim sistemi yok: burada dur
%else
        int 0x20                ; DOS'a dön (yığın derin olabilir: ret kullanılamaz)
%endif
        times -(bosluk-initial-1 != (ROOK|RSTART)) db 0 ; uzaklık tutmuyorsa nasm burada hata verir
%endif
        db 28*4+pawnw-desc      ; 9: beyaz piyon (PAWN|WPAWN)
rookd:  db 1,-1,16,-16          ; şah ve vezir: rookd + bishd, 8 yön art arda
bishd:  db 15,17,-15,-17
pawnw:  db -15,-17,-16,-32      ; piyon yönleri: iki çapraz, tek adım, çift adım (bu sırayla)
pawnb:  db 15,17,16,32
disp:   db 33,31,18,14,-14,-18,-31,-33
        times -((((desc)-start)^((disp+7)-start))>>8) db 0 ; desc..disp aynı sayfada olmalı
%endmacro

start:
        ; Terfi tablosu açılış kodunun kendi baytlarında duruyor (bu kod yalnız bir kez çalışır):
        ; B9 [42 4E 52 FC xx] -> ptab = start+1. Baytlar 'B', 'N', 'R', FC (şahın yeri: 5. biti 1,
        ; büyük harfe çevrilmiş hiçbir tuş ona eşit olamaz) ve bekçi (açılış bittikten sonra her
        ; terfide 5. karakterle ezilir). LO(ptab) = 1 olduğu için arama bitince DI'nin alt baytı
        ; doğrudan taşın kodudur: 2 fil, 3 at, 4 kale, 6 vezir. (DOS'ta da aynı: start = 0x100.)
        mov cx,0x4e42           ; 'B', 'N'; aynı zamanda doldurma sayısı: 0x7E80..0xCCC1
        push dx                 ; 52 = 'R' (değeri önemsiz; yığın main'de yeniden kurulur)
        cld                     ; FC: tablonun dolgu baytı (dize komutları ileri yönde)
%ifdef boot
        push byte 0             ; BIOS, DS/ES/SS/SP için bir şey garanti etmez: DS = ES = 0
        pop ds                  ; (SS:SP main'in başında kurulur; o ana kadar BIOS'un yığını kullanılır)
        push ds
        pop es
%endif
        mov di,ledger
        ; Doldurma: adresin 3. ya da 7. biti 1 ise çerçeve (0xFF), değilse boş kare (0).
fill:   mov ax,di
        and al,0x88
        neg al                  ; AL 0 değilse CF = 1
        salc                    ; AL = CF ? 0xFF : 0  (belgelenmemiş ama her x86'da var)
        stosb
        loop fill
        ; Taşları diz: arka sıralar initial tablosundan, piyonlar ikinci sıralara.
        mov di,board
        mov si,initial
        mov cl,8
setup:  lodsb
        mov [di+0x70],al        ; beyaz taş, 1. yatay (satır 7)
        or al,BLACK
        stosb                   ; siyah taş, 8. yatay (satır 0)
        mov byte [di+0x0f],PAWN|BLACK|PSTART    ; siyah piyon, 7. yatay
        mov byte [di+0x5f],PAWN|WPAWN|PSTART    ; beyaz piyon, 2. yatay
        loop setup
%ifdef ATLA60
        db 0xeb                 ; jmp short main; uzaklık = bir sonraki bayt (0x60)
%ifdef DISPLAYBASTA
        ekranayaz
%endif
%else
        jmp short main          ; try'ın başı arada duruyor, onun üstünden atla
%endif

        ; try: bir hamleyi bütün etkileriyle oynar (geçerken alma, terfi, 50 hamle sayacı),
        ; sonra rakibin bütün cevaplarını tarar. Rakip şahı alabiliyorsa hamle geçersizdir.
        ; Hamle geçerliyse yasal hamle sayacını artırır; girilen hamleyse (BUF'taki yazı) tahtada
        ; bırakır ve doğrudan aşağıdaki main'e düşer: bu yüzden try'ın başı main'in hemen önünde.
        ; Girdi: SI = çıkış karesi, DI = DX = varış karesi, AH = yön sayacı, BX = yön işaretçisi,
        ; CH = oynayan taraf, CL = 0. Çıkış: CF = 1 geçersiz; ZF = 1 ise rok hazırlandı.
try:    pusha
        salc                    ; AL = 0: çağrıdan hemen önceki test cl,cl CF'yi 0 yaptı
        xchg al,[si]            ; taşı al, çıkış karesini boşalt
        mov si,enp              ; SI artık serbest: enp = [si], hm = [si-1]
        and al,TASBIT           ; taş artık oynamış sayılır: işareti silinir
        test al,6               ; piyon mu?
        jnz .np                 ; değil: BX yön tablosunu gösteriyor, kare değil (enp'ye zararsız)
        mov bx,di
        xor bl,0x10             ; varışın bir satır gerisi/ilerisi (satır numarasının 0. biti)
        cmp di,[si]             ; geçerken alma mı?
        jne .ne
        mov [bx],cl             ; alınan piyonu kaldır (try içinde CL = 0)
.ne:    shr ah,1                ; AH 1 idiyse bu yön çift adımdı (piyon listesinin son yönü): ZF = CF = 1
        jz .pp                  ; çift adım: BX atlanan kare, enp'ye yazılır
        lea dx,[di-0x10]        ; son satır mı? beyazda 0-16, siyahta 0x70-16+32: ikisi de 0x80 ve üstü
        add dl,ch
        jns .nq
        ; Terfi: son tuşun kodu ptab'da aranır; bulunamazsa sondaki bekçiye (kendisine) çarpar.
        push di
        mov di,ptab
        mov al,[pkey]
        and al,0xdf             ; büyük harfe çevir
        mov [di+4],al           ; bekçi = 5. karakter
.p:     scasb
        jne .p
        xchg ax,di              ; AL = eşleşmenin bir sonrasının alt baytı = taş kodu
        pop di
        or al,ch                ; rengi ekle
.nq:    neg bh                  ; BX artık bir kare değil (0x81xx): "geçerken alma yok"; CF = 1
.pp:                            ; piyon hamlesi: CF = 1, 50 hamle sayacı sıfırlanacak
.np:    mov [si],bx
%ifdef FIFTY
        dec si                  ; SI = hm (CF korunur)
        xchg [di],al            ; taşı varışa koy; AL = alınan taş (0: boş kare)
        adc al,0xff             ; CF = alma var ya da piyon hamlesi (taşlar buraya CF = 0 ile gelir)
        salc                    ; AL = CF ? 0xFF : 0
%ifdef LIGHT
        ; Sonuç göstergesi yokken 50 hamle: sayaç dolduysa hiçbir hamle oynanmaz (oyun mat ya da
        ; pattaki gibi donar). Konum try.u'da yedekten geri gelir; CF = 0 olsa da rok denemesi
        ; ikinci adımda yine buraya takılır.
        cmp byte [si],(FRONT+PLIES)&255
        je .u
%endif
        inc byte [si]
        or [si],al              ; sıfırlama dalsız: sayaç yeniden 0xFF'den başlar
%else
        mov [di],al             ; taşı varışa koy
%endif
        call rply               ; rakip şahımızı alabiliyor mu? (CF = 1: hamle geçersiz)
        jc .u
.ok:    mov si,sp               ; SI = pusha çerçevesi: [si] = varış (DI), [si+2] = çıkış (SI)
        ; Girilen hamle bu mu? Yazı kareye çevrilmez: denenen hamlenin kareleri yazıyla karşılaştırılır.
        ; Böylece a1-h8 dışındaki hiçbir yazı bir hamleye eşit çıkamaz, ayrıca denetim gerekmez.
        mov di,BUF+2            ; önce varış (çerçevede [si]), sonra çıkış ([si+2], yazıda BUF)
.c:     lodsw
        xor al,0x70
        aam 16                  ; AH = yatay (0..7), AL = sütun (0..7)
        sub ax,[di]             ; yazı doğruysa -0x3141 ('1','A') ya da -0x3161 ('1','a')
        or al,0x20              ; ikisi yalnız 5. bitte ayrılır: büyük/küçük harf fark etmez
        xor ax,-0x3141          ; CF = 0 olur: eşit değilse try.u'ya "geçerli" olarak gidilir
        jnz .u
        dec di
        dec di
%if BUF & 255
        jpo .c                  ; BUF'un düşük baytı FB (tek eşlik): bir tur daha; F9 (çift): bitti
%else
        jpe .c                  ; BUF'un düşük baytı 0 (çift eşlik): bir tur daha; FE (tek): bitti
%endif
        ; Eşleşti: hamle tahtada kalır ve main'e düşülür. CH artık rakip (sıra ona geçti),
        ; CL = 1; aşağıdaki yedek döngüsü onu yine 0'a getirir.
%ifdef FLIP
        dec cx                  ; CL = 0: CX artık yalnız sıra (0: beyaz)
%endif
main:
%ifdef ATLA60
%ifdef DISPLAYBASTA
        times -(main-display != 0x61) db 0 ; uzaklık tutmuyorsa nasm burada hata verir
%else
        times -(main-try != 0x61) db 0
%endif
%endif
%ifdef boot
        push ds                 ; SS = 0; bir sonraki komut SP'yi kurana kadar kesme gelmez
        pop ss
%endif
%if BUF & 255
        mov sp,BUF-1            ; yığını boşalt (oynanan hamlenin çerçeveleri artık gereksiz); tamponun altından başlar
%else
        xor sp,sp               ; yığını boşalt (oynanan hamlenin çerçeveleri artık gereksiz)
%endif
        mov di,board-8          ; çizim DI ile (key ve display DI'ye dokunmaz); tahtadan önceki bir
.l:                             ; çerçeve karesiyle (yeni satır) başlar
%ifdef FLIP
        mov bx,di
        jcxz .w                 ; sıra siyahtaysa tahta 180 derece döner:
        xor bl,0x77             ; kare (r,c) -> (7-r,7-c); çerçeve yine çerçeveye düşer
.w:     mov al,[bx]
%else
        mov al,[di]
%endif
        ; Harf: renk ile türü ayır, türün büyük harfini al, rengi küçük harf biti olarak geri ekle.
        and al,0x27             ; yalnız renk ve tür kalır (çerçeve = 0x27)
        aam 0x20                ; AH = renk (0/1; çerçevede 1), AL = tür (çerçevede 7)
        mov bx,chars
        xlatb                   ; büyük harf
        aad 0x20                ; AL += 0x20 * AH: siyah küçük harf olur; çerçevede işaret biti 1
        jns .c
        add di,byte 7           ; çerçeve: satırın kalan 7 çerçeve karesini atla, satır sonu bas
%ifdef PAIRB
        mov ax,0x0d0a
        putc2                   ; LF, CR; AL = CR kalır, .c onu bir kez daha basar (zararsız)
%else
        mov al,0x0d
        putc
        mov al,0x0a
%endif
.c:     putc
        inc di
        jns .l                  ; DI 0x8000'e ulaşınca işaret biti 1 olur: tahta bitti
        ; Konum yedeği: ledger ve tahta sayfası save'e. DI çizimden 0x8000 = save ile çıkar.
        mov si,ledger
.b:     movsw                   ; 255 ya da 256 kelime (save'in ötesi boş bellek, zararsız)
        inc cl                  ; CL 0 ya da 1'den (eşleşme çıkışı) yine 0'a: CH korunur
        jnz .b
%if (BUF & 255) == 0
chk:    call root               ; bütün hamleleri dene; girilen hamle oynanırsa try main'e düşer
%endif
%ifndef LIGHT
        dec bp                  ; yasal hamle sayısı 0 idiyse -1 olur
        js over                 ; hiç yasal hamle yok: mat ya da pat
%ifdef FIFTY
%ifdef CODES
        mov ax,'50'
%endif
        cmp byte [si+hm-ledger],(FRONT+PLIES)&255  ; SI = save (tarama bitti): sayacın yedeği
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
giris:  mov di,BUF
.k:
%ifdef bios
        mov ah,0
        int 0x16
        call display            ; oku ve yankıla
%else
        mov ah,1
        int 0x21
%endif
        stosb
%ifdef LIGHT
        test di,di
        jnz .k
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
        mov di,ledger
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
        ; Hepsi tamamsa kale şahın geçtiği kareye konur ve ZF = 1 ile dönülür: üretici aynı
        ; yönde bir adım daha atar ve şahın ikinci adımını (e1-g1) sıradan bir hamle gibi dener.
        pusha                   ; üretecin yazmaçları (AL, BX, AH, DX) try.no'da geri gelir
        shr dl,1                ; CF = varış sütununun tekliği (DL = varış): şahın ilk adımı d ya da f, tek
        mov al,[si]             ; oynayan taş
        adc al,(ROOK|RSTART)-(KING|KSTART)-1    ; hiç oynamamış şah + tek sütun -> hiç oynamamış kale (rengiyle).
                                ; Bütün öbür taş/sütun çiftlerinde tahtada hiç bulunmayan bir değer çıkar
        mov ah,[bx]             ; AH = bu yönün adımı
        mov bx,si               ; BX = şahın karesi
try.w:  add bl,ah               ; aynı yönde yürü (sayfa içinde, üreteçteki gibi sarar)
        cmp [bx],cl             ; boş mu? (try içinde CL = 0)
        je try.w
        cmp al,[bx]             ; yürüyüşün sonunda hiç oynamamış kendi kalemiz mi?
        jne try.no
        pusha
        call rply               ; şah şu an tehdit altında mı?
        popa
        jc try.no
        sub [bx],al             ; kaleyi kaldır (sonuç 0: ZF = 1, CF = 0)
        mov [di],al             ; kaleyi şahın geçtiği kareye koy
%ifdef CIKISTABLODA
        ; Burası "jmp short bosluk" (popa / ret): uzaklık baytı, hemen arkadan gelen initial'ın ilk baytı.
        db 0xeb
%else
try.no: popa
try.r:  ret
%endif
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
        ; Oyun bitti: "jmp short bosluk" (orada durulur ya da DOS'a dönülür). Uzaklık baytı, hemen
        ; arkadan gelen initial'ın ilk baytı.
        db 0xeb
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
play:   mov si,board
sq:     mov al,[si]
        and al,TASBIT           ; oynamadı işaretini at
        xor al,ch               ; kendi taşımızda renk biti 0 olur
        dec ax
        cmp al,PAWN|WPAWN
        jnc nsq                 ; kendi taşımız değil (kendi taşları: 0-5 P F A K Ş V, 8 beyaz piyon)
        mov bx,desc
        xlatb                   ; AL = taşın tanımı
        aam 28                  ; AH = yön sayısı (4 ya da 8), AL = listenin desc'ten uzaklığı
        add bl,al               ; BX = yön listesi
dir:    mov dx,si               ; DH = tahta sayfası, DL = kare
step:   add dl,[bx]             ; sonraki kare (sayfa içinde sarar: taşan adım çerçeveye düşer)
        mov di,dx
        mov al,[di]
        test byte [si],6        ; piyon mu? (yalnız piyonda 1. ve 2. bitler 0)
        jnz pawn.np
pawn:   test byte [bx],0x1f     ; piyon: +-16 tek adım (eşlik tek), +-32 çift adım (sonuç 0), öbürleri çapraz
        jpo nsq.s
        jz nsq.w
        cmp di,[enp]            ; çapraz: geçerken alma karesiyse hedef boştur (AL = 0), aşağıda move'a gider;
        jne cap                 ; değilse yalnız rakip taşı alınabilir (boş kareyi cap geri çevirir)
.np:    test al,al
        jz move                 ; boş kareye hamle
        ; Hedefte bir şey var: rakip taşı mı, kendi taşımız mı, çerçeve mi, rakip şahı mı?
cap:    xor al,ch               ; rakip taşında renk biti 1 kalır, kendi taşımızda 0 olur
        ; Sabitler, taş kodları ve oynamadı işaretleri birlikte arandı (tools/search).
        shl al,1                ; rakip 42 (P, siyahı 52) 44 (F) 46 (A) 48 (K; 68) 4A (Ş) 4C (V); kendi 02..28;
        cmp al,0xc1             ; çerçeve FE ya da BE; boş kare 00 ya da 40. Taşma yalnız 41..7F'de, yani rakipte
        jno next                ; kendi taşı, çerçeve ya da boş kare: bu yön bitti
        das                     ; cmp'nin AF ve CF'si ile: AL -= 0x60 (şahta ve vezirde ayrıca 6)
        das                     ; şah 7E; öbürleri 80 ve üstü
        jns nsq.r               ; rakip şahı alınabiliyor: CF = 1, ZF = 0 (önceki hamle geçersiz)
                                ; alınan taş: AL'nin 7. biti 1 (bkz. cont)
move:   test cl,cl
        jnz cont                ; cevap katmanı: hamle oynanmaz, yalnız şah alma aranır
        call try
        je step                 ; rok hazırlandı: şahın ikinci adımı (geçersizde ZF = 0)
cont:   or al,[si]              ; boş hedefte AL = 0: AL = taş; kayan taşların kodu çift (2 fil, 4 kale, 6 vezir)
        and al,0x81             ; almada AL'nin 7. biti 1
        jz step                 ; boş hedef ve kayan taş: aynı yönde devam
next:   inc bx                  ; sıradaki yön
        dec ah
        jnz dir
        ; Yönler bitince buraya düşülür: AL sıfır olmadığı için aşağıdaki iki test etkisizdir.
nsq.w:  cmp [si],cl             ; çift adım: piyon hiç oynamamış mı (işaret biti)?
        jns nsq
nsq.s:  test al,al              ; ileri adım: hedef boşsa hamle; doluysa kalan yönler de ileri, bitir
        jz move
nsq:    inc si                  ; sıradaki kare
        jns sq                  ; 0x8000'de dur
.r:     ret                     ; son hücre çerçeve: CF = 0

%ifdef TABLOSONDA
        tablolar
%endif

%ifdef bios
%ifdef PAIR
disp2:  call display            ; AL'yi, sonra AH'yi yaz (ikincisi aşağı düşerek)
        xchg al,ah
%endif
%ifndef DISPLAYBASTA
        ekranayaz
%endif
%endif
%ifdef boot
        times 510-($-$$) db 0   ; kod 510 baytı aşarsa nasm burada hata verir
        dw 0xaa55               ; açılış imzası
%endif
