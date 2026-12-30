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
;     fullchess-light (-DLIGHT) 443/432, fullchess (-DFIFTY -DFLIP -DLINE -DERASE -DCODES) 510/491;
;     fullchess without the three extras (-DFIFTY -DFLIP) 490/472. Other combinations build too.
;   Piece codes: P1 R2 B3 N4 K5 Q6, colour 0x20, UNMOVED 0x80, black pawn mark 0x08, frame 0xFF.
;   Techniques: square from keys with aad 0xF0; display splits colour/type with aam 0x20 and
;   puts the colour back as the lower-case bit with aad 0x20; one descriptor byte per piece
;   (28*directions + distance of its direction list from the descriptor table) split by aam 28;
;   target square stepped in DL (DH = board page); pawn moves classified by the direction byte
;   (odd = diagonal, +-32 = double step); the capture test (and/add/sub and two jumps on the parity
;   flag, constants and piece codes found by an exhaustive search) gives a captured piece a value
;   with bit 6 set, so one or/and/cmp tells "empty square and sliding piece" apart (piece bytes
;   never have bit 6).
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
; Bir karedeki bayt: alt 3 bit taşın türü, 0x20 rengi (siyah), 0x80 "hiç oynamadı" işareti.
; Kodlar bilerek seçildi: kayan taşların (kale 2, fil 3, vezir 6) 1. biti 1, ötekilerin 0;
; piyonun (1) 1. ve 2. bitleri 0. Böylece "kayar mı" ve "piyon mu" soruları tek bir test.
; At 4, şah 5: alma testi (cap) bu dizilimde 10 bayta iniyor (at 5, şah 4 iken 12 idi).
PAWN    equ 1
ROOK    equ 2
BISHOP  equ 3
KNIGHT  equ 4
KING    equ 5
QUEEN   equ 6
FRONT   equ 0xff                ; çerçeve karesi (tahtanın dışı); alt 3 biti 7, ekranda satır sonu
BLACK   equ 0x20                ; renk biti: ekranda küçük harfe çevirme biti de budur
BPAWN   equ 0x08                ; siyah piyonlara ek işaret: kendi yön listelerini alsınlar diye.
                                ; Tür bitleri yine PAWN; ekran, piyon ve kayma testleri farkı görmez.
UNMOVED equ 0x80                ; hiç oynamamış şah ve kaleler (yalnız rokta sorulur, ilk hamlede silinir)

; --- Bellek haritası -----------------------------------------------------------------------------
; Tahta 0x7F00 sayfasında, 16 sütun genişliğinde: satır 0-7 x sütun 0-7 gerçek kareler
; (satır 0 = 8. yatay), sütun 8-15 ve satır 8-15 çerçeve. Bir adım yalnız alt bayta eklenir
; (DL), bu yüzden tahtadan taşan her adım bir çerçeve karesine düşer: sınır kontrolü gerekmez.
board   equ 0x7f00
ledger  equ board-0x80          ; tahtanın önündeki 128 bayt: oyunun küçük durum değişkenleri
enp     equ ledger+0x08         ; geçerken alma için atlanan kare (2 bayt)
hm      equ ledger              ; FIFTY: yarım hamle sayacı, FRONT'tan (0xFF) başlayıp sayar
%ifdef FIFTY
tbase   equ hm                  ; try içinde SI bu adresi gösterir: hm = [si], enp = [si+8]
%else
tbase   equ enp                 ; try içinde SI bu adresi gösterir: enp = [si]
%endif
; enp ve hm, yedeklenen bölgede (ledger) durur: geçersiz bir deneme konumu geri yükleyince
; onlar da kendiliğinden eski değerlerine döner.
%ifndef PLIES
PLIES   equ 100                 ; 50 hamle = 100 yarım hamle (75 hamle kuralı için -DPLIES=150)
%endif
save    equ 0x8000              ; konum yedeği: her hamle denemesinden sonra buradan geri yüklenir
inp     equ 0xfffc              ; girilen hamle, yığının en dibinde: [varış][çıkış] (girişte push edilir)
%ifdef LINE
BUF     equ 0xc000              ; yazılan satır: sayfa başında (düşük baytı 0) ve açılıştaki doldurmanın
                                ; içinde; böylece ilk taramada eski bir hamle kalmış olamaz
