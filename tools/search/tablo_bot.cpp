// tablo_bot.cpp: bilgisayara karşı sürümlerin tanım + yön tablosunu arar. Şah, vezir, kale, fil, at ve siyah piyonun yönleri
// sabit sırada (bilgisayarın eşit hamleler arasındaki seçimi sıraya bağlı), beyaz piyonun çaprazları serbest.
// kullanım: [AYRIK=1] SERB=1 NUM=şah,at,fil,kale,vezir,p1,p2 MK=0|1 ON=önceki baytlar SON=91 [LIM=n] ./tablo_bot Tmin Tmax ençok 0
//   ON'un son baytı 1 numaralı kodun (şah) tanımıdır; MK=0: p1 beyaz piyon. AYRIK: tablo_iki.cpp'deki gibi.
//   SERB olmadan: tablo bir kısa atlamanın arkasında, son sayı ck (tablo_iki.cpp'deki gibi).
// Yayımlanan tablolar:
//   AYRIK=1 SERB=1 MK=0 ON=EF SON=91 ./tablo_bot 29 29 2 0     fcvscpu.com
//   AYRIK=1 SERB=1 MK=0 ON=E9 SON=91 ./tablo_bot 30 30 2 0     fullchess-cpu.bin
//   AYRIK=1 SERB=1 MK=0 ON=EC SON=91 ./tablo_bot 30 30 2 0     fcvscpu3.com
//   AYRIK=1 SERB=1 MK=0 ON=D4 SON=91 ./tablo_bot 29 29 2 0     fullchess-cpu3.bin
// derleme: g++ -O3 -march=native -std=c++17 tablo_bot.cpp -o tablo_bot
#include <cstdio>
#include <cstring>
#include <cstdlib>
#include <vector>
#include <string>
#include <algorithm>
#include <set>
using namespace std; typedef unsigned U; typedef unsigned long long UL;
static const int DIR[18]={1,-1,16,-16,15,17,-15,-17,-33,-31,-18,-14,14,18,31,33,32,-32};
enum{ HNO=18, HBO=19, HPO=20, YOK=21 }; static U mk[256]; static const U TUM=(1u<<21)-1;
static inline int pc(U x){return __builtin_popcount(x);} static inline int ctz(U x){return __builtin_ctz(x);} 
static int didx(int v){ v&=255; for(int i=0;i<18;i++) if((DIR[i]&255)==v) return i; return -1; }
struct Piece{ char ad[4]; int id; vector<int> ord; bool sirali; bool pawn; int qmin; U zar; int n; };
static vector<Piece> P; static const int MX=48; struct D{ U c[MX]; };
static int E,N,TT0,QEK,nP; static int lo[8],le[8]; static bool atan[8]; static int fixv[MX]; static long dugum,LIM; static int bulunan,enfazla; static char baslik[200]; static int CIFT=0,AYRIK=0; static set<string> gor;
// liste otomati: durum = gorulen yon kumesi (sirali: onek uzunlugu). gecis(durum,deger) -> yeni durum ya da -1
static inline int gec(const Piece&p,int s,int v){ if(v>=18){ return (p.zar>>v&1)?s:-1; } int j=-1; for(int i=0;i<p.n;i++) if(p.ord[i]==v) j=i; if(j<0) return -1; if(p.sirali){ if(j<s) return p.pawn&&j>=2?-1:s; return j==s?s+1:-1; } 
  // sirasiz (beyaz piyon): 0,1 capraz serbest sira, 2 tek, 3 cift
  if(j<2) return (s&12)?-1:(s|(1<<j)); if(j==2) return (s==3)?(s|4):-1; return (s==7)?15:-1; }
static inline int son(const Piece&p){ return p.sirali?p.n:15; }
static bool suz(D&d,int k){ const Piece&p=P[k]; int L=le[k],a=lo[k]; static UL f[20]; f[0]=1; for(int i=0;i<L;i++){ UL g=0; U c=d.c[a+i]; UL s=f[i]; while(s){ int x=__builtin_ctzll(s); s&=s-1; U m=c; while(m){ int v=ctz(m); m&=m-1; int y=gec(p,x,v); if(y>=0){ if(p.pawn&&i<L-1&&y==son(p)) continue; g|=1ull<<y; } } } f[i+1]=g; if(!g) return false; }
  UL b=1ull<<son(p); if(!(f[L]&b)) return false; for(int i=L-1;i>=0;i--){ U c=d.c[a+i],yc=0; UL nb=0; UL s=f[i]; while(s){ int x=__builtin_ctzll(s); s&=s-1; U m=c; while(m){ int v=ctz(m); m&=m-1; int y=gec(p,x,v); if(y>=0&&(b>>y&1)){ if(p.pawn&&i<L-1&&y==son(p)) continue; yc|=1u<<v; nb|=1ull<<x; } } } d.c[a+i]=yc; b=nb; if(!yc) return false; } return true; }
