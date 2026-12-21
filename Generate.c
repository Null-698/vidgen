#include "Generate.h"
#include "stable-diffusion.h"
#include <stdio.h>
#define CHECK(call) do { if ((call) != SD_STATUS_OK) goto failed; } while(0)

uint8_t *generate(const char *model, const char *encoder, const char *vae,
                  const char *prompt, int frames, int steps, int seed, char *error) {
    sd_ctx_opt_t *opt = sd_ctx_opt_create();
    sd_vid_gen_opt_t *request = sd_vid_gen_opt_create();
    sd_ctx_t *ctx = NULL;
    sd_result_t *result = NULL;
    uint8_t *rgb = NULL;
    if (!opt || !request) goto failed;
    CHECK(sd_opt_set_string(opt,"diffusion_model_path",model));
    CHECK(sd_opt_set_string(opt,"t5xxl_path",encoder));
    CHECK(sd_opt_set_string(opt,"vae_path",vae));
    CHECK(sd_opt_set_bool(opt,"enable_mmap",true));
    CHECK(sd_opt_set_bool(opt,"auto_fit",true));
    CHECK(sd_opt_set_int(opt,"n_threads",4));
    CHECK(sd_ctx_create(opt,&ctx));
    CHECK(sd_opt_set_string(request,"prompt",prompt));
    CHECK(sd_opt_set_int(request,"width",320));
    CHECK(sd_opt_set_int(request,"height",192));
    CHECK(sd_opt_set_int(request,"video_frames",frames));
    CHECK(sd_opt_set_int(request,"fps",8));
    CHECK(sd_opt_set_int(request,"seed",seed));
    CHECK(sd_opt_set_int(request,"sample.steps",steps));
    CHECK(sd_opt_set_float(request,"sample.flow_shift",3.0));
    CHECK(sd_opt_set_float(request,"sample.guidance.txt_cfg",5.0));
    CHECK(sd_generate_video(ctx,request,&result));
    const sd_video_t *video = sd_result_get_video(result);
    const sd_tensor_t *t = video ? video->data : NULL;
    size_t count = (size_t)frames*320*192*3;
    if (!t || sd_tensor_rank(t)!=4 || sd_tensor_type(t)!=SD_TENSOR_U8 ||
        sd_tensor_dim(t,0)!=3 || sd_tensor_dim(t,1)!=320 || sd_tensor_dim(t,2)!=192 ||
        sd_tensor_dim(t,3)!=frames || sd_tensor_byte_size(t)!=count || !sd_tensor_data(t)) {
        snprintf(error,1024,"Unexpected video frame format.");
        goto done;
    }
    rgb = malloc(count);
    if (!rgb) goto failed;
    memcpy(rgb,sd_tensor_data(t),count);
    goto done;
failed: {
    const char *why = sd_get_last_error();
    snprintf(error,1024,"%s",why && *why ? why : "Wan generation failed. Try a shorter clip.");
}
done:
    if (result) sd_result_free(result);
    if (ctx) sd_ctx_free(ctx);
    if (opt) sd_opt_free(opt);
    if (request) sd_opt_free(request);
    return rgb;
}
