// One inference at a time. No dispatch pool, no mutable per-person cache.
#import <CoreML/CoreML.h>
#import <Accelerate/Accelerate.h>
#include <algorithm>
#include <cmath>
#include <vector>
#include <sys/resource.h>
#include <stdexcept>

namespace {
using Matrix = std::vector<float>;
using H = __fp16;
constexpr int N=352, D=128, C=48;
MLModel *blocks[25];
long long allowance;

bool room() {
    rusage u{};
    return !getrusage(RUSAGE_SELF,&u) && u.ru_maxrss < allowance;
}

float sigmoid(float x) { return 1.f/(1.f+expf(-x)); }
float normalize(float *v,int n,float eps,float scale=1.f) {
    float norm=cblas_sdot(n,v,1,v,1);
    float gain=scale/sqrtf(norm+eps);
    cblas_sscal(n,gain,v,1);
    return gain;
}

void mat(int r,int s,int c,const float *a,const float *b,float *out,
         bool trA=false,bool trB=false,float alpha=1,float beta=0) {
    cblas_sgemm(CblasRowMajor,trA?CblasTrans:CblasNoTrans,trB?CblasTrans:CblasNoTrans,
                r,c,s,alpha,a,trA?r:s,b,trB?s:c,beta,out,c);
}

// Solve the causal delta updates in tiles. During an update only the prefix
// of keys is visible. state is local to this head and this call.
void recurrent(const H *x,H *context,const float *coeff,int n) {
    const float *gamma=coeff+6144*4;
    Matrix q(C*D),k(C*D),v(C*D),diff(C*D),read(C*D),cross(C*C),kernel(C*C);
    float prefix[C],gain[C];
    for(int h=0;h<16;h++) {
        Matrix state(D*D,0);
        for(int base=0;base<n;base+=C) {
            int rows=std::min(C,n-base);
            for(int d=0;d<3*D;d++) {
                int channel=(d/D)*2048+h*D+d%D;
                auto values=x+channel*N;
                float *target=d<D?q.data():d<2*D?k.data():v.data();
                for(int j=0;j<rows;j++) {
                    float z=0;
                    for(int t=0;t<4 && t<=base+j;t++) z+=coeff[channel*4+3-t]*values[base+j-t];
                    target[j*D+d%D]=z*sigmoid(z);
                }
            }
            for(int j=0;j<rows;j++) {
                float a=x[(8192+h)*N+base+j]+gamma[144+h];
                float step=-expf(gamma[128+h])*(std::max(a,0.f)+log1pf(expf(-fabsf(a))));
                prefix[j]=step+(j?prefix[j-1]:0);
                gain[j]=sigmoid(x[(8208+h)*N+base+j]);
                normalize(q.data()+j*D,D,1e-6f,1.f/sqrtf(D));
                normalize(k.data()+j*D,D,1e-6f);
            }
            mat(rows,D,rows,k.data(),k.data(),kernel.data(),false,true);
            mat(rows,D,rows,q.data(),k.data(),cross.data(),false,true);
            mat(rows,D,D,k.data(),state.data(),diff.data());
            mat(rows,D,D,q.data(),state.data(),read.data());
            for(int j=0;j<rows;j++) {
                for(int l=0;l<rows;l++) {
                    float weight=l>j?0:expf(prefix[j]-prefix[l]);
                    kernel[j*rows+l]*=weight*gain[j];
                    cross[j*rows+l]*=weight;
                }
                float old=expf(prefix[j]);
                for(int i=j*D;i<(j+1)*D;i++) {
                    read[i]*=old;
                    diff[i]=gain[j]*(v[i]-old*diff[i]);
                }
            }
            cblas_strsm(CblasRowMajor,CblasLeft,CblasLower,CblasNoTrans,CblasUnit,
                        rows,D,1,kernel.data(),rows,diff.data(),D);
            mat(rows,rows,D,cross.data(),diff.data(),read.data(),false,false,1,1);
            for(int j=0;j<rows;j++) {
                normalize(read.data()+j*D,D,D*1.e-6f,sqrtf(D));
                for(int i=0;i<D;i++) {
                    int dest=(h*D+i)*N+base+j;
                    float z=x[6144*N+dest];
                    context[dest]=read[j*D+i]*gamma[i]*z*sigmoid(z);
                }
                cblas_sscal(D,expf(prefix[rows-1]-prefix[j]),diff.data()+j*D,1);
            }
            if(base+rows<n) mat(D,rows,D,k.data(),diff.data(),state.data(),true,false,1,expf(prefix[rows-1]));
        }
    }
}

void attention(const H *x,H *context,const float *coeff,int n) {
    constexpr int dim=256;
    Matrix query(n*dim),key(n*dim),value(n*dim),probs(n*n),read(n*dim);
    for(int h=0;h<8;h++) {
        for(int j=0;j<n;j++) {
            for(int branch=0;branch<2;branch++) {
                int start=branch?4096+(h/4)*dim:h*512;
                float *row=(branch?key:query).data()+j*dim;
                for(int i=0;i<dim;i++) row[i]=x[(start+i)*N+j];
                normalize(row,dim,dim*1.e-6f,16);
                for(int i=0;i<dim;i++) row[i]*=coeff[branch*dim+i];
                for(int i=0;i<32;i++) {
                    float phase=j*pow(1.e7,-i/32.0),cs=cosf(phase),sn=sinf(phase);
                    float a=row[i],b=row[i+32];
                    row[i]=a*cs-b*sn;
                    row[i+32]=b*cs+a*sn;
                }
            }
            for(int i=0;i<dim;i++) value[j*dim+i]=x[(4608+h/4*dim+i)*N+j];
        }
        mat(n,dim,n,query.data(),key.data(),probs.data(),false,true,1.f/16);
        for(int j=0;j<n;j++) {
            float *p=probs.data()+j*n;
            float top=*std::max_element(p,p+j+1),total=0;
            for(int i=0;i<=j;i++) total+=p[i]=expf(p[i]-top);
            cblas_sscal(j+1,1/total,p,1);
            std::fill(p+j+1,p+n,0);
        }
        mat(n,n,dim,probs.data(),value.data(),read.data());
        for(int i=0;i<dim;i++) for(int j=0;j<n;j++)
            context[(h*dim+i)*N+j]=read[j*dim+i]*sigmoid(x[(512*h+256+i)*N+j]);
    }
}

MLMultiArray *tensor(int d) {
    return [[MLMultiArray alloc] initWithShape:@[@1,@(d),@1,@(N)]
        dataType:MLMultiArrayDataTypeFloat16 error:nil];
}

H *storage(MLMultiArray *a,int d) {
    if(!a || a.dataType!=MLMultiArrayDataTypeFloat16 || a.count!=d*N ||
       a.strides.count!=4 || a.strides[1].intValue!=N || a.strides[3].intValue!=1)
        throw std::runtime_error("layout");
    return static_cast<H *>(a.dataPointer);
}
}

