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
;   nasm -f bin [-Dboot] -DPLY=n fullchess-cpu.asm -o x.bin     (no -Dboot: .COM)
;     -DPLY=1 : value of the piece captured
;     -DPLY=2 : captured - opponent's best capture
;     -DPLY=3 : captured - max over replies (their capture - my best capture)
;     -DPLY=4 : 4 plies, same size as 2 and 3
;     -Dboot / -Dbios : as in fullchess.asm
;   Sizes, boot code / .COM (build.sh): fullchess-cpu (-DPLY=1) 411/388, fullchess-cpu3
;     (-DPLY=3) 461/440.
;   Piece codes: at 1 ply K1 P2 N3 B4 R5 Q6, from 2 plies on K1 B2 R3 P4 N5 Q6; colour 0x20, black
;   pawn mark 0x08, frame 0xFF; a piece that has not moved yet carries a flag: king 0x10, rook and
;   pawn 0x80. The codes, the flags, the capture test and the value formula were found together by an
;   exhaustive search (tools/search).
;   Techniques, besides those of fullchess.asm: the capture test (shl/add/dec/add) has its two jumps on
;   the overflow flag and leaves the value of the captured piece in AL: in rising order at 1 ply, one
;   sub/aaa away from 1/3/3/5/11 from 2 plies on. The typed text is compared with the legal moves here
;   too. The computer's move is never stored. At 1 ply the scan is repeated with a falling threshold
;   (CL) and only captures worth exactly the threshold are tried: the first legal one is played. From
;   2 plies on the first pass finds the best score and the next one plays the first move that reaches
;   it: all scores of a node have the same parity and the best is kept one higher, so no move can equal
;   it before the main loop has taken that 1 away. Every search level has a buffer of its own, addressed
;   by BP: the copy of its position and, in front of it, its best score.
;   The comments below are in Turkish; docs/DEVLOG.tr.md has the full development record.
;   Labels try.ok, try.bot, try.oq and pkey are used by the test tools (they cost no bytes).
%ifndef PLY
%define PLY 3
%endif
%if PLY < 1 || PLY > 4
%error PLY 1, 2, 3 ya da 4 olmali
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
; Bir karedeki bayt: alt 3 bit taşın türü, 0x20 rengi (siyah), 0x10 ya da 0x80 "hiç oynamadı" işareti.
; Kodlar alma testi ve değerle birlikte arandı (cap'e bakın): ikisinde de en küçüğü şah.
KING    equ 1
%if PLY == 1
; Alma testinin sonucu kodla artar: kodlar değer sırasında (P < A < F < K < V). Kayan taşların (fil 4,
; kale 5, vezir 6) 2. biti 1, ötekilerin 0; yalnız piyonun (2) 0. ve 2. biti birlikte 0.
PAWN    equ 2
KNIGHT  equ 3
BISHOP  equ 4
ROOK    equ 5
PMASK   equ 5                   ; piyon testi: taş & PMASK = 0
%else
; Kayan taşların (fil 2, kale 3, vezir 6) 1. biti 1, ötekilerin 0; yalnız piyonun (4) alt iki biti 0.
BISHOP  equ 2
ROOK    equ 3
PAWN    equ 4
KNIGHT  equ 5
PMASK   equ 3
%endif
QUEEN   equ 6
FRONT   equ 0xff                ; çerçeve karesi; alt 3 biti 7, ekranda satır sonu
BLACK   equ 0x20
BPAWN   equ 0x08                ; siyah piyonlara ek işaret: kendi yön listelerini alsınlar diye
; Hiç oynamamış taş işaretleri: ilk hamlede silinir; şah ve kalede rok, piyonda çift adım izni.
; Şahınki ile kaleninki ayrı: rok testi böylece tek toplama oluyor (try.u'ya bakın). Piyonunki işaret
; bitini (0x80) içermeli (nsq.w).
KSTART  equ 0x10
RSTART  equ 0x80
PSTART  equ 0x80
TASBIT  equ 0xff & ~(KSTART | RSTART | PSTART)  ; işaretler atılınca kalan bitler

; --- Bellek haritası -----------------------------------------------------------------------------
; Tahta 0x7F00 sayfasında, 16 sütun genişliğinde: satır 0-7 x sütun 0-7 gerçek kareler (satır 0 = 8. yatay),
; gerisi çerçeve. Bir adım yalnız alt bayta eklenir (DL): tahtadan taşan adım bir çerçeve karesine düşer.
board   equ 0x7f00
ROW1    equ 7                   ; 1. yatayın satırı (test araçları için)
%if PLY == 1
ledger  equ board-0x80          ; tahtanın önündeki 128 bayt
enp     equ ledger+0x08         ; geçerken alma için atlanan kare (yedeklenen bölgede)
save    equ 0x8000              ; konum yedeği
BUF     equ 0xfffb              ; yazılan 5 karakter belleğin en sonunda: tampon dolunca DI = 0 olur
%else
; Her arama seviyesinin kendi tamponu var; seviyeyi BP'nin kendisi söyler: BP = tamponun adresi. rply her
; seviyede LEVEL ekler. Yaprak dışı seviyeler 0x8000'in üstünde (negatif), yaprak 0x10000'i aşıp belleğin
; başındaki boş bölgeye düşer (pozitif). İnsanın sırasında arama save'den başlar: ilk cevap katmanı
; yapraktır, yalnız yasallık denenir (hızlı). Bilgisayarın sırasında 0x2000 bayt aşağıdan başlar: tam
; derinlik. Tampon: [best: 16 bit][konumun kalanı]; geri yükleme +2'den başlar.
ledger  equ 0x7e77              ; yedeklenen bölgenin başı. İlk kelimesi, doldurmanın 00 FF sınırı: -256.
                                ; best oradan kopyalandığı için her seviyede -256'dan başlar
enp     equ ledger+0x0a
%if PLY == 4
save    equ 0xee00
LEVEL   equ 0x17f0              ; kök CE00, E5F0, FDE0, yaprak
%else
save    equ 0xe600
LEVEL   equ 0x8000/PLY & 0xe000 ; 2 derinlik 4000: kök C600, yaprak; 3 derinlik 2000: kök C600, E600, yaprak
%endif
; Yazılan 5 karakter ve hemen altından başlayan yığın, açılıştaki doldurmanın içinde: insanın ilk
; taramasında (tuştan önce) eski bir yazı kalmış olamaz.
%ifdef boot
BUF     equ save-0x2002         ; 5. karakter bilgisayarın kök tamponunun içinde: sıra ona gelince silinir,
%else                           ; bu yüzden bilgisayar hep vezire çıkar
BUF     equ 0xaffb
%endif
%endif
best    equ save                ; (test araçları için ad)
TRYSP   equ BUF-20              ; kök katmanda try'ın içinde SP (call root, call try, pusha); yığın BUF'ta başlar
pkey    equ BUF+4               ; 5. karakter: terfi harfi ya da Enter
%define TEK(x) ((0x6996 >> (((x) ^ ((x) >> 4)) & 15)) & 1)      ; x'in alt baytındaki 1'lerin sayısı tek mi

; enp taramada BP'ye göre bir bayt kısa adreslenir. 1 derinlikte BP boş: hep ledger'ı gösterir (boot'ta her
; taramadan önce kurulur: bazı BIOS'lar ekranı kaydırırken BP'yi bozar). 2+ derinlikte BP seviyenin
; tamponu: okurken onun kopyasına bakılır (hamleler arasında ledger'dakiyle aynı).
%if PLY == 1
%define ENP bp+enp-ledger
%define ENPOKU ENP
%else
%define ENP enp
%define ENPOKU bp+enp-ledger
%endif

%macro putc 0                   ; AL'deki karakteri ekrana yaz
%ifdef bios
        call display
%else
        int 0x29
%endif
%endmacro

start:
        ; Terfi tablosu açılış kodunun kendi baytlarında (bu kod yalnız bir kez çalışır). ptab'ın düşük
        ; baytı tablonun start'a uzaklığı olduğu için eşleşmeden sonra DI'nin alt baytı doğrudan taşın
        ; kodu. (DOS'ta da: start = 0x100.) Bekçi son baytın arkasında, 5. karakterle ezilir: vezir.
%if PLY == 1
        ; FC B9 [4E 42 52 xx]: 3 at, 4 fil, 5 kale, 6 vezir
ptab    equ start+2
PKOFF   equ 3
        cld                     ; dize komutları ileri yönde
        mov cx,0x424e           ; 'N', 'B'; aynı zamanda doldurma sayısı
        push dx                 ; 52 = 'R' (değeri önemsiz; yığın main'de yeniden kurulur)
%else
        ; B9 [42 52 BF 4E xx]: 2 fil, 3 kale, 4 dolgu (BF: 5. biti 1, büyük harfe çevrilmiş hiçbir tuş ona
        ; eşit olamaz), 5 at, 6 vezir
ptab    equ start+1
PKOFF   equ 4
        mov cx,0x5242           ; 'B', 'R'; aynı zamanda doldurma sayısı: 0x7E4E..0xD08F
        mov di,0x7e4e           ; 'N'; aynı zamanda doldurmanın başı
        cld                     ; dize komutları ileri yönde
%endif
%ifdef boot
        push byte 0             ; BIOS, DS/ES/SS/SP için bir şey garanti etmez: DS = ES = 0
        pop ds                  ; (SS:SP main'in başında kurulur; o ana kadar BIOS'un yığını kullanılır)
        push ds
        pop es
%if PLY == 1
        mov di,ledger
%endif
%elif PLY == 1
        mov di,cx               ; DOS: 0x424E..0x849B doldurulur (program bunun altında)
        mov bp,ledger
%endif
        ; Doldurma: adresin 3. ya da 7. biti 1 ise çerçeve (0xFF), değilse boş kare (0).
fill:   mov ax,di
        and al,0x88
        neg al                  ; AL 0 değilse CF = 1
        salc                    ; AL = CF ? 0xFF : 0
        stosb
        loop fill
        ; Taşları diz: arka sıralar initial tablosundan, piyonlar ikinci sıralara.
        mov di,board
        mov si,initial
        mov cl,8
setup:  lodsb
        mov [di+0x70],al        ; beyaz taş, 1. yatay
        or al,BLACK
        stosb                   ; siyah taş, 8. yatay
        mov byte [di+0x0f],PAWN|BLACK|BPAWN|PSTART      ; siyah piyon, 7. yatay
        mov byte [di+0x5f],PAWN|PSTART                  ; beyaz piyon, 2. yatay
        loop setup
        jmp short main          ; try'ın başı arada duruyor, onun üstünden atla

        ; try: bir hamleyi bütün etkileriyle oynar, sonra rakibin cevaplarını tarar (rply). Rakip şahı
        ; alabiliyorsa hamle geçersizdir. 1 derinlikte bilgisayarın ilk yasal hamlesi oynanır (yalnız eşik
        ; değerindeki hamleler denenir, bkz. move). 2+ derinlikte aynı tarama rakibin en iyisini de
        ; bulur: puan = aldığımız taşın değeri - rakibin en iyisi; daha iyi puan kaydedilir.
        ; Oynanan hamle tahtada kalır ve doğrudan aşağıdaki main'e düşülür.
        ; Girdi: DI = çıkış, SI = DX = varış, AL = alınan taşın değeri, yön sayacı (1 derinlik AH, 2+
        ; derinlik CL ve AH = 0), BX = yön işaretçisi, CH = oynayan taraf, 1 derinlikte CL = eşik (= AL),
        ; 2+ derinlikte BP = seviyenin tamponu. Çıkış: CF = 1 geçersiz; OF = 1 ise rok hazırlandı.
try:    pusha
        salc                    ; AL = 0: çağrıdan hemen önceki karşılaştırma CF'yi 0 yaptı
        xchg al,[di]            ; taşı al, çıkış karesini boşalt (DI artık serbest)
        and al,TASBIT           ; taş artık oynamış sayılır: işareti silinir
        test al,PMASK           ; piyon mu?
        jnz .np                 ; değil: BX yön tablosunu gösteriyor, kare değil (enp'ye zararsız)
        mov bx,si
        xor bl,0x10             ; varışın bir satır gerisi/ilerisi
        cmp si,[ENPOKU]         ; geçerken alma mı?
        jne .ne
%if PLY == 1
        mov [bx],cl             ; alınan piyonu kaldır (hedef boş, yani eşik CL = 0)
.ne:    dec ah                  ; AH 1 idiyse bu yön çift adımdı (piyon listesinin son yönü)
%else
        mov [bx],ah             ; alınan piyonu kaldır (AH = 0: move'daki cbw sıfırladı)
.ne:    dec cl                  ; CL 1 idiyse bu yön çift adımdı
%endif
        jz .pp                  ; çift adım: BX atlanan kare, enp'ye yazılır
        lea dx,[si-0x10]        ; son satır mı? beyazda 0-16, siyahta 0x70-16+32: ikisi de 0x80 ve üstü
        add dl,ch
        jns .nq
        ; Terfi: 5. karakter ptab'da aranır; bulunamazsa sondaki bekçiye (kendisine) çarpar: vezir.
        mov di,ptab
        mov al,[pkey]
        and al,0xdf             ; büyük harfe çevir
%if PLY == 1
%ifdef boot
.oq:    or al,ch                ; bilgisayarda (CH = 0x20) 5. bit 1 olur, harflerde 0: hep vezir
%endif
%endif
        mov [di+PKOFF],al
.p:     scasb
        jne .p
        xchg ax,di              ; AL = eşleşmenin bir sonrasının alt baytı
        or al,ch                ; rengi ekle
.nq:    mov bh,0                ; BX artık bir kare değil: "geçerken alma yok"
.pp:
.np:    mov [ENP],bx
        mov [si],al             ; taşı varışa koy
        call rply               ; rakip şahımızı alabiliyor mu? (CF = 1: geçersiz)
%if PLY == 1
        jc .u
.ok:    test ch,ch              ; (rply'den sonra CH = rakip)
.bot:   jz main                 ; bilgisayar: eşik değerindeki ilk yasal hamle oynanır
        mov si,sp               ; SI = pusha çerçevesi: [si] = çıkış (DI), [si+2] = varış (SI)
%else
        ; BP alt seviyenin tamponunda kaldı: [bp] = rakibin en iyisi. Hiç yasal cevabı yoksa -256: mat (ya da
        ; pat) eden hamlenin puanı her malzeme farkından büyük olur.
        mov si,sp               ; SI = pusha çerçevesi: [si] = çıkış (DI), [si+2] = varış (SI)
        mov ax,[si+14]          ; aldığımız taşın değeri (çerçevedeki AX; move'daki cbw: AH = 0)
        jc .u                   ; (mov'lar bayrak bozmaz; burada olunca .u menzilde kalıyor)
.ok:    sub ax,[bp]             ; puan (16 bit)
        mov di,[si+4]           ; kendi seviyemizin tamponu (çerçevedeki BP)
        cmp ax,[di]
        jg .rec                 ; daha iyi: kaydet (insanın sırasında olmaz), oynama
        je main                 ; en iyiye eşit: yalnız 2. geçişte olabilir (bkz. .rec), oyna
%endif
        ; Girilen hamle bu mu? Yazı kareye çevrilmez: denenen hamlenin kareleri yazıyla karşılaştırılır
        ; (fullchess.asm'deki gibi). Yazı SP'ye göre bulunur; kök dışındaki seviyelerde oraya dönüş adresleri
        ; denk gelir, onlar da hiçbir kareye eşit değil. Bilgisayarın hamlesi yazıya eşit çıkamaz: insanın
        ; hamlesiyle çıkış karesi boşaldı.
.c:     lodsw                   ; önce çıkış, sonra varış
        xor al,0x70             ; satır 0 = 8. yatay
        aam 16                  ; AH = yatay (0..7), AL = sütun (0..7)
        sub ax,[si+BUF-TRYSP-2] ; yazının aynı karesi; doğruysa -0x3141 ('1','A') ya da -0x3161 ('1','a')
        or al,0x20              ; ikisi yalnız 5. bitte ayrılır: büyük/küçük harf fark etmez
        xor ax,-0x3141          ; CF = 0 olur: eşit değilse try.u'ya "geçerli" olarak gidilir
        jnz .u
        test si,si
        jpo .c                  ; (düşük baytın eşliği: ilk turdan sonra tek, ikinciden sonra çift)
        times -((TEK(TRYSP+2) != 1) || (TEK(TRYSP+4) != 0)) db 0        ; BUF'ın adresi buna uymuyorsa nasm durur
        ; Eşleşti: hamle tahtada kalır ve main'e düşülür. CH artık rakip.
main:
%ifdef boot
        push ds                 ; SS = 0; bir sonraki komut SP'yi kurana kadar kesme gelmez
        pop ss
%endif
        mov sp,BUF              ; yığını boşalt (oynanan hamlenin çerçeveleri artık gereksiz)
        mov di,board-8          ; çizim DI ile (display DI'ye dokunmaz); tahtadan önceki bir
.l:                             ; çerçeve karesiyle (yeni satır) başlar
        ; Harf: renk ile türü ayır, türün büyük harfini al, rengi küçük harf biti olarak geri ekle.
        mov al,[di]
        and al,0x27             ; yalnız renk ve tür kalır (çerçeve = 0x27)
        aam 0x20                ; AH = renk (0/1), AL = tür (çerçevede 7)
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
%if PLY == 1
        ; Konum yedeği: DI çizimden 0x8000 = save ile çıkar. CL = 0 ya da son eşik + 1 (en çok 0x79): en az
        ; 256 bayt kopyalanır. Arkasındaki çerçeve baytları ilk yedekten (512 bayt) kalır, hiç değişmez.
%ifdef boot
        mov si,ledger
%else
        mov si,bp
%endif
.bk:    movsw
        inc cl
        jnz .bk                 ; CL = 0; CH korunur
        ; Eşik döngüsü: CL 0xFF'ten 0'a iner; her turda yalnız değeri tam CL olan hamleler denenir (move).
        ; Bilgisayar böylece en değerli almadan başlar, en sonda (0) sessiz hamleler; ilk yasal hamle
        ; oynanır. Hiç yasal hamlesi yoksa döngü sonsuza dek döner (oyun biter). İnsanda her tur girilen
        ; hamleyi arar; 0'dan sonra yeni giriş istenir.
chk:    inc cx
        loop .s                 ; CX 0 değilse atla (CX değişmez): bilgisayar ya da eşik henüz 0 değil
        mov di,sp               ; insan, tur bitti: 5 tuş, iki kare ve terfi harfi ya da Enter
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
        test di,di
        jnz .k
.s:     dec cl
%ifdef boot
        mov bp,ledger
%endif
        call root               ; dönerse hamle oynanmadı (oynanırsa try main'e düşer)
        jmp short chk
%else
        ; CL önceki taramanın yön sayacından kalan 0-2: seviyelerin hepsi o kadar kayar, zararsız.
        mov bp,save             ; insan (CH = 0): kendi kökü
        sub bp,cx               ; bilgisayar (CH = 0x20): 0x2000 aşağıdan
        call node               ; yedek (best = -256) + 1. geçiş: en iyi puanı best'e yazar
        ; Bilgisayarda her tur best'i 1 azaltıp yeniden tarar: 2. geçiş en iyi puana ulaşan ilk hamleyi oynar.
        ; Hiç yasal hamlesi yoksa döngü sonsuza dek döner (oyun biter).
chk:    test ch,ch
        jnz .b
        mov [bp],si             ; insan: best = 0x7Fxx (taramadan kalan SI), hiçbir puan ona ulaşamaz
        mov di,sp               ; 5 tuş: iki kare ve terfi harfi ya da Enter
        mov cl,5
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
        loop .k
.b:     dec word [bp]
        call root               ; dönerse hamle oynanmadı (oynanırsa try main'e düşer)
        jmp short chk

        ; Yeni en iyi. Bir seviyede bütün puanlar aynı teklikte (değerler çift, alt seviyenin sonucu hep aynı
        ; teklikte); best bir fazlası olarak yazılınca hiçbir puan ona eşit olamaz, ta ki ana döngü 1
        ; azaltana kadar.
try.rec: inc ax
        stosw
        clc                     ; geçerli ama oynanmayacak hamle
%endif
        ; try'ın devamı: konumu yedekten geri yükle, sonra rok fırsatına bak.
%if PLY == 1
try.u:  mov si,save
        mov di,bp               ; ledger
%else
try.u:  lea si,[bp+2-LEVEL]     ; kendi seviyemizin tamponu (BP bir alttakinde), best hariç
        mov di,ledger+2
%endif
        mov ch,1                ; en az 256 bayt (fazlası çerçeve, zararsız)
        rep movsb
        popa
        jc try.r                ; geçersiz hamle: rok da olamaz
        ; Rok (ayrıntılı açıklama fullchess.asm'de): hiç oynamamış şah yasal bir ilk adım attıysa, aynı
        ; yönde kaleye kadar kareler boş mu, uçta hiç oynamamış kendi kalemiz mi, şah şu an tehdit altında
        ; değil mi? Öyleyse kale şahın geçtiği kareye konur ve OF = 1 ile dönülür: üretici şahın ikinci
        ; adımını sıradan bir hamle gibi dener.
        pusha                   ; üretecin yazmaçları (AL değer, BX yön, sayaç) try.no'da geri gelir
        shr dl,1                ; CF = varış sütununun tekliği (DL = varış)
        mov al,[di]             ; oynayan taş (kendi taşımız olduğu belli)
        adc al,((ROOK|RSTART)-(KING|KSTART)-1) & 0xff   ; hiç oynamamış şah + tek sütun (şahın ilk adımı d ya da
                                ; f'ye) -> hiç oynamamış kale, rengiyle. Bütün öbür taş/sütun çiftlerinde
                                ; yürüyüşün sonunda bulunamayacak bir değer çıkar
        mov dl,[bx]             ; DL = bu yönün adımı
        mov bx,di               ; BX = şahın karesi
try.w:  add bl,dl               ; aynı yönde yürü (sayfa içinde, üreteçteki gibi sarar)
%if PLY == 1
        cmp [bx],cl             ; boş mu? (sessiz hamlede eşik CL = 0; almada ilk kare zaten dolu)
%else
        cmp [bx],ah             ; boş mu? (AH = 0: move'daki cbw sıfırladı)
%endif
        je try.w
        xor al,[bx]             ; yürüyüşün sonunda hiç oynamamış kendi kalemiz mi? (xor: OF = 0)
        jnz try.no
        xchg al,[bx]            ; kaleyi kaldır
        mov [si],al             ; şahın geçtiği kareye koy (şahın şu an tehdit altında olup olmaması değişmez)
        call rply               ; şah şu an tehdit altında mı? Değilse tarama sona varır: son inc di'den OF = 1
        jc try.u                ; altında: konumu geri yükle, geçersiz gibi dön (CF = 1, OF = 0)
try.no: popa
try.r:  ret

%ifdef bios
display:                        ; AL'yi yaz. BIOS CX, DX, SI ve DI'yi korur; BP'yi bazıları kaydırırken bozuyor,
%if PLY > 1                     ; AL de gerekiyor: 2+ derinlikte hepsi saklanır
        pusha
%endif
        mov bh,0
        mov ah,0x0e
        int 0x10
%if PLY > 1
        popa
%endif
        ret
%endif

%if PLY == 1
chars:  db '.KPNBRQ'            ; türden harf; [7] bir sonraki bayttır: rply'nin ilk baytı 0x80,
%else
chars:  db '.KBRPNQ'
%endif                          ; çerçevede +0x20 ile işaret biti 1 kalır (bkz. main)

        ; rply: bir alt katman (rakip). Tarafı çevirir ve tarar.
rply:   xor ch,BLACK
%if PLY == 1
        inc cx                  ; CL = eşik + 1: tek sayı; bütün değerler çift, yani bu katmanda hiçbir hamle
                                ; denenmez, yalnız şah alma aranır
%else
        add bp,LEVEL            ; sonraki seviyenin tamponu; dönüşte de orada kalır (try [bp]'yi okur)
node:   pusha                   ; konumu BP tamponuna yedekle (best = -256), sonra tara
        mov di,bp
        mov si,ledger
        mov ch,1                ; CX = 256-264 kelime; fazlası boş belleğe düşer
        rep movsw
        popa
%endif
        ; root/play: CH tarafının bütün taşlarının bütün hamlelerini üretir.
root:
play:   mov di,board
sq:     mov al,[di]
        and al,TASBIT           ; oynamadı işaretini at
        xor al,ch               ; kendi taşımızda renk biti 0 olur
        dec ax
        cmp al,PAWN|BPAWN
        jnc nsq                 ; kendi taşımız değil (kendi taşları: kod - 1; çerçeve hep daha büyük)
        mov bx,desc
        xlatb                   ; AL = taşın tanımı
        aam 28                  ; AH = yön sayısı (4 ya da 8), AL = listenin desc'ten uzaklığı
        add bl,al               ; BX = yön listesi
%if PLY > 1
        mov cl,ah               ; CL = yön sayısı (AH'yi aşağıdaki aaa ve cbw bozar)
%endif
dir:    mov dx,di               ; DX = imleç: DH = tahta sayfası, DL = kare
step:   add dl,[bx]             ; sonraki kare (sayfa içinde sarar: taşan adım çerçeveye düşer)
        mov si,dx
        mov al,[si]
        test byte [di],PMASK    ; piyon mu?
        jnz pawn.np
pawn:   test byte [bx],0x1f     ; piyon: +-16 tek adım (eşlik tek), +-32 çift adım (sonuç 0), öbürleri çapraz
        jpo nsq.s
        jz nsq.w
        cmp si,[ENPOKU]         ; çapraz: geçerken alma karesiyse hedef boştur (AL = 0), aşağıda move'a gider;
        jne cap                 ; değilse yalnız rakip taşı alınabilir (boş kareyi cap geri çevirir)
.np:    test al,al
        jz move                 ; boş kareye hamle
        ; Hedefte bir şey var: rakip taşı mı, kendi taşımız mı, çerçeve mi, rakip şahı mı?
        ; Sabitler, taş kodları ve oynamadı işaretleri birlikte arandı (tools/search).
cap:    xor al,ch               ; rakip taşında renk biti 1 kalır, kendi taşımızda 0 olur
        shl al,1                ; rakip: kod 1-6 -> 42, 44 .. 4C (işaretli şah 62, siyah piyon +10); boş 0 ya da 40
        add al,0x3e             ; taşma yalnız rakip taşında
        jno next                ; kendi taşı, çerçeve ya da boş kare: bu yön bitti
        dec ax                  ; rakip: şah 7F (9F), ötekiler 81, 83 .. 89 (siyah piyon +10)
        add al,0xe7
        jno nsq.r               ; rakip şahı alınabiliyor: CF = 1, ZF = 0, OF = 0 (önceki hamle geçersiz)
%if PLY == 1
        ; Alınan taş: P 68 (siyah 78), A 6A, F 6C, K 6E, V 70: hepsi çift, değer sırasında.
move:   cmp al,cl               ; değeri tam eşik kadar olan hamleler denenir (sessiz hamle: 0)
        jne cont
        call try
        jo step                 ; rok hazırlandı: şahın ikinci adımı (öbür bütün dönüşlerde OF = 0)
        ; Tek denetim: boş hedef ve kayan taş (2. bit) ise aynı yönde devam. Almada AL'nin 3. ya da 4. biti
        ; de 1; kayan taşlarda bu bitler hiç yok.
cont:   or al,[di]
        and al,0x1c
        sub al,4                ; (cmp değil sub: devam edilmiyorsa AL sıfır kalmasın, bkz. nsq.w)
        je step
%else
        ; Alınan taşın değeri, tablosuz: F 68, K 6A, P 6C (7C), A 6E, V 70; F, K ve V'de alt yarı bayttan borç
        ; çıkar (AF = 1), aaa onlara 6 ekler; alt yarı bayt kalır: P 1, A 3, F 3, K 5, V 11.
        sub al,0x0b
        aaa                     ; AH'yi bozar; cbw düzeltir
move:   cbw                     ; AH = 0 (değer küçük ve pozitif)
        add ax,ax               ; değerler çift olsun (bkz. try.rec); CF = 0 (bkz. try)
        test bp,bp
        js .t                   ; yaprak değil: hamleyi dene
        cmp ax,[bp]             ; yaprak: hamle oynanmaz, en değerli alma aranır
        jle cont
        mov [bp],ax
        jg cont                 ; (hep; mov bayrak bozmaz)
.t:     call try
        jo step                 ; rok hazırlandı: şahın ikinci adımı (öbür bütün dönüşlerde OF = 0)
        ; Boş hedef ve kayan taş (1. bit) ise aynı yönde devam. dec: boş hedefte FF, almada 1, 5, 9, 21:
        ; 1. bitleri 0. (Yönler bitince AL sıfır kalmamalı, bkz. nsq.w: işaret biti olan kalede 0. bit 1 kalır.)
cont:   dec ax
        and al,[di]
        test al,2
        jnz step
%endif
next:   inc bx                  ; sıradaki yön
%if PLY == 1
        dec ah
        jnz dir
        ; Yönler bitince buraya düşülür: AL sıfır olmadığı için aşağıdaki iki test etkisizdir.
nsq.w:  cmp [di],ah             ; çift adım: piyon hiç oynamamış mı (işaret biti)? (AH = 0 ya da 1)
%else
        dec cl
        jnz dir
nsq.w:  cmp [di],cl
%endif
        jns nsq
nsq.s:  test al,al              ; ileri adım: hedef boşsa hamle; doluysa kalan yönler de ileri, bitir
        jz move
nsq:    inc di                  ; sıradaki kare
        jns sq
.r:     ret                     ; tarama bitti: CF = 0, OF = 1 (0x7FFF'ten 0x8000'e)

initial:                        ; arka sıra (kurulumdan sonra okunmaz)
        db ROOK|RSTART,KNIGHT,BISHOP,QUEEN,KING|KSTART,BISHOP,KNIGHT,ROOK|RSTART
%ifndef boot
        times ((((($-$$)&255)+31)>>8))*((256-(($-$$)&255))&255) db 0 ; DOS: desc..disp (31-32 bayt) tek sayfada
%endif
        ; Taş tanımı: 28 * yön sayısı + yön listesinin desc'ten uzaklığı (< 28); sq'da aam 28 ikisini
        ; tek komutta ayırır. Taşın kodu k ise tanımı k. bayt; aradaki boşluklara yön listeleri kondu.
%if PLY == 1
desc:   db 28*8+rookd-desc      ; 1: şah
        db 28*4+pawnw-desc      ; 2: beyaz piyon
        db 28*8+disp-desc       ; 3: at
        db 28*4+bishd-desc      ; 4: fil
        db 28*4+rookd-desc      ; 5: kale
pawnw:  db -17,-15,-16,-32      ; piyon yönleri: iki çapraz, tek adım, çift adım (bu sırayla). İlki (EF) aynı
                                ; zamanda 6. tanım: vezir = 28*8+rookd-desc
        db 28*4+pawnb-desc      ; 10: siyah piyon (PAWN|BPAWN)
pawnb:  db 15,17,16,32
        db 0                    ; (boş: rookd 15'te olmalı)
rookd:  db 1,-1,16,-16          ; şah ve vezir: rookd + bishd, 8 yön art arda
bishd:  db 15,17,-15,-17
        times -((28*8+rookd-desc != 0xef) || (pawnw-desc != QUEEN-1)) db 0
%else
desc:   db 28*8+rookd-desc      ; 1: şah
        db 28*4+bishd-desc      ; 2: fil
        db 28*4+rookd-desc      ; 3: kale
        db 28*4+pawnw-desc      ; 4: beyaz piyon
        db 28*8+disp-desc       ; 5: at
        db 28*8+rookd-desc      ; 6: vezir
pawnw:  db -15,-17,-16,-32      ; piyon yönleri: iki çapraz, tek adım, çift adım (bu sırayla)
        db 0                    ; 11: bu kod tahtada yok
        db 28*4+pawnb-desc      ; 12: siyah piyon (PAWN|BPAWN)
rookd:  db 1,-1,16,-16          ; şah ve vezir: rookd + bishd, 8 yön art arda
bishd:  db 15,17,-15,-17
pawnb:  db 15,17,16,32
%endif
disp:   db -33,-31,-18,-14,14,18,31,33
        times -((((desc)-start)^((disp+7)-start))>>8) db 0 ; desc..disp aynı sayfada olmalı

%ifdef boot
        times 510-($-$$) db 0   ; kod 510 baytı aşarsa nasm burada hata verir
        dw 0xaa55               ; açılış imzası
%endif
