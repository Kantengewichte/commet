#ifndef COMMET_AUDIO_DENOISER_H
#define COMMET_AUDIO_DENOISER_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Opaque per-capture-stream DeepFilterNet3 state. */
void* commet_dfn3_create(void);

/*
 * Process exactly 480 mono float samples (10 ms at 48 kHz).
 * Input/output are normalized PCM in [-1, 1].
 * Returns 0 on success; on any nonzero result, pass through the original frame.
 */
int commet_dfn3_process(void* state, const float* input, float* output, size_t samples);

/* Call after the capture callback has stopped using state. */
void commet_dfn3_destroy(void* state);

/* RNNoise fallback. Same 480-sample, 48 kHz mono normalized-f32 contract. */
void* commet_rnnoise_create(void);
int commet_rnnoise_process(void* state, const float* input, float* output, size_t samples);
void commet_rnnoise_destroy(void* state);

#ifdef __cplusplus
}
#endif

#endif
