// tablo_iki.cpp: iki kişilik sürümlerin tanım + yön tablosunu arar (bir taşın yönlerinin sırası serbest).
// Tablo açılış kodunun sonundaki kısa atlamanın hemen arkasında: önündeki bayt (ON), atlamanın iki baytı (J ve uzaklığı) ve
// arkasındaki kodun ilk baytı (SON) da tabloya sayılır. Tanım = N * (yön sayısı - 1) + listenin tablonun başından uzaklığı.
// kullanım: [ON=E6] [SON=20] [J=71,79,E3] [AYRIK=1] [KK=1] [ENF=n] [LIM=n] ./tablo_iki Tmin Tmax ck,ck,.. SINIF|hepsi [bölüm kaç]
//   T     tablonun boyu; ck: tablonun sonundan atlamanın vardığı yere uzaklık (atlamanın uzaklık baytı = T + ck)
//   SINIF taş kodları: Ap = kale 2, piyon 3, fil 4, at 5, vezir 6; öbürleri SS dizisinde. KK=1: yalnız şah 1, KK=11: şah 0x11
//   AYRIK piyon listeleri fil, kale, vezir ve şahınkiyle bayt paylaşmasın (yayımlanan tablolar böyle; docs/comparison.md)
//   SERB  tablo atlamanın arkasında değil, yalnız ON baytlarından sonra; ENF: küme başına en çok çözüm
// Yayımlanan tablolar (--, listelerde kullanılmayan boş bayt; 08 / 18 / 91 yerine aynı işi gören başka bir bayt da olur):
//   AYRIK=1 KK=1 ON=E6 J=71 ./tablo_iki 28 28 68 Ap     fullchess-light
//   AYRIK=1 KK=1 ON=E6 J=71 ./tablo_iki 28 28 76 Ap     fullchess.bin
//   AYRIK=1 KK=1 ON=FC J=E3 ./tablo_iki 28 28 75 Ap     fchess.com
// derleme: g++ -O3 -march=native -std=c++17 tablo_iki.cpp -o tablo_iki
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
struct Piece{ char ad[4]; int id; vector<int> ord; bool sirali; bool pawn; int qmin; U zar; int n; U need; };
static vector<Piece> P; static const int MX=48; struct D{ U c[MX]; };
static int E,N,TT0,QEK,nP; static int lo[8],le[8]; static bool atan[8]; static int fixv[MX]; static long dugum,LIM; static int bulunan,enfazla; static char baslik[200]; static int CIFT=0,AREK=1,AYRIK=0; static set<string> gor;
struct BS{ UL w[4]; }; 
static bool suz(D&d,int k){ const Piece&p=P[k]; int L=le[k],a=lo[k];
  if(p.pawn){ // durum: 0..15 (capraz 2 bit, tek, cift)
    static UL f[20]; f[0]=1; for(int i=0;i<L;i++){ UL g=0; U c=d.c[a+i]; UL s=f[i]; while(s){ int x=__builtin_ctzll(s); s&=s-1; U m=c; while(m){ int v=ctz(m); m&=m-1; int y; if(v>=18) y=(p.zar>>v&1)?x:-1; else { int j=-1; for(int t=0;t<4;t++) if(p.ord[t]==v) j=t; if(j<0) y=-1; else if(j<2) y=(x&12)?-1:(x|(1<<j)); else if(j==2) y=(x==3)?7:-1; else y=(x==7)?15:-1; } if(y>=0){ if(i<L-1&&y==15) continue; if((x&4)&&v>=18&&!AREK) continue; g|=1ull<<y; } } } f[i+1]=g; if(!g) return false; }
    UL bb=1ull<<15; if(!(f[L]&bb)) return false; for(int i=L-1;i>=0;i--){ U c=d.c[a+i],yc=0; UL nb=0; UL s=f[i]; while(s){ int x=__builtin_ctzll(s); s&=s-1; U m=c; while(m){ int v=ctz(m); m&=m-1; int y; if(v>=18) y=(p.zar>>v&1)?x:-1; else { int j=-1; for(int t=0;t<4;t++) if(p.ord[t]==v) j=t; if(j<0) y=-1; else if(j<2) y=(x&12)?-1:(x|(1<<j)); else if(j==2) y=(x==3)?7:-1; else y=(x==7)?15:-1; } if(y>=0&&(bb>>y&1)){ if(i<L-1&&y==15) continue; if((x&4)&&v>=18&&!AREK) continue; yc|=1u<<v; nb|=1ull<<x; } } } d.c[a+i]=yc; bb=nb; if(!yc) return false; } return true; }
  // kayan/at/sah: n yon (4 ya da 8), durum = alt kume; 256 bitlik kume islemleriyle
  int n=p.n; U izin=p.need|p.zar; for(int i=0;i<L;i++){ d.c[a+i]&=izin; if(!d.c[a+i]) return false; }
  static const UL VAR[6]={0xAAAAAAAAAAAAAAAAull,0xCCCCCCCCCCCCCCCCull,0xF0F0F0F0F0F0F0F0ull,0xFF00FF00FF00FF00ull,0xFFFF0000FFFF0000ull,0xFFFFFFFF00000000ull};
  if(n==4){ static UL F[20],B[20]; F[0]=1; for(int i=0;i<L;i++){ U c=d.c[a+i]; UL f=F[i],g=(c&p.zar)?f:0; for(int j=0;j<4;j++) if(c>>p.ord[j]&1) g|=(f&VAR[j])|((f&~VAR[j])<<(1<<j)); F[i+1]=g&0xFFFF; } if(!(F[L]>>15&1)) return false; B[L]=1ull<<15; for(int i=L-1;i>=0;i--){ U c=d.c[a+i],yc=0; UL f=F[i],t=B[i+1],g=0; if((c&p.zar)&&(f&t)){ yc|=c&p.zar; g|=t; } for(int j=0;j<4;j++) if(c>>p.ord[j]&1){ UL u=t&VAR[j]; UL q=u|(u>>(1<<j)); if(f&q){ yc|=1u<<p.ord[j]; g|=q; } } B[i]=g&f; d.c[a+i]=yc; if(!yc) return false; } return true; }
  static UL F[20][4],B[20][4]; F[0][0]=1; F[0][1]=F[0][2]=F[0][3]=0;
  for(int i=0;i<L;i++){ U c=d.c[a+i]; UL*f=F[i],*g=F[i+1]; bool z=(c&p.zar)!=0; for(int w=0;w<4;w++) g[w]=z?f[w]:0; for(int j=0;j<8;j++) if(c>>p.ord[j]&1){ if(j<6){ for(int w=0;w<4;w++) g[w]|=(f[w]&VAR[j])|((f[w]&~VAR[j])<<(1<<j)); } else if(j==6){ g[1]|=f[1]|f[0]; g[3]|=f[3]|f[2]; } else { g[2]|=f[2]|f[0]; g[3]|=f[3]|f[1]; } } if(!(g[0]|g[1]|g[2]|g[3])) return false; }
  if(!(F[L][3]>>63&1)) return false; B[L][0]=B[L][1]=B[L][2]=0; B[L][3]=1ull<<63;
  for(int i=L-1;i>=0;i--){ U c=d.c[a+i],yc=0; UL*f=F[i],*t=B[i+1],*g=B[i]; UL h[4]={0,0,0,0}; if((c&p.zar)&&((f[0]&t[0])|(f[1]&t[1])|(f[2]&t[2])|(f[3]&t[3]))){ yc|=c&p.zar; for(int w=0;w<4;w++) h[w]|=t[w]; }
    for(int j=0;j<8;j++) if(c>>p.ord[j]&1){ UL q[4]; if(j<6){ for(int w=0;w<4;w++){ UL u=t[w]&VAR[j]; q[w]=u|(u>>(1<<j)); } } else if(j==6){ q[1]=q[0]=t[1]; q[3]=q[2]=t[3]; } else { q[2]=q[0]=t[2]; q[3]=q[1]=t[3]; } if((f[0]&q[0])|(f[1]&q[1])|(f[2]&q[2])|(f[3]&q[3])){ yc|=1u<<p.ord[j]; for(int w=0;w<4;w++) h[w]|=q[w]; } }
    for(int w=0;w<4;w++) g[w]=h[w]&f[w]; d.c[a+i]=yc; if(!yc) return false; }
  return true; }
