// Build with Lips.c and ONNX Runtime 1.17.1. Pass the verified ONNX path.
#include "../Generate.h"
#include <assert.h>
#include <string.h>
#include <stdio.h>

int main(int argc,char **argv) {
    assert(argc==2);
    float pcm[24000]={0};
    for(int i=12000;i<24000;i+=120) pcm[i]=0.9f;
    char error[1024]={0};
    LipEngine *model=lipOpen(argv[1],pcm,24000,error);
    if(!model){fprintf(stderr,"%s\n",error);return 1;}
    static unsigned char pixels[192*1344], first[sizeof pixels];
    memset(pixels,127,sizeof pixels);
    assert(lipFrame(model,pixels,1344,80,16,120,144,140,122,-1,error)==0);
    assert(lipFrame(model,pixels,1344,80,16,120,144,140,122,24000,error)==0);
    for(size_t i=0;i<sizeof pixels;i++) assert(pixels[i]==127);
    for(int t=0;t<24000;t+=1000) {
        memset(pixels,127,sizeof pixels);
        if(lipFrame(model,pixels,1344,80,16,120,144,140,122,t,error)!=1) {
            fprintf(stderr,"%s\n",error);return 1;
        }
        int changed=0;
        for(int y=0;y<192;y++) for(int x=0;x<336;x++) {
            unsigned char *p=pixels+y*1344+x*4;
            assert(p[3]==127);
            if(p[0]!=127 || p[1]!=127 || p[2]!=127) {
                assert(x>=90 && x<=190 && y>=88 && y<=156);
                changed++;
            }
        }
        assert(changed>0);
        if(t==0) memcpy(first,pixels,sizeof pixels);
        if(t==12000) assert(memcmp(first,pixels,sizeof pixels)!=0);
    }
    lipClose(model);
    puts("Passed 24 frames, timing boundaries, audio response and mouth mask");
}
