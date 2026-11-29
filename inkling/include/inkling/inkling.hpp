// Inkling: an inference engine for Inkling 2 Mini (Thinking Machines'
// Inkling2LoopForConditionalGeneration), text only.
//
// The engine's data structures are public: a model's configuration, tensors,
// per-layer weights and execution plan, and a session's tokens, caches,
// logits and (with tracing on) the named intermediate values of its last
// evaluated token. jank includes this header and reads them directly.
//
// libinkling is built with jank's clang and libc++ (see the Makefile), so the
// standard library types here are the ones jank uses. Errors are thrown as
// std::runtime_error.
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

namespace inkling
{
  enum class dtype : int32_t
  {
    f32,
    bf16,
    u32,
    u8,
    i32,
    f16,
    i64
  };

  char const *dtype_name(dtype t);
  size_t dtype_size(dtype t);

  // A view of data: a tensor of the model file, or of a cache or trace.
  // Shapes are row-major.
  struct tensor
  {
    std::string name;
    dtype type{};
    std::vector<int64_t> shape;
    void const *data{};
    uint64_t nbytes{};

    int64_t numel() const;
    int64_t dim(int32_t i) const { return shape.at(static_cast<size_t>(i)); }
    // Element i (row-major) as a float; packed types give their raw integer.
    float get(int64_t i) const;
  };

  // The text model's configuration (config.json's text_config).
  struct config
  {
    int32_t layers{};
    int32_t hidden{};
    int32_t vocab{};
    int32_t unpadded_vocab{};
    int32_t context{};
    int32_t head_dim{};
    int32_t heads{};
    int32_t kv_heads{};
    int32_t local_head_dim{};
    int32_t local_heads{};
    int32_t local_kv_heads{};
    int32_t rel_dim{};
    int32_t rel_extent{};
    int32_t window{};
    int32_t conv_taps{};
    int32_t experts{};
    int32_t top_k{};
    int32_t expert_width{};
    int32_t residual_block{};
    bool loop{};
    int32_t loop_start{};
    int32_t loop_end{};
    int32_t loop_passes{};
    int32_t gate_rank{};
    float norm_eps{};
    float qk_clip{};
    float rel_clip{};
    float log_floor{};
    float log_alpha{};
    float route_scale{};
    float gate_cap{};
    float up_cap{};
    float logit_cap{};
    std::vector<int32_t> local_layers;
    int32_t eos_token{};
  };

  // One step of the decoder: a physical layer, which pass of the loop runs
  // it, and whether its attention is local (a sliding window).
  struct visit
  {
    int32_t layer{};
    int32_t pass{};
    bool local{};
  };

  // A short causal convolution over time. Fixed: `weight` [channels, 1, taps],
  // taps in chronological order. Projected: `static_w` [taps, channels] plus
  // per-token taps from `weight_proj` [heads * taps, hidden], indexed by lag.
  struct short_conv
  {
    tensor const *weight{};
    tensor const *static_w{};
    tensor const *weight_proj{};
    int32_t heads{};
    int32_t channels{};
  };

  struct attention_weights
  {
    tensor const *wq{};
    tensor const *wk{};
    tensor const *wv{};
    tensor const *wo{};
    tensor const *wr{};
    tensor const *gate{};
    tensor const *sink{};
    tensor const *rel_proj{};
    tensor const *q_scale{};
    tensor const *r_scale{};
    short_conv k_conv;
    short_conv v_conv;
    int32_t head_dim{};
    int32_t heads{};
    int32_t kv_heads{};
    int32_t window{};
    int32_t rel_extent{};
  };

  // A loop controller: mixes the previous pass's output into a layer input.
  struct message_gate
  {
    tensor const *down{};
    tensor const *gain{};
    tensor const *forget{};
  };

