#include "c-api.h"
#include "Generate.h"
#include <stdio.h>
#include <math.h>

int speakLine(const char *dir, const char *text, const float *reference,
              int count, int hz, int temp, const char *out) {
    SherpaOnnxOfflineTtsConfig cfg = {0};
    char model[7][2048];
    const char *files[] = {"lm_flow.onnx","lm_main.onnx","encoder.onnx","decoder.onnx",
                           "text_conditioner.onnx","vocab.json","token_scores.json"};
    for (int i=0;i<7;++i) {
        if (snprintf(model[i],sizeof model[i],"%s/%s",dir,files[i]) >= sizeof model[i]) return 0;
        FILE *fp=fopen(model[i],"rb");
        if (!fp) return 0;
        fclose(fp);
    }
    cfg.model.pocket.lm_flow=model[0];
    cfg.model.pocket.lm_main=model[1];
    cfg.model.pocket.encoder=model[2];
    cfg.model.pocket.decoder=model[3];
    cfg.model.pocket.text_conditioner=model[4];
    cfg.model.pocket.vocab_json=model[5];
    cfg.model.pocket.token_scores_json=model[6];
    cfg.model.num_threads=3;
    cfg.model.provider="cpu";
    cfg.max_num_sentences=1;
    const SherpaOnnxOfflineTts *tts=SherpaOnnxCreateOfflineTts(&cfg);
    if (!tts) return 0;
    SherpaOnnxGenerationConfig gen={0};
    // EARS recordings have substantially less headroom usage than VCTK.
    float peak = 0;
    for (int i=0;i<count;i++) peak=fmaxf(peak,fabsf(reference[i]));
    float *condition = peak > 0.00001f ? malloc(sizeof(float)*count) : NULL;
    if (!condition) { SherpaOnnxDestroyOfflineTts(tts); return 0; }
    for (int i=0;i<count;i++) condition[i]=reference[i]*(0.8f/peak);
    gen.reference_audio=condition;
    gen.reference_audio_len=count;
    gen.reference_sample_rate=hz;
    gen.speed=1;
    gen.silence_scale=1;
    gen.num_steps=8;
    char extra[128];
    snprintf(extra,sizeof extra,"{\"seed\":42,\"temperature\":0.%02d,\"max_reference_audio_len\":10.0}",temp);
    gen.extra=extra;
    const SherpaOnnxGeneratedAudio *audio=SherpaOnnxOfflineTtsGenerateWithConfig(tts,text,&gen,NULL,NULL);
    free(condition);
    int ok=0;
    if (audio) {
        if (audio->n>0 && audio->sample_rate==24000)
            ok=SherpaOnnxWriteWave(audio->samples,audio->n,audio->sample_rate,out);
        SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio);
    }
    SherpaOnnxDestroyOfflineTts(tts);
    return ok;
}