pkey    equ BUF+4               ; satırın 5. karakteri: terfi harfi ya da Enter
%else
pkey    equ ptab+4              ; son terfi tuşunun saklandığı bayt (test araçları için ad; bayt tutmaz)
%endif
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

start:
%ifdef boot
        ; Terfi tablosu açılış kodunun kendi baytlarında duruyor (bu kod yalnız bir kez çalışır):
        ; B9 [52 42 4E FC 31] -> ptab = start+1. Baytlar 'R', 'B', 'N', FC (şahın yeri: 5. biti 1,
        ; büyük harfe çevrilmiş hiçbir tuş ona eşit olamaz) ve bekçi 31 (açılıştan sonra her tuşla
        ; ezilir). LO(ptab) = 1 olduğu için arama bitince DI'nin alt baytı doğrudan taşın kodudur:
        ; 2 kale, 3 fil, 4 at, 6 vezir.
        mov cx,0x4252           ; 'R', 'B'; aynı zamanda doldurma sayısı: 0x7E80..0xC0D1
        dec si                  ; 4E = 'N' (SI'nin değeri önemsiz)
        cld                     ; FC: tablonun dolgu baytı (dize komutları ileri yönde)
        xor ax,ax               ; BIOS, DS/ES/SS/SP için bir şey garanti etmez: hepsini kur
        mov ds,ax
        mov es,ax
        mov ss,ax
        mov sp,ax               ; yığın 0000:FFFE'den aşağı büyür
        mov di,ledger
%else
        mov di,ledger
%ifdef LINE
        mov ch,0x42             ; CX >= 0x4200: defter, tahta sayfası ve satır tamponu
%else
        mov ch,2                ; CX >= 0x200: defter ve tahta sayfası (0x180 bayt) için yeter
%endif
%endif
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
        mov byte [di+0x0f],PAWN+BLACK+BPAWN     ; siyah piyon, 7. yatay
        inc byte [di+0x5f]      ; beyaz piyon (0 -> 1), 2. yatay
        loop setup
        jmp short main          ; try'ın başı arada duruyor, onun üstünden atla

        ; try: bir hamleyi bütün etkileriyle oynar (geçerken alma, terfi, 50 hamle sayacı),
        ; sonra rakibin bütün cevaplarını tarar. Rakip şahı alabiliyorsa hamle geçersizdir.
        ; Hamle geçerliyse yasal hamle sayacını artırır; girilen hamleyse (inp) tahtada bırakır
        ; ve doğrudan aşağıdaki main'e düşer: bu yüzden try'ın başı main'in hemen önünde.
        ; Girdi: SI = çıkış karesi, DI = DX = varış karesi, AH = yön sayacı, BX = yön işaretçisi,
        ; CH = oynayan taraf, CL = 0. Çıkış: CF = 1 geçersiz; ZF = 1 ise rok hazırlandı.
try:    pusha
        salc                    ; AL = 0: çağrıdan hemen önceki test cl,cl CF'yi 0 yaptı
        xchg al,[si]            ; taşı al, çıkış karesini boşalt
        mov si,tbase            ; SI artık serbest: enp ve hm'ye kısa adreslerle ulaşmak için
        and al,0x7f             ; taş artık oynamış sayılır: UNMOVED silinir
        test al,6               ; piyon mu?
        jnz .np                 ; değil: BX yön tablosunu gösteriyor, kare değil (enp'ye zararsız)
        mov bx,di
        xor bl,0x10             ; varışın bir satır gerisi/ilerisi (satır numarasının 0. biti)
        cmp di,[si+enp-tbase]   ; geçerken alma mı?
        jne .ne
        mov [bx],cl             ; alınan piyonu kaldır (try içinde CL = 0)
.ne:    dec ah                  ; AH 1 idiyse bu yön çift adımdı (piyon listesinin son yönü)
        jz .pp                  ; çift adım: BX atlanan kare, enp'ye yazılır
        lea dx,[di+0x10]
        test dl,0x60            ; varış satırı 0 ya da 7 ise (satır+1)'in 1. ve 2. bitleri 0
        jnz .nq
        ; Terfi: son tuşun kodu ptab'da aranır; bulunamazsa sondaki bekçiye (kendisine) çarpar.
        push di
        mov di,ptab
%ifdef LINE
        mov al,[pkey]
        and al,0xdf             ; büyük harfe çevir
        mov [di+4],al           ; bekçi = 5. karakter
%else
        mov al,[di+4]           ; bekçi = 5. tuş (büyük harf)
%endif
.p:     scasb
        jne .p
        xchg ax,di              ; AL = eşleşmenin bir sonrasının alt baytı = taş kodu
%ifndef boot
        sub al,LO(ptab-1)       ; DOS'ta tablo başka yerde: koda çevir (2 kale, 3 fil, 4 at, 6 vezir)
%endif
        pop di
        or al,ch                ; rengi ekle
.nq:    mov bh,0                ; BX artık bir kare değil: enp'ye "geçerken alma yok" olarak yazılır
.pp:
%ifdef FIFTY
        stc                     ; piyon hamlesi: 50 hamle sayacı sıfırlanacak
%endif
.np:    mov [si+enp-tbase],bx
%ifdef FIFTY
        xchg [di],al            ; taşı varışa koy; AL = alınan taş (0: boş kare)
        adc al,0xff             ; CF = alma var ya da piyon hamlesi (taşlar buraya CF = 0 ile gelir)
        salc                    ; AL = CF ? 0xFF : 0
%ifdef LIGHT
        ; Sonuç göstergesi yokken 50 hamle: sayaç dolduysa hiçbir hamle oynanmaz (oyun mat ya da
        ; pattaki gibi donar). Konum try.u'da yedekten geri gelir; CF = 0 olsa da rok denemesi
        ; ikinci adımda yine buraya takılır.
        cmp byte [si+hm-tbase],(FRONT+PLIES)&255
        je .u
%endif
        inc byte [si+hm-tbase]
        or [si+hm-tbase],al     ; sıfırlama dalsız: sayaç yeniden 0xFF'den başlar
%else
        mov [di],al             ; taşı varışa koy
%endif
        call rply               ; rakip şahımızı alabiliyor mu? (CF = 1: hamle geçersiz)
        jc .u
.ok:    mov si,sp               ; SI = pusha çerçevesi: [si] = varış (DI), [si+2] = çıkış (SI)
%ifndef LIGHT
        inc word [si+4]         ; çerçevedeki BP: yasal hamle sayacı (popa ile geri gelmesin diye)
%endif
%ifdef LINE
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
        jpe .c                  ; BUF'un düşük baytı 0 (çift eşlik): bir tur daha; FE (tek): bitti
%else
        mov di,inp
        cmpsw                   ; girilen hamle bu mu?
        jne .m
        cmpsw
        jne .m
%endif
        ; Eşleşti: hamle tahtada kalır ve main'e düşülür. CH artık rakip (sıra ona geçti),
        ; CL = 1; aşağıdaki yedek döngüsü onu yine 0'a getirir. Yığını xor sp,sp toplar.
main:
%ifdef FLIP
        mov al,ch               ; sıra siyahtaysa (CH = 0x20) tahta 180 derece döner
        aam 0x20                ; AH = 1 ya da 0
        aad 0x77                ; AL = 0x77 ya da 0, AH = 0
        xchg dx,ax              ; DX = okuma maskesi
%endif
        mov di,board-8          ; çizim DI ile (key ve display DI'ye dokunmaz); tahtadan önceki bir
.l:                             ; çerçeve karesiyle (yeni satır) başlar
%ifdef FLIP
        mov bx,di
        xor bx,dx               ; kare (r,c) -> (7-r,7-c); çerçeve yine çerçeveye düşer
        mov al,[bx]
%else
        mov al,[di]
%endif
        ; Harf: renk ile türü ayır, türün büyük harfini al, rengi küçük harf biti olarak geri ekle.
        and al,0x67             ; UNMOVED ile 3-4. bitler gider: taş = renk|tür, çerçeve = 0x67
        aam 0x20                ; AH = renk (0/1; çerçevede 3), AL = tür (çerçevede 7)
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
%ifndef REDRAW
chk:
%ifdef LINE
        xor sp,sp               ; yığını boşalt (oynanan hamlenin çerçeveleri artık gereksiz)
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
        ; Giriş: her deneme 5 tuş. İki kare yığının dibine itilir (inp), 5. tuş terfi içindir.
        xor sp,sp               ; yığını boşalt: inp = FFFC varış, FFFE çıkış
        call key2
        push ax                 ; çıkış karesi
        call key2
        push ax                 ; varış karesi
        call key                ; 5. tuş (ekrana yazılır): terfi bekçisine kaydedilir
%ifdef REDRAW
        call root               ; LIGHT+REDRAW: oynansın ya da reddedilsin, tahta yeniden çizilir
        jmp main
%else
        jmp chk
%endif
%endif
        ; try'ın devamı: konumu yedekten geri yükle, sonra rok fırsatına bak.
%ifndef LINE
try.m:  clc                     ; geçerli ama girilen hamle değil
%endif
try.u:  mov si,save
        mov di,ledger
        mov cx,125
        rep movsw               ; ledger ve tahtanın 0-7. satırları (250 bayt) geri gelir
        popa
        jc try.r                ; geçersiz hamle: rok da olamaz
        ; Rok için ayrı bir hamle üretici yok. Hiç oynamamış şah yasal bir ilk adım attıysa
        ; (örneğin e1-f1), aynı yönde şahtan kaleye kadar bütün kareler boş mu, uçta hiç
        ; oynamamış kendi kalemiz mi ve şah şu an tehdit altında değil mi diye bakılır.
        ; Hepsi tamamsa kale şahın geçtiği kareye konur ve ZF = 1 ile dönülür: üretici aynı
        ; yönde bir adım daha atar ve şahın ikinci adımını (e1-g1) sıradan bir hamle gibi dener.
        pusha                   ; üretecin yazmaçları (AL, BX, AH, DX) try.no'da geri gelir
        mov al,KING|UNMOVED
        or al,ch
        cmp al,[si]             ; hiç oynamamış kendi şahımız mı? (AL = ŞAH|U|renk kalır)
        jne try.no
        mov ah,[bx]             ; AH = bu yönün adımı
        mov bx,di               ; BX = varış - adım: yürüyüş ilk adımın karesinden başlar,
        sub bl,ah               ; o kare de boş olmalı (rakip taş varsa rok yok)
        cmp bx,si               ; bu gerçekten şahın ilk adımı mı? (ikinci adımda değil)
        jne try.no
try.w:  add bl,ah               ; aynı yönde yürü (sayfa içinde, üreteçteki gibi sarar)
        cmp [bx],cl             ; boş mu? (try içinde CL = 0)
        je try.w
        xor al,KING^ROOK        ; AL = KALE|U|renk
        cmp al,[bx]             ; yürüyüşün sonunda hiç oynamamış kendi kalemiz mi?
        jne try.no
        pusha
        call rply               ; şah şu an tehdit altında mı?
        popa
        jc try.no
        sub [bx],al             ; kaleyi kaldır (sonuç 0: ZF = 1, CF = 0)
        mov [di],al             ; kaleyi şahın geçtiği kareye koy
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

chars:  db '.PRBNKQ'            ; türden harf; [7] bir sonraki bayttır (boot: initial[0] = 0x82,
                                ; DOS: 'R'), çerçevede +0x60 ile işaret biti 1 olur
%ifdef boot
ptab    equ start+1             ; terfi tablosu açılış kodunda (yukarıya bakın)
%else
ptab:   db 'R','B','N',' '      ; terfi, harfler tür-2 sırasıyla (boşluk: şahın yeri; 5. biti 1 olduğu için
                                ; büyük harfe çevrilmiş hiçbir tuş ona eşit olamaz)
%endif
initial:                        ; (DOS: initial[0] = ptab+4, bekçinin yeri; kurulumdan sonra okunmaz)
        db ROOK|UNMOVED,KNIGHT,BISHOP,QUEEN,KING|UNMOVED,BISHOP,KNIGHT,ROOK|UNMOVED
%ifndef boot
        times ((((($-$$)&255)+32)>>8))*((256-(($-$$)&255))&255) db 0 ; DOS: desc..disp (33 bayt) tek sayfada
%endif
        ; Taş tanımı: 28 * yön sayısı + yön listesinin desc'ten uzaklığı (< 28).
        ; aam 28 ikisini tek komutta ayırır: AH = yön sayısı, AL = uzaklık.
desc:   db 28*4+pawnw-desc, 28*4+rookd-desc, 28*4+bishd-desc, 28*8+disp-desc, 28*8+rookd-desc, 28*8+rookd-desc
        db 0,0                  ; 6, 7: bu kodlar tahtada yok
        db 28*4+pawnb-desc      ; 8: siyah piyon (PAWN|BPAWN)
rookd:  db 1,-1,16,-16          ; şah ve vezir: rookd + bishd, 8 yön art arda
bishd:  db 15,17,-15,-17
pawnw:  db -15,-17,-16,-32      ; piyon yönleri: iki çapraz, tek adım, çift adım (bu sırayla)
pawnb:  db 15,17,16,32
disp:   db 33,31,18,14,-14,-18,-31,-33
        times -((((desc)-start)^((disp+7)-start))>>8) db 0 ; desc..disp aynı sayfada olmalı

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
        and al,0x7f             ; UNMOVED'u at
        xor al,ch               ; kendi taşımızda renk biti 0 olur
        dec ax
        cmp al,BPAWN+1
        jnc nsq                 ; kendi taşımız değil (kendi taşları: 0-5 P K F A Ş V, 8 siyah piyon)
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
pawn:   test byte [bx],1        ; piyon: yön tek sayıysa çapraz
        jnz .d
        test al,al              ; ileri: hedef boş olmalı; doluysa kalan yönler de ileri, bitir
        jnz nsq
        test byte [bx],0x1f     ; +-16 tek adım, +-32 çift adım
        jnz move
        test si,0x60            ; çift adım: çıkış satırının 5. ve 6. bitleri eşit mi (satır 1 ya da 6)?
        jpe move                ; (piyon kendi rengine göre yanlış satırdaysa hedef çerçeveye düşer)
.d:     test al,al              ; çapraz dolu: alma denetimi (izinsiz çift adım da buraya AL = 0 ile düşer)
        jnz cap
.ep:    cmp di,[enp]            ; çapraz boş: yalnız geçerken alma olabilir
        jne next                ; (geçerken almada AL = 0: aşağıda move'a gider)
.np:    test al,al
        jz move                 ; boş kareye hamle
        ; Hedefte bir şey var: rakip taşı mı, kendi taşımız mı, çerçeve mi, rakip şahı mı?
cap:    xor al,ch               ; rakip taşında renk biti 1 kalır, kendi taşımızda 0 olur
        ; Dört sınıfı eşlik (parite) bayrağı ayırıyor; sabitler ve taş kodları birlikte arandı
        ; (tools/search/capval.cpp).
        and al,0x65             ; rakip 21 (P F) 20 (K) 24 (A V) 25 (Ş); kendi 01 00 04 05; çerçeve 65 ya da 45
        add al,0xdd             ; rakip FE FD 01 02; kendi DE DD E1 E2; çerçeve 42 ya da 22
        jpe next                ; kendi taşı ya da çerçeve (1 bitlerinin sayısı çift): bu yön bitti
        sub al,0x16             ; rakip E8 E7 EB, şah EC (tek işlemde CF = 1, ZF = 0)
        jpo nsq.r               ; rakip şahı alınabiliyor (önceki hamle geçersiz)
                                ; alınan taş: AL = E7, E8 ya da EB (6. bit 1, bkz. cont)
move:   test cl,cl
        jnz cont                ; cevap katmanı: hamle oynanmaz, yalnız şah alma aranır
        call try
        je step                 ; rok hazırlandı: şahın ikinci adımı (geçersizde ZF = 0)
cont:   or al,[si]              ; boş hedefte AL = 0: AL = taş; almada AL = 0xE7..0xEB | taş (6. bit 1;
        and al,0x42             ; taş baytında 6. bit hiç yok): yalnız boş hedefte ve kayan taşta
        cmp al,2                ; (kale 2, fil 3, vezir 6: 1. bit 1) sonuç 2: aynı yönde devam
        je step
next:   inc bx                  ; sıradaki yön
        dec ah
        jnz dir
nsq:    inc si                  ; sıradaki kare
        jns sq                  ; 0x8000'de dur
.r:     ret                     ; son hücre çerçeve: CF = 0

%ifdef bios
%ifdef PAIR
disp2:  call display            ; AL'yi, sonra AH'yi yaz (ikincisi aşağı düşerek)
        xchg al,ah
%ifndef LINE
        jmp short display
%endif
%endif
%endif
%ifdef LINE
%ifdef bios
display:                        ; AL'yi yaz; bütün yazmaçlar korunur
        pusha
        mov bh,0
        mov ah,0x0e
        int 0x10
        popa
        ret
%endif
%else
        ; key2: iki tuş okur ve kareye çevirir (AX). key: bir tuş okur, ekrana yazar.
        ; key2 önce key'i çağırır (dosya harfi), sonra aşağı düşerek ikinci tuşu (yatay) okur.
        ; Her tuş sayılır ve yazılır, ama harf a-h, rakam 1-8 değilse sonuç bir çerçeve karesidir:
        ; hiçbir hamle oradan başlamaz, oraya gitmez, yani hiçbir hamleyle eşleşmez.
key2:   call key
key:
%ifdef bios
        mov ah,0
        int 0x16                ; AL = karakter
display:                        ; (tahta çizimi de buradan girer: karakteri yazar)
        pusha
        mov bh,0
        mov ah,0x0e
        int 0x10
        popa
%else
        mov ah,1
        int 0x21                ; oku ve ekrana yaz
%endif
        mov ah,al               ; AH = bu tuş (yatay)
        and al,0xdf             ; büyük harfe çevir
        xchg al,[pkey]          ; AL = bir önceki tuş (dosya); bekçi = bu tuş (terfi için)
        sub ax,0x3141           ; AH = tuş - '1', AL = tuş - 'A': ikisi de 0..7 olmalı
        test ax,0xf8f8
        jz .ok
        mov al,8                ; sütun 8: çerçeve
.ok:    aad 0xf0                ; AL = sütun - 16 * yatay
        add al,0x70             ; satır = 7 - yatay
        mov ah,board>>8
        ret                     ; AX = kare (BX, DI ve BP'ye dokunulmaz)
%endif
%ifdef boot
        times 510-($-$$) db 0   ; kod 510 baytı aşarsa nasm burada hata verir
        dw 0xaa55               ; açılış imzası
%endif
