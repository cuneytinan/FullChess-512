// Bilgisayara karşı sürümlerin alma testi ve taş değeri araması: "hiç oynamadı" işaretleriyle birlikte.
// S1; jcc next; S2; jcc nsq.r; S3 biçimi. mod 1: 1 derinlik (yalnız sıra: P < A < F < K < V; AH'yi bozan komut
// yok), mod 3: 2+ derinlik (değerler tam 1 3 3 5 11). Son sayı 1 ise boş kare de next'e gider.
// 30.12.2026 akşamki sürümün sonucu: K10 R80 P80 bos1 | shl; add 3E; jno next; dec; add E7; jno .r; xor 04  /  sub 0B; aaa
//   g++ -O2 -o /tmp/capflagscpu capflagscpu.cpp
//   /tmp/capflagscpu 1 13 4 3 3 0 1 1 ; /tmp/capflagscpu 3 14 4 3 3 0 1 1
#include <cstdio>
#include <vector>
#include <string>
#include <unordered_set>
#include <algorithm>
#include <cstring>
#include <cstdlib>
using namespace std; typedef unsigned char u8;
static bool par[256];
struct S{u8 a;u8 c,z,s,p,o,x;}; // x: AF
enum{AND,OR,XOR,ADD,SUB,CMP,ADC,SBB,TEST,AAM,SHL,SHR,SAR,ROL,ROR,RCL,RCR,NEG,NOT,INC,DEC,DAA,DAS,AAA,AAS,CMC,STC,NOP};
static const char*nm[]={"and","or","xor","add","sub","cmp","adc","sbb","test","aam","shl","shr","sar","rol","ror","rcl","rcr","neg","not","inc","dec","daa","das","aaa","aas","cmc","stc","-"};
static int len(int o){return o<=NOT?2:o==NOP?0:1;}
static bool imm(int o){return o<=AAM;}
// geçerlilik maskesi: 1 C 2 Z 4 S 8 P 16 O 32 A
static int val(int o,int v){switch(o){case AND:case OR:case XOR:case TEST:return 31;case ADD:case SUB:case CMP:case ADC:case SBB:case NEG:return 63;case AAM:return 14;
 case SHL:case SHR:case SAR:return 31;case ROL:case ROR:case RCL:case RCR:return (v&14)|1|16;case NOT:return v;case INC:case DEC:return (v&1)|32; case DAA:case DAS:return 1|2|4|8|32;case AAA:case AAS:return 1|32;case CMC:case STC:return v|1;default:return v;}}
static bool need(int o,int v){switch(o){case ADC:case SBB:case RCL:case RCR:case CMC:return v&1;case DAA:case DAS:return (v&33)==33;case AAA:case AAS:return v&32;default:return true;}}
static inline void fl(S&f,int r){f.a=r;f.z=(u8)r==0;f.s=(r>>7)&1;f.p=par[(u8)r];}
static inline S ap(int o,int k,S f){int a=f.a,r;switch(o){
 case AND:fl(f,a&k);f.c=f.o=0;return f;case OR:fl(f,a|k);f.c=f.o=0;return f;case XOR:fl(f,a^k);f.c=f.o=0;return f;
 case TEST:{u8 q=f.a;fl(f,a&k);f.a=q;f.c=f.o=0;return f;}
 case ADC:case ADD:{int c=o==ADC?f.c:0;r=a+k+c;f.o=((~(a^k)&(a^r))>>7)&1;f.x=((a&15)+(k&15)+c)>15;f.c=r>255;fl(f,r&255);return f;}
 case SBB:case SUB:case CMP:{int c=o==SBB?f.c:0;r=a-k-c;f.o=(((a^k)&(a^r))>>7)&1;f.x=((a&15)-(k&15)-c)<0;f.c=r<0;fl(f,r&255);if(o==CMP)f.a=a;return f;}
 case AAM:fl(f,k?a%k:0);return f;
 case SHL:r=(a<<1)&255;f.c=a>>7;fl(f,r);f.o=f.s^f.c;return f;case SHR:f.c=a&1;f.o=a>>7;fl(f,a>>1);return f;case SAR:f.c=a&1;f.o=0;fl(f,((signed char)a>>1)&255);return f;
 case ROL:f.a=(a<<1)|(a>>7);f.c=f.a&1;f.o=(f.a>>7)^f.c;return f;case ROR:f.a=(a>>1)|(a<<7);f.c=f.a>>7;f.o=(f.a>>7)^((f.a>>6)&1);return f;
 case RCL:{int c=f.c;f.c=a>>7;f.a=(a<<1)|c;f.o=(f.a>>7)^f.c;return f;}case RCR:{int c=f.c;f.o=(a>>7)^c;f.c=a&1;f.a=(a>>1)|(c<<7);return f;}
 case NEG:f.c=a!=0;f.x=(a&15)!=0;f.o=a==0x80;fl(f,(-a)&255);return f;case NOT:f.a=~a;return f;
 case INC:f.x=(a&15)==15;f.a=a+1;return f;case DEC:f.x=(a&15)==0;f.a=a-1;return f;
 case DAA:{int al=a,c=f.c;bool q=(a&15)>9||f.x;bool h=a>0x99||c;if(q)al+=6;f.x=q;if(h)al+=0x60;f.c=h;fl(f,al&255);return f;}
 case DAS:{int al=a,c=f.c;bool q=(a&15)>9||f.x;bool h=a>0x99||c;int cc=0;if(q){cc=al<6;al-=6;}f.x=q;if(h)al-=0x60;f.c=h||(q&&cc);fl(f,al&255);return f;}
 case AAA:{bool q=(a&15)>9||f.x;if(q)f.a=(a+6)&15;else f.a=a&15;f.c=f.x=q;return f;}case AAS:{bool q=(a&15)>9||f.x;if(q)f.a=(a-6)&15;else f.a=a&15;f.c=f.x=q;return f;}
 case CMC:f.c^=1;return f;case STC:f.c=1;return f;default:return f;}}
