#pragma once

// glimmer's jank layer: the C++ functions src/glimmer/core.jank calls.
// Models and sessions are held in opaque boxes; model_of and session_of expose
// glimmer::model* and glimmer::session* directly for jank C++ interop.
#include <glimmer/glimmer.hpp>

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

namespace glimmer::jank_layer
{
  namespace rt = ::jank::runtime;
  using rt::object_ref;

  inline constexpr char const *model_box{ "glimmer::model" };
  inline constexpr char const *session_box{ "glimmer::session" };

  inline jtl::immutable_string istr(std::string_view const s)
  {
    return { s.data(), s.size() };
  }

  inline std::string to_std(object_ref const o)
  {
    auto const s{ o.to_string() };
    return { s.data(), s.size() };
  }

  inline object_ref str(std::string_view const s)
  {
    return rt::make_box<rt::obj::persistent_string>(istr(s));
  }

  inline object_ref kw(std::string_view const s)
  {
    return rt::__rt_ctx->intern_keyword(istr(s)).expect_ok();
  }

  inline object_ref num(int64_t const i)
  {
    return rt::make_box(i);
  }

  inline object_ref real(double const d)
  {
    return rt::make_box(d);
  }

  inline object_ref boolean(bool const b)
  {
    return b ? object_ref{ rt::jank_true } : object_ref{ rt::jank_false };
  }

  inline int64_t to_int(object_ref const o)
  {
    return rt::to_int(o);
  }

  inline double to_real(object_ref const o)
  {
    return rt::to_real(o);
  }

  template <typename F>
  auto guarded(F &&f) -> decltype(f())
  {
    try
    {
      return f();
    }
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
    for(auto const &x : items)
    {
      v = rt::conj(v, f(x));
    }
    return v;
  }

  inline std::vector<int32_t> to_i32_vec(object_ref const seq)
  {
    std::vector<int32_t> out;
    auto const n = rt::sequence_length(seq);
    out.reserve(n);
    for(size_t i = 0; i < n; ++i)
    {
      out.push_back(static_cast<int32_t>(to_int(rt::nth(seq, num(static_cast<int64_t>(i))))));
    }
    return out;
  }

  inline std::vector<float> to_f32_vec(object_ref const seq)
  {
    std::vector<float> out;
    auto const n = rt::sequence_length(seq);
    out.reserve(n);
    for(size_t i = 0; i < n; ++i)
    {
      out.push_back(static_cast<float>(to_real(rt::nth(seq, num(static_cast<int64_t>(i))))));
    }
    return out;
  }

  template <typename T>
  T *unbox(object_ref const o, char const *canonical)
  {
    if(o.get_type() != rt::object_type::opaque_box)
    {
      throw static_cast<object_ref>(rt::ex_info(istr(std::string{ "glimmer: expected a " } + canonical),
                                                rt::obj::persistent_array_map::empty()));
    }
    auto const b{ rt::expect_object<rt::obj::opaque_box>(o) };
    if(std::string_view{ b->canonical_type.data(), b->canonical_type.size() } != canonical)
    {
      throw static_cast<object_ref>(rt::ex_info(istr(std::string{ "glimmer: expected a " } + canonical),
                                                rt::obj::persistent_array_map::empty()));
    }
    auto const p{ static_cast<T *>(b->data.data) };
    if(!p)
    {
      throw static_cast<object_ref>(rt::ex_info(istr(std::string{ "glimmer: the " } + canonical + " was freed"),
                                                rt::obj::persistent_array_map::empty()));
    }
    return p;
  }

  inline model *model_of(object_ref const o) { return unbox<model>(o, model_box); }
  inline session *session_of(object_ref const o) { return unbox<session>(o, session_box); }

  inline int64_t thread_token()
  {
    return static_cast<int64_t>(std::hash<std::thread::id>{}(std::this_thread::get_id()));
  }

  // ---- Model ----

  inline object_ref convert(object_ref const src, object_ref const out)
  {
    return guarded([&] {
      glimmer::convert(to_std(src), to_std(out));
      return out;
    });
  }

  inline object_ref open_model(object_ref const path)
  {
    return guarded([&] {
      auto *m = glimmer::open(to_std(path));
      return rt::make_box<rt::obj::opaque_box>(m, istr(model_box));
    });
  }