extern "C" int open_graphs(const char *folder,long long bytes) {
    @autoreleasepool {
        allowance=bytes;
        MLModelConfiguration *configuration=[MLModelConfiguration new];
        configuration.computeUnits=MLComputeUnitsCPUAndNeuralEngine;
        for(int i=0;i<=24;i++) {
            NSURL *url=[NSURL fileURLWithPath:[NSString stringWithFormat:@"%s/block%d.mlmodelc",folder,i]];
            blocks[i]=[MLModel modelWithContentsOfURL:url configuration:configuration error:nil];
            if(!blocks[i] || !room()) return -1;
        }
        return 0;
    }
}

extern "C" int read_hidden(int n,const H *tokens,const float *coeff,float *answer) {
    if(n<1 || n>N) return -1;
    try {
        @autoreleasepool {
            MLMultiArray *hidden=tensor(1024), *context=tensor(2048);
            memcpy(storage(hidden,1024),tokens,1024*N*sizeof(H));
            H *output=storage(context,2048);
            memset(output,0,2048*N*sizeof(H));
            for(int i=0;i<=24;i++) @autoreleasepool {
                auto fields=[[MLDictionaryFeatureProvider alloc] initWithDictionary:
                             @{@"hidden":hidden,@"context":context} error:nil];
                id<MLFeatureProvider> result=[blocks[i] predictionFromFeatures:fields error:nil];
                if(!result || !room()) return -2;
                if(i) hidden=[result featureValueForName:@"residual"].multiArrayValue;
                if(i==24) break;
                bool full=i%4==3;
                auto features=storage([result featureValueForName:@"features"].multiArrayValue,full?5120:8224);
                if(full) attention(features,output,coeff,n);
                else recurrent(features,output,coeff,n);
                coeff+=full?512:24736;
            }
            auto last=storage(hidden,1024);
            for(int i=0;i<1024;i++) answer[i]=last[i*N+n-1];
        }
        return 0;
    } catch (...) { return -3; }
}
