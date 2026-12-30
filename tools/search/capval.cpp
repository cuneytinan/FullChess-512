// Alma testi, taş kodları ve değer formülü birlikte aranır (30.12.2026).
// Girdi: AL = [di] ^ CH (rakip taşı 0x20|tür, siyah piyonda +8, hiç oynamamış şah ve kalede +0x80;
// kendi taşı aynısı 0x20'siz; çerçeve FRONT ya da FRONT^0x20). İstenen: kendi taşı ve çerçevede 1.
// sıçrama; rakip şahında 2. sıçrama, CF = 1 ve ZF = 0 ile; öbür taşlarda AL = istenen değer.
// Aranan aile: [and M | shl 1 | aam n] ([add | xor] A) [cmp | add | sub] T, jcc, [cmp | add | sub] K, jcc,
// sonra değer formülü (AL/AH komutları, bayraklar dahil: daa, aaa, sbb, aam, aad, mul ...).
// Taş kodları serbest: 1..6'nın, tek maskeyle "piyon mu", tek bitle "kayar mı" sorulabilen ve terfi
// tablosu tek parça kalan (vezir en büyük terfi kodu, terfi kodları >= 2) bütün dizilimleri.
//
// Derleme: g++ -O3 -march=native -pthread -o capval capval.cpp
// Kullanım: capval TOPLAM SINIFLAMA FORMUL KIP [FF]
//   TOPLAM: yazılacak en uzun çözüm (bayt); SINIFLAMA: 10 ya da 12; FORMUL: değer formülünün en çok baytı
//   KIP 0: yaklaşık değerler (P 1, A ve F 2.6-3.7, K 4.2-6, V 7-11 piyon); 1: yalnız sınıflama + bütün
//   alınan taşlarda ortak 4. ya da 6. bit (cont tek karşılaştırma olur); 2: yalnız sıra P < A <= F < K < V
//   FF: çerçeve baytı 0xFF (yoksa 0xFF dışındaki negatif bütün uygun baytlar). "(cont)" yazan çözümler 1 bayt
//   eksik gösterilir: ortak bit cont'ta 1 bayt kazandırır.
// Sonuçlar:
//   capval 13 10 0 1 FF : 10 bayt, P1 kodlarıyla (R2 B3 N4 K5 Q6): iki kişilik sürümün cap'i (eskisi 12).
//   capval 13 10 3 2 FF : 12 bayt, P4 R3 B2 K1 N5 Q6: 1 derinlikli botun cap'i (12 idi, cont 10 -> 8).
//   capval 14 10 5 0    : 13 bayt, P4 R3 B2 K1 N5 Q6, değerler 1/3/3/5/11: 2+ derinlikte cap ve değer
//                         (eskisi 20). 1/3/3/5/9: P2 R5 B4 K1 N3 Q6 ile 13, P4 ile 14 bayt. 5 dakika.
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdint>
#include <vector>
#include <string>
#include <set>
#include <map>
#include <algorithm>
#include <thread>
#include <mutex>
#include <atomic>
using namespace std; typedef uint8_t u8; typedef uint16_t u16;
struct St{u8 al,ah,cf,af,zf,sf,of,pf; bool ahk;};
static inline void szp(St&s){s.zf=s.al==0;s.sf=s.al>>7;s.pf=!(__builtin_popcount(s.al)&1);}
enum{ADD,OR,ADC,SBB,AND,SUB,XOR,CMP,AAM,AAD};
static const char*ON[]={"add","or","adc","sbb","and","sub","xor","cmp","aam","aad"};
static inline bool imm(St&s,int op,int k){ int a=s.al,r,c=s.cf;
 switch(op){case ADD:c=0;case ADC:r=a+k+c;s.af=((a&15)+(k&15)+c)>15;s.of=(~(a^k)&(a^r)&0x80)!=0;s.cf=r>255;s.al=r;szp(s);return true;
 case SUB:case CMP:c=0;case SBB:{r=a-k-c;s.af=((a&15)-(k&15)-c)<0;s.of=((a^k)&(a^r)&0x80)!=0;s.cf=r<0;u8 o=s.al;s.al=r;szp(s);if(op==CMP)s.al=o;return true;}
 case AND:s.al=a&k;s.cf=s.of=s.af=0;szp(s);return true;case OR:s.al=a|k;s.cf=s.of=s.af=0;szp(s);return true;case XOR:s.al=a^k;s.cf=s.of=s.af=0;szp(s);return true;
 case AAM:if(!k)return false;s.ah=a/k;s.al=a%k;s.ahk=true;szp(s);s.cf=s.of=s.af=0;return true;
 case AAD:if(!s.ahk)return false;s.al=a+s.ah*k;s.ah=0;szp(s);s.cf=s.of=s.af=0;return true;}return false;}