  // Routed experts' weights. NVFP4: packed E2M1 values ([experts, rows,
  // cols / 8] u32), an E4M3 scale per 16 columns ([experts, rows, cols / 16]
  // u8), and a per-expert scale amax / denominator. MXFP8 (the last layers):
  // E4M3 values ([experts, rows, cols / 4] u32) and a power-of-two (E8M0)
  // scale per 32 columns; no per-expert scale.
  struct expert_bank
  {
    bool nvfp4{};
    tensor const *weight{};
    tensor const *scales{};
    tensor const *amax{};
    tensor const *denominator{};
    int32_t rows{};
    int32_t cols{};
  };

  struct layer_weights
  {
    int32_t index{};
    bool local{};
    attention_weights attn;
    std::array<tensor const *, 3> attn_norm{};
    // Residual-mix query of the attention inputs: [hidden] or, for a global
    // layer, [3, hidden] (q, k, v). Absent for layer 0.
    tensor const *attn_query{};
    short_conv attn_conv;
    tensor const *router{};
    tensor const *router_bias{};
    expert_bank gate_up;
    expert_bank down;
    tensor const *mlp_norm{};
    tensor const *mlp_query{};
    short_conv mlp_conv;
    // Loop layers: controllers for q, k, v and feed-forward inputs, and the
    // queries [4, hidden] mixing the previous pass into their messages.
    std::vector<message_gate> messages;
    std::vector<float> message_queries;
  };

  struct tokenizer
  {
    std::vector<std::string> pieces;
    std::unordered_map<std::string, int32_t> ids;
    std::vector<bool> special;
    std::vector<std::pair<std::string, int32_t>> specials;
    // (left << 32 | right) -> (rank << 32 | merged id)
    std::unordered_map<uint64_t, uint64_t> merges;
    bool ignore_merges{};
  };

  struct pool;
  struct metal_backend;
  struct metal_session;

  // Parts of a visit that can be switched off (model::ablate).
  enum ablation : uint8_t
  {
    no_attention = 1, // attention adds nothing to the stream (keys and values are still cached)
    no_feed_forward = 2, // the experts add nothing
    no_messages = 4 // a later pass of the loop ignores the previous pass (no controllers)
  };

  struct model
  {
    std::string path;
    config cfg;
    std::vector<tensor> tensors;
    std::unordered_map<std::string, size_t> index;
    std::map<std::string, std::string_view> files;
    std::vector<visit> plan;
    std::vector<layer_weights> layers;
    tensor const *embed{};
    tensor const *embed_norm{};
    tensor const *unembed{};
    tensor const *out_norm{};
    tensor const *out_query{};
    inkling::tokenizer tok;
    int32_t threads{};
    // Quantize the experts' inputs as the checkpoint's reference does (NVFP4
    // with 4-over-6 block scales, or MXFP8). Off: FP32 inputs.
    bool quantize_expert_inputs{ true };
    // One token over a context of 2,048 tokens or more on the GPU: the global
    // layers' attention split across the keys and merged (att_split, att_merge)
    // rather than a threadgroup a head. The same arithmetic in another order.
    bool split_attention{ true };
    // Experiments. ablate has a set of `ablation` bits per visit of the plan,
    // and banned_experts, per layer, experts the router may not choose.
    // While any is set, evals run on the CPU path, which implements them.
    std::vector<uint8_t> ablate;
    std::vector<std::vector<int32_t>> banned_experts;
    bool ablated() const;
    // The Metal backend, when the machine and the model's sizes allow it
    // (null otherwise). use_gpu chooses it for evals; sessions made while a
    // model has a backend can run on either.
    metal_backend *gpu{};
    bool use_gpu{ true };

    void const *map{};
    size_t map_size{};
    std::unique_ptr<inkling::pool> workers;
    // One forward pass at a time on a model: evals of its sessions from
    // different threads wait for each other (the workers, and the weight
    // copies made on first use, are the model's).
    std::mutex running;
    // Evals of one token on different sessions from different threads are
    // made one forward (eval_batch) when they meet: a token that comes while a
    // forward runs waits, and the next forward takes every token waiting. Each
    // session ends as after its own eval (the same bits). Off: each its own.
    bool auto_batch{ true };
    struct batch_queue;
    std::unique_ptr<batch_queue> batching;

