# FullChess

**English** · [Türkçe](#türkçe)

**Chess with the full rules of movement in a single 512-byte x86 boot sector.** No operating system and no
libraries: the computer starts straight into the game. The same programs also run in DOS.

Castling with all its conditions, en passant, promotion to any piece, no move that leaves your own king in
check; the game ends at checkmate or stalemate. There are four versions:

| Version | What it is | Boot sector | DOS `.com` |
|---|---|---|---|
| **`fullchess.bin`** | the main version: two players, with all the comforts | **468 bytes** | 449 `fchess.com` |
| **`fullchess-light.bin`** | two players, the smallest | **391 bytes** | 371 `fclite.com` |
| **`fullchess-cpu.bin`** | against the computer, the small one | **411 bytes** | 388 `fcvscpu.com` |
| **`fullchess-cpu3.bin`** | against the computer, the one that thinks ahead | **461 bytes** | 440 `fcvscpu3.com` |

## Why

Most famous tiny chess programs get small by leaving rules out, and their authors say so openly. FullChess asks
a different question: **how small can chess get if no rule of movement is dropped?**

| Program | Bytes | Castling | En passant | Promotion | Refuses illegal moves |
|---|---|---|---|---|---|
| **FullChess** | **391–468** | ✓ | ✓ | any piece | ✓ |
| AttoChess | 272 | ✗ | ✗ | ✗ | ✗ |
| LeanChess | 288 | ✗ | ✗ | ✗ | ✗ |
| Toledo Atomchess | 326–392 | ✗ | ✗ | ✗ | ✗ |
| BootChess | 487 | ✗ | ✗ | queen only | ✗ |
| Super Micro Chess "full FIDE" | 583, DOS | ✓ | ✓ | any piece | ? |
| Toledo Atomchess Reloaded | 779, 2 sectors | ✓ | ✓ | queen only | ✓ |

(As documented by their authors; ? = not stated.)

**As far as we know, FullChess is the smallest x86 chess program that has the full rules of movement and fits in
one boot sector.** If you know a smaller one, please tell us.

**The code is our own, on principle.** FullChess started from the design of Óscar Toledo's Atomchess and still
keeps a few of its ideas, with credit. But when a trick is recognisably another program's, we do not use it, even
where it would save bytes. What anyone solving the same problem would arrive at does not count. The full
comparison, its sources and the list of tricks we left out are in [`docs/comparison.md`](docs/comparison.md).

## Playing

The easiest way is the browser: open [copy.sh/v86](https://copy.sh/v86/), choose `fullchess.bin` as *Floppy disk
image* and press *Start*. In QEMU: `qemu-system-i386 -fda bin/fullchess.img`. In DOS or DOSBox, run a `.com` file
from `bin/`.

Type a move as two squares and press Enter: `e2e4`. To castle, move the king: `e1g1`. To promote, add the letter of
the piece: `e7e8n` makes a knight, `r` a rook, `b` a bishop, anything else a queen. White is in capitals, Black in
small letters. Only moves typed as two squares (a1–h8) are ever played, plus the optional promotion letter; any
other input leaves the board as it is.

`fullchess.bin` is the comfortable one. You can correct a typo with Backspace, the board turns around when Black is
to move, 50 moves without a capture or pawn move are a draw, and the end is announced: `W#` White won, `B#` Black
won, `SM` stalemate, `50` the 50-move draw.

The other three keep to the bare minimum. A move is always exactly five keys: the two squares, then Enter or the
promotion letter. Backspace does not work, and at mate or stalemate the game simply stops. What to do after a typo is
in [`docs/how-to-play.md`](docs/how-to-play.md).

Against the computer you play White. `fullchess-cpu` only looks for the most valuable piece it can take right now;
`fullchess-cpu3` looks three half-moves ahead. Both count nothing but material, so do not expect a strong opponent.

No version recognises draws by repetition or insufficient material.

## Tests, tools and thanks

Every version is tested, as a boot sector and as a DOS program, with python-chess as referee: published move counts
(perft), random games, illegal attempts and every possible pair of keys. The last full run, on 31 December 2026,
had 0 failures ([`TEST_RESULTS.txt`](TEST_RESULTS.txt)). It has been played in QEMU but not yet on a real old
computer.

**Found a bug?** Please open an [issue](https://github.com/cuneytinan/FullChess-512/issues) with the version and the
moves you typed.

FullChess is assembled with NASM and tested with [python-chess](https://python-chess.readthedocs.io/),
[Unicorn](https://www.unicorn-engine.org/) and QEMU. Thanks to Óscar Toledo G. for
[Atomchess](https://nanochess.org/chess6.html) and to Olivier Poudade for
[BootChess and ChessLin](https://github.com/Alex-PaulinePoudade/Chess).

## FullChess and FideLite

FullChess was inspired by level L1 of [FideLite](https://github.com/cuneytinan/FideLite), but it is an independent
project. `fullchess-light`, `fullchess-cpu` and `fullchess-cpu3` match L1. `fullchess.bin` goes a little beyond it, so
it should be judged on its own, apart from FideLite.

## Read more

- [How to play](docs/how-to-play.md): the details of every version, typos, limitations
- [Building and changing it](docs/building.md): putting your own version together from the flags, testing it
- [How it works](docs/how-it-works.md): the techniques behind the code
- [Comparison](docs/comparison.md): the other programs, sources, the tricks we left out
- In Turkish: [taking the extras out of `fullchess`](docs/GERI-DONUS.tr.md) and the
  [development log](docs/DEVLOG.tr.md)

License: [MIT](LICENSE)

---

# Türkçe

[English](#fullchess) · **Türkçe**

**Hareket kurallarının tamamıyla satranç, 512 baytlık tek bir x86 açılış sektöründe.** İşletim sistemi yok,
kütüphane yok: bilgisayar doğrudan oyuna açılıyor. Aynı programlar DOS'ta da çalışıyor.

Bütün koşullarıyla rok, geçerken alma, istenen taşa terfi, kendi şahını tehdit altında bırakan hamleye izin yok;
oyun mat ya da patla biter. Dört sürüm var:

| Sürüm | Ne | Açılış sektörü | DOS `.com` |
|---|---|---|---|
| **`fullchess.bin`** | ana sürüm: iki kişilik, bütün kolaylıklarla | **468 bayt** | 449 `fchess.com` |
| **`fullchess-light.bin`** | iki kişilik, en küçüğü | **391 bayt** | 371 `fclite.com` |
| **`fullchess-cpu.bin`** | bilgisayara karşı, küçük olanı | **411 bayt** | 388 `fcvscpu.com` |
| **`fullchess-cpu3.bin`** | bilgisayara karşı, ileriyi düşüneni | **461 bayt** | 440 `fcvscpu3.com` |

## Neden

Ünlü küçük satranç programlarının çoğu, kuralların bir kısmını atarak küçülür; yazarları da bunu açıkça söyler.
FullChess başka bir soru soruyor: **hiçbir hareket kuralı atılmazsa satranç ne kadar küçülebilir?**

| Program | Bayt | Rok | Geçerken alma | Terfi | Yasak hamleyi reddeder |
|---|---|---|---|---|---|
| **FullChess** | **391–468** | ✓ | ✓ | istenen taş | ✓ |
| AttoChess | 272 | ✗ | ✗ | ✗ | ✗ |
| LeanChess | 288 | ✗ | ✗ | ✗ | ✗ |
| Toledo Atomchess | 326–392 | ✗ | ✗ | ✗ | ✗ |
| BootChess | 487 | ✗ | ✗ | yalnız vezir | ✗ |
| Super Micro Chess "full FIDE" | 583, DOS | ✓ | ✓ | istenen taş | ? |
| Toledo Atomchess Reloaded | 779, 2 sektör | ✓ | ✓ | yalnız vezir | ✓ |

(Yazarlarının anlattığına göre; ? = belirtilmemiş.)

**Bildiğimiz kadarıyla FullChess, hareket kurallarının tamamını içerip tek bir açılış sektörüne sığan en küçük x86
satranç programı.** Daha küçüğünü biliyorsanız lütfen haber verin.

**Kodun bize ait olması bir ilke.** FullChess, Óscar Toledo'nun Atomchess'inin tasarımından yola çıktı ve birkaç
fikrini, adını anarak hâlâ taşıyor. Ama bir hilenin başka bir programa ait olduğu belliyse, bayt kazandıracak olsa
bile kullanmıyoruz. Aynı sorunu çözen herkesin varacağı çözümler buna girmez. Karşılaştırmanın tamamı, kaynakları ve
kullanmadığımız hilelerin listesi [`docs/comparison.md`](docs/comparison.md) dosyasında (İngilizce).

## Nasıl oynanır

En kolayı tarayıcı: [copy.sh/v86](https://copy.sh/v86/) sayfasını açın, *Floppy disk image* olarak `fullchess.bin`'i
seçin, *Start*'a basın. QEMU'da: `qemu-system-i386 -fda bin/fullchess.img`. DOS'ta ya da DOSBox'ta `bin/` içindeki
`.com` dosyalarından birini çalıştırın.

Hamleyi iki kare olarak yazıp Enter'a basın: `e2e4`. Rok için şahı oynatın: `e1g1`. Terfide taşın harfini ekleyin:
`e7e8n` at, `r` kale, `b` fil, başka her şey vezir yapar. Beyaz büyük, siyah küçük harfle gösterilir. Yalnız iki kare
(a1–h8) olarak yazılan hamleler oynanır, isteğe bağlı terfi harfiyle birlikte; başka her giriş tahtayı olduğu gibi
bırakır.

`fullchess.bin` rahat olanı. Yazım hatasını Backspace ile düzeltebilirsiniz, sıra siyaha gelince tahta döner, alma ve
piyon hamlesi olmadan geçen 50 hamle beraberedir ve sonuç yazılır: `W#` beyaz kazandı, `B#` siyah kazandı, `SM` pat,
`50` 50 hamle beraberliği.

Öbür üçü en azıyla yetinir. Bir hamle her zaman tam beş tuştur: iki kare, sonra Enter ya da terfi harfi. Backspace
çalışmaz, mat ya da patta oyun olduğu yerde durur. Yanlış yazınca ne yapılacağı
[`docs/how-to-play.md`](docs/how-to-play.md) dosyasında (İngilizce).

Bilgisayara karşı siz beyazsınız. `fullchess-cpu` yalnız o anda alabileceği en değerli taşa bakar; `fullchess-cpu3` üç
yarım hamle ileriyi görür. İkisi de taş değerinden başka bir şey saymaz, güçlü bir rakip beklemeyin.

Hiçbir sürüm tekrar ya da yetersiz materyal beraberliğini tanımaz.

## Testler, araçlar ve teşekkür

Her sürüm hem açılış sektörü hem DOS programı olarak, hakem python-chess ile sınanıyor: yayımlanmış hamle sayıları
(perft), rastgele oyunlar, yasak denemeler ve mümkün olan bütün tuş çiftleri. 31 Aralık 2026'daki son tam turda hata
çıkmadı ([`TEST_RESULTS.txt`](TEST_RESULTS.txt)). QEMU'da oynandı, gerçek bir eski bilgisayarda henüz denenmedi.

**Hata mı buldunuz?** Lütfen sürümü ve yazdığınız hamleleri belirterek bir
[issue](https://github.com/cuneytinan/FullChess-512/issues) açın.

FullChess NASM ile derleniyor; [python-chess](https://python-chess.readthedocs.io/),
[Unicorn](https://www.unicorn-engine.org/) ve QEMU ile sınanıyor. [Atomchess](https://nanochess.org/chess6.html) için
Óscar Toledo G.'ye, [BootChess ve ChessLin](https://github.com/Alex-PaulinePoudade/Chess) için Olivier Poudade'ye
teşekkürler.

## FullChess ve FideLite

FullChess, [FideLite](https://github.com/cuneytinan/FideLite)'ın L1 seviyesinden esinlendi ama bağımsız bir proje.
`fullchess-light`, `fullchess-cpu` ve `fullchess-cpu3` L1'e uyuyor. `fullchess.bin` onun biraz üstüne çıkıyor; bu yüzden
FideLite'tan ayrı, kendi başına değerlendirilmeli.

## Devamı

- [Nasıl oynanır](docs/how-to-play.md): her sürümün ayrıntısı, yazım hataları, sınırlar (İngilizce)
- [Derleme ve değiştirme](docs/building.md): anahtarlarla kendi sürümünüzü kurmak, sınamak (İngilizce)
- [Nasıl çalışıyor](docs/how-it-works.md): kodun arkasındaki teknikler (İngilizce)
- [Karşılaştırma](docs/comparison.md): öbür programlar, kaynaklar, kullanmadığımız hileler (İngilizce)
- Türkçe: [`fullchess`'in eklerini çıkarma rehberi](docs/GERI-DONUS.tr.md) ve
  [geliştirme günlüğü](docs/DEVLOG.tr.md)

Lisans: [MIT](LICENSE)
