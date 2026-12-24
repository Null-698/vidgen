#include <stdint.h>
#include <stdlib.h>
uint8_t *generate(const char *model, const char *encoder, const char *vae,
                  const char *prompt, int frames, int steps, int seed, char *error);
int speakLine(const char *dir, const char *text, int voice, const char *out);
