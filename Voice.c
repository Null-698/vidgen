#include "c-api.h"
#include <stdio.h>
#include <string.h>
int speakLine(const char *dir, const char *text, int voice, const char *out) {
    SherpaOnnxOfflineTtsConfig cfg = {0};
    char model[2048], voices[2048], tokens[2048], data[2048];
    snprintf(model,sizeof model,"%s/model.onnx",dir);
    snprintf(voices,sizeof voices,"%s/voices.bin",dir);
    snprintf(tokens,sizeof tokens,"%s/tokens.txt",dir);
    snprintf(data,sizeof data,"%s/espeak-ng-data",dir);
    cfg.model.kokoro.model = model;
    cfg.model.kokoro.voices = voices;
    cfg.model.kokoro.tokens = tokens;
    cfg.model.kokoro.data_dir = data;
    cfg.model.kokoro.length_scale = 1;
    cfg.model.num_threads = 3;
    cfg.model.provider = "cpu";
    cfg.max_num_sentences = 1;
    const SherpaOnnxOfflineTts *tts = SherpaOnnxCreateOfflineTts(&cfg);
    if (!tts) return 0;
    const SherpaOnnxGeneratedAudio *audio = SherpaOnnxOfflineTtsGenerate(tts,text,voice,1.0f);
    int ok = 0;
    if (audio) {
        if (audio->n > 0) ok = SherpaOnnxWriteWave(audio->samples,audio->n,audio->sample_rate,out);
        SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio);
    }
    SherpaOnnxDestroyOfflineTts(tts);
    return ok;
}