    model();
    ~model();
    model(model const &) = delete;
    model &operator=(model const &) = delete;

    tensor const *find(std::string_view name) const;
    tensor const &at(std::string_view name) const;
    // A tensor's values as F32 (converted once and kept).
    float const *f32(tensor const *t) const;
    mutable std::unordered_map<tensor const *, std::vector<float>> f32_copies;
  };

  // Opens a model file written by convert.
  model *open(std::string const &path);
  void close(model *m);
  void set_threads(model &m, int32_t n);

  // Converts a checkpoint into a model file. `source` is a directory of
  // safetensors files with config.json and the tokenizer files, or a
  // manifest listing tensor blobs (Ollama's `manifests/.../<tag>`; the blobs
  // are read from the `blobs` directory beside `manifests`).
  void convert(std::string const &source, std::string const &out_path);

  std::vector<int32_t> tokenize(model const &m, std::string_view text, bool special);
  std::string detokenize(model const &m, int32_t const *ids, size_t n);
  std::string detokenize(model const &m, std::vector<int32_t> const &ids);
  int32_t token_id(model const &m, std::string_view piece);

  // A named value recorded while tracing, for the last token of an eval.
  struct trace_entry
  {
    std::string name;
    std::vector<int64_t> shape;
    std::vector<float> values;
  };

  // The caches of one visit. Keys and values are [slots, kv_heads, head_dim]
  // IEEE halves: the reference's BF16-rounded value, held in a half so that
  // the GPU can load blocks of them directly (a value below 2^-17 in
  // magnitude loses its last bits). Their buffers have rows up to a
  // multiple of 32 slots. A local visit keeps a ring of window + chunk positions (slot =
  // pos % slots). conv: the last taps - 1 inputs of the key, value,
  // attention-output and feed-forward-output convolutions, F32 [taps - 1,
  // conv_width].
  //
  // The memory is shared by the CPU and the GPU (Metal buffers), or mapped
  // lazily when there's no GPU backend.
  struct visit_cache
  {
    int32_t slots{};
    int32_t kv_heads{};
    int32_t head_dim{};
    uint16_t *k{};
    uint16_t *v{};
    std::array<float *, 4> conv{};
    std::array<int32_t, 4> conv_width{};
    // A draft's check (an eval with all_logits): each convolution's inputs
    // [max_rows, width], and its history before the check, to roll back to any
    // of the check's tokens (`truncate`).
    std::array<float *, 4> kept{};
    std::array<std::vector<float>, 4> before{};

    // Elements of k (and of v), with the padding rows.
    size_t kv_elements() const { return static_cast<size_t>((slots + 31) / 32 * 32) * kv_heads * head_dim; }
    // Slot of a position.
    int32_t slot(int32_t pos) const { return pos % slots; }
  };

  // The values of one visit for every token of a chunk, at the points where
  // the CPU and GPU paths are compared (check.cpp). Row-major; the first
  // dimension is the token.
  struct visit_capture
  {
    // The controllers of a visit with messages (q, k, v, feed-forward): the
    // normalized pair of input and message [T, 2 hidden], and its low-rank
    // projection [T, gate_rank].
    std::array<std::vector<float>, 4> pairs, compressed;
    // The normalized attention inputs of q, k and v: [T, hidden].
    std::array<std::vector<float>, 3> inputs;
    // Projections as they come out (rounded), before the clip or the
    // convolution: queries, relative features, keys, values, the projected
    // convolution taps of a global visit [T, kv_heads * taps], and attention's
    // output [T, hidden]; and the keys and values after their convolution.
    std::vector<float> q_proj, r_proj, k_proj, v_proj, k_taps, v_taps, k_conv, v_conv, attn_proj;
    // Queries and relative features after the clip, [T, heads * head_dim] and
    // [T, heads * rel_dim]; sink logits [T, heads]; the output gate's
    // projection [T, heads * head_dim].
    std::vector<float> q, r, sink, gate;
    // The keys and values written to the cache: halves [T, kv_heads * head_dim].
    std::vector<uint16_t> k, v;
    // The convolution histories after the visit (as in visit_cache).
    std::array<std::vector<float>, 4> conv;
    // Attention's gated output before its projection: [T, heads * head_dim].
    std::vector<float> attended;
    // The stream's partial sum after attention, and after the visit: [T, hidden].
    std::vector<float> after_attention, partial;
    // The normalized feed-forward input: [T, hidden].
    std::vector<float> ffn_input;
    // Router logits [T, experts]; the chosen experts by decreasing score and
    // their weights: [T, top_k].
    std::vector<float> router;
    std::vector<int32_t> experts;
    std::vector<float> expert_weights;
    // The experts' input as they read it (quantized: inner values and each
    // token's maximum): [T, hidden], [T].
    std::vector<float> expert_input, expert_input_max;
    // The gated activations, [T, top_k, expert_width]: as computed, and as
    // the down projection reads them (quantized), with each route's maximum
    // [T, top_k].
    std::vector<float> activations_raw, activations, activation_max;
    // The experts' output before its convolution: [T, hidden]. ffn_routes
    // (CPU only) has each route's part of it, [T, top_k, hidden]: each is
    // rounded before they are summed.
    std::vector<float> ffn, ffn_routes;
  };

