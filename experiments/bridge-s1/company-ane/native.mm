#import <Foundation/Foundation.h>
#import <CoreML/CoreML.h>
#define ACCELERATE_NEW_LAPACK
#include <Accelerate/Accelerate.h>
#include <cmath>
#include <vector>
#include <algorithm>
#include <cstdio>
using namespace std;
using halfp=__fp16;
constexpr int W=352,D=128,F=256,B=64;
using Vec=vector<float>;
static inline float sig(float v){return 1.f/(1.f+expf(-v));}
static inline void gem(int m,int n,int k,const float *a,const float *b,float *c,
                       bool ta=false,bool tb=false,float scale=1,float keep=0){
 cblas_sgemm(CblasRowMajor,ta?CblasTrans:CblasNoTrans,tb?CblasTrans:CblasNoTrans,
             m,n,k,scale,a,ta?m:k,b,tb?k:n,keep,c,n);
}
static void linear(int h,int n,const halfp *x,halfp *out,const float *p){
 const float *gain=p+6144*4;
 const float A=-expf(gain[128+h]),dt=gain[144+h];
 Vec state(D*D),buf(6*B*D),dots(2*B*B);
 float *q=buf.data(),*k=q+B*D,*v=k+B*D,*delta=v+B*D,*y=delta+B*D,*tmp=y+B*D;
 float *L=dots.data(),*H=L+B*B;
 float cum[B],beta[B],decay[B];
 for(int off=0;off<n;off+=B){
  const int s=min(B,n-off);
  for(int channel=0;channel<D*3;channel++){
   int c=(channel/D)*2048+h*D+channel%D;
   const halfp *z=x+c*W; const float *w=p+c*4;
   float *dst=buf.data()+(channel/D)*B*D+channel%D;
   for(int t=0;t<s;t++){
    int i=off+t;
    float v0=w[3]*z[i]+(i>=1?w[2]*z[i-1]:0)+(i>=2?w[1]*z[i-2]:0)+(i>=3?w[0]*z[i-3]:0);
    dst[t*D]=v0*sig(v0);
   }
  }
  float sum=0;
  for(int t=0;t<s;t++){
   int i=off+t;
   float a=x[(8192+h)*W+i]+dt;
   sum+=A*(max(0.f,a)+log1pf(expf(-fabsf(a))));
   cum[t]=sum;decay[t]=expf(sum);
   beta[t]=sig(x[(8208+h)*W+i]);
   float q2=1e-6f,k2=1e-6f;
   for(int d=t*D;d<t*D+D;d++){q2+=q[d]*q[d];k2+=k[d]*k[d];}
   float qs=1/sqrtf(q2*D),ks=1/sqrtf(k2);
   for(int d=t*D;d<t*D+D;d++){q[d]*=qs;k[d]*=ks;}
  }
  // Chunked solution of the same causal Gated Delta recurrence. New state per person.
  gem(s,s,D,k,k,L,false,true);gem(s,s,D,q,k,H,false,true);
  gem(s,D,D,k,state.data(),delta);gem(s,D,D,q,state.data(),y);
  for(int i=0;i<s;i++){
   for(int j=0;j<s;j++){
    float f=j<=i?expf(cum[i]-cum[j]):0;
    L[i*s+j]=j==i?1:L[i*s+j]*f*beta[i];
    H[i*s+j]*=f;
   }
   for(int d=i*D;d<i*D+D;d++){
    delta[d]=beta[i]*(v[d]-decay[i]*delta[d]);
    y[d]*=decay[i];
   }
  }
  cblas_strsm(CblasRowMajor,CblasLeft,CblasLower,CblasNoTrans,CblasUnit,s,D,1,L,s,delta,D);
  gem(s,D,s,H,delta,y,false,false,1,1);
  if(off+s<n){
   for(int i=0;i<s;i++){
    float weight=expf(cum[s-1]-cum[i]);
    for(int d=i*D;d<i*D+D;d++)tmp[d]=delta[d]*weight;
   }
   gem(D,D,s,k,tmp,state.data(),true,false,1,decay[s-1]);
  }
  for(int i=0;i<s;i++){
   float ss=0;
   for(int d=i*D;d<i*D+D;d++)ss+=y[d]*y[d];
   float g=1/sqrtf(ss/D+1e-6f);
   for(int d=0;d<D;d++){
    int ix=(h*D+d)*W+i+off;
    float z=x[6144*W+ix];
    out[ix]=y[i*D+d]*g*gain[d]*z*sig(z);
   }
  }
 }
}
static float cosine[W][32],sine[W][32];
static void full(int h,int n,const halfp *x,halfp *out,const float *p){
 Vec vec(n*F*4),dots(n*n);
 float *q=vec.data(),*k=q+n*F,*v=k+n*F,*y=v+n*F;
 for(int t=0;t<n;t++){
  float *qt=q+t*F,*kt=k+t*F;
  float sq=0,sk=0;
  for(int d=0;d<F;d++){
   qt[d]=x[(h*2*F+d)*W+t];kt[d]=x[(4096+h/4*F+d)*W+t];
   v[t*F+d]=x[(4608+h/4*F+d)*W+t];
   sq+=qt[d]*qt[d];sk+=kt[d]*kt[d];
  }
  sq=1/sqrtf(sq/F+1e-6f);sk=1/sqrtf(sk/F+1e-6f);
  for(int d=0;d<F;d++){qt[d]*=sq*p[d];kt[d]*=sk*p[F+d];}
  for(float *z:{qt,kt})for(int d=0;d<32;d++){
   float a=z[d],b=z[d+32],c=cosine[t][d],s=sine[t][d];
   z[d]=a*c-b*s;z[d+32]=b*c+a*s;
  }
 }
 gem(n,n,F,q,k,dots.data(),false,true,1.f/16);
 for(int t=0;t<n;t++){
  float *r=dots.data()+n*t;
  float m=*max_element(r,r+t+1),sum=0;
  for(int j=0;j<=t;j++){r[j]=expf(r[j]-m);sum+=r[j];}
  for(int j=0;j<=t;j++)r[j]/=sum;
  fill(r+t+1,r+n,0);
 }
 gem(n,F,n,dots.data(),v,y);
 for(int d=0;d<F;d++)for(int t=0;t<n;t++)
  out[(h*F+d)*W+t]=y[t*F+d]*sig(x[((h*2+1)*F+d)*W+t]);
}
static MLModel *models[25];
static MLMultiArray *newBuffer(int channels){
 NSError *error=nil;
 auto a=[[MLMultiArray alloc] initWithShape:@[@1,@(channels),@1,@(W)] dataType:MLMultiArrayDataTypeFloat16 error:&error];
 if(!a)NSLog(@"%@",error);
 return a;
}
static halfp *raw(MLMultiArray *a,int c){
 if(!a||a.dataType!=MLMultiArrayDataTypeFloat16||a.count!=c*W||a.strides[1].intValue!=W||a.strides[3].intValue!=1){
   NSLog(@"unexpected layout %@ %@ %ld",a.shape,a.strides,(long)a.dataType);abort();
 }
 return (halfp*)a.dataPointer;
}
extern "C" int attach(int i,const char *path,bool cpu){
 @autoreleasepool {
  NSError *err=nil;
  auto config=[MLModelConfiguration new];
  config.computeUnits=cpu?MLComputeUnitsCPUOnly:MLComputeUnitsCPUAndNeuralEngine;
  models[i]=[MLModel modelWithContentsOfURL:[NSURL fileURLWithPath:@(path)] configuration:config error:&err];
  if(!models[i]){NSLog(@"%@",err);return -1;}
  if(i==0)for(int t=0;t<W;t++)for(int d=0;d<32;d++){
   double a=t*pow(1e7,-d/32.);
   cosine[t][d]=cos(a);sine[t][d]=sin(a);
  }
  return 0;
 }
}
extern "C" int forward(int n,const halfp *emb,const float **pars,float *hidden,double *times){
 @autoreleasepool {
  if(n>W||n<1)return -1;
  MLMultiArray *res=newBuffer(1024),*att=newBuffer(2048);
  memcpy(raw(res,1024),emb,1024*W*sizeof(halfp));
  auto a=raw(att,2048);memset(a,0,2048*W*sizeof(halfp));
  for(int i=0;i<25;i++)@autoreleasepool {
   NSError *err=nil;
   auto d=[[MLDictionaryFeatureProvider alloc] initWithDictionary:@{@"res":res,@"att":att} error:&err];
   double st=clock_gettime_nsec_np(CLOCK_UPTIME_RAW)*1e-9;
   auto reply=[models[i] predictionFromFeatures:d error:&err];
   times[0]+=clock_gettime_nsec_np(CLOCK_UPTIME_RAW)*1e-9-st;
   if(!reply){NSLog(@"%@",err);return i+1;}
   if(i)res=[reply featureValueForName:@"skip"].multiArrayValue;
   if(i==24)break;
   bool isfull=i%4==3;
   auto qkv=[reply featureValueForName:isfull?@"conv_4":@"concat_0"].multiArrayValue;
   auto data=raw(qkv,isfull?5120:8224);
   auto par=pars[i];
   st=clock_gettime_nsec_np(CLOCK_UPTIME_RAW)*1e-9;
   dispatch_apply(isfull?8:16,dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^(size_t h){
    if(isfull)full((int)h,n,data,a,par);else linear((int)h,n,data,a,par);
   });
   times[1]+=clock_gettime_nsec_np(CLOCK_UPTIME_RAW)*1e-9-st;
  }
  auto h=raw(res,1024);
  for(int d=0;d<1024;d++)hidden[d]=h[d*W+n-1];
  return 0;
 }
}
