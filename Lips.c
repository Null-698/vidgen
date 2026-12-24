#include "Generate.h"
#include "onnxruntime_c_api.h"
#include <math.h>
#include <stdio.h>
#include <string.h>

enum { Side=96, Plane=96*96, Window=800, Bins=401, Bands=80, Context=16 };
struct LipEngine {
    const OrtApi *api;
    OrtEnv *env;
    OrtSessionOptions *options;
    OrtSession *session;
    OrtMemoryInfo *memory;
    OrtValue *input[2];
    OrtAllocator *allocator;
    char *outputName;
    float face[6*Plane], audio[Bands*Context];
    float *mel;
    int columns, count;
};

static double mel(double f) {
    return f < 1000 ? f*.015 : 15 + 27*log(f/1000)/log(6.4);
}
static double hz(double m) {
    return m < 15 ? m/.015 : 1000*exp((m-15)*log(6.4)/27);
}

// Pocket TTS 24 kHz to Wav2Lip 16 kHz. Band-limit before fractional resampling.
static int features(LipEngine *e, const float *pcm, int n) {
    int size = 2*n/3;
    e->count=n;
    e->columns=size/200+1+Context;
    e->mel=calloc(e->columns*Bands,sizeof(float));
    float *signal=calloc(size,sizeof(float));
    if (!signal || !e->mel) { free(signal); return 0; }
    double prev=0;
    for(int i=0;i<size;i++) {
        double pos=1.5*i, s=0;
        for(int j=(int)pos-16;j<=(int)pos+16;j++) {
            if(j<0 || j>=n) continue;
            double d=j-pos;
            double sinc=d==0 ? 0.65 : sin(M_PI*0.65*d)/(M_PI*d);
            s+=pcm[j]*sinc*(.5+.5*cos(M_PI*d/17));
        }
        signal[i]=s-.97*prev;
        prev=s;
    }
    double edges[Bands+2], window[Window];
    for(int i=0;i<Bands+2;i++) edges[i]=hz(mel(55)+(mel(7600)-mel(55))*i/(Bands+1));
    for(int i=0;i<Window;i++) window[i]=.5-.5*cos(2*M_PI*i/Window);
    for(int t=0;t<e->columns;t++) {
        double frame[Window], magnitude[Bins]={0};
        for(int i=0;i<Window;i++) {
            int k=t*200+i-Window/2;
            frame[i]=(k>=0 && k<size) ? signal[k]*window[i] : 0;
        }
        for(int k=2;k<=380;k++) {
            double angle=2*M_PI*k/Window, coeff=2*cos(angle), a=0,b=0;
            for(int i=0;i<Window;i++) {
                double v=frame[i]+coeff*a-b;
                b=a; a=v;
            }
            magnitude[k]=hypot(a-b*cos(angle),b*sin(angle));
        }
        for(int band=0;band<Bands;band++) {
            double lo=edges[band], mid=edges[band+1], hi=edges[band+2], energy=0;
            for(int k=(int)ceil(lo/20); k<Bins && k*20<hi; k++)
                energy+=magnitude[k]*fmin((k*20-lo)/(mid-lo),(hi-k*20)/(hi-mid));
            double db=1.6*log10(fmax(1e-5,2*energy/(hi-lo)))+3.2;
            e->mel[t*Bands+band]=fmax(-4,fmin(4,db));
        }
    }
    free(signal);
    return 1;
}

void lipClose(LipEngine *e) {
    if(!e) return;
    const OrtApi *a=e->api;
    if(e->outputName) e->allocator->Free(e->allocator,e->outputName);
    if(e->input[0]) a->ReleaseValue(e->input[0]);
    if(e->input[1]) a->ReleaseValue(e->input[1]);
    if(e->memory) a->ReleaseMemoryInfo(e->memory);
    if(e->session) a->ReleaseSession(e->session);
    if(e->options) a->ReleaseSessionOptions(e->options);
    if(e->env) a->ReleaseEnv(e->env);
    free(e->mel);
    free(e);
}

#define TRY(x) do { OrtStatus *st=(x); if(st){ snprintf(error,1024,"%s",a->GetErrorMessage(st)); a->ReleaseStatus(st); goto fail; } } while(0)