static bool yay(D&d){ while(true){ D o=d; for(int k=0;k<nP;k++) if(atan[k]) if(!suz(d,k)) return false; if(!memcmp(&o,&d,sizeof(U)*(E+1))) return true; } }
static bool tamam(D&d){ if(!yay(d)) return false; bool liste[MX]={0}; for(int k=0;k<nP;k++) for(int i=lo[k];i<lo[k]+le[k];i++) liste[i]=true; int en=-1,ek=99; for(int i=0;i<=E;i++) if(liste[i]&&pc(d.c[i])>1&&pc(d.c[i])<ek){ ek=pc(d.c[i]); en=i; } if(en<0) return true; U m=d.c[en]; while(m){ int v=ctz(m); m&=m-1; D y=d; y.c[en]=1u<<v; if(tamam(y)){ d=y; return true; } } return false; }
static void yaz(D&d){ int val[MX]; bool bos[MX]; bool liste[MX]={0}; for(int k=0;k<nP;k++) for(int i=lo[k];i<lo[k]+le[k];i++) liste[i]=true; for(int i=0;i<=E;i++){ bos[i]=false; if(fixv[i]>=0) val[i]=fixv[i]; else if(!liste[i]){ bos[i]=true; val[i]=0; } else { int v=ctz(d.c[i]); val[i]=v<18?DIR[v]&255:v==HBO?0x18:v==HNO?0x08:0x91; } }
  if(CIFT){ bool v=false; for(int i=1;i+1<=E;i++){ bool x=(bos[i]&&i>=TT0)||val[i]==0x61, y=(bos[i+1]&&i+1>=TT0&&i+1<E)||val[i+1]==0xC3; if(CIFT==2){ if(x&&y) v=true; } else if(y||(i==1&&((bos[1]&&1>=TT0)||val[1]==0xC3))) v=true; } if(!v) return; }
  char s[600]; int n=0; n+=snprintf(s+n,300,"%s N=%d",baslik,N); for(int k=0;k<nP;k++) n+=snprintf(s+n,40," %s@%d/%d",P[k].ad,lo[k],le[k]); n+=snprintf(s+n,10," |"); for(int i=0;i<=E;i++){ if(i==TT0) n+=snprintf(s+n,5," ["); if(i==E) n+=snprintf(s+n,5," ]"); if(bos[i]) n+=snprintf(s+n,5," --"); else n+=snprintf(s+n,5," %02X",val[i]); } if(!gor.insert(s).second) return; bulunan++; if(bulunan<=enfazla){ puts(s); fflush(stdout);} }
static void ara(int k,D d){ if(++dugum>LIM||bulunan>=enfazla) return; if(k==nP){ D y=d; if(tamam(y)) yaz(y); return; } const Piece&p=P[k]; int sf=fixv[p.id]; int q0=p.qmin,q1=min(p.qmin+QEK,255/N);
  for(int q=q0;q<=q1;q++) for(int off=0;off<N&&off+q<=E;off++){ int v=q*N+off; if(v>255) break; if(sf>=0&&sf!=v) continue; D y=d; if(sf<0){ y.c[p.id]&=mk[v]; if(!y.c[p.id]){ bool ic=false; for(int j=0;j<k;j++) if(lo[j]<=p.id&&p.id<lo[j]+le[j]) ic=true; if(ic) continue; y.c[p.id]=1u<<YOK; } }
    fixv[p.id]=v; lo[k]=off; le[k]=q+1; atan[k]=true; bool ayr=true; if(AYRIK){ for(int j=0;j<k&&ayr;j++) if(P[j].pawn!=p.pawn&&P[j].ad[0]!='N'&&p.ad[0]!='N'){ int a=max(lo[j],lo[k]),b=min(lo[j]+le[j],lo[k]+le[k]); for(int i=a;i<b;i++){ y.c[i]&=~0x3FFFFu; if(!y.c[i]) ayr=false; } } } if(ayr&&yay(y)) ara(k+1,y); atan[k]=false; fixv[p.id]=sf; if(dugum>LIM||bulunan>=enfazla) return; } }