static inline bool cond(const St&s,int j){bool r;switch(j>>1){case 0:r=s.of;break;case 1:r=s.cf;break;case 2:r=s.zf;break;case 3:r=s.cf|s.zf;break;case 4:r=s.sf;break;case 5:r=s.pf;break;case 6:r=s.sf!=s.of;break;default:r=s.zf||s.sf!=s.of;}return r!=(j&1);}
static const char*JN[]={"jo","jno","jc","jnc","jz","jnz","jbe","ja","js","jns","jpe","jpo","jl","jge","jle","jg"};
struct G{const char*n;int b;};
static const G GN[]={{"shl1",2},{"shr1",2},{"sar1",2},{"rol1",2},{"ror1",2},{"rcl1",2},{"rcr1",2},{"neg",2},{"not",2},{"mul al",2},{"add al,ah",2},{"sub al,ah",2},{"xor al,ah",2},{"or al,ah",2},{"inc ax",1},{"dec ax",1},{"daa",1},{"das",1},{"aaa",1},{"aas",1},{"mul ah",2},{"add al,al",2},{"adc al,al",2},{"xchg al,ah",2}};
static inline bool gop(St&s,int g){int a=s.al;switch(g){case 0:case 21:s.cf=a>>7;s.al=a<<1;szp(s);return true;case 1:s.cf=a&1;s.al=a>>1;szp(s);return true;case 2:s.cf=a&1;s.al=(int8_t)a>>1;szp(s);return true;
 case 3:s.al=a<<1|a>>7;s.cf=a>>7;return true;case 4:s.al=a>>1|a<<7;s.cf=a&1;return true;case 5:case 22:s.al=a<<1|s.cf;s.cf=a>>7;return true;case 6:s.al=a>>1|s.cf<<7;s.cf=a&1;return true;
 case 7:s.al=-a;s.cf=a!=0;s.af=(a&15)!=0;szp(s);return true;case 8:s.al=~a;return true;case 9:{int r=a*a;s.al=r;s.ah=r>>8;s.ahk=true;s.cf=r>255;return r<128;}
 case 10:if(!s.ahk)return false;return imm(s,ADD,s.ah);case 11:if(!s.ahk)return false;return imm(s,SUB,s.ah);case 12:if(!s.ahk)return false;return imm(s,XOR,s.ah);case 13:if(!s.ahk)return false;return imm(s,OR,s.ah);
 case 14:s.al=a+1;szp(s);s.af=(a&15)==15;return true;case 15:s.al=a-1;szp(s);s.af=(a&15)==0;return true;
 case 16:{int o=a,c=s.cf;if((a&15)>9||s.af){a+=6;s.af=1;}else s.af=0;if(o>0x99||c){a+=0x60;s.cf=1;}else s.cf=0;s.al=a;return true;}
 case 17:{int o=a,c=s.cf;if((a&15)>9||s.af){a-=6;s.af=1;}else s.af=0;if(o>0x99||c){a-=0x60;s.cf=1;}else s.cf=0;s.al=a;return true;}
 case 18:if((a&15)>9||s.af){s.al=(a+6)&15;s.af=s.cf=1;s.ahk=false;}else{s.al=a&15;s.af=s.cf=0;}return true;
 case 19:if((a&15)>9||s.af){s.al=(a-6)&15;s.af=s.cf=1;s.ahk=false;}else{s.al=a&15;s.af=s.cf=0;}return true;
 case 20:{if(!s.ahk)return false;int r=a*s.ah;s.al=r;s.ah=r>>8;return r<128;} case 23:{if(!s.ahk)return false;u8 t=s.al;s.al=s.ah;s.ah=t;return true;}}return false;}
