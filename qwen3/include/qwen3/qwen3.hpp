// Qwen3: in-process C++/Metal inference engine for Qwen3ForCausalLM models
// (Goedel-Prover-V2-8B, Qwen3-0.6B, Qwen3-4B, Qwen3-8B, Qwen3-32B, ...)
// with affine 4-bit group-64 quantization, zero-copy Apple Silicon Metal GPU
// execution, per-layer tracing/steering/ablation, and exact speculative decoding.
#pragma once

#include <cstdint>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

namespace qwen3
{
  inline constexpr int32_t Q4_GROUP = 64;

  enum class dtype : int32_t
  {
    f32,
    bf16,
    f16,
    u8,
    u32,
    i32,
    i64
  };

  char const *dtype_name(dtype t);
  size_t dtype_size(dtype t);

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

  struct config
  {
    int32_t layers{ 36 };
    int32_t hidden{ 4096 };
    int32_t intermediate{ 12288 };
    int32_t vocab{ 151936 };
    int32_t context{ 40960 };
    int32_t heads{ 32 };
    int32_t kv_heads{ 8 };
    int32_t head_dim{ 128 };
    int32_t group_size{ Q4_GROUP };
    float rms_norm_eps{ 1e-6f };
    float rope_theta{ 1000000.0f };
    bool tie_word_embeddings{ false };
    int32_t bos_token{ 151643 };
    int32_t eos_token{ 151645 };
    int32_t im_start_token{ 151644 };
    int32_t im_end_token{ 151645 };
    int32_t think_start_token{ 151667 };
    int32_t think_end_token{ 151668 };
  };

  // Affine 4-bit quantized linear / embedding matrix (group size 64):
  //   weight: [out_features, in_features / 2] u8  (low nibble = even col, high nibble = odd col)
  //   params: [out_features, in_features / 64, 2] f16  (pairs of (scale, bias) per 64 cols)
  //   dequant(row, col) = float(nibble) * scale + bias
  struct q4_linear
  {
    tensor const *weight{};
    tensor const *params{}; // f16 pairs: [scale, bias]
    int32_t out_features{};
    int32_t in_features{};
  };

  struct layer_weights
  {
    int32_t index{};
    tensor const *input_layernorm{};          // [hidden] bf16
    tensor const *post_attention_layernorm{}; // [hidden] bf16
    tensor const *q_norm{};                   // [head_dim] bf16
    tensor const *k_norm{};                   // [head_dim] bf16

    q4_linear q_proj;
    q4_linear k_proj;
    q4_linear v_proj;
    q4_linear o_proj;
    q4_linear mlp_gate;
    q4_linear mlp_up;
    q4_linear mlp_down;
  };

  struct tokenizer
  {
    std::vector<std::string> pieces;
    std::unordered_map<std::string, int32_t> ids;
    std::vector<bool> special;
    std::vector<std::pair<std::string, int32_t>> specials;
    std::unordered_map<uint64_t, uint64_t> merges;
  };

  struct pool;
  struct metal_backend;
  struct metal_session;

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

    q4_linear embed;
    tensor const *out_norm{}; // [hidden] bf16
    q4_linear lm_head;        // aliases embed when tie_word_embeddings == true

    qwen3::tokenizer tok;
    int32_t threads{};
    std::vector<uint8_t> ablate;
    bool ablated() const;

    metal_backend *gpu{};
    bool use_gpu{ true };

    void const *map{};
    size_t map_size{};
    std::unique_ptr<qwen3::pool> workers;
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

  // Converts a Hugging Face Qwen3 safetensors directory into a single 16 KiB-aligned
  // QWEN3Q4 binary file (affine Q4 group-64 weights + BF16 norms + tokenizer.json).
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

  struct layer_cache
  {
    int32_t slots{};
    int32_t kv_heads{};
    int32_t head_dim{};
    std::vector<uint16_t> k;
    std::vector<uint16_t> v;
  };

  struct steering_term
  {
    std::string path;
    std::vector<float> attn_dir;    // [layers * hidden]
    std::vector<float> ffn_dir;     // [layers * hidden]
    std::vector<float> attn_scales; // [layers]
    std::vector<float> ffn_scales;  // [layers]
    float attn_scale{};
    float ffn_scale{};
    bool additive{ false };
  };

  struct check_row
  {
    int32_t layer{};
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

  struct spec_stats
  {
    uint64_t steps{};
    uint64_t drafted{};
    uint64_t accepted{};
    uint64_t emitted{};
    double draft_ms{};
    double verify_ms{};
  };

  struct session
  {
    model &m;
    int32_t context{};
    int32_t position{};
    std::vector<int32_t> tokens;
    std::vector<layer_cache> cache;
    std::vector<float> logits;        // [vocab] for the last evaluated token
    std::vector<float> batch_logits;  // [T * vocab] when all_logits is requested

    bool tracing{ false };
    std::vector<trace_entry> trace;

    std::vector<steering_term> steering;
    uint64_t steering_version{};

    // Optional attached draft session for exact lossless speculative decoding
    session *draft{ nullptr };
    bool owns_draft{ false };
    int32_t draft_depth{ 5 }; // 0 = disabled, 1..8 = draft tokens per verify step
    spec_stats spec;

    metal_session *gpu_sess{};
    bool gpu_dirty{ false };

    session(model &m, int32_t context);
    ~session();
    session(session const &) = delete;
    session &operator=(session const &) = delete;
  };

  session *make_session(model &m, int32_t context);
  void free_session(session *s);
  void reset(session &s);
  void copy(session &dst, session const &src);
  void truncate(session &s, int32_t pos);

  void eval(session &s, int32_t const *ids, size_t n);
  void eval(session &s, std::vector<int32_t> const &ids);
  void eval_all_logits(session &s, int32_t const *ids, size_t n);

  struct top_entry
  {
    int32_t id{};
    std::string piece;
    float logit{};
    float logprob{};
    float prob{};
  };

  std::vector<top_entry> top(session const &s, int32_t n);
  float logprob(session const &s, int32_t id);
  int32_t sample(session const &s, float temperature, float top_p, int32_t top_k, uint64_t seed);
  int32_t sample_from_logits(float const *logits, int32_t vocab, float temperature, float top_p, int32_t top_k, uint64_t seed);

  // Attach/detach a draft model (e.g. Qwen3-0.6B) to a session for speculative decoding.
  // depth > 0 enables drafting up to `depth` tokens (1..8); depth <= 0 disables drafting.
  void attach_draft(session &s, model *draft_model, int32_t depth);
  void set_draft_depth(session &s, int32_t depth);

  // Exact speculative decoding step: produces 1..min(limit, draft_depth+1) tokens
  // guaranteed bit-identical (greedy) or distribution-identical (sampled) to target-only eval!
  std::vector<int32_t> speculate(session &s, float temperature, float top_p, int32_t top_k, uint64_t seed, int32_t limit);

  void steer(session &s, std::string const &path, float attn_scale, float ffn_scale, bool additive = false);
  void add_steering(session &s, std::string const &path, float attn_scale, float ffn_scale, bool additive = false);
  void scale_steering(session &s, float factor);
  void set_steering_scales(session &s, std::vector<float> const &attn_scales, std::vector<float> const &ffn_scales);
  void clear_steering(session &s);

  void set_ablation(model &m, int32_t layer, uint8_t mask);
  check_result check_gpu(session &s, std::vector<int32_t> const &ids);

  // GPU info helpers
  bool gpu_available(model const &m);
  std::string gpu_name(model const &m);
  double gpu_vram_gb(model const &m);
}