  // A forward pass's values: see session::capturing.
  struct capture
  {
    int32_t tokens{};
    int32_t pos{};
    std::vector<float> embed;
    std::vector<visit_capture> visits;
    std::vector<float> hidden;
    std::vector<float> logits;
  };

  // A step of the Metal forward's residual stream bookkeeping (metal.mm): the
  // stream's blocks and partial sum live in numbered slots of one buffer.
  // visit is -1 for the embeddings and the plan's size for the output.
  struct stream_event
  {
    enum class kind : int32_t
    {
      take, // a free slot becomes the partial sum
      push, // the partial sum's slot becomes a block
      restart, // a loop pass starts again from the prelude's slot
      release, // a slot returns to the free list
      read, // a kernel of this visit reads the slot
      write // a kernel of this visit writes the slot
    };

    kind k{};
    int32_t visit{};
    int32_t slot{};
  };

  struct scratch;

  // A per-session activation edit, after the attention projection and the
  // experts' output, before their short convolutions: for each visit,
  //   y = y - scale * direction[visit] * dot(direction[visit], y)
  // A positive scale suppresses the direction; a negative scale amplifies it.
  // Directions are normalized offline, one row of `hidden` per visit; the
  // scales are per visit (0 leaves a visit alone).
  struct steering_layer
  {
    // [visits * hidden], empty when that component is not steered.
    std::vector<float> attn;
    std::vector<float> ffn;
    // [visits].
    std::vector<float> attn_scale;
    std::vector<float> ffn_scale;
    bool active() const { return !attn.empty() || !ffn.empty(); }
  };

  struct steering
  {
    // Applied in order: each layer's edit is another projection.
    std::vector<steering_layer> layers;
    // Bumped whenever the vectors or scales change (the GPU's buffers follow).
    uint64_t version{};
    bool active() const { return !layers.empty(); }
  };

