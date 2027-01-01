// uretec.cpp: arka sıranın sekiz taş kodunu veren kısa döngüyü arar (AX ve CX'i, DI'yi, tahtadaki baytları kullanan bütün 1, 2
// ve 3 baytlık komutlar; tek tek, yavaş). Döngü: m_r+1..m_n, aam k (ya da and al,m), add / xor al,c, yazmalar, m_1..m_r, jcc.
// kullanım: [SESSIZ=1] [KMAX=95] ./uretec GEO "K A F X Y" tohum,.. EKB plan [bölüm kaç]
//   GEO   isik | dos: iki kişilik (DI 8007'den aşağı, arka sıra h'den a'ya); asagi | yukari: bilgisayara karşı (DI 7F07'den aşağı,
//         7F00'dan yukarı). X ve Y: 4. ve 5. yazılan taş (aşağı: şah, vezir; yukarı: vezir, şah)
//   tohum döngüden önceki AX; EKB: karıştırmaya girerken AL'de siyahın (20) mı beyazın (0) mı kodu var
//   plan  m komutlarının boyları: 1, 2, 3, d (DI'li 2 bayt), w (add ax,imm16 gibi)
// SESSIZ: yalnız döngüyü kendisi bitirenler (DUR). Yayımlanan iki kişilik üreteç (birkaç dakika):
//   SESSIZ=1 ./uretec isik "42 45 44 49 46" 8008 0 2d2
// Bilgisayara karşı olanı uretec_hizli.cpp buldu.
// derleme: g++ -O3 -march=native -std=c++17 uretec.cpp -o uretec
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdint>
#include <vector>
#include <string>
using namespace std; typedef uint16_t W; typedef uint8_t Y; typedef uint32_t U;
struct St{ W a,cx; Y c,af,s,z,p,o; }; // 2: belirsiz
enum K{ A8,A8I,A16,A16I,SH8,SH16,SH8C,SH16C,MULr,IMULr,MUL16,IMUL16r,NEG8,NOT8,NEG16,NOT16,AAMk,AADk,MOVI,IMULI,XCH8,INC16,DEC16,INC8,DEC8,CBWk,AAAk,AASk,DAAk,DASk,SALCk,CMCk,XCHAC,LAHFk,STCk,CLCk,CWDk,M8,M16,MMUL,MIMUL,MIMULI };
struct Op{ Y len; Y k; Y d,s; int imm; };  // r8: 0 al 1 ah 2 cl 3 ch ; r16: 0 ax 1 cx 2 di
static int YON=-1; static W DI0=0x8007; static int BEYAZUST=1; static Y WPK=0xd3,BPK=0xe3; static short pg0[0x400],pg[0x400]; static W PB; // tahta
static inline Y r8(const St&x,int r){ switch(r){case 0:return x.a;case 1:return x.a>>8;case 2:return x.cx;default:return x.cx>>8;} }
static inline void w8(St&x,int r,Y v){ switch(r){case 0:x.a=(x.a&0xff00)|v;break;case 1:x.a=(x.a&0xff)|v<<8;break;case 2:x.cx=(x.cx&0xff00)|v;break;default:x.cx=(x.cx&0xff)|v<<8;} }
template<bool F> static inline void sz8(St&x,Y r){ if(F){ x.s=r>>7; x.z=r==0; x.p=!(__builtin_popcount(r)&1); } }
template<bool F> static inline void sz16(St&x,W r){ if(F){ x.s=r>>15; x.z=r==0; x.p=!(__builtin_popcount(r&255)&1); } }
template<bool F> static inline bool al8(St&x,int op,Y d,Y s,Y&r){ int c=x.c,v; switch(op){ case 0:v=d+s;x.c=v>255;x.af=((d&15)+(s&15))>15;break;case 1:v=d|s;x.c=0;x.af=2;break;case 2:if(c==2)return false;v=d+s+c;x.c=v>255;x.af=((d&15)+(s&15)+c)>15;break;case 3:if(c==2)return false;v=d-s-c;x.c=v<0;x.af=((d&15)-(s&15)-c)<0;break;case 4:v=d&s;x.c=0;x.af=2;break;case 5:v=d-s;x.c=v<0;x.af=((d&15)-(s&15))<0;break;case 6:v=d^s;x.c=0;x.af=2;break;default:r=s;return true; } r=v; if(F){ sz8<F>(x,r); if(op==0||op==2) x.o=((d^r)&(s^r)&0x80)!=0; else if(op==3||op==5) x.o=((d^s)&(d^r)&0x80)!=0; else x.o=0; } return true; }
template<bool F> static inline bool al16(St&x,int op,W d,W s,W&r){ int c=x.c,v; switch(op){ case 0:v=d+s;x.c=v>65535;x.af=((d&15)+(s&15))>15;break;case 1:v=d|s;x.c=0;x.af=2;break;case 2:if(c==2)return false;v=d+s+c;x.c=v>65535;x.af=((d&15)+(s&15)+c)>15;break;case 3:if(c==2)return false;v=d-s-c;x.c=v<0;x.af=((d&15)-(s&15)-c)<0;break;case 4:v=d&s;x.c=0;x.af=2;break;case 5:v=d-s;x.c=v<0;x.af=((d&15)-(s&15))<0;break;case 6:v=d^s;x.c=0;x.af=2;break;default:r=s;return true; } r=v; if(F){ sz16<F>(x,r); if(op==0||op==2) x.o=((d^r)&(s^r)&0x8000)!=0; else if(op==3||op==5) x.o=((d^s)&(d^r)&0x8000)!=0; else x.o=0; } return true; }
template<class T,int B,bool F> static inline bool kay(St&x,T&v,int s,int n){ int c=x.c; T v0=v; if(n==0) return true; for(int j=0;j<n;j++){ int nc; switch(s){ case 0:nc=v>>(B-1);v=v<<1|nc;break;case 1:nc=v&1;v=v>>1|nc<<(B-1);break;case 2:if(c==2)return false;nc=v>>(B-1);v=v<<1|c;break;case 3:if(c==2)return false;nc=v&1;v=v>>1|c<<(B-1);break;case 4:nc=v>>(B-1);v<<=1;break;case 5:nc=v&1;v>>=1;break;default:nc=v&1;v=(v>>1)|(v&(1<<(B-1))); } c=nc; } x.c=c; if(s>=4)x.af=2; if(F){ if(s>=4){ x.s=v>>(B-1);x.z=v==0;x.p=!(__builtin_popcount(v&255)&1);} x.o=n==1?(s==6?0:((v0^v)>>(B-1))&1):2; } return true; }
static inline int mem(int ad){ int i=ad-PB; return (i<0||i>=0x400)?-1:pg[i]; }
template<bool F> static inline bool ev(St&x,const Op&o,W di){
  auto r16=[&](int r)->W{ return r==0?x.a:r==1?x.cx:di; }; auto w16=[&](int r,W v){ if(r==0)x.a=v; else x.cx=v; };
  switch(o.k){
  case A8:{ Y r; if(!al8<F>(x,o.imm,r8(x,o.d),r8(x,o.s),r)) return false; w8(x,o.d,r); return true; }
  case A8I:{ Y r; if(!al8<F>(x,o.s,r8(x,o.d),o.imm,r)) return false; w8(x,o.d,r); return true; }
  case A16:{ W r; if(!al16<F>(x,o.imm,r16(o.d),r16(o.s),r)) return false; w16(o.d,r); return true; }
  case A16I:{ W r; if(!al16<F>(x,o.s,r16(o.d),o.imm,r)) return false; w16(o.d,r); return true; }
  case SH8:{ Y v=r8(x,o.d); if(!kay<Y,8,F>(x,v,o.s,o.imm)) return false; w8(x,o.d,v); return true; }
  case SH16:{ W v=r16(o.d); if(!kay<W,16,F>(x,v,o.s,o.imm)) return false; w16(o.d,v); return true; }
  case SH8C:{ Y v=r8(x,o.d); if(!kay<Y,8,F>(x,v,o.s,x.cx&31)) return false; w8(x,o.d,v); return true; }
  case SH16C:{ W v=r16(o.d); if(!kay<W,16,F>(x,v,o.s,x.cx&31)) return false; w16(o.d,v); return true; }
  case MULr:{ W r=(Y)x.a*r8(x,o.s); x.a=r; x.c=(r>>8)!=0; x.af=2; x.s=x.z=x.p=2; x.o=x.c; return true; }
  case IMULr:{ int r=(int)(int8_t)(Y)x.a*(int8_t)r8(x,o.s); x.a=r; x.c=r!=(int8_t)r; x.af=2; x.s=x.z=x.p=2; x.o=x.c; return true; }
  case MUL16:{ U r=(U)x.a*r16(o.s); x.a=r; x.c=(r>>16)!=0; x.af=2; x.s=x.z=x.p=2; x.o=x.c; return true; }
  case IMUL16r:{ int r=(int)(int16_t)x.a*(int16_t)r16(o.s); x.a=r; x.c=r!=(int16_t)r; x.af=2; x.s=x.z=x.p=2; x.o=x.c; return true; }
  case NEG8:{ Y v=r8(x,o.d); x.c=v!=0; x.af=(v&15)!=0; Y r=-v; w8(x,o.d,r); if(F){ sz8<F>(x,r); x.o=r==0x80; } return true; }
  case NOT8: w8(x,o.d,~r8(x,o.d)); return true;
  case NEG16:{ W v=r16(o.d); x.c=v!=0; x.af=(v&15)!=0; W r=-v; w16(o.d,r); if(F){ sz16<F>(x,r); x.o=r==0x8000; } return true; }
  case NOT16: w16(o.d,~r16(o.d)); return true;
  case AAMk:{ Y al=x.a; x.a=(W)((al/o.imm)<<8|(al%o.imm)); x.c=2; x.af=2; x.o=2; sz8<F>(x,x.a); return true; }
  case AADk: x.a=(Y)((x.a&255)+(x.a>>8)*o.imm); x.c=2; x.af=2; x.o=2; sz8<F>(x,x.a); return true;
  case MOVI: w8(x,o.d,o.imm); return true;
  case IMULI:{ int r=(int)(int16_t)r16(o.s)*(int)(int16_t)o.imm; w16(o.d,r); x.c=r!=(int16_t)r; x.af=2; x.s=x.z=x.p=2; x.o=x.c; return true; }
  case XCH8:{ Y t=r8(x,o.d); Y u=r8(x,o.s); w8(x,o.d,u); w8(x,o.s,t); return true; }
  case INC16:{ W r=r16(o.d)+1; w16(o.d,r); x.af=(r&15)==0; if(F){ sz16<F>(x,r); x.o=r==0x8000; } return true; }
  case DEC16:{ W r=r16(o.d)-1; w16(o.d,r); x.af=(r&15)==15; if(F){ sz16<F>(x,r); x.o=r==0x7fff; } return true; }
  case INC8:{ Y r=r8(x,o.d)+1; w8(x,o.d,r); x.af=(r&15)==0; if(F){ sz8<F>(x,r); x.o=r==0x80; } return true; }
  case DEC8:{ Y r=r8(x,o.d)-1; w8(x,o.d,r); x.af=(r&15)==15; if(F){ sz8<F>(x,r); x.o=r==0x7f; } return true; }
  case CBWk: x.a=(W)(int16_t)(int8_t)(Y)x.a; return true;
  case SALCk: if(x.c==2) return false; x.a=(x.a&0xff00)|(x.c?255:0); return true;
  case CMCk: if(x.c==2) return false; x.c^=1; return true;
  case STCk: x.c=1; return true; case CLCk: x.c=0; return true;
  case AAAk:{ if(x.af==2) return false; Y al=x.a; if((al&15)>9||x.af){ x.a+=0x106; x.af=x.c=1; } else x.af=x.c=0; x.a&=0xff0f; x.s=x.z=x.p=x.o=2; return true; }
  case AASk:{ if(x.af==2) return false; Y al=x.a; if((al&15)>9||x.af){ x.a-=6; x.a-=0x100; x.af=x.c=1; } else x.af=x.c=0; x.a&=0xff0f; x.s=x.z=x.p=x.o=2; return true; }
  case DAAk:{ if(x.af==2||x.c==2) return false; Y al=x.a,o0=al; int cf=x.c; x.c=0; if((al&15)>9||x.af){ al+=6; x.af=1; } else x.af=0; if(o0>0x99||cf){ al+=0x60; x.c=1; } else x.c=0; x.a=(x.a&0xff00)|al; sz8<F>(x,al); x.o=2; return true; }
  case DASk:{ if(x.af==2||x.c==2) return false; Y al=x.a,o0=al; int cf=x.c; x.c=0; if((al&15)>9||x.af){ int t=al-6; x.c=cf||t<0; al=t; x.af=1; } else x.af=0; if(o0>0x99||cf){ al-=0x60; x.c=1; } x.a=(x.a&0xff00)|al; sz8<F>(x,al); x.o=2; return true; }
  case XCHAC:{ W t=x.a; x.a=x.cx; x.cx=t; return true; }
  case M8:{ int m=mem((W)(di+o.imm)); if(m<0) return false; Y r; if(!al8<F>(x,o.s,r8(x,o.d),m,r)) return false; w8(x,o.d,r); return true; }
  case M16:{ int m=mem((W)(di+o.imm)),n=mem((W)(di+o.imm+1)); if(m<0||n<0) return false; W r; if(!al16<F>(x,o.s,r16(o.d),m|n<<8,r)) return false; w16(o.d,r); return true; }
  case MMUL:{ int m=mem((W)(di+o.imm)); if(m<0) return false; W r=(Y)x.a*m; x.a=r; x.c=(r>>8)!=0; x.af=2; x.s=x.z=x.p=2; x.o=x.c; return true; }
  case MIMUL:{ int m=mem((W)(di+o.imm)); if(m<0) return false; int r=(int)(int8_t)(Y)x.a*(int8_t)m; x.a=r; x.c=r!=(int8_t)r; x.af=2; x.s=x.z=x.p=2; x.o=x.c; return true; }
  } return false; }