// enemy idx: 0 P 1 P' 2 N 3 B 4 R 5 R' 6 Q
struct Tup{St s[7];};
#include <bitset>
double lo[4]={2.6,2.6,4.3,7.0},hi[4]={3.7,3.7,6.0,11};
static int MODE=0; static bool ORD(const Tup&t){auto v=[&](int i){return (int)t.s[i].al;};int p=max(v(0),v(1)),r=min(v(4),v(5)),R=max(v(4),v(5));return p<v(2)&&p<v(3)&&v(2)<=v(3)&&v(3)<r&&R<v(6);}
static inline bool good(const Tup&t){if(MODE==1){int a=255;for(int i=0;i<7;i++)a&=t.s[i].al;return (a&0x50)!=0;} if(MODE==2){return ORD(t);} int p=t.s[0].al,p2=t.s[1].al;if(p==0||p>18||p2==0||p2>18)return false;int q=t.s[6].al;if(q>127||q<7*max(p,p2)||q>11*min(p,p2))return false;
 for(int P:{p,p2}){for(int i=2;i<=3;i++){int v=t.s[i].al;if(v<2.6*P||v>3.7*P)return false;}for(int i=4;i<=5;i++){int v=t.s[i].al;if(v<4.2*P||v>6.0*P)return false;}}if(abs(p-p2)>p/4)return false;return true;}

#include <bitset>
#include <unordered_set>
#include <unordered_map>
typedef bitset<256> BS; static BS TK[3][256][16]; // op(cmp,add,sub ayni bayrak: cmp=sub) alinan
mutex mx; int BEST=99, TOTMAX=16;
struct Pre{string txt;int bytes;};
unordered_map<string,Pre> pool;
static inline bool sepbad(const Tup&t){if(MODE==1)return false;auto eq=[&](int a,int b){return t.s[a].al==t.s[b].al&&t.s[a].cf==t.s[b].cf&&t.s[a].af==t.s[b].af&&(!t.s[a].ahk||t.s[a].ah==t.s[b].ah);};
 return eq(0,2)||eq(0,3)||eq(0,4)||eq(0,6)||eq(1,2)||eq(1,3)||eq(1,4)||eq(1,6)||eq(4,2)||eq(4,3)||eq(5,2)||eq(5,3)||eq(4,6)||eq(5,6)||eq(2,6)||eq(3,6);}
void rep(const Tup&t,const Pre&p,const string&txt,int used){int a10=0xff;for(int i=0;i<7;i++)a10&=t.s[i].al;int c=(a10&0x50)?1:0;int tot=p.bytes+used-c;lock_guard<mutex>l(mx);if(tot<=TOTMAX){if(tot<BEST)BEST=tot;
 printf("%d %s| %s%s | P %d/%d N %d B %d R %d/%d Q %d\n",tot,c?"(cont) ":"",p.txt.c_str(),txt.c_str(),t.s[0].al,t.s[1].al,t.s[2].al,t.s[3].al,t.s[4].al,t.s[5].al,t.s[6].al);fflush(stdout);}}
string kser(const Tup&t){string k;for(int i=0;i<7;i++){const St&s=t.s[i];k+=char(s.al);k+=char(s.cf|s.af<<1|s.ahk<<2);k+=char(s.ahk?s.ah:0);}return k;}
struct It{Tup t;string txt;int used;};
void expand(const It&a,int maxb,vector<It>&out,unordered_set<string>&seen){
 for(int g=0;g<24;g++)if(a.used+GN[g].b<=maxb){Tup u=a.t;bool ok=true;for(int i=0;i<7&&ok;i++)ok=gop(u.s[i],g);if(!ok||sepbad(u))continue;if(seen.insert(kser(u)).second)out.push_back({u,a.txt+"; "+GN[g].n,a.used+GN[g].b});}
 if(a.used+2<=maxb)for(int op=0;op<10;op++){if(op==CMP||op==SUB)continue;for(int k=0;k<256;k++){Tup u=a.t;bool ok=true;for(int i=0;i<7&&ok;i++)ok=imm(u.s[i],op,k);if(!ok||sepbad(u))continue;if(!seen.insert(kser(u)).second)continue;char b[24];snprintf(b,24,"; %s %02X",ON[op],k);out.push_back({u,a.txt+b,a.used+2});}}}
