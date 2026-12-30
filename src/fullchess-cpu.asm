; fullchess-cpu.asm -- FullChess, human (White) vs computer (Black), x86 16-bit (boot or DOS .COM).
;   Same rules as fullchess.asm: legality, castling (all conditions), en passant, promotion choice.
;   The human's moves are fully checked; the computer uses the same generator, so it always
;   plays legal moves. No game-end indicator: if the computer has no move (mate/stalemate) the
;   program spins in an idle loop; if the human has no move, no input is accepted.
;   The computer only counts material. At 1 ply only the order of the values matters: pawn, knight,
;   bishop, rook, queen. From 2 plies on the values are P1 N3 B3 R5 Q11. Rules and evaluation are
;   interleaved: the opponent-reply scan done for legality also collects the opponent's most
;   valuable capture. Promotion: the human's 5th key picks the piece (N knight, R rook, B bishop
;   in either case, any other key a queen). In the boot sector the computer always promotes to a
;   queen; in the .COM to the piece of the human's last 5th key (normally a queen).
;
;   Input: 5 keys, two squares and Enter; only a-h (either case) and 1-8 can name a square, so a
;   wrong key never plays a move.
;
;   nasm -f bin [-Dboot] -DPLY=n [-DOR2] [-DSTDVAL] fullchess-cpu.asm -o x.bin     (no -Dboot: .COM)
;     -DPLY=1 : value of the piece captured
;     -DPLY=2 : captured - opponent's best capture
;     -DPLY=3 : captured - max over replies (their capture - my best capture)
;     -DPLY=4 : 4 plies; 2, 3 and 4 plies have the same size
;     -DOR2   : (2+ plies) at the deepest level, OR of the capturable values instead of their
;               maximum: 6 bytes shorter, but a rough estimate (two threatened pieces count as more
;               than the bigger one: 1|3 = 3, 3|5 = 7, 5|11 = 15)
;     -DSTDVAL: (1 ply) values 1/3/3/5/11: knight and bishop count the same; 2 bytes longer
;     -Dboot / -Dbios : as in fullchess.asm
;   Sizes, boot code / .COM (build.sh): fullchess-cpu (-DPLY=1) 461/444, fullchess-cpu3
;     (-DPLY=3) 508/491.
;   Piece codes: K1 B2 R3 P4 N5 Q6, colour 0x20, UNMOVED 0x80, black pawn mark 0x08; frame 0xFF at
;   1 ply, 0xC7 from 2 plies on (negative: sentinel). The codes, the capture test and the value
;   formula were found together by an exhaustive search (tools/search/capval.cpp). The generator
;   follows the two-player techniques: descriptor byte + aam 28 for piece selection, pawn moves told
;   apart by the direction byte, aam/aad 0x20 for the display. From 2 plies on a step is added to
;   the square as a 16-bit number: a step off the board lands on a frame square of the board page or
;   on the frame-filled bytes in front of it; and BP tells the search level (see below).
;   The comments below are in Turkish; docs/DEVLOG.tr.md has the full development record.
;   Labels try.ok and pkey are used by tools/perft.py (they cost no bytes).
%ifndef PLY
%define PLY 3
%endif
        cpu 286
%ifdef boot
%define bios
ORIGIN  equ 0x7c00              ; BIOS, açılış sektörünü 0000:7C00 adresine yükler
%else
ORIGIN  equ 0x100               ; DOS .COM programları 0x100'den başlar
%endif
        org ORIGIN

; --- Taş kodları ------------------------------------------------------------------------------
; Kodlar alma testi ve değer formülüyle birlikte arandı (cap'e bakın). Kayan taşların (fil 2, kale 3,
; vezir 6) 1. biti 1, ötekilerin 0; piyonun (4) alt iki biti 0, öbür taşların değil. Terfi taşları
; küçükten büyüğe fil, kale, at, vezir; aradaki 4 piyonun kodu (terfi tablosunda dolgu).
KING    equ 1
BISHOP  equ 2
ROOK    equ 3
PAWN    equ 4
KNIGHT  equ 5
QUEEN   equ 6
PKOFF   equ 4                   ; terfi tablosu 4 girişli (B, R, boş, N): bekçi ptab+4'te
; Çerçeve (FRONT): alt 3 biti 7 (ekranda satır sonu, bkz. main); 4. ya da 6. biti 1 olmalı ki iki
; renk için de "kendi taşı değil" sayılsın; negatif: yedekleme best'i bu değerle başlatır.
%if PLY == 1
FRONT   equ 0xff                ; 1 derinlik: puanlar negatif olmaz, best -1'den başlayabilir; 0xFF ile
                                ; doldurma iki kişilik sürümdeki gibi dalsız (neg/salc)