static const char*R8N[]={"al","ah","cl","ch"},*R16N[]={"ax","cx","di"},*ALN[]={"add","or","adc","sbb","and","sub","xor","mov"},*SHN[]={"rol","ror","rcl","rcr","shl","shr","sar"};
static string ad(const Op&o){ char s[90]="?"; switch(o.k){ case A8:sprintf(s,"%s %s,%s",ALN[o.imm],R8N[o.d],R8N[o.s]);break;case A8I:sprintf(s,"%s %s,0x%02x",ALN[o.s],R8N[o.d],o.imm&255);break;case A16:sprintf(s,"%s %s,%s",ALN[o.imm],R16N[o.d],R16N[o.s]);break;case A16I:sprintf(s,"%s %s,0x%04x",ALN[o.s],R16N[o.d],o.imm&0xffff);break;case SH8:sprintf(s,"%s %s,%d",SHN[o.s],R8N[o.d],o.imm);break;case SH16:sprintf(s,"%s %s,%d",SHN[o.s],R16N[o.d],o.imm);break;case SH8C:sprintf(s,"%s %s,cl",SHN[o.s],R8N[o.d]);break;case SH16C:sprintf(s,"%s %s,cl",SHN[o.s],R16N[o.d]);break;case MULr:sprintf(s,"mul %s",R8N[o.s]);break;case IMULr:sprintf(s,"imul %s",R8N[o.s]);break;case MUL16:sprintf(s,"mul %s",R16N[o.s]);break;case IMUL16r:sprintf(s,"imul %s",R16N[o.s]);break;case NEG8:sprintf(s,"neg %s",R8N[o.d]);break;case NOT8:sprintf(s,"not %s",R8N[o.d]);break;case NEG16:sprintf(s,"neg %s",R16N[o.d]);break;case NOT16:sprintf(s,"not %s",R16N[o.d]);break;case AAMk:sprintf(s,"aam 0x%02x",o.imm);break;case AADk:sprintf(s,"aad 0x%02x",o.imm);break;case MOVI:sprintf(s,"mov %s,0x%02x",R8N[o.d],o.imm);break;case IMULI:sprintf(s,"imul %s,%s,%d",R16N[o.d],R16N[o.s],(int)(int16_t)o.imm);break;case XCH8:sprintf(s,"xchg %s,%s",R8N[o.d],R8N[o.s]);break;case INC16:sprintf(s,"inc %s",R16N[o.d]);break;case DEC16:sprintf(s,"dec %s",R16N[o.d]);break;case INC8:sprintf(s,"inc %s",R8N[o.d]);break;case DEC8:sprintf(s,"dec %s",R8N[o.d]);break;case CBWk:return "cbw";case SALCk:return "salc";case CMCk:return "cmc";case STCk:return "stc";case CLCk:return "clc";case AAAk:return "aaa";case AASk:return "aas";case DAAk:return "daa";case DASk:return "das";case XCHAC:return "xchg ax,cx";
  case M8:sprintf(s,"%s %s,[di%+d]",ALN[o.s],R8N[o.d],o.imm);break;case M16:sprintf(s,"%s %s,[di%+d]",ALN[o.s],R16N[o.d],o.imm);break;case MMUL:sprintf(s,"mul byte [di%+d]",o.imm);break;case MIMUL:sprintf(s,"imul byte [di%+d]",o.imm);break; } return s; }
