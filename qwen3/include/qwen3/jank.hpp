#pragma once

// qwen3's jank layer: the C++ functions src/qwen3/core.jank calls.
// API-compatible with glimmer::jank_layer & llm.core, plus exact speculative decoding.
#include <qwen3/qwen3.hpp>

#include <algorithm>
#include <cmath>
#include <thread>

#include <jank/runtime/context.hpp>
#include <jank/runtime/core.hpp>
#include <jank/runtime/core/make_box.hpp>
#include <jank/runtime/core/seq.hpp>
#include <jank/runtime/core/truthy.hpp>
#include <jank/runtime/obj/keyword.hpp>
#include <jank/runtime/obj/opaque_box.hpp>
#include <jank/runtime/obj/persistent_array_map.hpp>
#include <jank/runtime/obj/persistent_string.hpp>
#include <jank/runtime/obj/persistent_vector.hpp>

namespace qwen3::jank_layer
{
  namespace rt = ::jank::runtime;
  using rt::object_ref;

  inline constexpr char const *model_box{ "qwen3::model" };
  inline constexpr char const *session_box{ "qwen3::session" };

  inline jtl::immutable_string istr(std::string_view const s) { return { s.data(), s.size() }; }
  inline std::string to_std(object_ref const o) { auto const s{ o.to_string() }; return { s.data(), s.size() }; }
  inline object_ref str(std::string_view const s) { return rt::make_box<rt::obj::persistent_string>(istr(s)); }
  inline object_ref kw(std::string_view const s) { return rt::__rt_ctx->intern_keyword(istr(s)).expect_ok(); }
  inline object_ref num(int64_t const i) { return rt::make_box(i); }
  inline object_ref real(double const d) { return rt::make_box(d); }
  inline object_ref boolean(bool const b) { return b ? object_ref{ rt::jank_true } : object_ref{ rt::jank_false }; }
  inline int64_t to_int(object_ref const o) { return rt::to_int(o); }
  inline double to_real(object_ref const o) { return rt::to_real(o); }

  template <typename F>
  auto guarded(F &&f) -> decltype(f())
  {
    try { return f(); }
    catch(std::exception const &e)
    {
      throw static_cast<object_ref>(rt::ex_info(istr(e.what()), rt::obj::persistent_array_map::empty()));
    }
  }

  struct map_builder
  {
    object_ref m{ rt::obj::persistent_array_map::empty() };
    map_builder &operator()(std::string_view const k, object_ref const v)
    {
      m = rt::assoc(m, kw(k), v);
      return *this;
    }
  };

  template <typename T, typename F>
  object_ref vec_of(T const &items, F &&f)
  {
    object_ref v{ rt::obj::persistent_vector::empty() };
    for(auto const &x : items) v = rt::conj(v, f(x));
    return v;
  }

  inline std::vector<int32_t> to_i32_vec(object_ref const seq)
  {
    std::vector<int32_t> out;
    auto const n = rt::sequence_length(seq);
    out.reserve(n);
    for(size_t i = 0; i < n; ++i)
      out.push_back(static_cast<int32_t>(to_int(rt::nth(seq, num(static_cast<int64_t>(i))))));
    return out;
  }

  inline std::vector<float> to_f32_vec(object_ref const seq)
  {
    std::vector<float> out;
    auto const n = rt::sequence_length(seq);
    out.reserve(n);
    for(size_t i = 0; i < n; ++i)
      out.push_back(static_cast<float>(to_real(rt::nth(seq, num(static_cast<int64_t>(i))))));
    return out;
  }

  template <typename T>
  T *unbox(object_ref const o, char const *canonical)
  {
    if(o.get_type() != rt::object_type::opaque_box)
      throw static_cast<object_ref>(rt::ex_info(istr(std::string{ "qwen3: expected a " } + canonical), rt::obj::persistent_array_map::empty()));
    auto const b{ rt::expect_object<rt::obj::opaque_box>(o) };
    if(std::string_view{ b->canonical_type.data(), b->canonical_type.size() } != canonical)
      throw static_cast<object_ref>(rt::ex_info(istr(std::string{ "qwen3: expected a " } + canonical), rt::obj::persistent_array_map::empty()));
    auto const p{ static_cast<T *>(b->data.data) };
    if(!p)
      throw static_cast<object_ref>(rt::ex_info(istr(std::string{ "qwen3: the " } + canonical + " was freed"), rt::obj::persistent_array_map::empty()));
    return p;
  }

