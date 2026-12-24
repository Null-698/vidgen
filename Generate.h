#include <stdint.h>
#include <stdlib.h>
uint8_t *generate(const char *model, const char *encoder, const char *vae,
                  const char *prompt, int frames, int steps, int seed, char *error);
int speakLine(const char *dir, const char *text, const float *reference, int count, int hz, int temp, const char *out);
typedef struct LipEngine LipEngine;
LipEngine *lipOpen(const char *path, const float *speech, int count, char *error);
int lipFrame(LipEngine *engine, unsigned char *bgra, int pitch, float x, float y,
             float width, float height, float mouthX, float mouthY, int sample, char *error);
void lipClose(LipEngine *engine);