  inline object_ref close_model(object_ref const o)
  {
    return guarded([&] {
      auto *m = model_of(o);
      auto const b = rt::expect_object<rt::obj::opaque_box>(o);
      b->data.data = nullptr;
      glimmer::close(m);
      return object_ref{ rt::jank_nil };
    });
  }

  inline object_ref is_model(object_ref const o)
  {
    if(o.get_type() != rt::object_type::opaque_box) return boolean(false);
    auto const b = rt::expect_object<rt::obj::opaque_box>(o);
    return boolean(std::string_view{ b->canonical_type.data(), b->canonical_type.size() } == model_box && b->data.data != nullptr);
  }

  inline object_ref model_path(object_ref const o)
  {
    return guarded([&] { return str(model_of(o)->path); });
  }

  inline object_ref config_of(object_ref const o)
  {
    return guarded([&] {
      auto const *m = model_of(o);
      auto const &c = m->cfg;
      map_builder mb;
      mb("layers", num(c.layers))
        ("hidden", num(c.hidden))
        ("intermediate", num(c.intermediate))
        ("vocab", num(c.vocab))
        ("context", num(c.context))
        ("heads", num(c.heads))
        ("kv-heads", num(c.kv_heads))
        ("head-dim", num(c.head_dim))
        ("window", num(c.window))
        ("rms-norm-eps", real(c.rms_norm_eps))
        ("post-norm-eps", real(c.post_norm_eps))
        ("qk-scale-factor", real(c.qk_scale_factor))
        ("output-multiplier", real(c.output_multiplier))
        ("final-logit-softcapping", real(c.final_logit_softcapping))
        ("rope-theta", real(c.rope_theta))
        ("bos-token", num(c.bos_token))
        ("eos-token", num(c.eos_token))
        ("eom-token", num(c.eom_token))
        ("eot-token", num(c.eot_token))
        ("gpu", str(gpu_name(*m)))
        ("gpu-vram-gb", real(static_cast<double>(gpu_vram_bytes(*m)) / 1073741824.0));
      return mb.m;
    });
  }

  inline object_ref plan_of(object_ref const o)
  {
    return guarded([&] {
      auto const *m = model_of(o);
      return vec_of(m->layers, [](layer_weights const &lw) {
        map_builder mb;
        mb("visit", num(lw.index))
          ("layer", num(lw.index))
          ("pass", num(0))
          ("local", boolean(lw.sliding))
          ("rope-theta", real(lw.rope_theta));
        return mb.m;
      });
    });
  }

  inline object_ref tensor_map(tensor const &t)
  {
    map_builder mb;
    mb("name", str(t.name))
      ("dtype", str(dtype_name(t.type)))
      ("shape", vec_of(t.shape, [](int64_t d) { return num(d); }))
      ("bytes", num(static_cast<int64_t>(t.nbytes)));
    return mb.m;
  }

  inline object_ref tensors_of(object_ref const o)
  {
    return guarded([&] {
      auto const *m = model_of(o);
      return vec_of(m->tensors, tensor_map);
    });
  }

  inline object_ref tensor_info(object_ref const o, object_ref const name)
  {
    return guarded([&] {
      auto const *t = model_of(o)->find(to_std(name));
      return t ? tensor_map(*t) : object_ref{ rt::jank_nil };
    });
  }

  inline object_ref tensor_values(object_ref const o, object_ref const name, int64_t const start, int64_t const n)
  {
    return guarded([&] {
      auto const &t = model_of(o)->at(to_std(name));
      int64_t const total = t.numel();
      int64_t const s = std::max<int64_t>(0, start);
      int64_t const e = std::min<int64_t>(total, s + std::max<int64_t>(0, n));
      object_ref v{ rt::obj::persistent_vector::empty() };
      for(int64_t i = s; i < e; ++i)
      {
        v = rt::conj(v, real(t.get(i)));
      }
      return v;
    });
  }

