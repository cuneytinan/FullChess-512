#!/usr/bin/env python3
"""Tanım tablosu ile yön listelerinin en kısa yerleşimi (desc, bkz. src/*.asm).

Taşın kodu k ise tanımı desc'in k. baytıdır: 28 * yön sayısı + yön listesinin desc'ten uzaklığı (< 28).
Aradaki boşluklara yön listeleri konur; bir tanım baytı, değeri tutuyorsa bir listenin elemanı da olabilir
(28*8 + 15..18 = -17..-14). Listeler birbirinin baytını paylaşmaz: o hile ChessLin'in, bilerek kullanılmıyor.

  kullanım: tablo.py P A F K V S P2 iki|bot
    P A F K V S  taşların kodları (piyon, at, fil, kale, vezir, şah), P2: işaretli piyonun kodu
    iki          iki kişilik: listelerin iç sırası serbest (piyonunki dışında)
    bot          bilgisayara karşı: iç sıralar sabit, çünkü eşit değerli hamlelerden hangisinin oynanacağını
                 onlar belirliyor (yalnız beyaz piyonun iki çaprazı yer değiştirebilir)
  kullanılanlar: 2 3 1 4 5 6 0x12 iki -> 30 ; 2 3 4 5 6 1 0x0a bot -> 31 ; 4 5 2 3 6 1 0x0c bot -> 32"""
import sys

ROOK, BISHOP = [1, -1, 16, -16], [15, 17, -15, -17]
KNIGHT = [-33, -31, -18, -14, 14, 18, 31, 33]
UP, DOWN = [15, 17, 16, 32], [-15, -17, -16, -32]


def apart(x, lx, others):
    return all(x + lx <= o or o + lo <= x for o, lo in others)


def solve(P, N, B, R, Q, K, P2, free):
    """(bayt sayısı, listelerin yerleri) ya da None."""
    ids = {P - 1: 'P', N - 1: 'N', B - 1: 'B', R - 1: 'R', Q - 1: 'Q', K - 1: 'K', P2 - 1: 'M'}
    if len(ids) < 7: return None
    best = None

    def fixed(at, lst, val):                    # sırası sabit liste: çakışan her tanım o elemana eşit mi?
        return all(val.get(ids[at + i]) == v & 255 for i, v in enumerate(lst) if at + i in ids)

    def anyorder(at, lst, val):                 # sırası serbest liste: çakışanlar listede ve birbirinden farklı mı?
        used = [val.get(ids[at + i]) for i in range(len(lst)) if at + i in ids]
        return all(u in {v & 255 for v in lst} for u in used) and len(set(used)) == len(used)

    def pawn(at, lst, val, swap):               # piyon: iki çapraz, tek adım, çift adım
        return fixed(at, lst, val) or swap and fixed(at, [lst[1], lst[0], *lst[2:]], val)

    for r in range(28):                         # rookd ve bishd art arda (şah ve vezir 8'lik listeyi kullanır)
        for ro, bo in ((r, r + 4), (r + 4, r)) if free else ((r, r + 4),):
            if max(ro, bo) > 27: continue
            val = {'Q': 224 + r, 'K': 224 + r, 'R': 112 + ro, 'B': 112 + bo}
            four = anyorder if free else fixed
            if not (four(ro, ROOK, val) and four(bo, BISHOP, val)): continue
            for n in range(28):
                if not apart(n, 8, [(r, 8)]): continue
                val['N'] = 224 + n
                if not (four(n, KNIGHT, val) and four(ro, ROOK, val) and four(bo, BISHOP, val)): continue
                for u in range(28):
                    if not apart(u, 4, [(r, 8), (n, 8)]) or not pawn(u, UP, val, free): continue
                    for d in range(28):
                        if not apart(d, 4, [(r, 8), (n, 8), (u, 4)]) or not pawn(d, DOWN, val, True): continue
                        end = max(r + 8, n + 8, u + 4, d + 4, max(ids) + 1)
                        if best is None or end < best[0]:
                            best = end, {'rookd': ro, 'bishd': bo, 'disp': n, '+15 +17 +16 +32': u, '-15 -17 -16 -32': d}
    return best


if __name__ == '__main__':
    if len(sys.argv) != 9: sys.exit(__doc__)
    s = solve(*(int(a, 0) for a in sys.argv[1:8]), sys.argv[8] == 'iki')
    print('yerleşim yok' if s is None else f'{s[0]} bayt: ' + ', '.join(f'{k} {v}' for k, v in s[1].items()))