int main(int c,char**v){ int Tmin=atoi(v[1]),Tmax=atoi(v[2]); enfazla=atoi(v[3]); int ck=atoi(v[4]); QEK=getenv("QEK")?atoi(getenv("QEK")):2; AYRIK=getenv("AYRIK")?1:0; CIFT=getenv("CIFT")?atoi(getenv("CIFT")):0; LIM=getenv("LIM")?atol(getenv("LIM")):20000000L;
  for(int x=0;x<256;x++){ int d=didx(x); U m; if(d>=0) m=1u<<d; else { bool hn=x==0||(x&15)==8||(x>=0x78&&x<=0x88); int z=x&0x1f; bool hp=((x&15)==8||(x>=0x68&&x<=0x98))&&z&&!(pc(z)&1); m=hn&&hp?1u<<HBO:hn?1u<<HNO:hp?1u<<HPO:1u<<YOK; } mk[x]=m; }
  int num[7]={1,3,4,5,6,2,0x12}; if(getenv("NUM")) sscanf(getenv("NUM"),"%i,%i,%i,%i,%i,%i,%i",num,num+1,num+2,num+3,num+4,num+5,num+6); int mkk=getenv("MK")?atoi(getenv("MK")):0;
  auto Dd=[&](vector<int> l){ vector<int> r; for(int x:l) r.push_back(didx(x)); return r; };
  auto tas=[&](const char*ad,int kod,vector<int> o,int qmin){ Piece p; strcpy(p.ad,ad); p.id=kod-1; p.ord=Dd(o); p.n=o.size(); p.sirali=true; p.pawn=false; p.qmin=qmin; p.zar=1u<<HNO|1u<<HBO; return p; };
  vector<int> Ro={1,-1,16,-16},Bo={15,17,-15,-17},Qo={1,-1,16,-16,15,17,-15,-17},No={-33,-31,-18,-14,14,18,31,33};
  Piece Pw; strcpy(Pw.ad,"Pw"); Pw.id=num[mkk?6:5]-1; Pw.ord=Dd({-15,-17,-16,-32}); Pw.n=4; Pw.sirali=false; Pw.pawn=true; Pw.qmin=3; Pw.zar=1u<<HPO|1u<<HBO;
  Piece Pb; strcpy(Pb.ad,"Pb"); Pb.id=num[mkk?5:6]-1; Pb.ord=Dd({15,17,16,32}); Pb.n=4; Pb.sirali=true; Pb.pawn=true; Pb.qmin=3; Pb.zar=1u<<HPO|1u<<HBO;
  vector<Piece> P0={tas("K",num[0],Qo,7),tas("N",num[1],No,7),tas("B",num[2],Bo,3),tas("R",num[3],Ro,3),tas("Q",num[4],Qo,7),Pw,Pb};
  auto hexl=[&](const char*s){ vector<int> r; char b[300]; strcpy(b,s); for(char*z=strtok(b,",");z;z=strtok(0,",")) r.push_back(strtol(z,0,16)); return r; };
  vector<int> on=hexl(getenv("ON")?getenv("ON"):"E2,EF"),J=hexl(getenv("J")?getenv("J"):"71,73,75,77,79,7A,7B,7D,7F,EB,E3"),SON=hexl(getenv("SON")?getenv("SON"):"3A,85"); int tmin=getenv("tmin")?atoi(getenv("tmin")):1,tmax=getenv("tmax")?atoi(getenv("tmax")):(int)on.size()+1; int Nmin=getenv("Nmin")?atoi(getenv("Nmin")):17,Nmax=getenv("Nmax")?atoi(getenv("Nmax")):85; int SERB=getenv("SERB")?1:0; // SERB: uzaklik D serbest degil: tablo baska yerde (onek yok)
  nP=7; long top=0; int asim=0;
  for(int T=Tmin;T<=Tmax;T++){ int tb=0; for(int t=tmin;t<=tmax;t++) for(int j:J) for(int s:SON){ int DV=T+ck; if(!SERB&&DV>127) continue; E=t+1+T; TT0=t+1; if(SERB){ E=(int)on.size()+T; TT0=on.size(); if(t!=tmin||j!=J[0]) continue; } if(E>=MX) continue;
      for(N=Nmin;N<=Nmax;N++){ D d; for(int i=0;i<MX;i++){ d.c[i]=i<=E?TUM:0; fixv[i]=-1; } auto sab=[&](int i,int val){ fixv[i]=val; d.c[i]=mk[val]; }; if(SERB){ for(int i=0;i<(int)on.size();i++) sab(i,on[i]); } else { for(int i=0;i<t-1;i++) sab(i,on[on.size()-(t-1)+i]); sab(t-1,j); sab(t,DV); } sab(E,s);
        P=P0; stable_sort(P.begin(),P.end(),[&](const Piece&a,const Piece&b){ auto w=[&](const Piece&x){ return fixv[x.id]>=0?0:(x.ad[0]=='N'?1:x.ad[0]=='Q'?2:x.ad[0]=='K'?3:4); }; return w(a)<w(b); }); bool ol=true; for(auto&p:P){ if(p.id>E) ol=false; else if(fixv[p.id]>=0){ int v=fixv[p.id],q=v/N,o=v%N; if(q<p.qmin||q>p.qmin+QEK||o+q>E) ol=false; } } if(!ol) continue;
        for(int i=0;i<8;i++) atan[i]=false; snprintf(baslik,200,"T=%d t=%d J=%02X D=%02X son=%02X",T,t,j,DV,s); bulunan=0; dugum=0; ara(0,d); top+=dugum; if(dugum>LIM) asim++; tb+=bulunan; } }
    printf("T=%d ck=%d: %d cozum (dugum %ld, asim %d)\n",T,ck,tb,top,asim); fflush(stdout); if(tb&&!getenv("HEPSI")) break; }
}