  inline object_ref layer_info(object_ref const o, int64_t const idx)
  {
    return guarded([&] {
      auto const *m = model_of(o);
      if(idx < 0 || idx >= m->cfg.layers) throw std::runtime_error("glimmer: layer index out of range");
      auto const &lw = m->layers[static_cast<size_t>(idx)];
      map_builder mb;
      mb("index", num(lw.index))
        ("local", boolean(lw.sliding))
        ("rope-theta", real(lw.rope_theta))
        ("input-layernorm", str(lw.input_layernorm->name))
        ("post-attention-layernorm", str(lw.post_attention_layernorm->name))
        ("pre-feedforward-layernorm", str(lw.pre_feedforward_layernorm->name))
        ("post-feedforward-layernorm", str(lw.post_feedforward_layernorm->name))
        ("q-proj", str(lw.q_proj.weight->name))
        ("k-proj", str(lw.k_proj.weight->name))
        ("v-proj", str(lw.v_proj.weight->name))
        ("gate-proj", str(lw.gate_proj.weight->name))
        ("o-proj", str(lw.o_proj.weight->name))
        ("mlp-gate", str(lw.mlp_gate.weight->name))
        ("mlp-up", str(lw.mlp_up.weight->name))
        ("mlp-down", str(lw.mlp_down.weight->name));
      return mb.m;
    });
  }

  inline object_ref options_of(object_ref const o)
  {
    return guarded([&] {
      auto const *m = model_of(o);
      map_builder mb;
      mb("gpu", boolean(m->use_gpu && m->gpu != nullptr))
        ("threads", num(m->threads))
        ("high-nibble-first", boolean(m->high_nibble_first));
      return mb.m;
    });
  }

  inline object_ref set_option(object_ref const o, object_ref const k, object_ref const v)
  {
    return guarded([&] {
      auto *m = model_of(o);
      auto const key = to_std(k);
      if(key == ":gpu") m->use_gpu = rt::truthy(v) && (m->gpu != nullptr);
      else if(key == ":threads") set_threads(*m, static_cast<int32_t>(to_int(v)));
      else if(key == ":high-nibble-first") m->high_nibble_first = rt::truthy(v);
      else throw std::runtime_error("glimmer: unknown option " + key);
      return options_of(o);
    });
  }

  // ---- Tokenizer ----

  inline object_ref tokenize_str(object_ref const o, object_ref const text, bool const special)
  {
    return guarded([&] {
      auto const ids = glimmer::tokenize(*model_of(o), to_std(text), special);
      return vec_of(ids, [](int32_t id) { return num(id); });
    });
  }

  inline object_ref detokenize_ids(object_ref const o, object_ref const ids)
  {
    return guarded([&] {
      return str(glimmer::detokenize(*model_of(o), to_i32_vec(ids)));
    });
  }

  inline object_ref token_id_of(object_ref const o, object_ref const piece)
  {
    return guarded([&] {
      return num(glimmer::token_id(*model_of(o), to_std(piece)));
    });
  }

  inline object_ref pieces_of(object_ref const o, object_ref const ids)
  {
    return guarded([&] {
      auto const *m = model_of(o);
      auto const v = to_i32_vec(ids);
      return vec_of(v, [&](int32_t id) {
        map_builder mb;
        mb("id", num(id))("piece", str(glimmer::detokenize(*m, &id, 1)));
        return mb.m;
      });
    });
  }

  // ---- Sessions ----

  inline object_ref make_session(object_ref const o, int64_t const context)
  {
    return guarded([&] {
      auto *s = glimmer::new_session(*model_of(o), static_cast<int32_t>(context));
      return rt::make_box<rt::obj::opaque_box>(s, istr(session_box));
    });
  }

  inline object_ref free_sess(object_ref const o)
  {
    return guarded([&] {
      auto *s = session_of(o);
      auto const b = rt::expect_object<rt::obj::opaque_box>(o);
      b->data.data = nullptr;
      glimmer::free_session(s);
      return object_ref{ rt::jank_nil };
    });
  }

  inline object_ref is_session(object_ref const o)
  {
    if(o.get_type() != rt::object_type::opaque_box) return boolean(false);
    auto const b = rt::expect_object<rt::obj::opaque_box>(o);
    return boolean(std::string_view{ b->canonical_type.data(), b->canonical_type.size() } == session_box && b->data.data != nullptr);
  }