  inline model *model_of(object_ref const o) { return unbox<model>(o, model_box); }
  inline session *session_of(object_ref const o) { return unbox<session>(o, session_box); }

  inline int64_t thread_token() { return static_cast<int64_t>(std::hash<std::thread::id>{}(std::this_thread::get_id())); }

  // ---- Model ----

  inline object_ref convert(object_ref const src, object_ref const out)
  {
    return guarded([&] { qwen3::convert(to_std(src), to_std(out)); return out; });
  }

  inline object_ref open_model(object_ref const path)
  {
    return guarded([&] {
      auto *m = qwen3::open(to_std(path));
      return rt::make_box<rt::obj::opaque_box>(m, istr(model_box));
    });
  }

  inline object_ref close_model(object_ref const o)
  {
    return guarded([&] {
      auto const b{ rt::expect_object<rt::obj::opaque_box>(o) };
      if(auto *m = static_cast<model *>(b->data.data))
      {
        qwen3::close(m);
        b->data.data = nullptr;
      }
      return object_ref{ rt::jank_nil };
    });
  }

  inline object_ref is_model(object_ref const o)
  {
    if(o.get_type() != rt::object_type::opaque_box) return boolean(false);
    auto const b{ rt::expect_object<rt::obj::opaque_box>(o) };
    return boolean(std::string_view{ b->canonical_type.data(), b->canonical_type.size() } == model_box && b->data.data != nullptr);
  }

  inline object_ref is_session(object_ref const o)
  {
    if(o.get_type() != rt::object_type::opaque_box) return boolean(false);
    auto const b{ rt::expect_object<rt::obj::opaque_box>(o) };
    return boolean(std::string_view{ b->canonical_type.data(), b->canonical_type.size() } == session_box && b->data.data != nullptr);
  }

  inline object_ref model_path(object_ref const o) { return str(model_of(o)->path); }

  inline object_ref config_of(object_ref const o)
  {
    auto const *m = model_of(o);
    auto const &c = m->cfg;
    return map_builder{}
      ("layers", num(c.layers))
      ("hidden", num(c.hidden))
      ("intermediate", num(c.intermediate))
      ("vocab", num(c.vocab))
      ("context", num(c.context))
      ("heads", num(c.heads))
      ("kv-heads", num(c.kv_heads))
      ("head-dim", num(c.head_dim))
      ("group-size", num(c.group_size))
      ("rms-norm-eps", real(c.rms_norm_eps))
      ("rope-theta", real(c.rope_theta))
      ("tie-word-embeddings", boolean(c.tie_word_embeddings))
      ("bos-token", num(c.bos_token))
      ("eos-token", num(c.eos_token))
      ("im-start-token", num(c.im_start_token))
      ("im-end-token", num(c.im_end_token))
      ("think-start-token", num(c.think_start_token))
      ("think-end-token", num(c.think_end_token))
      ("gpu", str(gpu_name(*m)))
      ("gpu-vram-gb", real(gpu_vram_gb(*m)))
      .m;
  }

  inline object_ref plan_of(object_ref const o)
  {
    auto const *m = model_of(o);
    object_ref v{ rt::obj::persistent_vector::empty() };
    for(int32_t i = 0; i < m->cfg.layers; ++i)
    {
      v = rt::conj(v, map_builder{}
        ("visit", num(i))("layer", num(i))("pass", num(0))
        ("local", boolean(false))("rope-theta", real(m->cfg.rope_theta)).m);
    }
    return v;
  }

  inline object_ref tensors_of(object_ref const o)
  {
    auto const *m = model_of(o);
    return vec_of(m->tensors, [](tensor const &t) {
      return map_builder{}
        ("name", str(t.name))
        ("dtype", str(dtype_name(t.type)))
        ("shape", vec_of(t.shape, [](int64_t d) { return num(d); }))
        ("bytes", num(static_cast<int64_t>(t.nbytes))).m;
    });
  }