static vector<Op> O1,O2,O3,OW,OD,O4;
static void kur(){ auto e=[&](vector<Op>&v,int l,int k,int d,int s,int im){ v.push_back({(Y)l,(Y)k,(Y)d,(Y)s,im}); };
  for(int r=0;r<2;r++){ e(O1,1,INC16,r,0,0); e(O1,1,DEC16,r,0,0); } for(int k:{CBWk,AAAk,AASk,DAAk,DASk,SALCk,CMCk,XCHAC,STCk}) e(O1,1,k,0,0,0);
  for(int op=0;op<8;op++) for(int d=0;d<4;d++) for(int s=0;s<4;s++){ if(d==s&&op!=0&&op!=2&&op!=3) continue; e(O2,2,A8,d,s,op); }
  for(int op=0;op<8;op++) for(int d=0;d<2;d++) for(int s=0;s<3;s++){ if(d==s&&op!=0&&op!=2&&op!=3) continue; e(O2,2,A16,d,s,op); if(s==2&&op!=4) e(OD,2,A16,d,s,op); }
  for(int s=0;s<7;s++){ for(int d=0;d<4;d++){ e(O2,2,SH8,d,s,1); e(O2,2,SH8C,d,s,0); } for(int d=0;d<2;d++){ e(O2,2,SH16,d,s,1); e(O2,2,SH16C,d,s,0); } }
  for(int s=0;s<4;s++){ e(O2,2,MULr,0,s,0); e(O2,2,IMULr,0,s,0); } for(int s=0;s<3;s++){ e(O2,2,MUL16,0,s,0); } e(OD,2,MUL16,0,2,0);
  for(int d=0;d<4;d++){ e(O2,2,NEG8,d,0,0); e(O2,2,NOT8,d,0,0); e(O2,2,INC8,d,0,0); e(O2,2,DEC8,d,0,0); } for(int d=0;d<2;d++){ e(O2,2,NEG16,d,0,0); e(O2,2,NOT16,d,0,0); } for(int d=0;d<4;d++) for(int s=d+1;s<4;s++) e(O2,2,XCH8,d,s,0);
  for(int i=2;i<256;i++) e(O2,2,AAMk,0,0,i); for(int i=1;i<256;i++) e(O2,2,AADk,0,0,i); for(int i=0;i<256;i++) for(int op:{0,1,2,3,4,6}){ if((op==0||op==1||op==6)&&i==0) continue; if(op==4&&i==255) continue; e(O2,2,A8I,0,op,i); } for(int d=0;d<4;d++) for(int i=0;i<256;i++) e(O2,2,MOVI,d,0,i);
  for(int op=0;op<8;op++){ for(int d=0;d<4;d++) e(O2,2,M8,d,op,0); for(int d=0;d<2;d++) e(O2,2,M16,d,op,0); } e(O2,2,MMUL,0,0,0); e(O2,2,MIMUL,0,0,0);
  for(int op:{0,1,2,3,4,6}) for(int i=0;i<256;i++){ for(int d=1;d<4;d++) e(O3,3,A8I,d,op,i); for(int d=0;d<2;d++) e(O3,3,A16I,d,op,(W)(int16_t)(int8_t)i); }
  for(int d=0;d<2;d++) for(int s=0;s<3;s++) for(int i=0;i<256;i++) e(O3,3,IMULI,d,s,(W)(int16_t)(int8_t)i); for(int d=0;d<4;d++) for(int s=0;s<7;s++) for(int n=2;n<8;n++) e(O3,3,SH8,d,s,n); for(int d=0;d<2;d++) for(int s=0;s<7;s++) for(int n=2;n<16;n++) e(O3,3,SH16,d,s,n);
  for(int m=-128;m<128;m++) if(m){ for(int op=0;op<8;op++){ for(int d=0;d<4;d++) e(O3,3,M8,d,op,m); for(int d=0;d<2;d++) e(O3,3,M16,d,op,m); } e(O3,3,MMUL,0,0,m); e(O3,3,MIMUL,0,0,m); }
  for(int op:{0,1,2,3,4,6}) for(int i=0;i<65536;i++) e(OW,3,A16I,0,op,i); for(int d=0;d<2;d++) for(int i=0;i<65536;i++) e(OW,3,A16I,d,7,i); for(int i=0;i<65536;i++) e(O4,4,IMULI,0,0,i); }
