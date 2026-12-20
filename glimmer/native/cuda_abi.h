#pragma once

// Pure C-ABI interface between the C++ host engine (compiled with jank's
// clang++ & libc++) and the CUDA backend (compiled with nvcc / host g++).
// Zero STL types cross this boundary, preventing libc++/libstdc++ ABI clashes.

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct glimmer_cuda_nvfp4_desc
{
  void const *weight;
  size_t weight_bytes;
  void const *scale;
  size_t scale_bytes;
  float scale2;
  int32_t out_features;
  int32_t in_features;
} glimmer_cuda_nvfp4_desc;

typedef struct glimmer_cuda_layer_desc
{
  uint8_t sliding;
  float rope_theta;
  void const *input_ln;
  void const *post_attn_ln;
  void const *pre_ffn_ln;
  void const *post_ffn_ln;
  glimmer_cuda_nvfp4_desc q_proj;
  glimmer_cuda_nvfp4_desc k_proj;
  glimmer_cuda_nvfp4_desc v_proj;
  glimmer_cuda_nvfp4_desc gate_proj;
  glimmer_cuda_nvfp4_desc o_proj;
  glimmer_cuda_nvfp4_desc mlp_gate;
  glimmer_cuda_nvfp4_desc mlp_up;
  glimmer_cuda_nvfp4_desc mlp_down;
} glimmer_cuda_layer_desc;

typedef struct glimmer_cuda_model_desc
{
  int32_t layers;
  int32_t hidden;
  int32_t intermediate;
  int32_t vocab;
  int32_t heads;
  int32_t kv_heads;
  int32_t head_dim;
  int32_t window;
  float rms_norm_eps;
  float post_norm_eps;
  float qk_scale_factor;
  float output_multiplier;
  float final_logit_softcapping;
  float const *fp4_lut;
  float const *fp8_lut;
  glimmer_cuda_nvfp4_desc embed;
  void const *out_norm;
  glimmer_cuda_nvfp4_desc lm_head;
  glimmer_cuda_layer_desc const *layer_descs;
  size_t total_weights_bytes;
  void const *mmap_base;
  size_t mmap_size;
} glimmer_cuda_model_desc;

typedef struct glimmer_cuda_steer_desc
{
  float const *attn_dir;    // [layers * hidden]
  float const *ffn_dir;     // [layers * hidden]
  float const *attn_scales; // [layers]
  float const *ffn_scales;  // [layers]
  uint8_t additive;         // 0 = projection (y -= s*(y.d)*d), 1 = additive (y += s*||y||*d)
} glimmer_cuda_steer_desc;

typedef void (*glimmer_trace_cb)(void *ctx, char const *name, int64_t const *shape, int32_t ndim, float const *vals, size_t n);

typedef struct glimmer_cuda_capture_desc
{
  float *embed;        // [hidden]
  float **layers;      // [L] pointers to [hidden]
  float *final_hidden; // [hidden]
  float *logits;       // [vocab]
} glimmer_cuda_capture_desc;

typedef struct glimmer_cuda_backend glimmer_cuda_backend;
typedef struct glimmer_cuda_session glimmer_cuda_session;

glimmer_cuda_backend *glimmer_cuda_open(glimmer_cuda_model_desc const *desc, char *err_buf, size_t err_cap);
void glimmer_cuda_close(glimmer_cuda_backend *b);
char const *glimmer_cuda_device_name(glimmer_cuda_backend const *b);
size_t glimmer_cuda_device_vram(glimmer_cuda_backend const *b);

glimmer_cuda_session *glimmer_cuda_new_session(glimmer_cuda_backend const *b, int32_t context, char *err_buf, size_t err_cap);
void glimmer_cuda_free_session(glimmer_cuda_session *s);
int glimmer_cuda_copy_session(glimmer_cuda_session *dst, glimmer_cuda_session const *src, char *err_buf, size_t err_cap);
int glimmer_cuda_sync_kv_to_host(glimmer_cuda_session const *s, int32_t layer, uint16_t *k_dst, uint16_t *v_dst, size_t n_elems, char *err_buf, size_t err_cap);

int glimmer_cuda_eval(glimmer_cuda_backend *b,
                      glimmer_cuda_session *s,
                      int32_t pos0,
                      int32_t const *ids,
                      size_t n,
                      uint8_t high_nibble_first,
                      uint8_t const *ablate,
                      glimmer_cuda_steer_desc const *steers,
                      size_t n_steers,
                      uint64_t steering_version,
                      uint8_t trace_on,
                      glimmer_trace_cb trace_cb,
                      void *trace_ctx,
                      glimmer_cuda_capture_desc const *cap,
                      float *logits_out,
                      char *err_buf,
                      size_t err_cap);

#ifdef __cplusplus
}
#endif