  inline object_ref tensor_info(object_ref const o, object_ref const name)
  {
    auto const *t = model_of(o)->find(to_std(name));
    if(!t) return object_ref{ rt::jank_nil };
    return map_builder{}
      ("name", str(t->name))
      ("dtype", str(dtype_name(t->type)))
      ("shape", vec_of(t->shape, [](int64_t d) { return num(d); }))
      ("bytes", num(static_cast<int64_t>(t->nbytes))).m;
  }

  inline object_ref tensor_values(object_ref const o, object_ref const name, int64_t start, int64_t n)
  {
    return guarded([&] {
      auto const &t = model_of(o)->at(to_std(name));
      int64_t lim = std::min(t.numel(), start + n);
      object_ref v{ rt::obj::persistent_vector::empty() };
      for(int64_t i = std::max<int64_t>(0, start); i < lim; ++i) v = rt::conj(v, real(t.get(i)));
      return v;
    });
  }

  inline object_ref layer_info(object_ref const o, int64_t idx)
  {
    auto const *m = model_of(o);
    if(idx < 0 || idx >= m->cfg.layers) return object_ref{ rt::jank_nil };
    auto const &lw = m->layers[static_cast<size_t>(idx)];
    return map_builder{}
      ("layer", num(idx))
      ("input-layernorm", str(lw.input_layernorm->name))
      ("post-attention-layernorm", str(lw.post_attention_layernorm->name))
      ("q-norm", str(lw.q_norm->name))
      ("k-norm", str(lw.k_norm->name))
      ("q-proj", str(lw.q_proj.weight->name))
      ("k-proj", str(lw.k_proj.weight->name))
      ("v-proj", str(lw.v_proj.weight->name))
      ("o-proj", str(lw.o_proj.weight->name))
      ("mlp-gate", str(lw.mlp_gate.weight->name))
      ("mlp-up", str(lw.mlp_up.weight->name))
      ("mlp-down", str(lw.mlp_down.weight->name)).m;
  }

  inline object_ref options_of(object_ref const o)
  {
    auto const *m = model_of(o);
    return map_builder{}("gpu", boolean(m->use_gpu))("threads", num(m->threads)).m;
  }

  inline object_ref set_option(object_ref const o, object_ref const k, object_ref const v)
  {
    auto *m = model_of(o);
    std::string ks = to_std(k);
    if(ks == ":gpu") m->use_gpu = rt::truthy(v);
    else if(ks == ":threads") set_threads(*m, static_cast<int32_t>(to_int(v)));
    return options_of(o);
  }

  // ---- Tokenizer ----

  inline object_ref tokenize_str(object_ref const o, object_ref const text, bool special)
  {
    auto ids = tokenize(*model_of(o), to_std(text), special);
    return vec_of(ids, [](int32_t id) { return num(id); });
  }

  inline object_ref tokenize_for(object_ref const s, object_ref const text)
  {
    auto ids = tokenize(session_of(s)->m, to_std(text), true);
    return vec_of(ids, [](int32_t id) { return num(id); });
  }

  inline object_ref detokenize_ids(object_ref const o, object_ref const ids)
  {
    return str(detokenize(*model_of(o), to_i32_vec(ids)));
  }

  inline object_ref token_id_of(object_ref const o, object_ref const piece)
  {
    int32_t id = token_id(*model_of(o), to_std(piece));
    return id < 0 ? object_ref{ rt::jank_nil } : num(id);
  }

  inline object_ref pieces_of(object_ref const o, object_ref const ids)
  {
    auto const *m = model_of(o);
    auto v = to_i32_vec(ids);
    return vec_of(v, [&](int32_t id) {
      return map_builder{}("id", num(id))("piece", str(detokenize(*m, &id, 1))).m;
    });
  }

  // ---- Sessions ----

  inline object_ref make_session(object_ref const m_o, int64_t ctx)
  {
    return guarded([&] {
      auto *s = qwen3::make_session(*model_of(m_o), static_cast<int32_t>(ctx));
      return rt::make_box<rt::obj::opaque_box>(s, istr(session_box));
    });
  }