static Op M[6]; static int NM; static bool bellekli; static Y SET[8][256]; static vector<int> RK; static int EKB=0x20; static vector<W> TOHUM; static int KMAX=95; static double nT=0; static long bul=0,dur=0; static int SESSIZ=0; static W CX0=0;
static Y DV[128][256],DQ[128][256]; static Y MASK[]={7,15,0x47,0x4f}; static int S1K=0; // son yazilan R kodu
struct Yz{ int i; short v; }; 
static inline void yaz(int i,Y kod){ // i. adimda yazilanlar (DI = DI0 + YON*i)
  int b=(DI0+YON*i)-PB; Y w=kod,k=kod|0x20; pg[b]=BEYAZUST?w:k; pg[b+0x70]=BEYAZUST?k:w; pg[b+0x10]=BEYAZUST?WPK:BPK; pg[b+0x60]=BEYAZUST?BPK:WPK; }
static inline void sil(int i){ int b=(DI0+YON*i)-PB; pg[b]=pg0[b]; pg[b+0x70]=pg0[b+0x70]; pg[b+0x10]=pg0[b+0x10]; pg[b+0x60]=pg0[b+0x60]; }
static inline bool uygula(St&x,int bas,int son,W di){ for(int j=bas;j<son;j++) if(!ev<false>(x,M[j],di)) return false; return true; }
static void sonuc(int r,W ax0,const St&b,int mod,int k,int ek,int c){ // bastan bayraklarla
  St x=b; St fl[8]; int kod[8]; if(bellekli) for(int i=0;i<8;i++) sil(i); bool ok=true; St son[8];
  for(int i=0;i<8;i++){ Y al=x.a; if(mod==0){ int q=al/k; al%=k; x.a=q<<8|al; } else x.a=(x.a&0xff00)|(al&k); Y t=ek?((Y)x.a^c):((Y)x.a+c); if(!SET[i][t]||(i==7&&t!=kod[0])){ printf("HATA adim %d %02x\n",i,t); return; } kod[i]=t; if(bellekli) yaz(i,t); x.a=(x.a&0xff00)|(Y)(t|EKB); x.c=0; x.af=2; x.s=0; x.z=0; x.o=0; x.p=!(__builtin_popcount((Y)x.a)&1); W di=DI0+YON*(i+1); fl[i]=x; for(int j=0;j<NM;j++){ if(j==r) fl[i]=x; if(!ev<true>(x,M[j],di)){ ok=false; if(i<7||j<r) { printf("HATA2\n"); return; } break; } } if(r==NM) fl[i]=x; }
  if(bellekli) for(int i=0;i<8;i++) sil(i);
  bul++; string d; auto dn=[&](const char*ad,auto g){ for(int i=0;i<7;i++) if(g(fl[i])!=1) return; if(g(fl[7])==0){ d+=" "; d+=ad; } }; auto q=[](int v,int w){ return v==2?2:(v==w?1:0); };
  dn("js",[&](St&f){return q(f.s,1);}); dn("jns",[&](St&f){return q(f.s,0);}); dn("jz",[&](St&f){return q(f.z,1);}); dn("jnz",[&](St&f){return q(f.z,0);}); dn("jpe",[&](St&f){return q(f.p,1);}); dn("jpo",[&](St&f){return q(f.p,0);}); dn("jc",[&](St&f){return q(f.c,1);}); dn("jnc",[&](St&f){return q(f.c,0);}); dn("jo",[&](St&f){return q(f.o,1);}); dn("jno",[&](St&f){return q(f.o,0);});
  dn("ja",[&](St&f){return (f.c==2||f.z==2)?2:(!f.c&&!f.z);}); dn("jbe",[&](St&f){return (f.c==2||f.z==2)?2:(f.c||f.z);}); dn("jl",[&](St&f){return (f.s==2||f.o==2)?2:(f.s!=f.o);}); dn("jge",[&](St&f){return (f.s==2||f.o==2)?2:(f.s==f.o);}); dn("jg",[&](St&f){return (f.s==2||f.o==2||f.z==2)?2:(!f.z&&f.s==f.o);}); dn("jle",[&](St&f){return (f.s==2||f.o==2||f.z==2)?2:(f.z||f.s!=f.o);});
  // jcxz / loop: CX durumu
  bool lp=true; for(int i=0;i<7;i++) if((W)(fl[i].cx-1)==0) lp=false; if((W)(fl[7].cx-1)!=0) lp=false; if(lp) d+=" LOOP"; bool jc=true; for(int i=0;i<7;i++) if(fl[i].cx!=0) jc=false; if(fl[7].cx==0) jc=false; if(jc) d+=" JCXZ";
  if(!d.empty()) dur++; if(d.empty()&&SESSIZ) return; int top=4; for(int j=0;j<NM;j++) top+=M[j].len; printf("%s TOP=%d r=%d AX0=%04x |",d.empty()?"S":"DUR",top,r,ax0); for(int j=r;j<NM;j++) printf(" %s /",ad(M[j]).c_str()); printf(" %s 0x%02x / %s al,0x%02x / YAZ%s /",mod?"and al,":"aam",k,ek?"xor":"add",c,EKB?"":"(son beyaz)"); for(int j=0;j<r;j++) printf(" %s /",ad(M[j]).c_str()); if(!d.empty()) printf("%s (cikista AX=%04x CX=%04x SF=%d ZF=%d PF=%d CF=%d OF=%d)",d.c_str(),fl[7].a,fl[7].cx,fl[7].s,fl[7].z,fl[7].p,fl[7].c,fl[7].o); printf(" ["); for(int i=0;i<8;i++) printf("%02x%s",kod[i],i<7?" ":"]\n"); fflush(stdout); }
