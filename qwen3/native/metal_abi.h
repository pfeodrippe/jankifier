// Pure C ABI boundary between C++ (jank libc++) and ObjC++ Metal (system libc++).
#pragma once

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct qwen3_metal_backend qwen3_metal_backend;
typedef struct qwen3_metal_session qwen3_metal_session;

typedef struct qwen3_q4_desc
{
  void const *weight;
  size_t weight_bytes;
  void const *params; // f16 [scale, bias] pairs
  size_t params_bytes;
  int32_t out_features;
  int32_t in_features;
} qwen3_q4_desc;

typedef struct qwen3_layer_desc
{
  void const *input_ln;
  void const *post_attn_ln;
  void const *q_norm;
  void const *k_norm;
  qwen3_q4_desc q_proj;
  qwen3_q4_desc k_proj;
  qwen3_q4_desc v_proj;
  qwen3_q4_desc o_proj;
  qwen3_q4_desc mlp_gate;
  qwen3_q4_desc mlp_up;
  qwen3_q4_desc mlp_down;
} qwen3_layer_desc;

typedef struct qwen3_model_desc
{
  int32_t layers;
  int32_t hidden;
  int32_t intermediate;
  int32_t vocab;
  int32_t heads;
  int32_t kv_heads;
  int32_t head_dim;
  int32_t group_size;
  float rms_norm_eps;
  float rope_theta;
  int32_t tie_word_embeddings;

  void const *map_base;
  size_t map_size;

  qwen3_q4_desc embed;
  void const *out_norm;
  qwen3_q4_desc lm_head;
  qwen3_layer_desc const *layer_descs;
} qwen3_model_desc;

typedef struct qwen3_steer_desc
{
  float const *attn_dir;    // [layers * hidden]
  float const *ffn_dir;     // [layers * hidden]
  float const *attn_scales; // [layers]
  float const *ffn_scales;  // [layers]
  int32_t additive;
} qwen3_steer_desc;

typedef struct qwen3_trace_cb
{
  void *ctx;
  void (*emit)(void *ctx, char const *name, int32_t ndim, int64_t const *shape, float const *data, size_t count);
} qwen3_trace_cb;

qwen3_metal_backend *qwen3_metal_create(qwen3_model_desc const *desc, char *err_buf, size_t err_cap);
void qwen3_metal_destroy(qwen3_metal_backend *b);
char const *qwen3_metal_device_name(qwen3_metal_backend const *b);
size_t qwen3_metal_vram_total(qwen3_metal_backend const *b);

qwen3_metal_session *qwen3_metal_session_create(qwen3_metal_backend *b, int32_t context, char *err_buf, size_t err_cap);
void qwen3_metal_session_destroy(qwen3_metal_session *s);
void qwen3_metal_session_reset(qwen3_metal_session *s);
void qwen3_metal_session_copy(qwen3_metal_session *dst, qwen3_metal_session const *src, int32_t pos);

// KV sync between CPU vectors and GPU shared buffers
void qwen3_metal_kv_upload(qwen3_metal_session *s, int32_t layer, uint16_t const *k, uint16_t const *v, size_t elems);
void qwen3_metal_kv_download(qwen3_metal_session const *s, int32_t layer, uint16_t *k, uint16_t *v, size_t elems);

// Forward pass for `n` tokens starting at `pos0`.
// If `all_logits == 0`, writes `[vocab]` floats into `out_logits` for the last token only.
// If `all_logits != 0`, writes `[n * vocab]` floats into `out_logits` for every token in the batch.
int qwen3_metal_forward(qwen3_metal_backend *b,
                        qwen3_metal_session *s,
                        int32_t const *tok_ids,
                        int32_t n,
                        int32_t pos0,
                        uint8_t const *ablate_masks,
                        qwen3_steer_desc const *steers,
                        int32_t n_steers,
                        uint64_t steer_version,
                        int32_t all_logits,
                        float *out_logits,
                        qwen3_trace_cb const *trace_cb,
                        char *err_buf,
                        size_t err_cap);

#ifdef __cplusplus
}
#endif