  // The state of one sequence. Several sessions can share a model.
  struct session
  {
    inkling::model *model{};
    int32_t context{};
    int32_t pos{};
    std::vector<int32_t> tokens;
    std::vector<visit_cache> caches;
    std::vector<float> logits;
    // With all_logits on, an eval also keeps every token's logits, row after
    // row (a draft's check), in row_logits; `logits` is still the last one's.
    bool all_logits{};
    std::vector<float> row_logits;
    // Where the last eval with all_logits started (-1: none since), and the
    // logits before it: what `truncate` goes back to.
    int32_t checked_from{ -1 };
    std::vector<float> logits_before;
    // Hidden states kept for a draft model (keep_taps): every evaluated
    // position keeps, as BF16 bits, the partial sum entering each visit of
    // tap_visits and then the final norm's output, at row pos % tap_slots of
    // tap_ring: [tap_slots][tap_visits.size() + 1][hidden]. A position's row
    // stays until tap_slots positions later (rolled-back positions are written
    // again).
    std::vector<int32_t> tap_visits;
    uint16_t *tap_ring{};
    std::vector<uint16_t> tap_storage;
    // The session's draft model (use_draft_model), which speculate uses when
    // given none; freed with the session.
    struct drafter *draft_model{};
    // Tracing: evals run on the CPU and record the named values of their
    // last token.
    bool trace{};
    std::vector<trace_entry> traces;
    std::unique_ptr<inkling::scratch> work;
    // Capturing: each forward (CPU or GPU) fills `captured` with the values
    // of its chunk. On the GPU this runs every stage in its own command
    // buffer, so it is slow.
    bool capturing{};
    inkling::capture captured;
    // The session's steering vectors and scales (see `steering`).
    steering steer;
    // Recording: the Metal forward lists its stream bookkeeping in `events`.
    bool record{};
    std::vector<stream_event> events;
    metal_session *gpu{};
    std::vector<std::pair<void *, size_t>> maps;

    session();
    ~session();
    session(session const &) = delete;
    session &operator=(session const &) = delete;

    trace_entry const *find_trace(std::string_view name) const;
  };

  // Tokens evaluated per forward (longer inputs are split into chunks).
  inline constexpr int32_t max_chunk{ 512 };
  // Tokens an eval with all_logits takes at most (one forward on the GPU).
  inline constexpr int32_t max_rows{ 16 };
  // Sessions in one forward at most (eval_batch makes forwards of this many): over 16
  // rows, the forward's matrix-product and grouped-expert kernels add in another order,
  // and a session's bits would not be those it gets alone.
  inline constexpr int32_t max_batch{ 16 };
  // Positions a session keeps hidden states for a draft model (a window of
  // 1,024 and room for a chunk).
  inline constexpr int32_t tap_slots{ 1024 + max_chunk };

  session *new_session(model &m, int32_t context);
  void free_session(session *s);
  void reset(session &s);
  void copy(session &dst, session const &src);
  // Loads a steering file: [2][visits][hidden] little-endian f32, the attention
  // directions then the feed-forward ones, each direction normalized. Every
  // visit gets `attn_scale` and `ffn_scale` (0 leaves that component alone).
  // A missing or badly sized file throws.
  void set_steering(session &s, std::string const &path, float attn_scale, float ffn_scale);
  // The same with the vectors given (what a direction builder has in memory).
  // The scales are per visit; a shorter scale vector is padded with zeros.
  void set_steering(session &s, std::vector<float> attn, std::vector<float> ffn,
                    std::vector<float> attn_scales, std::vector<float> ffn_scales);
  // Adds another direction layer, keeping the session's existing ones.
  void add_steering(session &s, std::vector<float> attn, std::vector<float> ffn,
                    std::vector<float> attn_scales, std::vector<float> ffn_scales);
  void add_steering(session &s, std::string const &path, float attn_scale, float ffn_scale);
  // Multiplies every visit's scale by `factor` (what a REPL changes mid-session).
  void scale_steering(session &s, float factor);
  // Replaces the per-visit scales; an empty vector leaves that component's scales.
  void set_steering_scales(session &s, std::vector<float> attn_scales, std::vector<float> ffn_scales);
  void clear_steering(session &s);
  // Evaluates tokens at the end of the sequence; the logits of the last one
  // are then in s.logits.
  void eval(session &s, int32_t const *ids, size_t n);
  void eval(session &s, std::vector<int32_t> const &ids);
  // One token for each session (ids[i] is sessions[i]'s), in one forward when they can
  // share it (the GPU; none keeping every row's logits, capturing, recording, keeping taps
  // or drafting), else one at a time: each session ends as after eval of its token.
  void eval_batch(std::vector<session *> const &sessions, std::vector<int32_t> const &ids);
  // The session rolled back to its first `pos` tokens, which must be within
  // the last eval with all_logits (a draft's check): the tokens after are
  // forgotten, as if never evaluated, and the logits are those of token
  // pos - 1. It can go back again, within the same check, until the next eval.
  void truncate(session &s, int32_t pos);
  // The session keeps, from now on, the hidden states a draft model reads
  // (session::tap_visits and tap_ring) for every position it evaluates.
  void keep_taps(session &s, std::vector<int32_t> const &visits);