static inline void surdur(int r,W ax0,const St&b,int mod,int k,int ek,int c,int R,St x,int i){ // x: i. yazmadan sonraki karistirmanin ciktisi; hist yazildi (bellekliyse 0..i)
  for(i=i+1;i<8;i++){ Y al=x.a,v; W h; if(mod==0){ v=DV[k][al]; h=DQ[k][al]<<8; } else { v=al&k; h=x.a&0xff00; } Y t=ek?(v^c):(v+c); if(i==7){ if(t!=R) break; } else if(!SET[i][t]) break; if(i==7){ sonuc(r,ax0,b,mod,k,ek,c); if(bellekli) for(int j=0;j<8;j++) sil(j); return; } if(bellekli) yaz(i,t); x.a=h|(Y)(t|EKB); x.c=0; x.af=2; if(!uygula(x,0,NM,DI0+YON*(i+1))) break; }
  if(bellekli) for(int j=1;j<8;j++) sil(j); }
static void test(){ nT++; bellekli=false; for(int j=0;j<NM;j++) if(M[j].k>=M8) bellekli=true;
  for(size_t t=0;t<TOHUM.size();t++) for(int r=1;r<=NM;r++){ if(r==NM&&t){ bool ay=false; for(size_t t2=0;t2<t;t2++) if((TOHUM[t2]&255)==(TOHUM[t]&255)) ay=true; if(ay) continue; }
    St b{TOHUM[t],CX0,0,2,0,0,0,0}; if(!uygula(b,r,NM,DI0)) continue; Y u0=b.a;
    for(int R:RK){ // aam
      int eq=-1; St x1; bool iyi=false; for(int k=9;k<=KMAX;k++){ int v0=DV[k][u0],q0=DQ[k][u0]; if(q0!=eq){ eq=q0; x1=b; x1.a=(W)(q0<<8|R|EKB); x1.c=0; x1.af=2; if(bellekli) yaz(0,R); iyi=uygula(x1,0,NM,DI0+YON); } if(!iyi) continue; int v1=DV[k][(Y)x1.a]; Y c1=R^v0,c2=R-v0; if(SET[1][v1^c1]) surdur(r,TOHUM[t],b,0,k,1,c1,R,x1,0); if(bellekli) yaz(0,R); if(SET[1][(Y)(v1+c2)]) surdur(r,TOHUM[t],b,0,k,0,c2,R,x1,0); if(bellekli) yaz(0,R); }
      if(bellekli) sil(0);
      x1=b; x1.a=(b.a&0xff00)|R|EKB; x1.c=0; x1.af=2; if(bellekli) yaz(0,R); if(uygula(x1,0,NM,DI0+YON)) for(Y m:MASK){ Y v0=u0&m,v1=(Y)x1.a&m; Y c1=R^v0,c2=R-v0; if(SET[1][v1^c1]) surdur(r,TOHUM[t],b,1,m,1,c1,R,x1,0); if(bellekli) yaz(0,R); if(SET[1][(Y)(v1+c2)]) surdur(r,TOHUM[t],b,1,m,0,c2,R,x1,0); if(bellekli) yaz(0,R); }
      if(bellekli) sil(0); } } }