static bool yay(D&d,U kirli=0){ // kirli: hucre maskesi (0: hepsi)
  UL kh=kirli?0:~0ull; bool ilk=true; D o=d; while(true){ bool deg=false; UL yeni=0; for(int k=0;k<nP;k++) if(atan[k]){ UL lm=((1ull<<le[k])-1)<<lo[k]; if(!ilk&&!(kh&lm)) continue; D q=d; if(!suz(d,k)) return false; for(int i=lo[k];i<lo[k]+le[k];i++) if(q.c[i]!=d.c[i]) { yeni|=1ull<<i; deg=true; } } if(!deg) return true; kh=yeni; ilk=false; } }
static bool tamam(D&d){ if(!yay(d)) return false; bool liste[MX]={0}; for(int k=0;k<nP;k++) for(int i=lo[k];i<lo[k]+le[k];i++) liste[i]=true; int en=-1,ek=99; for(int i=0;i<=E;i++) if(liste[i]&&pc(d.c[i])>1&&pc(d.c[i])<ek){ ek=pc(d.c[i]); en=i; } if(en<0) return true; U m=d.c[en]; while(m){ int v=ctz(m); m&=m-1; D y=d; y.c[en]=1u<<v; if(tamam(y)){ d=y; return true; } } return false; }
static void yaz(D&d){ int val[MX]; bool bos[MX]; bool liste[MX]={0}; for(int k=0;k<nP;k++) for(int i=lo[k];i<lo[k]+le[k];i++) liste[i]=true; for(int i=0;i<=E;i++){ bos[i]=false; if(fixv[i]>=0) val[i]=fixv[i]; else if(!liste[i]){ bos[i]=true; val[i]=0; } else { int v=ctz(d.c[i]); val[i]=v<18?DIR[v]&255:v==HBO?0x18:v==HNO?0x08:0x91; } }
  if(CIFT){ bool v=false; for(int i=1;i+1<=E;i++){ bool x=(bos[i]&&i>=TT0)||val[i]==0x61, y=(bos[i+1]&&i+1>=TT0&&i+1<E)||val[i+1]==0xC3; if(CIFT==2){ if(x&&y) v=true; } else if(y||(i==1&&((bos[1]&&1>=TT0)||val[1]==0xC3))) v=true; } if(!v) return; }
  char s[600]; int n=0; n+=snprintf(s+n,300,"%s N=%d",baslik,N); for(int k=0;k<nP;k++) n+=snprintf(s+n,40," %s@%d/%d",P[k].ad,lo[k],le[k]); n+=snprintf(s+n,10," |"); for(int i=0;i<=E;i++){ if(i==TT0) n+=snprintf(s+n,5," ["); if(i==E) n+=snprintf(s+n,5," ]"); if(bos[i]) n+=snprintf(s+n,5," --"); else n+=snprintf(s+n,5," %02X",val[i]); } if(!gor.insert(s).second) return; bulunan++; if(bulunan<=enfazla){ puts(s); fflush(stdout);} }