void last(const It&a,const Pre&p){ if(MODE){if(good(a.t))rep(a.t,p,a.txt,a.used);return;}
 if(good(a.t))rep(a.t,p,a.txt,a.used);
 for(int g=0;g<24;g++){Tup u=a.t;bool ok=true;for(int i=0;i<7&&ok;i++)ok=gop(u.s[i],g);if(ok&&good(u))rep(u,p,a.txt+"; "+GN[g].n,a.used+GN[g].b);}
 auto tr=[&](int op,int k){St x=a.t.s[0];if(!imm(x,op,k)||x.al==0||x.al>18)return;St q=a.t.s[6];if(!imm(q,op,k)||q.al<7*x.al||q.al>127)return;Tup u=a.t;for(int i=0;i<7;i++)if(!imm(u.s[i],op,k))return;if(good(u)){char b[24];snprintf(b,24,"; %s %02X",ON[op],k);rep(u,p,a.txt+b,a.used+2);}};
 int p0=a.t.s[0].al;for(int v=1;v<=18;v++){tr(ADD,(v-p0)&255);tr(XOR,v^p0);tr(ADC,(v-p0-a.t.s[0].cf)&255);tr(SBB,(p0-a.t.s[0].cf-v)&255);}
 for(int k=1;k<=18;k++)tr(OR,k);for(int k=0;k<256;k++)tr(AND,k);for(int k=8;k<=255;k++)tr(AAM,k);if(a.t.s[0].ahk)for(int k=0;k<256;k++)tr(AAD,k);}