  inline object_ref free_sess(object_ref const o)
  {
    return guarded([&] {
      auto const b{ rt::expect_object<rt::obj::opaque_box>(o) };
      if(auto *s = static_cast<session *>(b->data.data))
      {
        qwen3::free_session(s);
        b->data.data = nullptr;
      }
      return object_ref{ rt::jank_nil };
    });
  }

  inline object_ref session_info(object_ref const o)
  {
    auto const *s = session_of(o);
    return map_builder{}
      ("position", num(s->position))
      ("context", num(s->context))
      ("tracing", boolean(s->tracing))
      ("draft-attached", boolean(s->draft != nullptr))
      ("draft-depth", num(s->draft_depth))
      ("steering-count", num(static_cast<int64_t>(s->steering.size()))).m;
  }

  inline object_ref spec_stats_of(object_ref const o)
  {
    auto const &st = session_of(o)->spec;
    double acc_rate = st.drafted > 0 ? (100.0 * static_cast<double>(st.accepted) / static_cast<double>(st.drafted)) : 0.0;
    double tok_step = st.steps > 0 ? (static_cast<double>(st.emitted) / static_cast<double>(st.steps)) : 0.0;
    return map_builder{}
      ("steps", num(static_cast<int64_t>(st.steps)))
      ("drafted", num(static_cast<int64_t>(st.drafted)))
      ("accepted", num(static_cast<int64_t>(st.accepted)))
      ("emitted", num(static_cast<int64_t>(st.emitted)))
      ("accept-pct", real(acc_rate))
      ("tokens-per-step", real(tok_step))
      ("draft-ms", real(st.draft_ms))
      ("verify-ms", real(st.verify_ms)).m;
  }

  inline object_ref tail_str(object_ref const o, int64_t n)
  {
    auto const *s = session_of(o);
    size_t k = static_cast<size_t>(std::max<int64_t>(0, n));
    size_t start = s->tokens.size() > k ? s->tokens.size() - k : 0;
    return str(detokenize(s->m, s->tokens.data() + start, s->tokens.size() - start));
  }

  inline object_ref eval_text(object_ref const o, object_ref const text)
  {
    return guarded([&] {
      auto *s = session_of(o);
      auto ids = tokenize(s->m, to_std(text), true);
      eval(*s, ids);
      return num(s->position);
    });
  }

  inline object_ref eval_ids(object_ref const o, object_ref const ids)
  {
    return guarded([&] {
      auto *s = session_of(o);
      eval(*s, to_i32_vec(ids));
      return num(s->position);
    });
  }

  inline object_ref reset_sess(object_ref const o) { reset(*session_of(o)); return o; }
  inline object_ref copy_sess(object_ref const dst, object_ref const src) { copy(*session_of(dst), *session_of(src)); return dst; }
  inline object_ref truncate_sess(object_ref const o, int64_t pos) { truncate(*session_of(o), static_cast<int32_t>(pos)); return num(session_of(o)->position); }
  inline object_ref position_of(object_ref const o) { return num(session_of(o)->position); }
  inline object_ref tokens_of(object_ref const o) { return vec_of(session_of(o)->tokens, [](int32_t id) { return num(id); }); }
  inline object_ref logits_of(object_ref const o) { return vec_of(session_of(o)->logits, [](float v) { return real(v); }); }

  inline object_ref top_k(object_ref const o, int64_t n)
  {
    auto entries = top(*session_of(o), static_cast<int32_t>(n));
    return vec_of(entries, [](top_entry const &e) {
      return map_builder{}("id", num(e.id))("piece", str(e.piece))("logit", real(e.logit))("logprob", real(e.logprob))("prob", real(e.prob)).m;
    });
  }

  inline object_ref logprob_of(object_ref const o, int64_t id) { return real(logprob(*session_of(o), static_cast<int32_t>(id))); }

  inline object_ref sample_next(object_ref const o, double temp, double top_p, int64_t top_k, int64_t seed)
  {
    return num(sample(*session_of(o), static_cast<float>(temp), static_cast<float>(top_p), static_cast<int32_t>(top_k), static_cast<uint64_t>(seed)));
  }