static void ara(int k,D d){ if(++dugum>LIM||bulunan>=enfazla) return; if(k==nP){ D y=d; if(tamam(y)) yaz(y); return; } const Piece&p=P[k]; int sf=fixv[p.id]; int q0=p.qmin,q1=min(p.qmin+QEK,255/N);
  for(int q=q0;q<=q1;q++) for(int off=0;off<N&&off+q<=E;off++){ int v=q*N+off; if(v>255) break; if(sf>=0&&sf!=v) continue; D y=d; if(sf<0){ y.c[p.id]&=mk[v]; if(!y.c[p.id]){ bool ic=false; for(int j=0;j<k;j++) if(lo[j]<=p.id&&p.id<lo[j]+le[j]) ic=true; if(ic) continue; y.c[p.id]=1u<<YOK; } }
    fixv[p.id]=v; lo[k]=off; le[k]=q+1; atan[k]=true; bool ayr=true; if(AYRIK){ for(int j=0;j<k&&ayr;j++) if(P[j].pawn!=p.pawn&&P[j].ad[0]!='N'&&p.ad[0]!='N'){ int a=max(lo[j],lo[k]),b=min(lo[j]+le[j],lo[k]+le[k]); for(int i=a;i<b;i++){ y.c[i]&=~0x3FFFFu; if(!y.c[i]) ayr=false; } } } if(ayr&&yay(y)) ara(k+1,y); atan[k]=false; fixv[p.id]=sf; if(dugum>LIM||bulunan>=enfazla) return; } }
