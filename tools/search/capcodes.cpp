// Alma testi (cap), taş kodları ve "hiç oynamadı" işaretleri birlikte aranır. Bir dizilim ancak piyon, kayma, rok
// ve terfi testleri de onunla çalışıyorsa denenir; test S1; jcc next; S2; jcc nsq.r biçiminde. next: kendi taşı,
// çerçeve, boş kare; nsq.r: rakip şahı (CF = 1, ZF = 0). capflagscpu.cpp'den farkı: her komutun belgelenmiş bayrakları
// tutulur, tanımsız bir bayrağa (kaydırmadan sonra AF, das'tan sonra OF gibi) dayanan çözüm sayılmaz.
//   mod 1: 1 derinlik. Değerler çift ve sırası P < A < F < K < V (eşik döngüsü, bkz. fullchess-cpu.asm'de move)
//   mod 3: 2+ derinlik. Değerler k * (1 3 3 5 11)
//   mod 0: iki kişilik, çerçeve 0xFF iken (bugünkü iki kişilik test aramadan değil, elle)
// Baştaki sayı: test + terfi tablosu + sürdürme testi (+ değer) baytları. Tanım tablosunun boyu dizilime göre değişir,
// onu tablo.py verir; ikisinin toplamı en küçük olan seçilir. Kullanılan sonuçlar:
//   mod 1: P2 N3 B4 R5 Q6 K1 mk08 fk10 fr80 fp80 | shl; add 3E; jno next; dec; add E7; jno .r
//   mod 3: P4 N5 B2 R3 Q6 K1 mk08 fk10 fr80 fp80 | aynısı, sonra sub 0B; aaa
//   g++ -O2 -o /tmp/capcodes capcodes.cpp
//   /tmp/capcodes 11 1 0 0 1 | sort -n ; /tmp/capcodes 11 3 0 0 1 | sort -n
//   (en uzun test, mod, 1: şahta OF = 0 da istenir, parça no, parça sayısı; süre 0,5 ve 4 dakika)
#include <cstdio>
#include <cstdint>
#include <vector>
#include <string>
#include <algorithm>
#include <cstdlib>
#include <cstring>
#include <map>
using namespace std; typedef uint8_t u8;
struct S{u8 a; bool c,z,s,o,p,af; bool od,ad; bool cd;}; // od: OF tanimli, ad: AF tanimli, cd: CF tanimli
static bool par(u8 x){return !(__builtin_popcount(x)&1);}
static void szp(S&s){s.z=s.a==0;s.s=s.a>>7;s.p=par(s.a);}
enum{ADD,SUB,XOR,AND,OR,CMP,SHL,SHR,ROL,ROR,NEG,NOT,INC,DEC,DAS,DAA,AAA,AAS,SALC,NOPS};
static const char*nm[]={"add","sub","xor","and","or","cmp","shl","shr","rol","ror","neg","not","inc","dec","das","daa","aaa","aas","salc"};
static int len(int op){return op<=NOT?2:1;}
static bool ap(S&s,int op,u8 i){ // false: tanimsiz bayraga bagli
  u8 a=s.a; int r;
  switch(op){
  case ADD:r=a+i;s.a=r;s.c=r>>8;s.o=((a^r)&(i^r)&0x80)!=0;s.af=((a&15)+(i&15))>15;s.od=s.ad=s.cd=1;szp(s);break;
  case SUB:case CMP:r=a-i;s.c=a<i;{u8 q=r;s.o=((a^i)&(a^q)&0x80)!=0;s.af=(a&15)<(i&15);s.od=s.ad=s.cd=1;u8 k=a;s.a=q;szp(s);if(op==CMP)s.a=k;}break;
  case XOR:s.a=a^i;s.c=s.o=0;s.od=s.cd=1;s.ad=0;szp(s);break;
  case AND:s.a=a&i;s.c=s.o=0;s.od=s.cd=1;s.ad=0;szp(s);break;
  case OR:s.a=a|i;s.c=s.o=0;s.od=s.cd=1;s.ad=0;szp(s);break;
  case SHL:s.c=a>>7;s.a=a<<1;s.o=(s.a>>7)!=s.c;s.od=s.cd=1;s.ad=0;szp(s);break;
  case SHR:s.c=a&1;s.a=a>>1;s.o=a>>7;s.od=s.cd=1;s.ad=0;szp(s);break;
  case ROL:s.c=a>>7;s.a=a<<1|a>>7;s.o=(s.a>>7)!=s.c;s.od=1;s.cd=1;break;
  case ROR:s.c=a&1;s.a=a>>1|a<<7;s.o=((s.a>>7)^(s.a>>6))&1;s.od=1;s.cd=1;break;
  case NEG:s.c=a!=0;s.a=-a;s.o=a==0x80;s.af=(a&15)!=0;s.od=s.ad=s.cd=1;szp(s);break;
  case NOT:s.a=~a;break;
  case INC:s.a=a+1;s.z=0;s.s=0;s.od=0;s.ad=0;/* inc ax: 16 bit bayraklar */ s.p=par(s.a);break;
  case DEC:s.a=a-1;s.z=0;s.s=0;s.od=0;s.ad=0;s.p=par(s.a);break;
  case DAS:{if(!s.ad||!s.cd)return false;u8 o=a;bool oc=s.c;bool c=0;if((a&15)>9||s.af){a-=6;c=oc||o<6;s.af=1;}else s.af=0;if(o>0x99||oc){a-=0x60;c=1;}s.a=a;s.c=c;s.od=0;szp(s);}break;
  case DAA:{if(!s.ad||!s.cd)return false;u8 o=a;bool oc=s.c;bool c=0;if((a&15)>9||s.af){a+=6;c=oc||o>0xf9;s.af=1;}else s.af=0;if(o>0x99||oc){a+=0x60;c=1;}s.a=a;s.c=c;s.od=0;szp(s);}break;
  case AAA:{if(!s.ad)return false;if((a&15)>9||s.af){a+=6;s.af=s.c=1;}else s.af=s.c=0;s.a=a&15;s.cd=1;s.od=0;s.z=0;s.s=0;}break;
  case AAS:{if(!s.ad)return false;if((a&15)>9||s.af){a-=6;s.af=s.c=1;}else s.af=s.c=0;s.a=a&15;s.cd=1;s.od=0;s.z=0;s.s=0;}break;
  case SALC:if(!s.cd)return false;s.a=s.c?0xff:0;break;
  } return true;}
