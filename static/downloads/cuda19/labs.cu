// Gfit | CUDA dataflow labs. Reconstructed examples, not historical timing code.
// nvcc -std=c++17 -O2 -lineinfo labs.cu -lcublas -o labs
#include <cuda_runtime.h>
#include <cublas_v2.h>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <numeric>
#include <vector>
using std::vector;
#define CHECK(x) do { cudaError_t e_=(x); if(e_!=cudaSuccess){ \
    fprintf(stderr,"%d: %s: %s\n",__LINE__,#x,cudaGetErrorString(e_)); exit(1); } } while(0)
#define REQUIRE(x) do {if(!(x)){fprintf(stderr,"%d: %s\n",__LINE__,#x);exit(2);}} while(0)

template<class T, bool Host=false> struct Buffer {
    T* p=nullptr;
    explicit Buffer(size_t n) {
        if constexpr(Host){ CHECK(cudaMallocHost(&p,n*sizeof(T))); }
        else { CHECK(cudaMalloc(&p,n*sizeof(T))); }
    }
    Buffer(const Buffer&)=delete;
    Buffer& operator=(const Buffer&)=delete;
    ~Buffer(){ if constexpr(Host){ CHECK(cudaFreeHost(p)); } else { CHECK(cudaFree(p)); } }
};
template<class T> void upload(T* d,const vector<T>& h) {
    CHECK(cudaMemcpy(d,h.data(),h.size()*sizeof(T),cudaMemcpyHostToDevice));
}
template<class T> void verify(const T* d,const vector<T>& ref){
    vector<T> h(ref.size());
    CHECK(cudaMemcpy(h.data(),d,h.size()*sizeof(T),cudaMemcpyDeviceToHost));
    for(size_t i=0;i<h.size();++i) if(h[i]!=ref[i]){
        fprintf(stderr,"mismatch at %zu : %g vs %g\n",i,double(h[i]),double(ref[i])); exit(3);
    }
}
// Default stream only. 'run' enqueues one complete operation.
template<class F> float bench(F run,int repeats){
    cudaEvent_t start,stop;
    CHECK(cudaEventCreate(&start)); CHECK(cudaEventCreate(&stop));
    for(int i=0;i<5;++i)run();
    CHECK(cudaGetLastError()); CHECK(cudaDeviceSynchronize());
    CHECK(cudaEventRecord(start));
    for(int i=0;i<repeats;++i)run();
    CHECK(cudaEventRecord(stop)); CHECK(cudaGetLastError());
    CHECK(cudaEventSynchronize(stop));
    float ms=0; CHECK(cudaEventElapsedTime(&ms,start,stop));
    CHECK(cudaEventDestroy(start)); CHECK(cudaEventDestroy(stop));
    return ms/repeats;
}

__global__ void add7(int* d,int len){
    int i=blockDim.x*blockIdx.x+threadIdx.x;
    if(i<len)d[i]+=7;
}
struct Slot{
    Buffer<int,true> in,out;
    Buffer<int> device;
    cudaStream_t s;
    cudaEvent_t done;
    int begin=0,len=0;
    explicit Slot(int cap):in(cap),out(cap),device(cap){
        CHECK(cudaStreamCreateWithFlags(&s,cudaStreamNonBlocking));
        CHECK(cudaEventCreateWithFlags(&done,cudaEventDisableTiming));
    }
    void finish(vector<int>& result){
        if(!len)return;
        CHECK(cudaEventSynchronize(done));
        std::copy_n(out.p,len,result.data()+begin);
        len=0;
    }
    void submit(int b,int n){
        REQUIRE(len==0); begin=b;len=n;
        for(int i=0;i<len;++i)in.p[i]=(begin+i)%17-8;
        size_t bytes=len*sizeof(int);
        CHECK(cudaMemcpyAsync(device.p,in.p,bytes,cudaMemcpyHostToDevice,s));
        add7<<<(len+127)/128,128,0,s>>>(device.p,len);
        CHECK(cudaGetLastError());
        CHECK(cudaMemcpyAsync(out.p,device.p,bytes,cudaMemcpyDeviceToHost,s));
        CHECK(cudaEventRecord(done,s));
    }
    ~Slot(){CHECK(cudaStreamSynchronize(s));CHECK(cudaEventDestroy(done));CHECK(cudaStreamDestroy(s));}
};
void pipeline(int n,int cap){
    REQUIRE(cap>0);
    Slot a(cap),b(cap);
    vector<int> h(n,-999);
    for(int i=0,id=0;i<n;i+=cap,++id){
        Slot& slot=(id%2)?b:a;
        slot.finish(h);
        slot.submit(i,std::min(cap,n-i));
    }
    a.finish(h);b.finish(h);
    for(int i=0;i<n;++i) REQUIRE(h[i]==i%17-1);
}

constexpr int T=128;
template<class V> __device__ V warp_sum(V x){
    int lane=threadIdx.x%32;
    for(int offset=16;offset;offset/=2){
        V other=__shfl_down_sync(0xffffffffu,x,offset);
        if(lane<offset)x+=other;
    }
    return x;
}
template<bool Hybrid> __global__ void reduce(const int* src,int* dst,int n){
    int t=threadIdx.x,i=blockIdx.x*T+t;
    int v=i<n?src[i]:0;
    if constexpr(Hybrid){
        __shared__ int sums[T/32];
        int lane=t%32,w=t/32;
        v=warp_sum(v);
        if(lane==0)sums[w]=v;
        __syncthreads();
        if(w==0){
            v=warp_sum(lane<T/32?sums[lane]:0);
            if(t==0)dst[blockIdx.x]=v;
        }
    }else{
        __shared__ int p[T];
        p[t]=v; __syncthreads();
        for(int stride=T/2;stride;stride/=2){
            if(t<stride)p[t]+=p[t+stride];
            __syncthreads();
        }
        if(!t)dst[blockIdx.x]=p[0];
    }
}
template<bool Hybrid> void sum_case(int n,int repeats){
    if(!n){puts("sum(empty) = 0 (host)");return;}
    vector<int> h(n);
    for(int i=0;i<n;++i)h[i]=i%17-8;
    const int cap=(n+T-1)/T;
    Buffer<int> input(n),a(cap),b(cap);
    upload(input.p,h);
    auto run=[&](){
        int count=n;
        const int* src=input.p;
        int* dst=a.p;
        while(count>1){
            int blocks=(count+T-1)/T;
            reduce<Hybrid><<<blocks,T>>>(src,dst,count);
            count=blocks;src=dst;dst=(dst==a.p)?b.p:a.p;
        }
        return src;
    };
    const int* result=run();CHECK(cudaGetLastError());
    verify(result,vector<int>{std::accumulate(h.begin(),h.end(),0)});
    if(repeats && n>1)printf("sum n=%d %s %.6f ms\n",n,Hybrid?"hybrid":"shared",bench(run,repeats));
}

struct View{
    const float* p;
    int rows,cols,rs,cs;
    __host__ __device__ float at(int r,int c)const{return p[r*rs+c*cs];}
    View transpose()const{return {p,cols,rows,cs,rs};}
};
__global__ void naive(View a,View b,float* c,int ldc){
    int r=blockIdx.y*blockDim.y+threadIdx.y,j=blockIdx.x*blockDim.x+threadIdx.x;
    if(r>=a.rows||j>=b.cols)return;
    float v=0;
    for(int k=0;k<a.cols;++k)v+=a.at(r,k)*b.at(k,j);
    c[r*ldc+j]=v;
}
constexpr int S=16;
__global__ void tiled(View a,View b,float* c,int ldc){
    __shared__ float A[S][S],B[S][S];
    int x=threadIdx.x,y=threadIdx.y,r=blockIdx.y*S+y,j=blockIdx.x*S+x;
    float v=0;
    for(int base=0;base<a.cols;base+=S){
        A[y][x]=(r<a.rows && base+x<a.cols)?a.at(r,base+x):0;
        B[y][x]=(base+y<b.rows && j<b.cols)?b.at(base+y,j):0;
        __syncthreads();
        for(int k=0;k<S;++k)v+=A[y][k]*B[k][x];
        __syncthreads();
    }
    if(r<a.rows && j<b.cols)c[r*ldc+j]=v;
}
void gemm(cublasHandle_t handle,int M,int N,int K,int pad){
    int sa=K+pad,sb=N+pad,sc=N+pad;
    vector<float> a(M*sa,99),b(K*sb,99),bt(N*sa,99),empty(M*sc,-777),ref=empty;
    for(int r=0;r<M;++r)for(int k=0;k<K;++k)a[r*sa+k]=(r+3*k)%7-3;
    for(int k=0;k<K;++k)for(int j=0;j<N;++j)bt[j*sa+k]=b[k*sb+j]=(k+2*j)%5-2;
    for(int r=0;r<M;++r)for(int j=0;j<N;++j){
        float v=0;
        for(int k=0;k<K;++k)v+=a[r*sa+k]*b[k*sb+j];
        ref[r*sc+j]=v;
    }
    Buffer<float> A(a.size()),B(b.size()),BT(bt.size()),C(empty.size());
    upload(A.p,a);upload(B.p,b);upload(BT.p,bt);
    View av{A.p,M,K,sa,1},bv{B.p,K,N,sb,1},btv{BT.p,N,K,sa,1};
    dim3 block(S,S),grid((N+S-1)/S,(M+S-1)/S);
    for(View v:{bv,btv.transpose()}){
        REQUIRE(av.cols==v.rows);
        upload(C.p,empty);naive<<<grid,block>>>(av,v,C.p,sc);CHECK(cudaGetLastError());verify(C.p,ref);
        upload(C.p,empty);tiled<<<grid,block>>>(av,v,C.p,sc);CHECK(cudaGetLastError());verify(C.p,ref);
    }
    upload(C.p,empty);
    const float one=1,zero=0;
    REQUIRE(cublasSgemm(handle,CUBLAS_OP_N,CUBLAS_OP_N,N,M,K,
        &one,B.p,sb,A.p,sa,&zero,C.p,sc)==CUBLAS_STATUS_SUCCESS);
    verify(C.p,ref);
}

template<int Pad> __global__ void trans(const float* a,float* b,int H,int W){
    __shared__ float tile[32][32+Pad];
    int x=threadIdx.x,y=threadIdx.y;
    int c=blockIdx.x*32+x,r=blockIdx.y*32+y;
    for(int j=0;j<32;j+=8)if(r+j<H && c<W)tile[y+j][x]=a[(r+j)*W+c];
    __syncthreads();
    c=blockIdx.y*32+x;r=blockIdx.x*32+y;
    for(int j=0;j<32;j+=8)if(r+j<W && c<H)b[(r+j)*H+c]=tile[x][y+j];
}
template<int Pad> void transpose_case(int H,int W,int repeats){
    vector<float> a(H*W),b(H*W);
    for(int r=0;r<H;++r)for(int c=0;c<W;++c)b[c*H+r]=a[r*W+c]=float(r*W+c);
    Buffer<float> A(H*W),B(H*W);upload(A.p,a);
    auto run=[&](){trans<Pad><<<dim3((W+31)/32,(H+31)/32),dim3(32,8)>>>(A.p,B.p,H,W);};
    run();CHECK(cudaGetLastError());verify(B.p,b);
    if(repeats)printf("transpose %dx%d pad=%d %.6f ms\n",H,W,Pad,bench(run,repeats));
}
template<bool Fused> __global__ void bias_add(const float* x,const float* bias,float* y,int n,int cols){
    int i=blockIdx.x*blockDim.x+threadIdx.x;
    if(i<n){
        float v=x[i]+bias[i%cols];
        y[i]=Fused?fmaxf(v,0.f):v;
    }
}
__global__ void relu(const float* t,float* y,int n){
    int i=blockIdx.x*blockDim.x+threadIdx.x;
    if(i<n)y[i]=fmaxf(t[i],0.f);
}
void fusion(int rows,int cols,int repeats){
    int n=rows*cols,g=(n+255)/256;
    vector<float> x(n),bias(cols),ref(n);
    for(int i=0;i<cols;++i)bias[i]=i%7-3;
    for(int i=0;i<n;++i){x[i]=i%17-8;ref[i]=std::max(0.f,x[i]+bias[i%cols]);}
    Buffer<float> X(n),B(cols),Tmp(n),Y(n),Z(n);upload(X.p,x);upload(B.p,bias);
    auto split=[&](){bias_add<false><<<g,256>>>(X.p,B.p,Tmp.p,n,cols);relu<<<g,256>>>(Tmp.p,Y.p,n);};
    auto fused=[&](){bias_add<true><<<g,256>>>(X.p,B.p,Z.p,n,cols);};
    split();fused();CHECK(cudaGetLastError());verify(Y.p,ref);verify(Z.p,ref);
    if(repeats){
        float a=bench(split,repeats),b=bench(fused,repeats);
        printf("bias+relu %dx%d split %.6f ms fused %.6f ms %.3fx\n",rows,cols,a,b,a/b);
    }
}
// Additional worked example for this article. One block per dot product.
// Launch exactly T=128 threads. A and B must have matching inner dimensions.
__global__ void dot_blocks(View a, View b, float* c) {
    __shared__ float sums[T/32];
    int row=blockIdx.y, col=blockIdx.x;
    int t=threadIdx.x, lane=t%32, w=t/32;
    float v=0;
    for(int k=t;k<a.cols;k+=T) v+=a.at(row,k)*b.at(k,col);
    v=warp_sum(v);
    if(lane==0) sums[w]=v;
    __syncthreads();
    if(w==0){
        float total=warp_sum(lane<T/32?sums[lane]:0.f);
        if(lane==0) c[row*b.cols+col]=total;
    }
}

// Three independent input cases. Changing a multiplier is safe; skipping a
// producer before a block barrier would not be a valid control experiment.
void trace_output(float a19, float a32) {
    constexpr int M=17,N=19,K=33,n=M*N,idx=3*N+18;
    Buffer<float,true> ha(M*K),hb(K*N),bias(N),hc(n),hy(n);
    std::fill_n(ha.p,M*K,0.f);
    std::fill_n(hb.p,K*N,0.f);
    std::fill_n(bias.p,N,0.f);
    ha.p[3*K+19]=a19; hb.p[19*N+18]=3;
    ha.p[3*K+32]=a32; hb.p[32*N+18]=1;
    bias.p[18]=-5;
    // Unrelated row and column guard against using a single fixed index.
    ha.p[1*K+5]=3; hb.p[5*N+2]=4; bias.p[2]=1;
    Buffer<float> A(M*K),AT(K*M),B(K*N),D(N),C(n),Tmp(n),Y(n);
    cudaStream_t s;
    cudaEvent_t ready;
    CHECK(cudaStreamCreateWithFlags(&s,cudaStreamNonBlocking));
    CHECK(cudaEventCreateWithFlags(&ready,cudaEventDisableTiming));
    CHECK(cudaMemcpyAsync(A.p,ha.p,M*K*sizeof(float),cudaMemcpyHostToDevice,s));
    CHECK(cudaMemcpyAsync(B.p,hb.p,K*N*sizeof(float),cudaMemcpyHostToDevice,s));
    CHECK(cudaMemcpyAsync(D.p,bias.p,N*sizeof(float),cudaMemcpyHostToDevice,s));
    View av{A.p,M,K,K,1},bv{B.p,K,N,N,1};
    dim3 grid((N+S-1)/S,(M+S-1)/S),block(S,S);
    const char* names[]={"naive+split","tiled+fused","AT-view+tiled+fused","dot-blocks+fused"};
    for(int mode=0;mode<4;++mode){
        CHECK(cudaMemsetAsync(C.p,0xff,n*sizeof(float),s));
        CHECK(cudaMemsetAsync(Y.p,0xff,n*sizeof(float),s));
        if(mode==0){
            naive<<<grid,block,0,s>>>(av,bv,C.p,N);
        }else if(mode==1){
            tiled<<<grid,block,0,s>>>(av,bv,C.p,N);
        }else if(mode==2){
            trans<1><<<dim3((K+31)/32,(M+31)/32),dim3(32,8),0,s>>>(A.p,AT.p,M,K);
            CHECK(cudaGetLastError());
            View phys{AT.p,K,M,M,1};
            tiled<<<grid,block,0,s>>>(phys.transpose(),bv,C.p,N);
        }else{
            dot_blocks<<<dim3(N,M),T,0,s>>>(av,bv,C.p);
        }
        CHECK(cudaGetLastError());
        if(mode==0){
            bias_add<false><<<(n+255)/256,256,0,s>>>(C.p,D.p,Tmp.p,n,N);
            CHECK(cudaGetLastError());
            relu<<<(n+255)/256,256,0,s>>>(Tmp.p,Y.p,n);
        }else{
            bias_add<true><<<(n+255)/256,256,0,s>>>(C.p,D.p,Y.p,n,N);
        }
        CHECK(cudaGetLastError());
        CHECK(cudaMemcpyAsync(hc.p,C.p,n*sizeof(float),cudaMemcpyDeviceToHost,s));
        CHECK(cudaMemcpyAsync(hy.p,Y.p,n*sizeof(float),cudaMemcpyDeviceToHost,s));
        CHECK(cudaEventRecord(ready,s));
        CHECK(cudaEventSynchronize(ready));
        for(int row=0;row<M;++row)for(int col=0;col<N;++col){
            float ref=0;
            for(int k=0;k<K;++k)ref+=ha.p[row*K+k]*hb.p[k*N+col];
            REQUIRE(hc.p[row*N+col]==ref);
            REQUIRE(hy.p[row*N+col]==std::max(0.f,ref+bias.p[col]));
        }
        printf("%s A19=%.0f A32=%.0f C[3,18]=%.0f Y[3,18]=%.0f PASS\n",
               names[mode],a19,a32,hc.p[idx],hy.p[idx]);
    }
    CHECK(cudaEventDestroy(ready));
    CHECK(cudaStreamDestroy(s));
}
int main(int argc,char** argv){
    trace_output(2,4);
    trace_output(0,4);
    trace_output(2,0);
    const int repeats=argc>1?std::atoi(argv[1]):0;
    REQUIRE(repeats>=0 && repeats<=10000);
    for(int n:{0,1,129,1000})for(int cap:{128,257})pipeline(n,cap);
    puts("pipeline PASS");
    for(int n:{0,1,17,31,32,33,127,128,129,255,256,257,1000,16385,1048576}){
        sum_case<false>(n,n>=129?repeats:0);sum_case<true>(n,n>=129?repeats:0);
    }
    puts("reduction PASS");
    cublasHandle_t handle;
    REQUIRE(cublasCreate(&handle)==CUBLAS_STATUS_SUCCESS);
    for(int pad:{0,3}){
        gemm(handle,1,1,1,pad);gemm(handle,2,4,3,pad);
        gemm(handle,17,19,33,pad);gemm(handle,128,256,64,pad);
    }
    REQUIRE(cublasDestroy(handle)==CUBLAS_STATUS_SUCCESS);
    puts("GEMM PASS");
    for(int n:{1,31,65,256,1024,4096}){
        if(!repeats && n>256)break;
        int w=n<256?n+2:n,r=n<256?0:repeats;
        transpose_case<0>(n,w,r);transpose_case<1>(n,w,r);transpose_case<2>(n,w,r);
    }
    puts("transpose PASS");
    fusion(3,17,0);fusion(1,1024,repeats);
    if(repeats){fusion(1024,1024,repeats);fusion(4096,4096,repeats);}
    puts("fusion PASS");
    CHECK(cudaDeviceReset());
}