  inline object_ref attach_draft_model(object_ref const s_o, object_ref const dm_o, int64_t depth)
  {
    return guarded([&] {
      model *dm = rt::truthy(dm_o) ? model_of(dm_o) : nullptr;
      attach_draft(*session_of(s_o), dm, static_cast<int32_t>(depth));
      return session_info(s_o);
    });
  }

  inline object_ref set_draft(object_ref const s_o, int64_t depth)
  {
    set_draft_depth(*session_of(s_o), static_cast<int32_t>(depth));
    return session_info(s_o);
  }

  inline object_ref speculate_step(object_ref const s_o, double temp, double top_p, int64_t top_k, int64_t seed, int64_t limit)
  {
    return guarded([&] {
      auto ids = speculate(*session_of(s_o), static_cast<float>(temp), static_cast<float>(top_p),
                           static_cast<int32_t>(top_k), static_cast<uint64_t>(seed), static_cast<int32_t>(limit));
      return vec_of(ids, [](int32_t id) { return num(id); });
    });
  }

  // ---- Tracing, Steering, Ablations, Parity ----

  inline object_ref set_trace(object_ref const o, bool on) { session_of(o)->tracing = on; return boolean(on); }
  inline object_ref trace_names(object_ref const o) { return vec_of(session_of(o)->trace, [](trace_entry const &t) { return str(t.name); }); }

  inline object_ref trace_value(object_ref const o, object_ref const name)
  {
    std::string target = to_std(name);
    for(auto const &t : session_of(o)->trace)
    {
      if(t.name == target)
      {
        return map_builder{}
          ("name", str(t.name))
          ("shape", vec_of(t.shape, [](int64_t d) { return num(d); }))
          ("values", vec_of(t.values, [](float v) { return real(v); })).m;
      }
    }
    return object_ref{ rt::jank_nil };
  }

  inline object_ref steer_sess(object_ref const o, object_ref const p, double a, double f, bool add)
  {
    return guarded([&] { steer(*session_of(o), to_std(p), static_cast<float>(a), static_cast<float>(f), add); return o; });
  }

  inline object_ref add_steering_sess(object_ref const o, object_ref const p, double a, double f, bool add)
  {
    return guarded([&] { add_steering(*session_of(o), to_std(p), static_cast<float>(a), static_cast<float>(f), add); return o; });
  }

  inline object_ref scale_steer(object_ref const o, double factor) { scale_steering(*session_of(o), static_cast<float>(factor)); return o; }
  inline object_ref set_steer_scales(object_ref const o, object_ref const a, object_ref const f)
  {
    return guarded([&] { set_steering_scales(*session_of(o), to_f32_vec(a), to_f32_vec(f)); return o; });
  }
  inline object_ref clear_steer(object_ref const o) { clear_steering(*session_of(o)); return o; }

  inline object_ref steering_info(object_ref const o)
  {
    return vec_of(session_of(o)->steering, [](steering_term const &st) {
      return map_builder{}("path", str(st.path))("attn", real(st.attn_scale))("ffn", real(st.ffn_scale))("additive", boolean(st.additive)).m;
    });
  }

  inline object_ref set_ablation_fn(object_ref const o, int64_t layer, int64_t mask)
  {
    return guarded([&] { set_ablation(*model_of(o), static_cast<int32_t>(layer), static_cast<uint8_t>(mask)); return o; });
  }

  inline object_ref ablations_of(object_ref const o)
  {
    return vec_of(model_of(o)->ablate, [](uint8_t b) { return num(b); });
  }

  inline object_ref check_gpu_run(object_ref const o, object_ref const ids)
  {
    return guarded([&] {
      auto res = check_gpu(*session_of(o), to_i32_vec(ids));
      return map_builder{}
        ("ok", boolean(res.ok))
        ("compared", num(res.compared))
        ("beyond", num(res.beyond))
        ("rows", vec_of(res.rows, [](check_row const &r) {
          return map_builder{}
            ("layer", num(r.layer))("field", str(r.field))("count", num(r.count))
            ("max-abs", real(r.max_abs))("mean-abs", real(r.mean_abs))
            ("cosine", real(r.cosine))("ok", boolean(r.ok)).m;
        })).m;
    });
  }
}