int main(int ac,char**av){ TOTMAX=atoi(av[1]);int cls=atoi(av[2]);if(ac>4)MODE=atoi(av[4]);int gmax=atoi(av[3]); // toplam sinir, siniflama bayti (10/12), formul baytı
 for(int o=0;o<3;o++)for(int T=0;T<256;T++)for(int v=0;v<256;v++){St s{};s.al=v;imm(s,o==0?CMP:o==1?ADD:SUB,T);for(int j=0;j<16;j++)if(cond(s,j))TK[o][T][j][v]=1;}
 vector<u8> Fs;if(ac>5&&!strcmp(av[5],"FF"))Fs.push_back(0xFF);else for(int f=0x80;f<0x100;f++)if((f&7)==7&&(f&0x5F)!=7&&f<0xF8)Fs.push_back(f);
 int perm[6]={1,2,3,4,5,6};
 do{ int P=perm[0],R=perm[1],B=perm[2],K=perm[3],N=perm[4],Q=perm[5];
  bool pt=false;for(int m=1;m<8;m++){if(P&m)continue;bool ok=true;for(int x:{R,B,K,N,Q})if(!(x&m))ok=false;if(ok)pt=true;}
  bool sl=false;for(int m=1;m<8;m<<=1)if((R&m)&&(B&m)&&(Q&m)&&!(P&m)&&!(K&m)&&!(N&m))sl=true;
  if(!pt||!sl)continue; if(Q<R||Q<B||Q<N)continue; if(R==1||B==1||N==1)continue;
  unordered_set<string>done;char an[32];snprintf(an,32,"P%dR%dB%dK%dN%dQ%d ",P,R,B,K,N,Q);fprintf(stderr,"%s",an);
  u8 en[7]={u8(0x20|P),u8(0x28|P),u8(0x20|N),u8(0x20|B),u8(0x20|R),u8(0xA0|R),u8(0x20|Q)},kg[2]={u8(0x20|K),u8(0xA0|K)};
  u8 own[9]={u8(P),u8(P|8),u8(N),u8(B),u8(R),u8(0x80|R),u8(Q),u8(K),u8(0x80|K)};
  for(int o1=0;o1<4;o1++)for(int M=0;M<256;M++){ // 0 and, 1 shl1, 2 aam, 3 yok(ilk islem add/xor)
   if(o1==0&&!(M&0x20))continue; if(o1==1&&M)break; if(o1==2&&(M<8||cls>=12))continue; if(o1==3)break;
   for(int o2=-1;o2<2;o2++)for(int A=0;A<256;A++){ if(o2==-1&&A)break; if(o2>=0&&(!A||cls<12))continue; if(o2==1&&A==0x80)continue;
    auto pre=[&](u8 v){St s{};s.al=v;if(o1==0)imm(s,AND,M);else if(o1==1)gop(s,0);else imm(s,AAM,M);if(o2==0)imm(s,ADD,A);if(o2==1)imm(s,XOR,A);return s;};
    St e[7],k[2];BS E,O;for(int i=0;i<7;i++){e[i]=pre(en[i]);E[e[i].al]=1;}for(int i=0;i<2;i++){k[i]=pre(kg[i]);if(E[k[i].al]&&o1!=2)goto nx;}
    {for(int i=0;i<2;i++)E[k[i].al]=1;for(int i=0;i<9;i++)O[pre(own[i]).al]=1;if((E&O).any())goto nx;
    if(MODE!=1&&(e[0].al==e[2].al||e[0].al==e[4].al||e[4].al==e[6].al||e[2].al==e[4].al||e[3].al==e[4].al||e[3].al==e[0].al))goto nx;
    BS f1[40];int nf=0;for(u8 f:Fs){BS b;b[pre(f).al]=1;b[pre(f^0x20).al]=1;f1[nf++]=b;}
    string ek;for(int i=0;i<7;i++)ek+=char(e[i].al);ek+=char(k[0].al);ek+=char(k[1].al);if(done.count(ek))goto nx;
    for(int ot=0;ot<(o2>=0?1:3);ot++){ bool found=false; for(int T=0;T<256&&!(found&&ot==0);T++)for(int j=0;j<16;j++){const BS&t=TK[ot][T][j];if((E&t).any()||(O&~t).any())continue;int F=-1;for(int q=0;q<nf;q++)if((f1[q]&~t).none()){F=Fs[q];break;}if(F<0)continue;found=true;
      St e1[7],k1[2];for(int i=0;i<7;i++){e1[i]=e[i];imm(e1[i],ot==0?CMP:ot==1?ADD:SUB,T);}for(int i=0;i<2;i++){k1[i]=k[i];imm(k1[i],ot==0?CMP:ot==1?ADD:SUB,T);}
      for(int ok2:{CMP,ADD,SUB})for(int Kk=0;Kk<256;Kk++){St e2[7],k2[2];for(int i=0;i<2;i++){k2[i]=k1[i];imm(k2[i],ok2,Kk);}if(!k2[0].cf||k2[0].zf||!k2[1].cf||k2[1].zf)continue;
       for(int i=0;i<7;i++){e2[i]=e1[i];imm(e2[i],ok2,Kk);}
       for(int j2=0;j2<16;j2++){if(!cond(k2[0],j2)||!cond(k2[1],j2))continue;bool g=true;for(int i=0;i<7&&g;i++)g=!cond(e2[i],j2);if(!g)continue;
        Tup t;for(int i=0;i<7;i++)t.s[i]=e2[i];int by=2+(o2>=0?2:0)+8;string sk=kser(t);auto it=pool.find(sk);if(it==pool.end()||it->second.bytes>by){char b[160];char o1s[16];if(o1==0)snprintf(o1s,16,"and %02X",M);else if(o1==1)strcpy(o1s,"shl1");else snprintf(o1s,16,"aam %02X",M);
         snprintf(b,160,"%sF%02X %s%s%02X; %s %02X %s; %s %02X %s",an,F,o1s,o2<0?"":o2?"; xor ":"; add ",o2<0?0:A,ot==0?"cmp":ot==1?"add":"sub",T,JN[j],ON[ok2],Kk,JN[j2]);pool[sk]={b,by};}}}
      if(ot==0){if(o2>=0)done.insert(ek);break;}} } }
    nx:; } } }while(next_permutation(perm,perm+6));
 vector<pair<string,Pre>>L(pool.begin(),pool.end());fprintf(stderr,"%zu durum\n",L.size());
 atomic_int nx{0};vector<thread>TT;for(int w=0;w<2;w++)TT.emplace_back([&]{for(;;){size_t i=nx++;if(i>=L.size())break;Tup t;memset(&t,0,sizeof t);for(int j=0;j<7;j++){t.s[j].al=L[i].first[3*j];int f=L[i].first[3*j+1];t.s[j].cf=f&1;t.s[j].af=f>>1&1;t.s[j].ahk=f>>2&1;t.s[j].ah=L[i].first[3*j+2];}
   const Pre&p=L[i].second;int gb=min(gmax,TOTMAX+1-p.bytes);if(gb<0)continue;It s{t,"",0};last(s,p);if(gb<=2)continue;unordered_set<string>seen;vector<It>l1,l2;expand(s,gb-2+1,l1,seen);for(auto&a:l1)last(a,p);if(gb<=4)continue;for(auto&a:l1){l2.clear();expand(a,gb-1,l2,seen);for(auto&b:l2)last(b,p);if(gb>6){} }
   if(i%500==0)fprintf(stderr,"%zu/%zu\n",i,L.size());}});
 for(auto&t:TT)t.join();fprintf(stderr,"en kisa %d\n",BEST);}