static void kos(vector<vector<Op>*>&L,int j){ if(j==(int)L.size()){ test(); return; } for(auto&o:*L[j]){ M[j]=o; NM=j+1; kos(L,j+1); } NM=j; }
static vector<int> liste(const char*p){ vector<int> v; while(*p){ char*e; v.push_back(strtol(p,&e,16)); p=e; if(*p) p++; } return v; }
int main(int c,char**v){ // g32 GEO "R|.. N|.. B|.. X|.. Y|.." tohumlar EKB plan [bolum kac] ; GEO: isik | dos | asagi | yukari
  string g=v[1]; if(g=="isik"){ DI0=0x8007; YON=-1; BEYAZUST=1; WPK=0xd3; BPK=0xe3; } else if(g=="dos"){ DI0=0x8007; YON=-1; BEYAZUST=1; WPK=0xd5; BPK=0xe5; } else if(g=="asagi"){ DI0=0x7f07; YON=-1; BEYAZUST=0; WPK=0xd2; BPK=0xe2; } else { DI0=0x7f00; YON=1; BEYAZUST=0; WPK=0xd2; BPK=0xe2; } if(getenv("WPK")) WPK=strtol(getenv("WPK"),0,16); if(getenv("BPK")) BPK=strtol(getenv("BPK"),0,16);
  PB=(DI0&0xff00)-0x100; for(int i=0;i<0x400;i++){ int a=PB+i; pg0[i]= g=="yukari"? ((a&0x80)?0x88:(a&8)) : g=="asagi"? (a>=0x7f08?((a&0x80)?0x88:(a&8)):-1) : (a>=0x8008?(a&0x88):-1); } memcpy(pg,pg0,sizeof pg);
  memset(SET,0,sizeof SET); vector<int> s[5]; { string z=v[2]; size_t p=0; for(int i=0;i<5;i++){ size_t e=z.find(' ',p); s[i]=liste(z.substr(p,e-p).c_str()); p=e+1; } } int ord[8]={0,1,2,3,4,2,1,0}; for(int i=0;i<8;i++) for(int x:s[ord[i]]) SET[i][x]=1; RK=s[0];
  for(int x:liste(v[3])) TOHUM.push_back(x); EKB=strtol(v[4],0,16); string pl=v[5]; int bl=c>6?atoi(v[6]):0,ka=c>7?atoi(v[7]):1; if(getenv("KMAX")) KMAX=atoi(getenv("KMAX")); SESSIZ=getenv("SESSIZ")!=0;
  kur(); vector<vector<Op>*> L; for(char h:pl) L.push_back(h=='1'?&O1:h=='2'?&O2:h=='3'?&O3:h=='w'?&OW:h=='d'?&OD:&O4); if(ka>1){ int en=0; for(int j=0;j<(int)L.size();j++) if(L[j]->size()>L[en]->size()) en=j; vector<Op>*n=new vector<Op>(); for(size_t i=bl;i<L[en]->size();i+=ka) n->push_back((*L[en])[i]); L[en]=n; }
  for(int k=1;k<128;k++) for(int u=0;u<256;u++){ DV[k][u]=u%k; DQ[k][u]=u/k; } kos(L,0); printf("#%s %s EKB=%02x %s bolum %d/%d: dizi %.0f bulunan %ld, dogal duran %ld (O1 %zu O2 %zu O3 %zu OD %zu)\n",v[1],v[2],EKB,pl.c_str(),bl,ka,nT,bul,dur,O1.size(),O2.size(),O3.size(),OD.size()); }