int main(int c,char**v){ // ara13 Tmin Tmax cklist SINIFLAR bolum kac  [env ON SON J LIM AYRIK TEK]
  int Tmin=atoi(v[1]),Tmax=atoi(v[2]); enfazla=getenv("ENF")?atoi(getenv("ENF")):1; int bl=c>5?atoi(v[5]):0,ka=c>6?atoi(v[6]):1; QEK=getenv("QEK")?atoi(getenv("QEK")):2; AYRIK=getenv("AYRIK")?1:0; LIM=getenv("LIM")?atol(getenv("LIM")):300000L;
  for(int x=0;x<256;x++){ int d=didx(x); U m; if(d>=0) m=1u<<d; else { bool hn=x==0||(x&15)==8||(x>=0x78&&x<=0x88); int z=x&0x1f; bool hp=((x&15)==8||(x>=0x68&&x<=0x98))&&z&&!(pc(z)&1); m=hn&&hp?1u<<HBO:hn?1u<<HNO:hp?1u<<HPO:1u<<YOK; } mk[x]=m; }
  auto Dd=[&](vector<int> l){ vector<int> r; for(int x:l) r.push_back(didx(x)); return r; };
  auto tas=[&](const char*ad,int kod,vector<int> o,int qmin){ Piece p; strcpy(p.ad,ad); p.id=kod-1; p.ord=Dd(o); p.n=o.size(); p.sirali=false; p.pawn=false; p.qmin=qmin; p.zar=1u<<HNO|1u<<HBO; p.need=0; for(int x:p.ord) p.need|=1u<<x; return p; };
  auto piy=[&](const char*ad,int kod,int yon){ Piece p; strcpy(p.ad,ad); p.id=kod-1; p.ord=Dd({15*yon,17*yon,16*yon,32*yon}); p.n=4; p.sirali=false; p.pawn=true; p.qmin=3; p.zar=1u<<HPO|1u<<HBO; p.need=0; for(int x:p.ord) p.need|=1u<<x; return p; };
  vector<int> Ro={1,-1,16,-16},Bo={15,17,-15,-17},Qo={1,-1,16,-16,15,17,-15,-17},No={-33,-31,-18,-14,14,18,31,33};
  auto hexl=[&](const char*s,int tb){ vector<int> r; char b[600]; strcpy(b,s); for(char*z=strtok(b,",");z;z=strtok(0,",")) r.push_back(strtol(z,0,tb)); return r; };
  struct Sn{ const char*ad; int k[6]; }; static const Sn SS[]={{"A",{5,2,4,6,3,0x13}},{"Ap",{5,4,2,6,3,0x13}},{"E",{2,4,5,6,3,0x13}},{"Ep",{2,5,4,6,3,0x13}},{"H",{3,4,5,6,2,0x12}},{"Hp",{3,5,4,6,2,0x12}},{"G",{5,2,3,6,4,0x14}},{"Gp",{5,3,2,6,4,0x14}},{"C",{3,2,4,6,5,0x15}},{"Cp",{3,4,2,6,5,0x15}},{"D",{4,2,3,6,5,0x15}},{"Dp",{4,3,2,6,5,0x15}}};
  string istek=string(",")+v[4]+","; vector<int> on=hexl(getenv("ON")?getenv("ON"):"E6,FC",16),J=hexl(getenv("J")?getenv("J"):"71,73,75,77,79,7A,7B,7D,7F,EB,E3",16),SON=hexl(getenv("SON")?getenv("SON"):"20",16),CK=hexl(v[3],10); int SERB=getenv("SERB")?1:0; nP=7; int is=0;
  for(int T=Tmin;T<=Tmax;T++){ for(int ck:CK){ for(auto&sn:SS){ if(istek!=",hepsi,"&&istek.find(string(",")+sn.ad+",")==string::npos) continue; for(int K:{1,0x11}) if(!getenv("KK")||strtol(getenv("KK"),0,16)==K) for(int mkk=0;mkk<2;mkk++){ if((is++)%ka!=bl) continue; int tb=0,asim=0;
      vector<Piece> P0={tas("K",K,Qo,7),tas("N",sn.k[0],No,7),tas("B",sn.k[1],Bo,3),tas("R",sn.k[2],Ro,3),tas("Q",sn.k[3],Qo,7),piy(mkk?"Pw":"Pb",sn.k[4],mkk?1:-1),piy(mkk?"Pb":"Pw",sn.k[5],mkk?-1:1)};
      for(int t=1;t<=(int)on.size()+1&&tb<enfazla;t++) for(int j:J) for(int s:SON){ int DV=T+ck; if(!SERB&&DV>127) continue; E=t+1+T; TT0=t+1; if(SERB){ E=(int)on.size()+T; TT0=on.size(); if(t!=1||j!=J[0]) continue; } if(E>=MX) continue;
      for(N=17;N<=36;N++){ D d; for(int i=0;i<MX;i++){ d.c[i]=i<=E?TUM:0; fixv[i]=-1; } auto sab=[&](int i,int val){ fixv[i]=val; d.c[i]=mk[val]; }; if(SERB){ for(int i=0;i<(int)on.size();i++) sab(i,on[i]); } else { for(int i=0;i<t-1;i++) sab(i,on[on.size()-(t-1)+i]); sab(t-1,j); sab(t,DV); } if(s>=0) sab(E,s);
        P=P0; stable_sort(P.begin(),P.end(),[&](const Piece&a,const Piece&b){ auto w=[&](const Piece&x){ return fixv[x.id]>=0?0:(x.ad[0]=='N'?1:x.ad[0]=='Q'?2:x.ad[0]=='K'?3:x.ad[0]=='P'?4:5); }; return w(a)<w(b); }); bool ol=true; for(auto&p:P){ if(p.id>E) ol=false; else if(fixv[p.id]>=0){ int v=fixv[p.id],q=v/N,o=v%N; if(q<p.qmin||q>p.qmin+QEK||o+q>E) ol=false; } } if(!ol) continue;
        for(int i=0;i<8;i++) atan[i]=false; snprintf(baslik,200,"ck=%d %s K=%x mk%d T=%d t=%d J=%02X D=%02X son=%02X",ck,sn.ad,K,mkk,T,t,j,DV,s); bulunan=0; dugum=0; ara(0,d); if(dugum>LIM) asim++; tb+=bulunan; } }
      if(asim) { printf("#asim ck=%d %s K=%x mk%d T=%d %d\n",ck,sn.ad,K,mkk,T,asim); fflush(stdout); } } } } printf("#T=%d bitti\n",T); fflush(stdout); } }