  // A comparison of two captures, field by field (GPU against CPU).
  struct check_row
  {
    int32_t visit{}; // -1: embeddings; the plan's size: the output
    std::string field;
    int64_t count{}; // values compared
    int64_t different{}; // values that aren't bitwise equal
    int64_t beyond{}; // values further apart than the field's tolerance
    double worst{}; // the largest difference, in the field's unit (see check.cpp)
  };

  struct check_report
  {
    std::vector<check_row> rows;
    int64_t compared{};
    int64_t beyond{};
    bool ok() const { return beyond == 0; }
  };

  // Evaluates ids at the end of the session on the CPU, then again on the
  // GPU from the same state, forcing the CPU's values in after every stage of
  // every visit, so each GPU stage is compared on identical inputs. The
  // session ends as after eval on the CPU.
  check_report check_gpu(session &s, std::vector<int32_t> const &ids);

  // Samples from logits. temperature <= 0 is greedy (argmax).
  int32_t sample(float const *logits, int32_t n, float temperature, float top_p, int32_t top_k, uint64_t &rng);

  // Speculative decoding's draft from the context: after the sequence's
  // tokens and `next`, the tokens that followed the longest earlier match of
  // its end, when that match has at least `least` tokens; at most `most` of
  // them. Empty when there is no such match.
  std::vector<int32_t> context_draft(session const &s, int32_t next, int32_t least, int32_t most);

  // Up to `limit` tokens, the same as `limit` turns of sampling from the
  // session's logits (token i with the generator seeded `(seed + i) | 1`, as
  // inkling.core/sample is) and evaluating the token, but drafted from the
  // context (context_draft with `least` and `most`) and the drafts checked in
  // one forward: drafts are kept while each equals the token sampled at its
  // place. Returns the tokens evaluated (at least one); the session ends as
  // after evaluating them one at a time, the same bits.
  //
  // With a drafter, when the context has no match, the draft model proposes up
  // to its depth (set_draft_depth) tokens instead.
  struct drafter;
  std::vector<int32_t> speculate(session &s, float temperature, float top_p, int32_t top_k, uint64_t seed,
                                 int32_t limit, int32_t least, int32_t most, drafter *d = nullptr);

  // The checkpoint's draft model (a DSpark drafter, docs/drafting.md) for the
  // session, which keeps from now on the hidden states it reads (keep_taps).
  // With cpu, its CPU version (the reference) even for a GPU session.
  drafter *new_drafter(session &s, bool cpu = false);
  void free_drafter(drafter *d);
  // Tokens speculate drafts with it at most (0 to block size - 1; 7 at first);
  // each check takes the depth with the most tokens a millisecond expected,
  // from the times and acceptance measured (as oMLX does).
  // With adaptive false, every check drafts `depth` tokens (for measuring).
  void set_draft_depth(drafter &d, int32_t depth, bool adaptive = true);
  // Up to `count` proposals for the tokens after `anchor`, the token sampled
  // after the session's last one (not yet evaluated), greedy.
  std::vector<int32_t> draft(drafter &d, session const &s, int32_t anchor, int32_t count);
  // The session's own draft model, at most `depth` drafts a check (made the
  // first time); a negative depth removes it.
  void use_draft_model(session &s, int32_t depth);
  // What a drafter's checks did: by depth (drafts a check), the checks, the
  // drafts kept and the milliseconds a check (as measured for choosing); the
  // acceptance at each place.
  struct draft_stats
  {
    int64_t checks{};
    int64_t at_depth[8]{}, kept_at[8]{};
    double ms[8]{};
    // Milliseconds in all by depth: the checks, and their drafts.
    double total_ms[8]{}, draft_ms[8]{};
    float accept[8]{};
  };
  draft_stats stats_of(drafter const &d);
}
