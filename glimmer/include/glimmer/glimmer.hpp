// Glimmer: an in-process inference engine for Meta's Muse Glimmer 1.5 30B
// (MuseGlimmerForConditionalGeneration, text decoder, Native NVFP4 QAD).
//
// All core data structures are public: model configuration, memory-mapped
// tensors, per-layer NVFP4 weights, tokenizer, and a session's tokens,
// BF16 KV caches, logits, steering vectors, ablations, and per-layer traces.
// jank includes this header and reads them directly via C++ interop.
#pragma once

#include <array>
#include <cstdint>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

namespace glimmer
{
  enum class dtype : int32_t
  {
    f32,
    bf16,
    f16,
    f8_e4m3,
    u8,
    u32,
    i32,
    i64
  };

  char const *dtype_name(dtype t);
  size_t dtype_size(dtype t);

  // FP4 E2M1 (4-bit) and FP8 E4M3FN (8-bit) exact lookup tables.
  extern float const fp4_e2m1_lut[16];
  extern float const fp8_e4m3_lut[256];

  struct tensor
  {
    std::string name;
    dtype type{};
    std::vector<int64_t> shape;
    void const *data{};
    uint64_t nbytes{};

    int64_t numel() const;
    int64_t dim(int32_t i) const { return shape.at(static_cast<size_t>(i)); }
    float get(int64_t i) const;
  };

  // MuseGlimmerTextConfig (text_config in config.json).
  struct config
  {
    int32_t layers{ 52 };
    int32_t hidden{ 6656 };
    int32_t intermediate{ 19968 };
    int32_t vocab{ 202048 };
    int32_t context{ 1048576 };
    int32_t heads{ 32 };
    int32_t kv_heads{ 2 };
    int32_t head_dim{ 128 };
    int32_t window{ 2048 };
    float rms_norm_eps{ 1e-5f };
    float post_norm_eps{ 1e-8f };
    float qk_scale_factor{ 3.87f };
    float output_multiplier{ 0.19611613513818404f };
    float final_logit_softcapping{ 20.0f };
    float rope_theta{ 500000.0f };
    int32_t bos_token{ 200000 };
    int32_t eos_token{ 200001 };
    int32_t eom_token{ 200007 };
    int32_t eot_token{ 200008 };
    int32_t pad_token{ 200018 };
    std::vector<bool> sliding_layers;   // true = sliding_attention, false = full_attention
    std::vector<float> layer_rope_theta; // >0 = RoPE with this theta, 0 = NoPE
  };

  // ModelOpt NVFP4 linear / embedding weight block (block size 16):
  //   weight:         [out_features, in_features / 2] u8 (2x FP4 E2M1 nibbles/byte)
  //   weight_scale:   [out_features, in_features / 16] f8_e4m3 (block scale per 16 cols)
  //   weight_scale_2: [1] or [] f32 (per-tensor scale = amax / 2688.0)
  //   input_scale:    optional [] f32 (calibrated static activation scale on MLP linears)
  struct nvfp4_linear
  {
    tensor const *weight{};
    tensor const *weight_scale{};
    tensor const *weight_scale_2{};
    tensor const *input_scale{};
    int32_t out_features{};
    int32_t in_features{};
    float scale2{ 1.0f };
    float act_scale{ 0.0f };
  };

  struct layer_weights
  {
    int32_t index{};
    bool sliding{};
    float rope_theta{};

    // Centered RMSNorms: y = rmsnorm(x, eps) * (1.0 + w)
    tensor const *input_layernorm{};            // eps = rms_norm_eps (1e-5)
    tensor const *post_attention_layernorm{};   // eps = post_norm_eps (1e-8)
    tensor const *pre_feedforward_layernorm{};  // eps = rms_norm_eps (1e-5)
    tensor const *post_feedforward_layernorm{}; // eps = post_norm_eps (1e-8)

    // Attention projections (W4A16 NVFP4)
    nvfp4_linear q_proj;
    nvfp4_linear k_proj;
    nvfp4_linear v_proj;
    nvfp4_linear gate_proj;
    nvfp4_linear o_proj;

    // MLP projections (SwiGLU, W4A4/W4A16 NVFP4)
    nvfp4_linear mlp_gate;
    nvfp4_linear mlp_up;
    nvfp4_linear mlp_down;
  };

  struct tokenizer
  {
    std::vector<std::string> pieces;
    std::unordered_map<std::string, int32_t> ids;
    std::vector<bool> special;
    std::vector<std::pair<std::string, int32_t>> specials;
    std::unordered_map<uint64_t, uint64_t> merges;
    bool ignore_merges{};
  };

  struct pool;
  struct cuda_backend;
  struct cuda_session;

  enum ablation : uint8_t
  {
    no_attention = 1,
    no_feed_forward = 2
  };

  struct model
  {
    std::string path;
    config cfg;
    std::vector<tensor> tensors;
    std::unordered_map<std::string, size_t> index;
    std::map<std::string, std::string_view> files;
    std::vector<layer_weights> layers;

    nvfp4_linear embed;
    tensor const *out_norm{}; // Plain RMSNorm: y = rmsnorm(x, eps) * w (NOT 1 + w!)
    nvfp4_linear lm_head;