// kosullar: 0 o 1 no 2 c 3 nc 4 z 5 nz 6 be 7 a 8 s 9 ns 10 pe 11 po 12 l 13 ge 14 le 15 g
static const char*jn[]={"jo","jno","jc","jnc","jz","jnz","jbe","ja","js","jns","jpe","jpo","jl","jge","jle","jg"};
static int J(const S&s,int j){ // -1 tanimsiz
  int r; switch(j>>1){case 0:if(!s.od)return -1;r=s.o;break;case 1:if(!s.cd)return -1;r=s.c;break;case 2:r=s.z;break;case 3:if(!s.cd)return -1;r=s.c||s.z;break;case 4:r=s.s;break;case 5:r=s.p;break;
  case 6:if(!s.od)return -1;r=s.s!=s.o;break;default:if(!s.od)return -1;r=s.z||s.s!=s.o;} return r^(j&1);}
struct Cfg{int c[6];int ek,mk;int fk,fr,fp;}; // P N B R Q K
struct Ins{int op;u8 i;};
static vector<Ins> all1;
int main(int ac,char**av){
  int maxlen=atoi(av[1]); int mode=atoi(av[2]); int needOF=atoi(av[3]); int part=atoi(av[4]),parts=atoi(av[5]);
  // mode 0: iki kisilik
  for(int op=ADD;op<=CMP;op++)for(int i=0;i<256;i++)all1.push_back({op,(u8)i});
  vector<Ins> un; for(int op=SHL;op<NOPS;op++)un.push_back({op,0});
  vector<vector<Ins>> S1; for(auto&a:all1)S1.push_back({a}); 
  for(auto&u:un)if(u.op!=SALC&&u.op<INC)for(auto&a:all1)S1.push_back({u,a});
  vector<vector<Ins>> S2; for(auto&u:un)S2.push_back({u}); for(auto&a:all1)S2.push_back({a}); S2.push_back({});
  for(auto&u:un)for(auto&v:un)S2.push_back({u,v});
  for(auto&u:un)if(len(u.op)==1)for(auto&a:all1){S2.push_back({u,a});S2.push_back({a,u});}
  auto L=[&](const vector<Ins>&v){int l=0;for(auto&x:v)l+=len(x.op);return l;};
  int bits[]={0x80,0x40,0x10,0x08}; long ncfg=0; int idx=0;
  int p[6]={1,2,3,4,5,6};
  do{
    int P=p[0],N=p[1],B=p[2],R=p[3],Q=p[4],K=p[5];
    // terfi tablosu
    int cost=99;
    auto ok=[&](int a,int b,int c,int q){int x[3]={N,B,R},y[3]={a,b,c};sort(x,x+3);sort(y,y+3);return Q==q&&x[0]==y[0]&&x[1]==y[1]&&x[2]==y[2];};
    if(ok(2,3,5,6))cost=7; else if(ok(2,3,4,6)||ok(2,3,4,5)||ok(1,3,4,5)||ok(1,3,4,6)||ok(1,4,5,6)||ok(2,4,5,6)||ok(3,4,5,6))cost=8;
    if(cost==99)continue;
    for(int ek:{0,8,0x10,0x18})for(int mk:{8,0x10,0x18}){
      int perm=7|0x20|ek|mk;
      vector<int> fs; for(int m=1;m<16;m++){int f=0;for(int b=0;b<4;b++)if(m>>b&1)f|=bits[b];if(f&perm)continue;if(__builtin_popcount(f)>2)continue;fs.push_back(f);}
      for(int fk:fs)for(int fr:fs)for(int fp:fs){ if(!(fp&0x80))continue;
        if((idx++)%parts!=part)continue;
        // degerler
        int bas[7]={P,P|mk,N,B,R,Q,K|ek}; int typ[7]={0,0,1,2,3,4,5}; int flg[7]={fp,fp,0,0,fr,0,fk};
        vector<pair<int,int>> own; for(int i=0;i<7;i++){own.push_back({bas[i],typ[i]});if(flg[i])own.push_back({bas[i]|flg[i],typ[i]});}
        int tas=0xff&~(fk|fr|fp);
        // kendi testi
        int X=0;for(int i=0;i<7;i++)X=max(X,bas[i]); bool g=true;
        for(int ch:{0,0x20}){int v=(((0xff&tas)^ch)-1)&0xff;if(v<X)g=false;} if(!g)continue;
        // piyon maskesi
        int po=0;for(auto&o:own)if(o.second==0)po|=o.first; int m1=0xff&~(po|0x20); bool pm=true;
        for(auto&o:own)if(o.second&&!(o.first&m1&tas))pm=false; if(!pm)continue;
        // kayma maskesi
        int so=0x20;for(auto&o:own)if(o.second>=2&&o.second<=4)so|=o.first; int M=0xff&~so; bool sm=true;
        for(auto&o:own)if(o.second<=1||o.second==5)if(!(o.first&M))sm=false;
        // eslikli kayma: alt 3 bit
        int M2=7; bool sp=true; for(auto&o:own){bool sl=o.second>=2&&o.second<=4; if(par(o.first&7)!=sl)sp=false;}
        int cM=-1,cV=-1; if(mode==1&&!sm){ // cmp bicimi
          for(int m=1;m<256&&cM<0;m++){ int V=-1;bool k=true; for(auto&o:own)if(o.second>=2&&o.second<=4)for(int col:{0,0x20}){int x=(o.first|col)&m;if(V<0)V=x;else if(V!=x)k=false;} if(!k)continue;
            for(auto&o:own)if(o.second<=1||o.second==5)for(int col:{0,0x20})if(((o.first|col)&m)==V)k=false; if(k){cM=m;cV=V;} } if(cM<0)continue; }
        if(mode==0&&!sm&&!sp)continue;
        // rok
        int C=((R|fr)-((K|ek)|fk)-1)&0xff; bool cs=true; vector<bool> cell(256,false); for(auto&o:own){cell[o.first]=1;cell[o.first|0x20]=1;} cell[0xff]=1;
        for(auto&o:own)for(int col:{0,0x20})for(int e:{0,1}){int v=o.first|col; if(v==((K|ek|fk)|col)&&e==1)continue; if(cell[(v+C+e)&0xff])cs=false;}
        if(!cs)continue;
        ncfg++;
        // siniflar
        vector<u8> nx={0x00,0x20,0xff,0xdf}; for(auto&o:own)nx.push_back(o.first); vector<u8> kg,cp; vector<int> ct;
        for(auto&o:own){if(o.second==5)kg.push_back(o.first|0x20);else{cp.push_back(o.first|0x20);ct.push_back(o.second);}}
        for(auto&s1:S1){int l1=L(s1); if(l1+4>maxlen)continue;
          S st0; auto run=[&](u8 v,S&s){s=S{};s.a=v;s.cd=1;s.od=1;s.ad=0;szp(s);for(auto&x:s1)if(!ap(s,x.op,x.i))return false;return true;};
          // hizli ele: kosul maskesi
          int okm=0xffff; S s; bool bad=false;
          auto upd=[&](u8 v,bool want){ if(!run(v,s)){bad=true;return;} for(int j=0;j<16;j++)if(okm>>j&1){int r=J(s,j);if(r<0||r!=(int)want)okm&=~(1<<j);} };
          for(u8 v:kg){upd(v,false);if(bad||!okm)break;} if(bad||!okm)continue;
          for(u8 v:nx){upd(v,true);if(!okm)break;} if(!okm)continue;
          for(u8 v:cp){upd(v,false);if(!okm)break;} if(!okm)continue;
          vector<S> ks,cs2; for(u8 v:kg){run(v,s);ks.push_back(s);} for(u8 v:cp){run(v,s);cs2.push_back(s);}
          int j1=__builtin_ctz(okm);
          for(auto&s2:S2){int l2=L(s2); int lt=l1+l2+4; if(lt>maxlen)continue;
            int ok2=0xffff; vector<S> a=ks,b=cs2; bool bd=false; for(auto&q:a)for(auto&x:s2)if(!ap(q,x.op,x.i))bd=true; if(bd)continue;
            for(auto&q:a){ if(!q.cd||!q.c||q.z){bd=true;break;} if(needOF&&(!q.od||q.o)){bd=true;break;} for(int j=0;j<16;j++){int r=J(q,j);if(r!=1)ok2&=~(1<<j);} if(!ok2)break;} if(bd||!ok2)continue;
            for(auto&q:b){for(auto&x:s2)if(!ap(q,x.op,x.i)){bd=true;break;} if(bd)break; for(int j=0;j<16;j++){int r=J(q,j);if(r!=0)ok2&=~(1<<j);} if(!ok2)break;} if(bd||!ok2)continue;
            // cont
            if(mode==3){ // deger: k*(1,3,3,5,11)
              static map<vector<int>,pair<int,string>> memo; vector<int> key; for(size_t t=0;t<b.size();t++){key.push_back(ct[t]);key.push_back(b[t].a);key.push_back(b[t].c|b[t].af<<1|b[t].ad<<2|b[t].cd<<3);}
              auto it=memo.find(key); if(it==memo.end()){ int bl=99; string bs;
                auto tst=[&](const vector<Ins>&v,int aam,int pos){ int k=-1; static const int w[5]={1,3,3,5,11}; int l=L(v)+(aam?2:0); 
                  for(size_t t=0;t<b.size();t++){ S q=b[t]; int pc=0; for(auto&x:v){ if(aam&&pos==pc){q.a=q.a%aam;q.ad=0;q.cd=0;q.od=0;} if(!ap(q,x.op,x.i))return; pc++;} if(aam&&pos==pc)q.a=q.a%aam; int x=q.a; if(!x||x>=0x80)return; int kk=x/w[ct[t]]; if(kk*w[ct[t]]!=x)return; if(k<0)k=kk; else if(k!=kk)return; }
                  int c=l+((k&1)?2:0); if(c<bl){bl=c;char z[40];bs="";int p2=0;for(auto&x:v){if(aam&&pos==p2){sprintf(z," aam %02X;",aam);bs+=z;}sprintf(z," %s",nm[x.op]);bs+=z;if(x.op<=CMP){sprintf(z," %02X",x.i);bs+=z;}bs+=";";p2++;}if(aam&&pos==p2){sprintf(z," aam %02X;",aam);bs+=z;}sprintf(z," k=%d",k);bs+=z;} };
                tst({},0,0); for(auto&x:un)tst({x},0,0); for(auto&x:all1)tst({x},0,0); for(auto&x:un)for(auto&y:un)tst({x,y},0,0); for(auto&x:un)for(auto&y:all1){tst({x,y},0,0);tst({y,x},0,0);}
                for(int n=2;n<64;n++){tst({},n,0);for(auto&x:un){tst({x},n,0);tst({x},n,1);}for(auto&x:all1){if(x.op==CMP||x.op==AND||x.op==OR)continue;tst({x},n,1);if(n<26)tst({x},n,0);}}
                it=memo.emplace(key,make_pair(bl,bs)).first; }
              int vl=it->second.first; if(vl>=8)continue;
              // cont: deger tek*2 -> 1. bit; genel maske
              int cc=9; int vv[5]={2,6,6,10,22}; // iki katina cikmis
              for(int m=1;m<256;m++){int V=-1;bool k=true;for(auto&o:own)if(o.second>=2&&o.second<=4)for(int col:{0,0x20}){int x=(o.first|col)&m;if(V<0)V=x;else if(V!=x)k=false;} if(!k)continue;
                 for(auto&o:own)for(int col:{0,0x20}){ if(o.second<=1||o.second==5)if(((o.first|col)&m)==V)k=false; for(int q=0;q<5;q++)if((((o.first|col)|vv[q])&m)==V)k=false; } if(k)cc=min(cc,V==0?6:8);}
              if(cost+lt+vl+cc>32)continue;
              printf("%d | P%d N%d B%d R%d Q%d K%d ek%02X mk%02X fk%02X fr%02X fp%02X | cap%d terfi%d cont%d val%d |",cost+lt+vl+cc,P,N,B,R,Q,K,ek,mk,fk,fr,fp,lt,cost,cc,vl);
              for(auto&x:s1){printf(" %s",nm[x.op]);if(x.op<=CMP)printf(" %02X",x.i);printf(";");} printf(" %s next;",jn[j1]);
              for(auto&x:s2){printf(" %s",nm[x.op]);if(x.op<=CMP)printf(" %02X",x.i);printf(";");} printf(" %s .r;",jn[__builtin_ctz(ok2)]); printf("%s |",it->second.second.c_str());
              for(size_t t=0;t<b.size();t++)printf(" %c%02X","PNBRQ"[ct[t]],b[t].a); printf(" X=%d\n",X); continue; }
            if(mode==1){ // sira ve ciftlik (T = CL)
              int mx[5]={0,0,0,0,0},mn[5]={999,999,999,999,999}; bool ev=true; for(size_t t=0;t<b.size();t++){int v=b[t].a; if((v&1)||!v)ev=false; if((int)t<(int)b.size()){ int raw=cp[t]&~0x20; if(ct[t]==0&&(raw&mk&~P))continue; mx[ct[t]]=max(mx[ct[t]],v);mn[ct[t]]=min(mn[ct[t]],v);} }
              if(!ev)continue; bool od=mx[0]<mn[1]&&mx[1]<mn[2]&&mx[2]<mn[3]&&mx[3]<mn[4]; if(!od)continue;
              int cc=6; if(sm){for(auto&q:b)if(!(q.a&M))cc=8;} else cc=8;
              int bm=-1,bv=0; if(cc==8){ for(int m=1;m<256&&bm<0;m++){int V=-1;bool k=true;for(auto&o:own)if(o.second>=2&&o.second<=4)for(int col:{0,0x20}){int x=(o.first|col)&m;if(V<0)V=x;else if(V!=x)k=false;} if(!k)continue;
                 for(auto&o:own)for(int col:{0,0x20}){ if(o.second<=1||o.second==5)if(((o.first|col)&m)==V)k=false; for(auto&q:b)if((((o.first|col)|q.a)&m)==V)k=false; } if(k){bm=m;bv=V;}} if(bm<0)continue; }
              printf("%d | P%d N%d B%d R%d Q%d K%d ek%02X mk%02X fk%02X fr%02X fp%02X | cap%d terfi%d cont%d |",cost+lt+cc,P,N,B,R,Q,K,ek,mk,fk,fr,fp,lt,cost,cc);
              for(auto&x:s1){printf(" %s",nm[x.op]);if(x.op<=CMP)printf(" %02X",x.i);printf(";");} printf(" %s next;",jn[j1]);
              for(auto&x:s2){printf(" %s",nm[x.op]);if(x.op<=CMP)printf(" %02X",x.i);printf(";");} printf(" %s .r |",jn[__builtin_ctz(ok2)]);
              for(size_t t=0;t<b.size();t++)printf(" %c%02X","PNBRQ"[ct[t]],b[t].a); printf(" M=%02X V=%02X X=%d\n",cc==6?M:bm,bv,X); continue; }
            bool cz=sm; if(cz)for(auto&q:b)if(!(q.a&M))cz=false;
            bool cp2=sp; int extra=0; if(cp2)for(auto&q:b)if((q.a&7)!=7)cp2=false;
            bool cps=false; if(!cz&&!cp2&&sp){ // salc ile: CF=1
              cps=true; for(auto&q:b)if(!q.cd||!q.c)cps=false; if(cps)extra=1; }
            if(!cz&&!cp2&&!cps)continue; if(lt+extra>maxlen)continue;
            int tot=cost+lt+extra+(needOF?9:11);
            printf("%d | P%d N%d B%d R%d Q%d K%d ek%02X mk%02X fk%02X fr%02X fp%02X | cap%d terfi%d |",tot,P,N,B,R,Q,K,ek,mk,fk,fr,fp,lt+extra,cost);
            for(auto&x:s1){printf(" %s",nm[x.op]);if(x.op<=CMP)printf(" %02X",x.i);printf(";");} printf(" %s next;",jn[j1]);
            for(auto&x:s2){printf(" %s",nm[x.op]);if(x.op<=CMP)printf(" %02X",x.i);printf(";");} printf(" %s .r;%s %s |",jn[__builtin_ctz(ok2)],extra?" salc;":"",cz?"jz":"jpe"); 
            for(size_t t=0;t<b.size();t++)printf(" %c%02X","PNBRQ"[ct[t]],b[t].a); printf(" M=%02X X=%d\n",cz?M:7,X);
          }
        }
      }
    }
  }while(next_permutation(p,p+6));
  fprintf(stderr,"cfg %ld\n",ncfg);
}