%else
FRONT   equ 0xc7                ; 2+ derinlik: best 16 bit 0xC7C7 = -14393'ten başlar (puanlar negatif olabilir);
                                ; alt baytı -57: rakibin yasal cevabı yoksa üst seviyeye dönen değer
%endif
BLACK   equ 0x20
BPAWN   equ 0x08                ; siyah piyonlara ek işaret: kendi yön listelerini alsınlar diye
                                ; (iki kişilik sürümdeki gibi; tür bitleri yine PAWN)
UNMOVED equ 0x80                ; hiç oynamamış şah ve kaleler (yalnız rokta sorulur, ilk hamlede silinir)

; --- Bellek haritası -----------------------------------------------------------------------------
; Tahta 0x7F00 sayfasında, 16 sütun genişliğinde (bkz. fullchess.asm): taşan adım çerçeveye düşer.
board   equ 0x7f00
ledger  equ board-0x80          ; tahtanın önündeki 128 bayt
enp     equ ledger+0x08         ; geçerken alma için atlanan kare (yedeklenen bölgede)
%if PLY == 1
save    equ 0x8000              ; konum yedeği: yedekleme 510-512 bayt, geri yükleme 250 bayt
inp     equ save+0x1f8          ; girilen ya da seçilen hamle: [varış][çıkış]; yedekleme FRONT yapar
best    equ inp+4               ; en iyi puan (8 bit); yedekleme onu her konumda FRONT (-1) yapar.
                                ; İnsanın girişinde yığın best'in altından (inp+4) başlar: 250 bayt yer var
%else
; 2+ derinlikte her arama seviyesinin kendi yedek tamponu var; seviyeyi BP'nin kendisi söyler. Yaprak
; dışı seviyelerde BP = tamponun adresi, 0x8000'den büyük, yani negatif. rply her seviyede LEVEL
; ekler; toplam 0x10000'i aşınca BP pozitif olur: yaprak (orada BP en iyi almayı toplar). İnsanın
; sırasında arama save'den başlar: ilk cevap katmanı yapraktır, yalnız yasallık denenir (hızlı).
; Bilgisayarın sırasında CX (CH = 0x20, CL = 0) kadar, 0x2000 bayt aşağıdan başlar: tam derinlik.
; Tamponun başında [inp: varış, çıkış][best: 16 bit] durur; geri yükleme +6'dan başlar.
save    equ 0xf07f              ; insanın kök tamponu; alt 7 bit 1: OR2'de "or bp,ax" adresi bozmaz
inp     equ save                ; girilen hamle (insanın girişi buraya push edilir)
best    equ save+4
%if PLY == 2
LEVEL   equ 0x3000              ; kök 0xD07F, sonra yaprak
%elif PLY == 3
LEVEL   equ 0x2000              ; kök 0xD07F, 0xF07F, yaprak
%elif PLY == 4
LEVEL   equ 0x1000              ; kök 0xD07F, 0xE07F, 0xF07F, yaprak
%else
%error PLY 1, 2, 3 ya da 4 olmali
%endif
%endif
pkey    equ ptab+PKOFF          ; son terfi tuşunun saklandığı bayt (test araçları için ad; bayt tutmaz)
%define LO(x) (((x)-start) & 255)

%macro putc 0                   ; AL'deki karakteri ekrana yaz
%ifdef bios
        call display
%else
        int 0x29
%endif
%endmacro