    glimmer::tokenizer tok;
    int32_t threads{};
    // ModelOpt packs col 2k into low nibble (bits 0..3) and col 2k+1 into high nibble (bits 4..7).
    bool high_nibble_first{ false };
    // Experiments: per-layer ablation bitmask (no_attention | no_feed_forward).
    std::vector<uint8_t> ablate;
    bool ablated() const;

    // CUDA backend (non-null when compiled with GLIMMER_CUDA and a CUDA GPU is available).
    cuda_backend *gpu{};
    bool use_gpu{ true };

    void const *map{};
    size_t map_size{};
    std::unique_ptr<glimmer::pool> workers;
    std::mutex running;

    model();
    ~model();
    model(model const &) = delete;
    model &operator=(model const &) = delete;

    tensor const *find(std::string_view name) const;
    tensor const &at(std::string_view name) const;
    float const *f32(tensor const *t) const;
    mutable std::unordered_map<tensor const *, std::vector<float>> f32_copies;
  };

  model *open(std::string const &path);
  void close(model *m);
  void set_threads(model &m, int32_t n);

  // Converts a Hugging Face Muse Glimmer safetensors directory into a single
  // text-only 16 KiB-aligned GLIMMER1 .glim file (~16.2 GB).
  void convert(std::string const &source, std::string const &out_path);

  std::vector<int32_t> tokenize(model const &m, std::string_view text, bool special);
  std::string detokenize(model const &m, int32_t const *ids, size_t n);
  std::string detokenize(model const &m, std::vector<int32_t> const &ids);
  int32_t token_id(model const &m, std::string_view piece);

  struct trace_entry
  {
    std::string name;
    std::vector<int64_t> shape;
    std::vector<float> values;
  };

  // Per-layer KV cache (BF16 stored as uint16_t): [slots, kv_heads, head_dim].
  // For sliding layers, slots = min(context, window + 64) ring buffer;
  // for global layers, slots = context.
  struct layer_cache
  {
    int32_t slots{};
    int32_t kv_heads{};
    int32_t head_dim{};
    std::vector<uint16_t> k;
    std::vector<uint16_t> v;

    int32_t slot(int32_t pos) const { return pos % slots; }
  };

  // Steering state: per-layer unit direction vectors for attention & FFN outputs
  // (`[layers][hidden]`) and per-layer scales (positive suppresses direction,
  // negative amplifies, matching inkling's convention: x <- x - scale * (x·d) * d).
  struct steering_term
  {
    std::string path;
    std::vector<float> attn_dir; // [layers * hidden]
    std::vector<float> ffn_dir;  // [layers * hidden]
    std::vector<float> attn_scales; // [layers]
    std::vector<float> ffn_scales;  // [layers]
    float attn_scale{};
    float ffn_scale{};
    bool additive{ false };
  };

  struct check_row
  {
    int32_t layer{}; // -1 = embed, 0..L-1 = layer output, L = final hidden, L+1 = logits
    std::string field;
    int64_t count{};
    float max_abs{};
    float mean_abs{};
    float cosine{};
    bool ok{};
  };

  struct check_result
  {
    bool ok{};
    int64_t compared{};
    int64_t beyond{};
    std::vector<check_row> rows;
  };

  struct session
  {
    model *m{};
    int32_t context{};
    int32_t pos{};
    bool has_logits{};
    bool trace_on{};

    std::vector<int32_t> tokens;
    std::vector<float> logits; // [vocab]
    std::vector<layer_cache> kv; // [layers], host copy (used on CPU and for cache inspection)
    std::vector<trace_entry> trace;
    std::vector<steering_term> steering;
    uint64_t steering_version{};

    cuda_session *gpu{};

    session(model *m, int32_t context);
    ~session();
    session(session const &) = delete;
    session &operator=(session const &) = delete;
  };

  session *new_session(model &m, int32_t context);
  void free_session(session *s);
  void reset(session &s);
  void copy_session(session &dst, session const &src);
  void truncate(session &s, int32_t pos);

  void eval(session &s, int32_t const *ids, size_t n);
  void eval(session &s, std::vector<int32_t> const &ids);

  // Sampling & top-k
  struct top_token
  {
    int32_t id{};
    std::string piece;
    float logit{};
    float logprob{};
    float prob{};
  };

  std::vector<top_token> top(session const &s, int32_t n);
  float logprob(session const &s, int32_t id);
  int32_t sample(session const &s, double temperature, double top_p, int32_t top_k, uint64_t seed);

  // Steering (direction file format: raw f32 [2][layers][hidden], attn then ffn)
  void steer(session &s, std::string const &path, float attn_scale, float ffn_scale, bool additive = false);
  void add_steering(session &s, std::string const &path, float attn_scale, float ffn_scale, bool additive = false);
  void steer_vectors(session &s, std::vector<float> const &attn_dir, std::vector<float> const &ffn_dir,
                     float attn_scale, float ffn_scale, std::string const &label = "<inline>");
  void scale_steering(session &s, float factor);
  void set_steering_scales(session &s, std::vector<float> const &attn, std::vector<float> const &ffn);
  void clear_steering(session &s);

  // Verification: runs CPU reference and CUDA path from the same session state
  // and compares embed, every layer's output, final hidden state, and logits.
  check_result check_gpu(session &s, std::vector<int32_t> const &ids);

  // GPU info string (e.g. "NVIDIA RTX PRO 6000 Blackwell (96 GB)" or "none").
  std::string gpu_name(model const &m);
  size_t gpu_vram_bytes(model const &m);
}