LipEngine *lipOpen(const char *path,const float *pcm,int n,char *error) {
    const OrtApi *a=OrtGetApiBase()->GetApi(ORT_API_VERSION);
    LipEngine *e=calloc(1,sizeof *e);
    if(!e || !a || n<2 || n>75000) { free(e); return NULL; }
    e->api=a;
    int64_t audioShape[]={1,1,Bands,Context}, faceShape[]={1,6,Side,Side};
    if(!features(e,pcm,n)) goto fail;
    TRY(a->CreateEnv(ORT_LOGGING_LEVEL_WARNING,"Vidgen",&e->env));
    TRY(a->CreateSessionOptions(&e->options));
    TRY(a->SetIntraOpNumThreads(e->options,3));
    TRY(a->CreateSession(e->env,path,e->options,&e->session));
    TRY(a->GetAllocatorWithDefaultOptions(&e->allocator));
    TRY(a->SessionGetOutputName(e->session,0,e->allocator,&e->outputName));
    TRY(a->CreateCpuMemoryInfo(OrtArenaAllocator,OrtMemTypeDefault,&e->memory));
    TRY(a->CreateTensorWithDataAsOrtValue(e->memory,e->audio,sizeof e->audio,audioShape,4,ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT,&e->input[0]));
    TRY(a->CreateTensorWithDataAsOrtValue(e->memory,e->face,sizeof e->face,faceShape,4,ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT,&e->input[1]));
    return e;
fail:
    lipClose(e); return NULL;
}

static float bilinear(const float *p, float x, float y) {
    int i=(int)x,j=(int)y;
    float u=x-i,v=y-j;
    p+=j*Side+i;
    return (1-v)*((1-u)*p[0]+u*p[1])+v*((1-u)*p[Side]+u*p[Side+1]);
}

int lipFrame(LipEngine *e,unsigned char *pixels,int pitch,float x,float y,float w,float h,
             float mx,float my,int sample,char *error) {
    if(sample<0 || sample>=e->count || w<24 || h<24 || pitch<1280) return 0;
    const OrtApi *a=e->api;
    const char *names[]={"source","target"}, *outNames[]={e->outputName};
    OrtValue *out=NULL;
    OrtTensorTypeAndShapeInfo *info=NULL;
    float *result=NULL;
    size_t size=0;
    for(int b=0;b<Bands;b++) for(int t=0;t<Context;t++)
        e->audio[b*Context+t]=e->mel[(sample/300+t)*Bands+b];
    for(int j=0;j<Side;j++) for(int i=0;i<Side;i++) {
        int px=fmin(319,fmax(0,x+(i+.5)*w/Side)), py=fmin(191,fmax(0,y+(j+.5)*h/Side));
        for(int c=0;c<3;c++) {
            int k=c*Plane+j*Side+i;
            e->face[k+3*Plane]=pixels[py*pitch+px*4+c]/255.f;
            e->face[k]=j<48 ? e->face[k+3*Plane] : 0;
        }
    }
    TRY(a->Run(e->session,NULL,names,(const OrtValue *const*)e->input,2,outNames,1,&out));
    TRY(a->GetTensorTypeAndShape(out,&info));
    TRY(a->GetTensorShapeElementCount(info,&size));
    if(size!=3*Plane) goto fail;
    TRY(a->GetTensorMutableData(out,(void**)&result));
    for(int py=fmax(0,y);py<192 && py<y+h;py++) for(int px=fmax(0,x);px<320 && px<x+w;px++) {
        float u=(px+.5-x)*Side/w-.5,v=(py+.5-y)*Side/h-.5;
        if(u<0 || u>=95 || v<0 || v>=95) continue;
        float d=hypotf((px-mx)/(.41*w),(py-my)/(.235*h));
        float alpha=fminf(1,fmaxf(0,(1-d)*3));
        alpha*=alpha*(3-2*alpha);
        unsigned char *p=pixels+py*pitch+4*px;
        for(int c=0;c<3;c++) {
            float value=bilinear(result+c*Plane,u,v)*255;
            p[c]=fmin(255,fmax(0,p[c]+alpha*(value-p[c])));
        }
    }
    a->ReleaseTensorTypeAndShapeInfo(info); a->ReleaseValue(out);
    return 1;
fail:
    if(info) a->ReleaseTensorTypeAndShapeInfo(info);
    if(out) a->ReleaseValue(out);
    return -1;
}
