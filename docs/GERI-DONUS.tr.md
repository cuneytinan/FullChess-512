# fullchess'i yalın hâline döndürme rehberi

**Kısası:** `build.sh`'de `fullchess` satırının sonundaki `-DLINE -DERASE -DCODES` silinir ve yeniden derlenir.
`fullchess` 418 yerine **402 bayt** olur ve öbür üç sürümle aynı durumda kalır: yanlış tuşlara karşı koruma var,
başka bir şey eklenmemiş.

## İki tür değişiklik var

30.12.2026'da, `4c0d87b` sürümünün üstüne iki ayrı şey eklendi:

1. **Yanlış girdi koruması: dört sürümde de var, hep açık.** Yalnız a1-h8 kare sayılır. Başka hiçbir tuş, Alt ile
   sayısal tuş takımından yazılan karakterler dahil, bir kare yerine geçemez.
2. **Rahat kullanım ekleri: yalnız `fullchess`'te, her biri bir anahtar.** Satır düzenleme (`-DLINE`), silinen
   harfin ekrandan da kalkması (`-DERASE`) ve bitiş kodları (`-DCODES`).

Bu rehber ikincileri çıkarmak içindir. Sonuç, dört sürümde de yalnız 1. değişiklik yapılmış hâldir:

| Sürüm | `4c0d87b` (önce) | Yalın | Bugün yayımlanan |
|---|---|---|---|
| `fullchess-light` | 434 / 425 | **346 / 330** | aynı |
| `fullchess` | 481 / 465 | **402 / 380** | 418 / 398 |
| `fullchess-cpu` | 456 / 439 | **364 / 343** | aynı |
| `fullchess-cpu3` | 502 / 487 | **408 / 395** | aynı |

(boot kodu / DOS `.com`, bayt; sonraki üç kısaltma turuyla birlikte, onlar hiçbir özelliği değiştirmedi)

## Adımlar

1. `build.sh`'de şu satırın sonundaki üç anahtarı sil:

   ```
   b fullchess  bin  fchess  fullchess.asm  -DFIFTY -DFLIP -DLINE -DERASE -DCODES     (şimdi)
   b fullchess  bin  fchess  fullchess.asm  -DFIFTY -DFLIP                            (yalın)
   ```

   Aynı işi yapan komut: `sed -i 's/ -DLINE -DERASE -DCODES$//' build.sh`

2. `bash build.sh` çalıştır. `fullchess.bin` satırında `boot 402`, `fchess.com` için `380` görünmeli.
3. `python3 tools/check.py full` çalıştır, `fullchess.bin` için de 0 hata çıkmalı. Testler hangi girişin derlendiğini
   `build.sh`'den kendileri anlar, onlarda değişecek bir şey yok.
4. `python3 tools/check.py --save-sizes` ile yeni boyutları `tools/sizes.txt`'ye yaz.
5. Belgelerde `fullchess`'i anlatan yerleri düzelt:
   - `README.md`, iki dilde de: sürüm tablosunda boyutlar 402 ve 380, karşılaştırmada `346–418` yerine `346–408`, oynanışta
     `fullchess.bin` paragrafı (Backspace yok, bitiş `#` / `=`)
   - `docs/how-to-play.md`: sürüm tablosu ve sütun açıklamaları, "In `fullchess`" bölümü, "Limitations"
   - `docs/building.md`: "Building" listesi; `docs/comparison.md`: boyut aralığı ve 3. dipnot
6. `src/fullchess.asm`'nin başındaki "Built versions" satırlarını düzelt.

Kaynakta silinecek kod yoktur: anahtar yoksa o parçalar derlenmez.

## Davranışta ne değişir

| | Bugün (418) | Yalın (402) |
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
| `-DLINE -DERASE -DCODES` | 418 | 398 | hepsi (yayımlanan) |
| `-DLINE -DCODES` | 418 | 400 | silinen harf ekranda kalır, üstüne yazılır |
| `-DLINE -DERASE` | 417 | 397 | bitişte `#` / `=` |
| `-DLINE` | 410 | 389 | yalnız satır düzenleme |
| `-DCODES` | 410 | 391 | 5 tuşlu giriş, yeni bitiş kodları |
| (hiçbiri) | 402 | 380 | yalnız koruma |

Satır düzenleme tek başına 8 bayt tutuyor (402 → 410). Yayımlanan küme kendine özel bir yerleşimle derleniyor; bu yüzden
`-DERASE` ya da `-DCODES` tek başına çıkarılınca program neredeyse hiç küçülmez.

## Kaynakta nerede

Hepsi `src/fullchess.asm`'de, `%ifdef` ile ayrılmış:

| Anahtar | Yer | İş |
|---|---|---|
| `-DLINE` | `girdi` makrosundaki `satir` bloğu | tuşları okur, Backspace, Enter |
| `-DERASE` | `satir` içinde `mov ax,0x0820` | silinen harfin üstüne boşluk |
| `-DCODES` | `over` bloğu ve `over.v`'de `mov ax,'50'` | bitiş kodları |
| `PAIR` | `disp2`, `putc2`, `main`'de satır sonu | iki karakteri birden yazar; `-DERASE` ya da `-DCODES` varsa kendiliğinden açılır |

Yanlış girdi koruması anahtarsızdır ve ayrı bir denetim değildir: dört sürümde de yazı kareye çevrilmez, `try.ok`'tan
sonraki `.c` döngüsünde her yasal hamleyle karşılaştırılır. Bir hamlenin kendi yazılışından başka hiçbir şey ona eşit
çıkamaz.

## Korumadan da önceki hâl

`4c0d87b` depo geçmişinde duruyor:

```
git show 4c0d87b:fullchess.bin > eski-fullchess.bin          # yalnız dosyaya bakmak için (Git Bash'te)
git checkout 4c0d87b -- src build.sh tools                   # kaynağı, derlemeyi ve testleri geri almak için
```

O sürümde bazı yanlış tuşlar kare sayılıyordu (`q3` = `a2`, `er` = `e2`).