  inline object_ref session_info(object_ref const o)
  {
    return guarded([&] {
      auto const *s = session_of(o);
      map_builder mb;
      mb("position", num(s->pos))
        ("context", num(s->context))
        ("logits", boolean(s->has_logits))
        ("gpu", boolean(s->m->use_gpu && s->m->gpu != nullptr && s->gpu != nullptr));
      return mb.m;
    });
  }

  inline object_ref tail_str(object_ref const o, int64_t const n)
  {
    return guarded([&] {
      auto const *s = session_of(o);
      size_t const total = s->tokens.size();
      size_t const k = static_cast<size_t>(std::max<int64_t>(0, std::min<int64_t>(n, static_cast<int64_t>(total))));
      return str(glimmer::detokenize(*s->m, s->tokens.data() + (total - k), k));
    });
  }

  inline object_ref eval_ids(object_ref const o, object_ref const ids)
  {
    return guarded([&] {
      auto *s = session_of(o);
      glimmer::eval(*s, to_i32_vec(ids));
      return num(s->pos);
    });
  }

  inline object_ref eval_text(object_ref const o, object_ref const text)
  {
    return guarded([&] {
      auto *s = session_of(o);
      auto const ids = glimmer::tokenize(*s->m, to_std(text), true);
      glimmer::eval(*s, ids);
      return num(s->pos);
    });
  }

  inline object_ref tokenize_for(object_ref const o, object_ref const text)
  {
    return guarded([&] {
      auto const *s = session_of(o);
      auto const ids = glimmer::tokenize(*s->m, to_std(text), true);
      return vec_of(ids, [](int32_t id) { return num(id); });
    });
  }

  inline object_ref reset_sess(object_ref const o)
  {
    return guarded([&] {
      glimmer::reset(*session_of(o));
      return object_ref{ rt::jank_nil };
    });
  }

  inline object_ref copy_sess(object_ref const dst, object_ref const src)
  {
    return guarded([&] {
      glimmer::copy_session(*session_of(dst), *session_of(src));
      return object_ref{ rt::jank_nil };
    });
  }

  inline object_ref truncate_sess(object_ref const o, int64_t const pos)
  {
    return guarded([&] {
      glimmer::truncate(*session_of(o), static_cast<int32_t>(pos));
      return num(pos);
    });
  }

  inline object_ref position_of(object_ref const o)
  {
    return guarded([&] { return num(session_of(o)->pos); });
  }

  inline object_ref tokens_of(object_ref const o)
  {
    return guarded([&] {
      return vec_of(session_of(o)->tokens, [](int32_t id) { return num(id); });
    });
  }

  inline object_ref logits_of(object_ref const o)
  {
    return guarded([&] {
      auto const *s = session_of(o);
      if(!s->has_logits) return object_ref{ rt::jank_nil };
      return vec_of(s->logits, [](float f) { return real(f); });
    });
  }

  inline object_ref top_k(object_ref const o, int64_t const n)
  {
    return guarded([&] {
      auto const rows = glimmer::top(*session_of(o), static_cast<int32_t>(n));
      return vec_of(rows, [](top_token const &t) {
        map_builder mb;
        mb("id", num(t.id))
          ("piece", str(t.piece))
          ("logit", real(t.logit))
          ("logprob", real(t.logprob))
          ("prob", real(t.prob));
        return mb.m;
      });
    });
  }

  inline object_ref logprob_of(object_ref const o, int64_t const id)
  {
    return guarded([&] { return real(glimmer::logprob(*session_of(o), static_cast<int32_t>(id))); });
  }

  inline object_ref sample_next(object_ref const o, double const temp, double const top_p, int64_t const top_k, int64_t const seed)
  {
    return guarded([&] {
      return num(glimmer::sample(*session_of(o), temp, top_p, static_cast<int32_t>(top_k), static_cast<uint64_t>(seed)));
    });
  }

  // ---- Tracing ----

  inline object_ref set_trace(object_ref const o, bool const on)
  {
    return guarded([&] {
      session_of(o)->trace_on = on;
      return boolean(on);
    });
  }

