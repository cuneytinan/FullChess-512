# fullchess'i yalın hâline döndürme rehberi

**Kısası:** `build.sh`'de `fullchess` satırının sonundaki `-DLINE -DERASE -DCODES` silinir ve yeniden derlenir.
`fullchess` 510 yerine **490 bayt** olur ve öbür üç sürümle aynı durumda kalır: yanlış tuşlara karşı koruma var,
başka bir şey eklenmemiş.

## İki tür değişiklik var

30.12.2026'da, `4c0d87b` sürümünün üstüne iki ayrı şey eklendi:

1. **Yanlış girdi koruması: dört sürümde de var, hep açık.** Yalnız a1-h8 kare sayılır. Başka hiçbir tuş, Alt ile
   sayısal tuş takımından yazılan karakterler dahil, bir kare yerine geçemez.
2. **Rahat kullanım ekleri: yalnız `fullchess`'te, her biri bir anahtar.** Satır düzenleme (`-DLINE`), silinen
   harfin ekrandan da kalkması (`-DERASE`) ve bitiş kodları (`-DCODES`).

Bu rehber ikincileri çıkarmak içindir. Sonuç, dört sürümde de yalnız 1. değişiklik yapılmış hâldir:

| Sürüm | `4c0d87b` (önce) | Yalnız koruma | Bugün yayımlanan |
|---|---|---|---|
| `fullchess-light` | 434 / 425 | **443 / 432** | aynı |
| `fullchess` | 481 / 465 | **490 / 472** | 510 / 491 |
| `fullchess-cpu` | 456 / 439 | **461 / 444** | aynı |
| `fullchess-cpu3` | 502 / 487 | **508 / 491** | aynı |

(boot kodu / DOS `.com`, bayt)

## Adımlar

1. `build.sh`'de şu satırın sonundaki üç anahtarı sil:

   ```
   b fullchess  bin  fchess  fullchess.asm  -DFIFTY -DFLIP -DLINE -DERASE -DCODES     (şimdi)
   b fullchess  bin  fchess  fullchess.asm  -DFIFTY -DFLIP                            (yalın)
   ```

   Aynı işi yapan komut: `sed -i 's/ -DLINE -DERASE -DCODES$//' build.sh`

2. `bash build.sh` çalıştır. `fullchess.bin` satırında `boot 490`, `fchess.com` için `472` görünmeli.
3. `python3 tools/check.py full` çalıştır, `fullchess.bin` için de 0 hata çıkmalı. Testler hangi girişin derlendiğini
   `build.sh`'den kendileri anlar, onlarda değişecek bir şey yok.
4. `python3 tools/check.py --save-sizes` ile yeni boyutları `tools/sizes.txt`'ye yaz.
5. Belgelerde `fullchess`'i anlatan yerleri düzelt:
   - `README.md`, iki dilde de: sürüm tablosunda boyutlar 490 ve 472, karşılaştırmada `443–508`, oynanışta
     `fullchess.bin` paragrafı (Backspace yok, bitiş `#` / `=`)
   - `docs/how-to-play.md`: sürüm tablosu ve sütun açıklamaları, "In `fullchess`" bölümü, "Limitations"
   - `docs/building.md`: "Building" listesi; `docs/comparison.md`: boyut aralığı ve 3. dipnot
6. `src/fullchess.asm`'nin başındaki "Built versions" satırlarını düzelt.

Kaynakta silinecek kod yoktur: anahtar yoksa o parçalar derlenmez.

## Davranışta ne değişir

| | Bugün (510) | Yalın (490) |
|---|---|---|
| Hamle | Enter'a kadar serbest yazılır | her zaman 5 tuş: 4 koordinat + Enter |
| Yanlış yazınca | Backspace tek karakter siler | silinemez; 5'e Enter'la tamamlanır, reddedilir, yeniden yazılır |
| Terfi | `e7e8n` + Enter | `e7e8` + `n` (Enter yerine) |
| Oyun sonu | `W#` `B#` `SM` `50` | `#` (mat) ya da `=` (berabere) |
| Yanlış tuşun kare sayılması | olmaz | olmaz |

## Yalnız bir kısmını çıkarmak

Anahtarlar tek tek de çıkarılabilir. `-DERASE` yalnız `-DLINE` ile çalışır, `-DCODES` bağımsızdır.

| `-DFIFTY -DFLIP` ile birlikte | Boot | DOS | Ne kalır |
|---|---|---|---|
| `-DLINE -DERASE -DCODES` | 510 | 491 | hepsi (yayımlanan) |
| `-DLINE -DCODES` | 504 | 482 | silinen harf ekranda kalır, üstüne yazılır |
| `-DLINE -DERASE` | 500 | 477 | bitişte `#` / `=` |
| `-DLINE` | 490 | 468 | yalnız satır düzenleme |
| `-DCODES` | 506 | 486 | 5 tuşlu giriş, yeni bitiş kodları |
| (hiçbiri) | 490 | 472 | yalnız koruma |

Satır düzenleme tek başına boot'ta hiç yer tutmuyor (490 → 490; DOS'ta 4 bayt kısaltıyor): onu çıkarmak yer açmaz. En çok yeri `-DCODES` ile `-DERASE` açar.

## Kaynakta nerede

Hepsi `src/fullchess.asm`'de, `%ifdef` ile ayrılmış:

| Anahtar | Yer | İş |
|---|---|---|
| `-DLINE` | `chk`'dan sonraki `satir` bloğu | tuşları okur, Backspace, Enter |
| `-DLINE` | `try.ok`'tan sonraki `.c` döngüsü | yazıyı denenen hamleyle karşılaştırır |
| `-DLINE` | `BUF`, `pkey`; `start`'ta DOS doldurması; `try`'da terfi harfi | satır tamponu ve 5. karakter |
| `-DERASE` | `satir` içinde `mov ax,0x0820` | silinen harfin üstüne boşluk |
| `-DCODES` | `chk`'da `mov ax,'50'` ve `over` bloğu | bitiş kodları |
| `PAIR` | `disp2`, `putc2`, `main`'de satır sonu | iki karakteri birden yazar; `-DERASE` ya da `-DCODES` varsa kendiliğinden açılır |

Yanlış girdi koruması anahtarsızdır ve iki kaynağın sonundaki `key2` / `key` bölümündedir: `test ax,0xf8f8`,
`jz .ok`, `mov al,8`. a1-h8 olmayan çift 8. sütuna, yani çerçeveye düşer; hiçbir hamle oradan başlamaz, oraya gitmez.

## Korumadan da önceki hâl

`4c0d87b` depo geçmişinde duruyor:

```
git show 4c0d87b:fullchess.bin > eski-fullchess.bin          # yalnız dosyaya bakmak için (Git Bash'te)
git checkout 4c0d87b -- src build.sh tools                   # kaynağı, derlemeyi ve testleri geri almak için
```

O sürümde bazı yanlış tuşlar kare sayılıyordu (`q3` = `a2`, `er` = `e2`).