start:
%ifdef boot
        ; Terfi tablosu açılış kodunun kendi baytlarında (bu kod yalnız bir kez çalışır):
        ; B9 [42 52 FC 4E 31] -> ptab = start+1. Baytlar 'B', 'R', FC (piyonun yeri: 5. biti 1, büyük
        ; harfe çevrilmiş hiçbir tuş ona eşit olamaz), 'N' ve bekçi 31 (sonra her tuşla ezilir).
        ; LO(ptab) = 1: eşleşmeden sonra DI'nin alt baytı doğrudan taşın kodu.
        mov cx,0x5242           ; 'B', 'R'; aynı zamanda doldurma sayısı: 0x7E80..0xD0C1
        cld                     ; FC: tablonun dolgu baytı (dize komutları ileri yönde)
        dec si                  ; 4E = 'N' (SI'nin değeri önemsiz)
        xor ax,ax               ; BIOS, DS/ES/SS/SP için bir şey garanti etmez: hepsini kur
        mov ds,ax
        mov es,ax
        mov ss,ax
        mov sp,ax               ; yığın 0000:FFFE'den aşağı büyür
        mov di,ledger
%else
        mov di,ledger
        mov cx,di
%endif
        ; Doldurma: adresin 3. ya da 7. biti 1 ise çerçeve (FRONT), değilse boş kare (0).
%if FRONT == 0xff
fill:   mov ax,di
        and al,0x88
        neg al                  ; AL 0 değilse CF = 1
        salc                    ; AL = CF ? 0xFF : 0
        stosb
        loop fill
%else
fill:   mov ax,di
        and al,0x88
        jz .z
        mov al,FRONT
.z:     stosb
        loop fill
%endif
        ; Taşları diz: arka sıralar initial tablosundan, piyonlar ikinci sıralara.
        mov di,board
        mov si,initial
        mov cl,8
setup:  lodsb
        mov [di+0x70],al        ; beyaz taş, 1. yatay
        or al,BLACK
        stosb                   ; siyah taş, 8. yatay
        mov byte [di+0x0f],PAWN+BLACK+BPAWN     ; siyah piyon, 7. yatay
        mov byte [di+0x5f],PAWN                 ; beyaz piyon, 2. yatay
        loop setup
        jmp short main          ; try'ın başı arada duruyor, onun üstünden atla

        ; try: bir hamleyi bütün etkileriyle oynar, sonra rakibin cevaplarını tarar
        ; (rply). Rakip şahı alabiliyorsa hamle geçersizdir. Aynı tarama rakibin en değerli
        ; almasını da toplar: puan = aldığımız taşın değeri - rakibin en iyi cevabı.
        ; Daha iyi puan kaydedilir (best/inp); kayıtlı ya da girilen hamle (inp) ise hamle
        ; tahtada kalır ve doğrudan aşağıdaki main'e düşülür.
        ; Girdi: SI = çıkış, DI = varış, AL = alınan taşın değeri, yön sayacı (1 derinlik AH;
        ; 2+ derinlik DL, AH = 0), BX = yön işaretçisi, CH = oynayan taraf, CL = 0, BP = seviyenin
        ; tamponu (2+ derinlik). Çıkış: CF = 1 geçersiz; ZF = 1 ise rok hazırlandı.
try:    pusha
        salc                    ; AL = 0: çağrıdan hemen önceki test CF'yi 0 yaptı
        xchg al,[si]            ; taşı al, çıkış karesini boşalt
        mov si,enp              ; SI artık serbest: enp = [si]
        and al,0x7f             ; taş artık oynamış sayılır: UNMOVED silinir
        test al,3               ; piyon mu?
        jnz .np                 ; değil: BX yön tablosunu gösteriyor, kare değil (enp'ye zararsız)
        mov bx,di
        xor bl,0x10             ; varışın bir satır gerisi/ilerisi
        cmp di,[si]             ; geçerken alma mı?
        jne .ne
%if PLY == 1
        mov [bx],cl             ; alınan piyonu kaldır (kök katmanında CL = 0)
.ne:    dec ah                  ; AH 1 idiyse bu yön çift adımdı (piyon listesinin son yönü)
%else
        mov [bx],ah             ; alınan piyonu kaldır (AH = 0: move'daki cbw sıfırladı)
.ne:    dec dl                  ; DL 1 idiyse bu yön çift adımdı; DX bundan sonra serbest
%endif
        jz .pp                  ; çift adım: BX atlanan kare, enp'ye yazılır
        lea dx,[di+0x10]
        test dl,0x60            ; varış satırı 0 ya da 7 ise (satır+1)'in 1. ve 2. bitleri 0
        jnz .nq
        ; Terfi: bekçideki harf ptab'da aranır; bulunamazsa sondaki bekçiye (kendisine) çarpar: vezir.
        ; İnsanın hamlesinde bekçi onun 5. tuşudur. Boot'ta tahta çizimi bekçiyi satır sonu
        ; karakteriyle ezdiği için bilgisayar hep vezire çıkar; DOS'ta insanın son 5. tuşu kalır.
        push di
        mov di,ptab
        mov al,[di+PKOFF]       ; bekçi
.p:     scasb
        jne .p
        xchg ax,di              ; AL = eşleşmenin bir sonrasının alt baytı
%ifndef boot
        sub al,LO(ptab)-1       ; DOS: tablo başka yerde -> doğrudan taşın kodu
%endif
        pop di
        or al,ch                ; rengi ekle
.nq:    mov bh,0                ; BX artık bir kare değil: "geçerken alma yok"
.pp:
.np:    mov [si],bx
        mov [di],al             ; taşı varışa koy
        call rply               ; rakip şahımızı alabiliyor mu? (CF = 1: geçersiz); BP = rakibin en iyisi
        jc .u
.ok:    mov si,sp               ; SI = pusha çerçevesi
%if PLY >= 2
        ; Puan ve best 16 bittir. İnsanın girişi best'e bir kare kelimesi (0x7Fxx) yazar; hiçbir puan
        ; onu geçemez, bu yüzden insanın eşleşme taramasında hiçbir hamle "daha iyi" diye kaydedilip
        ; girilen hamlenin (inp) üstüne yazılamaz (terfi taşı puanı değiştirse de).
        mov ax,[si+14]          ; puan = aldığımız taşın değeri (çerçevedeki AX; move'daki cbw: AH = 0)
        sub ax,bp               ; eksi alt katmanın sonucu (16 bit)
        mov di,[si+4]           ; kendi seviyemizin tamponu = inp (çerçevedeki BP)
        cmp ax,[di+best-inp]
%else
        mov al,[si+14]          ; puan = aldığımız taşın değeri (çerçevedeki AL): büyük olan iyi
        mov di,inp
        cmp al,[di+best-inp]    ; 1 derinlikte puan terfi taşına bağlı değil: 1. geçişin best'i yeter
%endif
        jg .rec                 ; daha iyi: kaydet (insanın sırasında olmaz), oynama
        cmpsw                   ; girilen ya da seçilen hamle bu mu?
        jne .m
        cmpsw
        jne .m
        ; Eşleşti: hamle tahtada kalır ve main'e düşülür. CH artık rakip. Yığın burada
        ; toplanmaz: insanın her girişinde yeniden kurulur.
main:
        mov di,board-8          ; çizim DI ile (key ve display DI'ye dokunmaz); tahtadan önceki bir
.l:                             ; çerçeve karesiyle (yeni satır) başlar
        ; Harf: renk ile türü ayır, türün büyük harfini al, rengi küçük harf biti olarak geri ekle
        ; (iki kişilik sürümdeki yöntem).
        mov al,[di]
        and al,0x67             ; UNMOVED ile 3-4. bitler gider: taş = renk|tür, çerçeve = 0x67 ya da 0x47
        aam 0x20                ; AH = renk (0/1; çerçevede 3 ya da 2), AL = tür (çerçevede 7)
        mov bx,chars
        xlatb                   ; büyük harf
        aad 0x20                ; AL += 0x20 * AH: siyah küçük harf olur; çerçevede işaret biti 1
        jns .c
        add di,byte 7           ; çerçeve: satırın kalan 7 çerçeve karesini atla, satır sonu bas
        mov al,0x0d
        putc
        mov al,0x0a
.c:     putc
        inc di
        jns .l                  ; DI 0x8000'e ulaşınca dur
%if PLY >= 2
        mov bp,save             ; insan (CX = 0): kök 0xF07F
        sub bp,cx               ; bilgisayar (CX = 0x2000): kök 0xD07F
        call node               ; yedek (best = FRONT) + 1. geçiş
        ; 1. geçiş her yasal hamleyi puanlar ve en iyisini best/inp'e yazar. Sıra bilgisayardaysa
        ; 2. geçiş aynı taramayı yapar ve inp'teki hamleyi oynar. Bilgisayarın hamlesi yoksa
        ; bu döngü sonsuza dek döner (oyun biter).
chk:    test ch,ch
        jnz .b                  ; bilgisayar: 2. geçiş
        ; İnsanın girişi: 5 tuş; iki kare inp'e, 5. tuş terfi bekçisine. Yığın best'in hemen üstüne
        ; alınır: kareler oraya push edilir. key'in dönüş adresleri de oraya düşer ama push'larla
        ; ezilir; 5. tuşunki tamponun altındaki boş belleğe düşer.
        lea sp,[bp+best-inp+2]
        call key2
        push ax                 ; çıkış -> best (0x7Fxx: hiçbir puan geçemez)
        push ax                 ; çıkış -> inp+2
        call key2
        push ax                 ; varış -> inp
        call key                ; 5. tuş (ekrana yazılır): terfi bekçisine kaydedilir
.b:     call root               ; dönerse hamle oynanmadı (oynanırsa try main'e düşer)
        jmp chk
%else
        ; Konum yedeği: DI çizimden 0x8000 = save ile çıkar.
        mov si,ledger
.bk:    movsw                   ; 255 ya da 256 kelime: save + 0x180'den sonrası yedeğin kendi başının
                                ; kopyası, yani inp ve best de çerçeve baytı (FRONT) olur
        inc cl                  ; CL 0 ya da 1'den (eşleşme çıkışı) yine 0'a; CH korunur
        jnz .bk
        ; 1. geçiş her yasal hamleyi puanlar ve en iyisini best/inp'e yazar. Sıra bilgisayardaysa
        ; 2. geçiş aynı taramayı yapar ve inp'teki hamleyi oynar. Bilgisayarın hamlesi yoksa
        ; bu döngü sonsuza dek döner (oyun biter). Sıra insandaysa insanın hamlesi yalnız inp ile
        ; eşleşerek oynanır, hiçbir hamle kaydedilmez: 1. geçiş best'i en büyük değere getirir.
chk:    call root
        test ch,ch
        jnz chk                 ; bilgisayar: 2. geçiş
        ; İnsanın girişi: 5 tuş; iki kare inp'e push edilir, 5. tuş terfi bekçisine.
        mov sp,inp+4
        call key2
        push ax                 ; çıkış -> inp+2
        call key2
        push ax                 ; varış -> inp
        call key                ; 5. tuş (ekrana yazılır): terfi bekçisine kaydedilir
        jmp chk
%endif

        ; try'ın devamı.
try.rec: movsw                  ; yeni en iyi: varış, çıkış, puan -> inp, best
        movsw
%if PLY >= 2
        stosw                   ; puan 16 bit
%else
        stosb
%endif
try.m:  clc                     ; geçerli ama oynanmayacak hamle
%if PLY >= 2
try.u:  popa                    ; BP = kendi seviyemizin tamponu (bayraklar korunur)
        pusha
        lea si,[bp+6]           ; geri yükleme tamponun +6'sından
        mov di,ledger+6
%else
try.u:  mov si,save
        mov di,ledger
%endif
        mov cx,125
        rep movsw               ; konumu geri yükle (best ve inp hariç)
        popa
        jc try.r                ; geçersiz hamle: rok da olamaz
        ; Rok (ayrıntılı açıklama fullchess.asm'de): hiç oynamamış şah yasal bir ilk adım
        ; attıysa, aynı yönde kaleye kadar kareler boş mu, uçta hiç oynamamış kendi kalemiz
        ; mi, şah şu an tehdit altında değil mi? Öyleyse kale şahın geçtiği kareye konur ve
        ; ZF = 1 ile dönülür: üretici şahın ikinci adımını sıradan bir hamle gibi dener.
        pusha                   ; üretecin yazmaçları (AL değer, BX yön, sayaç) try.no'da geri gelir
        mov al,KING|UNMOVED
        or al,ch
        cmp al,[si]             ; hiç oynamamış kendi şahımız mı? (AL = ŞAH|U|renk kalır)
        jne try.no
%if PLY == 1
        mov ah,[bx]             ; AH = bu yönün adımı (yön sayacı popa ile geri gelir)
        mov bx,di               ; BX = varış - adım: yürüyüş ilk adımın karesinden başlar,
        sub bl,ah               ; o kare de boş olmalı (rakip taş varsa rok yok)
        cmp bx,si               ; bu gerçekten şahın ilk adımı mı?
        jne try.no
try.w:  add bl,ah               ; aynı yönde yürü (sayfa içinde, üreteçteki gibi sarar)
        cmp [bx],cl             ; boş mu? (kök katmanında CL = 0)
        je try.w
%else
        mov dl,[bx]             ; DL = bu yönün adımı (AH = 0 kalır: move'daki cbw)
        mov bx,di               ; BX = varış - adım: yürüyüş ilk adımın karesinden başlar,
        sub bl,dl               ; o kare de boş olmalı (rakip taş varsa rok yok)
        cmp bx,si               ; bu gerçekten şahın ilk adımı mı?
        jne try.no
try.w:  add bl,dl               ; aynı yönde yürü (sayfa içinde, üreteçteki gibi sarar)
        cmp [bx],ah             ; boş mu? (AH = 0)
        je try.w
%endif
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

%ifdef boot
ptab    equ start+1             ; terfi tablosu açılış kodunda (start'a bakın)
%else
ptab:   db 'B','R',' ','N'      ; terfi, kod sırasıyla: fil, kale, (piyonun yeri: boşluk, 5. biti 1), at
%endif
initial:                        ; DOS: initial[0] = ptab+PKOFF, bekçinin yeri (kurulumdan sonra okunmaz)
        db ROOK|UNMOVED,KNIGHT,BISHOP,QUEEN,KING|UNMOVED,BISHOP,KNIGHT,ROOK|UNMOVED
%ifndef boot
        times ((((($-$$)&255)+31)>>8))*((256-(($-$$)&255))&255) db 0 ; DOS: desc..disp (32 bayt) tek sayfada
%endif
        ; Taş tanımı: 28 * yön sayısı + yön listesinin desc'ten uzaklığı (< 28); sq'da aam 28 ikisini
        ; tek komutta ayırır. Siyah piyonun kodu 4|8 = 12, tanımı 12. girişte; aradaki kullanılmayan
        ; 5 girişin dördünde beyaz piyonun yön listesi duruyor.
desc:   db 28*8+rookd-desc      ; 1 şah
        db 28*4+bishd-desc      ; 2 fil
        db 28*4+rookd-desc      ; 3 kale
        db 28*4+pawnw-desc      ; 4 beyaz piyon
        db 28*8+disp-desc       ; 5 at
        db 28*8+rookd-desc      ; 6 vezir
pawnw:  db -15,-17,-16,-32      ; piyon yönleri: iki çapraz, tek adım, çift adım (bu sırayla)
        db 0                    ; 11: bu kod tahtada yok
        db 28*4+pawnb-desc      ; 12: siyah piyon (PAWN|BPAWN)
rookd:  db 1,-1,16,-16          ; şah ve vezir: rookd + bishd, 8 yön art arda
bishd:  db 15,17,-15,-17
pawnb:  db 15,17,16,32
disp:   db -33,-31,-18,-14,14,18,31,33
        times -((((desc)-start)^((disp+7)-start))>>8) db 0 ; desc..disp aynı sayfada olmalı
chars:  db '.KBRPNQ'            ; türden harf; [7] bir sonraki bayttır: rply'nin ilk baytı 0x80,
                                ; çerçevede +0x60 ya da +0x40 ile işaret biti 1 kalır (bkz. main)

        ; rply: bir alt katman (rakip). Tarafı çevirir. 1 derinlikte CL = 1 yapar ve root'a düşer.
rply:   xor ch,BLACK
%if PLY == 1
        inc cx
%else
        ; 2+ derinlikte sonraki seviyenin tamponuna geçer. BP hâlâ negatifse o seviye de bütün
        ; hamleleri dener (node); pozitifse yaprak: BP = 0'dan başlayıp en değerli almayı toplar.
        add bp,LEVEL
        js .n
        xor bp,bp
        jmp short root
.n:     call node               ; yedek + bu seviyenin her hamlesi
        mov al,[bp+best-inp]    ; sonuç = seviyenin best'inin alt baytı (BP seviye boyunca korunur; CF de)
        cbw                     ; Hiç yasal hamle yoksa best = 0xC7C7 ve sonuç -57: her malzeme farkından
        xchg bp,ax              ; büyük, ama kökün başlangıç değerinden küçük değil. 16 bit dönseydi 4
        ret                     ; derinlikte her hamlesi mata giden bilgisayar hiçbirini seçemezdi (donardı).
node:   pusha                   ; konumu BP tamponuna yedekle (best ve inp = FRONT), sonra tara
        mov di,bp
        mov si,ledger
        mov ch,1                ; CX = 256 kelime (CL = 0); fazlası boş belleğe düşer
        rep movsw
        popa
%endif
        ; root/play: CH tarafının bütün taşlarının bütün hamlelerini üretir.
root:
play:   mov si,board
sq:     mov al,[si]
        and al,0x7f             ; UNMOVED'u at
        xor al,ch               ; kendi taşımızda renk biti 0 olur
        dec ax
        cmp al,PAWN|BPAWN
        jnc nsq                 ; kendi taşımız değil (kendi taşları: 0-5 Ş F K P A V, 11 siyah piyon;
                                ; çerçeve: 0xC7 -> 0x46 ya da 0x66)
        mov bx,desc
        xlatb                   ; AL = taşın tanımı
        aam 28                  ; AH = yön sayısı (4 ya da 8), AL = listenin desc'ten uzaklığı
        add bl,al               ; BX = yön listesi
%if PLY == 1
        ; 1 derinlikte iki kişilik sürümün adımı: AH = yön sayısı, DX = imleç (DH = tahta sayfası,
        ; DL = kare); taşan adım sayfa içinde bir çerçeve karesine sarar. Değer AL'de yeter (cbw yok).
dir:    mov dx,si
step:   add dl,[bx]
        mov di,dx
%else
        mov dl,ah               ; DL = yön sayısı (AH aşağıdaki cbw ile ezilir)
dir:    mov di,si
step:   mov al,[bx]             ; sonraki kare: adım 16 bit eklenir. Tahtadan taşan adım ya
        cbw                     ; sayfadaki çerçeveye ya da tahtanın önündeki, çerçeve değeriyle
        add di,ax               ; dolu bölgeye (ledger+0x5F..0x7F) düşer: sınır kontrolü gerekmez
%endif
        mov al,[di]
        test byte [si],3        ; piyon mu? (yalnız piyonda alt iki bit 0)
        jnz pawn.np
        ; Piyon: hamle türü yön baytından (iki kişilik sürümdeki yöntem): tek sayı çapraz,
        ; +-16 tek adım, +-32 çift adım.
pawn:   test byte [bx],1
        jnz .d                  ; çapraz
        test al,al              ; ileri: hedef boş olmalı; doluysa kalan yönler de ileri, bitir
        jnz nsq
        test byte [bx],0x1f
        jnz move                ; tek adım
        test si,0x60            ; çift adım: çıkış satırının 5. ve 6. bitleri eşit mi (satır 1 ya da 6)?
        jpe move                ; (piyon kendi rengine göre yanlış satırdaysa hedef çerçeveye düşer)
.d:     test al,al              ; çapraz dolu: alma denetimi (izinsiz çift adım buraya AL = 0 ile düşer)
        jnz cap
.ep:    cmp di,[enp]            ; çapraz boş: yalnız geçerken alma olabilir
        jne next                ; (geçerken almada AL = 0: aşağıda move'a gider)
.np:    test al,al
        jz move                 ; boş kareye hamle
        ; Hedefte bir şey var: rakip taşı mı, kendi taşımız mı, çerçeve mi, rakip şahı mı?
        ; Sabitler ve taş kodları birlikte arandı (tools/search/capval.cpp). shl UNMOVED'u atar.
cap:    xor al,ch               ; rakip taşında renk biti 1 kalır, kendi taşımızda 0 olur
        shl al,1                ; rakip: Ş 42, F 44, K 46, P 48 (siyah 58), A 4A, V 4C
%if PLY == 1 && !%isdef(STDVAL)
        ; 1 derinlikte puan yalnız sıralama için: P < A < F < K < V.
        add al,0xdc             ; rakip: Ş 1E, F 20, K 22, P 24 (34), A 26, V 28; kendi ve çerçeve >= 80
        js next                 ; kendi taşı ya da çerçeve: bu yön bitti
        cmp al,0x20
        jc nsq.r                ; rakip şahı alınabiliyor: CF = 1, ZF = 0 (önceki hamle geçersiz)
        xor al,0x54             ; P 70 (siyah 60), A 72, F 74, K 76, V 7C (6. bit 1, bkz. cont)
%else
%if PLY == 1
        add al,0x44             ; (çerçeve 0xFF)
        jno next                ; taşma yalnız rakip taşında: kendi taşı ya da çerçevede bu yön bitti
        cmp al,0x87
%else
        add al,0x54             ; rakip: Ş 96, F 98, K 9A, P 9C (siyah AC), A 9E, V A0
        jno next                ; taşma yalnız rakip taşında: kendi taşı ya da çerçevede bu yön bitti
        cmp al,0x97
%endif
        jc nsq.r                ; rakip şahı alınabiliyor: CF = 1, ZF = 0 (önceki hamle geçersiz)
        ; Alınan taşın değeri, tablosuz: fark F 8D, K 8F, P 91 (A1), A 93, V 95; F, K ve V'de alt yarı
        ; bayttan borç çıkar (AF = 1), aaa onlara 6 ekler; alt yarı bayt kalır: P 1, A 3, F 3, K 5, V 11.
        sbb al,0x0b             ; (CF = 0)
        aaa                     ; AH'yi bozar; move'daki cbw düzeltir
%endif
move:
%if PLY >= 2
        cbw                     ; AH = 0 (değer küçük ve pozitif)
        ; Yaprakta BP rakibin en değerli almasıdır. Yaprak dışında BP bir adrestir (0x8000'den
        ; büyük): işaretsiz karşılaştırmada her değerden büyük, OR'da alt bitleri zaten 1; ikisi de
        ; onu değiştirmez. Sonraki sıçrama iki durumu işaretinden ayırır (CF = 0 kalır, bkz. try).
%ifdef OR2
        or bp,ax
%else
        cmp bp,ax
        jnc .k
        mov bp,ax
.k:     test bp,bp
%endif
        jns cont                ; yaprak: hamle oynanmaz
%else
        test cl,cl
        jnz cont                ; yaprak: yalnız şah alma aranır
%endif
        call try
        je step                 ; rok hazırlandı: şahın ikinci adımı (geçersizde ZF = 0)
cont:                           ; AL = alınan taşın değeri: 0 yalnız boş hedefte
%if PLY == 1 && !%isdef(STDVAL)
        ; Tek denetim: boş hedef ve kayan taş (1. bit) ise aynı yönde devam. Almada AL'nin 6. biti 1;
        ; taş baytında 6. bit hiç yok (renk 0x20, UNMOVED 0x80, siyah piyon 0x08).
        or al,[si]
        and al,0x42
        cmp al,2
        je step
%else
        test al,al
        jnz next                ; bir taş alındı: bu yön bitti
        test byte [si],2        ; kayan taş mı (fil 2, kale 3, vezir 6)? öyleyse aynı yönde devam
        jnz step
%endif
next:   inc bx                  ; sıradaki yön
%if PLY == 1
        dec ah
%else
        dec dl
%endif
        jnz dir
nsq:    inc si                  ; sıradaki kare
        jns sq
.r:     ret                     ; son hücre çerçeve: CF = 0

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
%ifdef boot
        times 510-($-$$) db 0   ; kod 510 baytı aşarsa nasm burada hata verir
        dw 0xaa55               ; açılış imzası
%endif