  inline object_ref trace_names(object_ref const o)
  {
    return guarded([&] {
      return vec_of(session_of(o)->trace, [](trace_entry const &e) {
        map_builder mb;
        mb("name", str(e.name))
          ("shape", vec_of(e.shape, [](int64_t d) { return num(d); }));
        return mb.m;
      });
    });
  }

  inline object_ref trace_value(object_ref const o, object_ref const name)
  {
    return guarded([&] {
      auto const key = to_std(name);
      for(auto const &e : session_of(o)->trace)
      {
        if(e.name == key)
        {
          map_builder mb;
          mb("name", str(e.name))
            ("shape", vec_of(e.shape, [](int64_t d) { return num(d); }))
            ("values", vec_of(e.values, [](float f) { return real(f); }));
          return mb.m;
        }
      }
      return object_ref{ rt::jank_nil };
    });
  }

  // ---- Steering & Ablations ----

  inline object_ref steer_sess(object_ref const o, object_ref const path, double const attn, double const ffn, bool const additive)
  {
    return guarded([&] {
      glimmer::steer(*session_of(o), to_std(path), static_cast<float>(attn), static_cast<float>(ffn), additive);
      return object_ref{ rt::jank_nil };
    });
  }

  inline object_ref add_steering_sess(object_ref const o, object_ref const path, double const attn, double const ffn, bool const additive)
  {
    return guarded([&] {
      glimmer::add_steering(*session_of(o), to_std(path), static_cast<float>(attn), static_cast<float>(ffn), additive);
      return object_ref{ rt::jank_nil };
    });
  }

  inline object_ref scale_steer(object_ref const o, double const factor)
  {
    return guarded([&] {
      glimmer::scale_steering(*session_of(o), static_cast<float>(factor));
      return object_ref{ rt::jank_nil };
    });
  }

  inline object_ref set_steer_scales(object_ref const o, object_ref const attn, object_ref const ffn)
  {
    return guarded([&] {
      glimmer::set_steering_scales(*session_of(o), to_f32_vec(attn), to_f32_vec(ffn));
      return object_ref{ rt::jank_nil };
    });
  }

  inline object_ref clear_steer(object_ref const o)
  {
    return guarded([&] {
      glimmer::clear_steering(*session_of(o));
      return object_ref{ rt::jank_nil };
    });
  }

  inline object_ref steering_info(object_ref const o)
  {
    return guarded([&] {
      auto const *s = session_of(o);
      map_builder mb;
      mb("active", boolean(!s->steering.empty()))
        ("count", num(static_cast<int64_t>(s->steering.size())));
      if(!s->steering.empty())
      {
        auto const &t = s->steering.back();
        mb("path", str(t.path))
          ("attn-scale", real(t.attn_scale))
          ("ffn-scale", real(t.ffn_scale));
      }
      return mb.m;
    });
  }

  inline object_ref set_ablation(object_ref const o, int64_t const layer, int64_t const bits)
  {
    return guarded([&] {
      auto *m = model_of(o);
      if(layer < 0 || layer >= m->cfg.layers) throw std::runtime_error("glimmer: layer index out of range");
      m->ablate[static_cast<size_t>(layer)] = static_cast<uint8_t>(bits);
      return num(bits);
    });
  }

  inline object_ref ablations_of(object_ref const o)
  {
    return guarded([&] {
      return vec_of(model_of(o)->ablate, [](uint8_t b) { return num(b); });
    });
  }

  inline object_ref check_gpu_run(object_ref const o, object_ref const ids)
  {
    return guarded([&] {
      auto const r = glimmer::check_gpu(*session_of(o), to_i32_vec(ids));
      map_builder mb;
      mb("ok", boolean(r.ok))
        ("compared", num(r.compared))
        ("beyond", num(r.beyond))
        ("rows", vec_of(r.rows, [](check_row const &row) {
          map_builder rb;
          rb("visit", num(row.layer))
            ("layer", num(row.layer))
            ("field", str(row.field))
            ("count", num(row.count))
            ("max-abs", real(row.max_abs))
            ("mean-abs", real(row.mean_abs))
            ("cosine", real(row.cosine))
            ("ok", boolean(row.ok));
          return rb.m;
        }));
      return mb.m;
    });
  }
}