static unsigned conds(const S&f){unsigned b=0;auto t=[&](int j,bool v){b|=1u<<(v?j:j+1);};t(0,f.c);t(2,f.z);t(4,f.s);t(6,f.p);t(8,f.o);t(10,f.c||f.z);t(12,f.s!=f.o);t(14,f.z||f.s!=f.o);return b;}
static unsigned cvalid(int v){unsigned b=0;if(v&1)b|=3;if(v&2)b|=3<<2;if(v&4)b|=3<<4;if(v&8)b|=3<<6;if(v&16)b|=3<<8;if((v&3)==3)b|=3<<10;if((v&20)==20)b|=3<<12;if((v&22)==22)b|=3<<14;return b;}
static const char*cn[]={"c","nc","z","nz","s","ns","pe","po","o","no","be","a","l","ge","le","g"};
struct Op{int o,k;};static vector<Op> two,one;
typedef vector<Op> Q;static vector<Q> seqs[5];
static string str(const Q&q){string r;char b[24];for(auto&o:q){if(imm(o.o))sprintf(b,"%s %02X; ",nm[o.o],o.k);else sprintf(b,"%s; ",nm[o.o]);r+=b;}return r;}
int main(int ac,char**av){
 for(int i=0;i<256;i++)par[i]=!(__builtin_popcount(i)&1);
 int mode=atoi(av[1]);int maxb=atoi(av[2]);int s1max=atoi(av[3]);int s2max=atoi(av[4]);int s3max=atoi(av[5]);int part=atoi(av[6]),parts=atoi(av[7]);
 for(int o=0;o<NOP;o++){if(mode==1&&(o==AAA||o==AAS||o==AAM))continue;if(len(o)==1)one.push_back({o,0});else if(imm(o)){for(int k=(o==AAM?2:0);k<256;k++)two.push_back({o,k});}else two.push_back({o,0});}
 seqs[0].push_back({});for(auto&a:one)seqs[1].push_back({a});for(auto&a:two)seqs[2].push_back({a});for(auto&a:one)for(auto&b:one)seqs[2].push_back({a,b});
 for(auto&a:one)for(auto&b:two){seqs[3].push_back({a,b});seqs[3].push_back({b,a});}for(auto&a:one)for(auto&b:one)for(auto&c:one)seqs[3].push_back({a,b,c});
 for(auto&a:two)for(auto&b:two){if(a.o==TEST||a.o==CMP){if(b.o!=ADC&&b.o!=SBB&&b.o!=RCL&&b.o!=RCR)continue;}seqs[4].push_back({a,b});}
 for(auto&a:one)for(auto&b:one)for(auto&c:two){seqs[4].push_back({a,b,c});seqs[4].push_back({a,c,b});seqs[4].push_back({c,a,b});}
 fprintf(stderr,"%zu %zu %zu %zu\n",seqs[1].size(),seqs[2].size(),seqs[3].size(),seqs[4].size());


 enum{P,N,B,R,Q,K};int c[6]={4,5,2,3,6,1}; int emp0=atoi(av[8]); vector<int> frs=mode==1?vector<int>{0xFF}:vector<int>{0xC7,0xCF,0xD7,0x8F,0xDF};
 vector<vector<int>> fs;vector<int> sub={0x10,0x40,0x50,0x80,0x90,0xC0,0xD0};
 for(int fk:sub)for(int fr:sub)for(int fp:{0x80,0x90,0xC0,0xD0}){vector<int> ex;for(int cb:{0,0x20}){int pw=c[P]|(cb?8:0);for(int t:{B,N,R,K,Q})ex.push_back(c[t]|cb);ex.push_back(pw|cb);ex.push_back(pw|cb|fp);ex.push_back(c[R]|cb|fr);ex.push_back(c[K]|cb|fk);}
   int D=((c[R]|fr)-(c[K]|fk))&255;bool any=false;for(int e:{-1,1}){bool ok=true;for(int x:ex)for(int o=0;o<2;o++){if(o&&(x&0xDF)==(c[K]|fk))continue;int y=(x+D+(o?0:e))&255;if(y==0xFF||y==0||find(ex.begin(),ex.end(),y)!=ex.end())ok=false;}any|=ok;}if(any)fs.push_back({fk,fr,fp});}
 stable_sort(fs.begin(),fs.end(),[](const vector<int>&a,const vector<int>&b){auto w=[](const vector<int>&v){return __builtin_popcount(v[0])+__builtin_popcount(v[1])+__builtin_popcount(v[2]);};return w(a)<w(b);});
 fprintf(stderr,"%zu işaret kümesi\n",fs.size());
 for(int fr0:frs){
  auto build=[&](int fk,int fr,int fp,vector<u8>&nx,vector<u8>&en,vector<int>&tv,vector<u8>&kg){nx.clear();en.clear();kg.clear();tv.clear();
   for(int ch=0;ch<2;ch++){for(int own=0;own<2;own++)for(int t=0;t<6;t++){bool wh=(ch==0)==(own==1);int f=t==K?fk:t==R?fr:t==P?fp:0;for(int u=0;u<(f?2:1);u++){u8 x=c[t]|(own?0:0x20)|((t==P&&!wh)?8:0)|(u?f:0);
      if(own)nx.push_back(x);else if(t==K)kg.push_back(x);else{int v=mode==1?(ch?t:-1):(t==P?1:t==N?3:t==B?3:t==R?5:11);bool dup=false;for(size_t i=0;i<en.size();i++)if(en[i]==x){dup=true;if(v>=0)tv[i]=v;}if(!dup){en.push_back(x);tv.push_back(v);}}}}
     nx.push_back(fr0^(ch?0x20:0));if(emp0)nx.push_back(ch?0x20:0);}
   for(auto*v:{&nx,&kg}){sort(v->begin(),v->end());v->erase(unique(v->begin(),v->end()),v->end());}};
  vector<u8> nx,en,kg;vector<int> tv;build(0,0,0,nx,en,tv,kg);vector<u8> all=nx;all.insert(all.end(),en.begin(),en.end());all.insert(all.end(),kg.begin(),kg.end());int nn=nx.size(),nt=all.size();
  vector<pair<int,int>> pass;for(int b1=1;b1<=s1max;b1++)for(size_t qi=0;qi<seqs[b1].size();qi++){auto&q1=seqs[b1][qi];bool ok=true;int vv=31;for(auto&o:q1){if(!need(o.o,vv)){ok=false;break;}vv=val(o.o,vv);}if(!ok)continue;
    unsigned jn=cvalid(vv),je=0;bool dead=false;for(int i=0;i<nt;i++){S f;memset(&f,0,sizeof f);fl(f,all[i]);for(auto&o:q1)f=ap(o.o,o.k,f);unsigned cc=conds(f);if(i<nn)jn&=cc;else je|=cc;if(!(jn&~je)){dead=true;break;}}if(!dead)pass.push_back({b1,(int)qi});}
  fprintf(stderr,"F%02X: %zu S1\n",fr0,pass.size());
  for(auto&F:fs){int fk=F[0],fr=F[1],fp=F[2];build(fk,fr,fp,nx,en,tv,kg);all=nx;all.insert(all.end(),en.begin(),en.end());all.insert(all.end(),kg.begin(),kg.end());nn=nx.size();int ne=en.size();nt=all.size();
   vector<pair<u8,bool>> mv;for(int w=0;w<2;w++)for(int t=0;t<6;t++){int m=c[t]|(w?0:0x20)|((t==P&&!w)?8:0);bool sl=t==B||t==R||t==Q;mv.push_back({(u8)m,sl});int f=t==K?fk:t==R?fr:t==P?fp:0;if(f)mv.push_back({(u8)(m|f),sl});}
   auto contok=[&](const vector<u8>&V,int&mm,int&kk){for(int m=1;m<256;m++){int k=-1;bool ok=true;for(auto&x:mv)if(x.second){int q=x.first&m;if(k<0)k=q;else if(k!=q){ok=false;break;}}if(!ok)continue;for(auto&x:mv){if(!x.second&&(x.first&m)==k){ok=false;break;}for(u8 v:V)if(((x.first|v)&m)==k){ok=false;break;}if(!ok)break;}if(ok){mm=m;kk=k;return true;}}return false;};
   unordered_set<string> seen1,seen2;long cnt=0;int best=99,sh=0;
   for(auto&pq:pass){int b1=pq.first;auto&q1=seqs[b1][pq.second];int vv=31;for(auto&o:q1)vv=val(o.o,vv);
    S st[64];unsigned jn=cvalid(vv),je=0;bool dead=false;for(int i=0;i<nt;i++){S f;memset(&f,0,sizeof f);fl(f,all[i]);for(auto&o:q1)f=ap(o.o,o.k,f);st[i]=f;unsigned cc=conds(f);if(i<nn)jn&=cc;else je|=cc;if(!(jn&~je)){dead=true;break;}}
    if(dead)continue;unsigned g=jn&~je;if(!g)continue;int j1=__builtin_ctz(g);
    string key((char*)(st+nn),sizeof(S)*(nt-nn));key+=char(vv);if(!seen1.insert(key).second)continue;
    for(int b2=0;b2<=s2max&&b1+b2+4<=maxb;b2++)for(auto&q2:seqs[b2]){ int w=vv;bool ok2=true;for(auto&o:q2){if(!need(o.o,w)){ok2=false;break;}w=val(o.o,w);}if(!ok2||!(w&1)||!(w&2))continue;
      S s2[64];unsigned kj=cvalid(w),ej=0;bool bad=false;for(int i=nt-1;i>=nn;i--){S f=st[i];for(auto&o:q2)f=ap(o.o,o.k,f);s2[i]=f;unsigned cc=conds(f);if(i>=nn+ne){if(!f.c||f.z){bad=true;break;}kj&=cc;}else ej|=cc;if(!(kj&~ej)){bad=true;break;}}
      if(bad)continue;unsigned g2=kj&~ej;if(!g2)continue;int j2=__builtin_ctz(g2);
      string k2((char*)(s2+nn),sizeof(S)*ne);k2+=char(w);k2+=char(b1+b2);if(!seen2.insert(k2).second)continue;
      for(int b3=0;b3<=s3max;b3++){int b=b1+b2+b3+4;if(b>maxb)break;for(auto&q3:seqs[b3]){u8 V[64];bool ok3=true;int lo[5],hi[5];for(int i=0;i<5;i++)lo[i]=999,hi[i]=-999;
        for(int i=nn;i<nn+ne&&ok3;i++){S f=s2[i];int uu=w;for(auto&o:q3){if(!need(o.o,uu)){ok3=false;break;}uu=val(o.o,uu);f=ap(o.o,o.k,f);}V[i-nn]=f.a;int t=tv[i-nn];
          if(mode==1){int x=(signed char)f.a;if(t<0){if(!f.a)ok3=false;}else{if(x<=0)ok3=false;if(x<lo[t])lo[t]=x;if(x>hi[t])hi[t]=x;if(lo[t]!=hi[t])ok3=false;}}else if(f.a!=t)ok3=false;}
        if(ok3&&mode==1)for(int i=0;i<4;i++)if(lo[i]>=lo[i+1])ok3=false;
        if(!ok3)continue;int mm=0,kk=0;if(mode==1){vector<u8> VV(V,V+ne);if(!contok(VV,mm,kk))continue;}
        cnt++;if(b<best||(b==best&&sh<2)){if(b<best)sh=0;sh++;best=b;printf("%d K%02X R%02X P%02X F%02X bos%d | %sj%s next; %sj%s .r; %s | and %02X sub %02X\n",b,fk,fr,fp,fr0,emp0,str(q1).c_str(),cn[j1],str(q2).c_str(),cn[j2],str(q3).c_str(),mm,kk);fflush(stdout);}}}
    }}
   if(cnt)fprintf(stderr,"K%02X R%02X P%02X F%02X: %ld en az %d\n",fk,fr,fp,fr0,cnt,best);
  }
  fprintf(stderr,"F%02X bitti\n",fr0);
 }
}
