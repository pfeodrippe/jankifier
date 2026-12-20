// Glimmer CPU reference engine (exact FP32 arithmetic matching Hugging Face's
// MuseGlimmerForConditionalGeneration), thread pool, session lifecycle,
// steering, sampling, and stage-by-stage GPU verification.
#include "internal.hpp"

#include <algorithm>
#include <cmath>
#include <fstream>
#include <limits>
#include <numeric>

namespace glimmer
{
  // ---- Portable thread pool ----

  pool::pool(int32_t const n)
  {
    int32_t const workers = std::max(1, n) - 1;
    threads.reserve(static_cast<size_t>(workers));
    for(int32_t i = 0; i < workers; ++i)
    {
      threads.emplace_back([this]() {
        uint64_t seen = 0;
        for(;;)
        {
          std::function<void(int32_t, int32_t)> fn;
          int32_t total = 0;
          {
            std::unique_lock lk(mu);
            cv.wait(lk, [&] { return stop || generation != seen; });
            if(stop) return;
            seen = generation;
            fn = task;
            total = count;
          }
          for(;;)
          {
            int32_t start = 0;
            int32_t end = 0;
            {
              std::lock_guard lk(mu);
              if(next_idx >= total) break;
              int32_t const chunk = std::max(1, (total - next_idx) / (static_cast<int32_t>(threads.size() + 1) * 2));
              start = next_idx;
              end = std::min(total, start + chunk);
              next_idx = end;
            }
            fn(start, end);
          }
          {
            std::lock_guard lk(mu);
            if(--active == 0) done_cv.notify_one();
          }
        }
      });
    }
  }

  pool::~pool()
  {
    {
      std::lock_guard lk(mu);
      stop = true;
    }
    cv.notify_all();
    for(auto &t : threads)
    {
      if(t.joinable()) t.join();
    }
  }

  void pool::run(int32_t const n_items, std::function<void(int32_t, int32_t)> fn)
  {
    if(n_items <= 0) return;
    if(threads.empty() || n_items <= 1)
    {
      fn(0, n_items);
      return;
    }
    {
      std::lock_guard lk(mu);
      task = fn;
      count = n_items;
      next_idx = 0;
      active = static_cast<int32_t>(threads.size());
      ++generation;
    }
    cv.notify_all();
    // Main thread participates too.
    for(;;)
    {
      int32_t start = 0;
      int32_t end = 0;
      {
        std::lock_guard lk(mu);
        if(next_idx >= n_items) break;
        int32_t const chunk = std::max(1, (n_items - next_idx) / (static_cast<int32_t>(threads.size() + 1) * 2));
        start = next_idx;
        end = std::min(n_items, start + chunk);
        next_idx = end;
      }
      fn(start, end);
    }
    {
      std::unique_lock lk(mu);
      done_cv.wait(lk, [&] { return active == 0; });
    }
  }

  // ---- Math helpers ----

  namespace
  {
    inline float silu(float const x)
    {
      return x / (1.0f + std::exp(-x));
    }

    inline float sigmoid(float const x)
    {
      return 1.0f / (1.0f + std::exp(-x));
    }

    // Weightless RMSNorm: y = x * pow(mean(x^2) + eps, -0.5)
    void rmsnorm_weightless(float const *x, float *y, int32_t const n, float const eps)
    {
      double sum = 0.0;
      for(int32_t i = 0; i < n; ++i)
      {
        double const v = x[i];
        sum += v * v;
      }
      float const inv = 1.0f / std::sqrt(static_cast<float>(sum / n) + eps);
      for(int32_t i = 0; i < n; ++i) y[i] = x[i] * inv;
    }

    // Centered RMSNorm: y = x * rsqrt(mean(x^2) + eps) * (1.0 + w)
    void rmsnorm_centered(float const *x, float const *w, float *y, int32_t const n, float const eps)
    {
      double sum = 0.0;
      for(int32_t i = 0; i < n; ++i)
      {
        double const v = x[i];
        sum += v * v;
      }
      float const inv = 1.0f / std::sqrt(static_cast<float>(sum / n) + eps);
      for(int32_t i = 0; i < n; ++i) y[i] = x[i] * inv * (1.0f + w[i]);
    }

    // Plain RMSNorm (final norm): y = x * rsqrt(mean(x^2) + eps) * w
    void rmsnorm_plain(float const *x, float const *w, float *y, int32_t const n, float const eps)
    {
      double sum = 0.0;
      for(int32_t i = 0; i < n; ++i)
      {
        double const v = x[i];
        sum += v * v;
      }
      float const inv = 1.0f / std::sqrt(static_cast<float>(sum / n) + eps);
      for(int32_t i = 0; i < n; ++i) y[i] = x[i] * inv * w[i];
    }

    // Dequantize a single NVFP4 row [in_features] into out[in_features].
    void dequant_nvfp4_row(nvfp4_linear const &lin, int32_t const row, bool const hi_first, float *out)
    {
      int32_t const in_f = lin.in_features;
      int32_t const blocks = in_f / 16;
      auto const *w = static_cast<uint8_t const *>(lin.weight->data) + static_cast<size_t>(row) * (in_f / 2);
      auto const *sc = static_cast<uint8_t const *>(lin.weight_scale->data) + static_cast<size_t>(row) * blocks;
      float const s2 = lin.scale2;
      for(int32_t b = 0; b < blocks; ++b)
      {
        float const scale = fp8_e4m3_lut[sc[b]] * s2;
        uint8_t const *wb = w + b * 8;
        float *ob = out + b * 16;
        if(!hi_first)
        {
          for(int32_t k = 0; k < 8; ++k)
          {
            uint8_t const byte = wb[k];
            ob[2 * k] = fp4_e2m1_lut[byte & 0x0Fu] * scale;
            ob[2 * k + 1] = fp4_e2m1_lut[(byte >> 4) & 0x0Fu] * scale;
          }
        }
        else
        {
          for(int32_t k = 0; k < 8; ++k)
          {
            uint8_t const byte = wb[k];
            ob[2 * k] = fp4_e2m1_lut[(byte >> 4) & 0x0Fu] * scale;
            ob[2 * k + 1] = fp4_e2m1_lut[byte & 0x0Fu] * scale;
          }
        }
      }
    }

    // NVFP4 matrix-vector multiply: y[out_f] = W[out_f, in_f] * x[in_f]
    void matvec_nvfp4(pool &workers, nvfp4_linear const &lin, bool const hi_first, float const *x, float *y)
    {
      int32_t const out_f = lin.out_features;
      int32_t const in_f = lin.in_features;
      int32_t const blocks = in_f / 16;
      auto const *w_base = static_cast<uint8_t const *>(lin.weight->data);
      auto const *sc_base = static_cast<uint8_t const *>(lin.weight_scale->data);
      float const s2 = lin.scale2;

      workers.run(out_f, [&](int32_t r0, int32_t r1) {
        for(int32_t r = r0; r < r1; ++r)
        {
          uint8_t const *w = w_base + static_cast<size_t>(r) * (in_f / 2);
          uint8_t const *sc = sc_base + static_cast<size_t>(r) * blocks;
          float total = 0.0f;
          for(int32_t b = 0; b < blocks; ++b)
          {
            float const bscale = fp8_e4m3_lut[sc[b]];
            uint8_t const *wb = w + b * 8;
            float const *xb = x + b * 16;
            float acc = 0.0f;
            if(!hi_first)
            {
              for(int32_t k = 0; k < 8; ++k)
              {
                uint8_t const byte = wb[k];
                acc += fp4_e2m1_lut[byte & 0x0Fu] * xb[2 * k] +
                       fp4_e2m1_lut[(byte >> 4) & 0x0Fu] * xb[2 * k + 1];
              }
            }
            else
            {
              for(int32_t k = 0; k < 8; ++k)
              {
                uint8_t const byte = wb[k];
                acc += fp4_e2m1_lut[(byte >> 4) & 0x0Fu] * xb[2 * k] +
                       fp4_e2m1_lut[byte & 0x0Fu] * xb[2 * k + 1];
              }
            }
            total += acc * bscale;
          }
          y[r] = total * s2;
        }
      });
    }

    // NeoX half-split RoPE (rotate_half) applied in-place on [heads, head_dim].
    void apply_rope(float *x, int32_t const heads, int32_t const head_dim, int32_t const pos, float const theta)
    {
      int32_t const half = head_dim / 2;
      std::vector<float> cs(static_cast<size_t>(half));
      std::vector<float> sn(static_cast<size_t>(half));
      for(int32_t i = 0; i < half; ++i)
      {
        double const inv_freq = 1.0 / std::pow(static_cast<double>(theta), static_cast<double>(2 * i) / head_dim);
        double const angle = static_cast<double>(pos) * inv_freq;
        cs[static_cast<size_t>(i)] = static_cast<float>(std::cos(angle));
        sn[static_cast<size_t>(i)] = static_cast<float>(std::sin(angle));
      }
      for(int32_t h = 0; h < heads; ++h)
      {
        float *xh = x + static_cast<size_t>(h) * head_dim;
        for(int32_t i = 0; i < half; ++i)
        {
          float const x1 = xh[i];
          float const x2 = xh[i + half];
          float const c = cs[static_cast<size_t>(i)];
          float const s = sn[static_cast<size_t>(i)];
          xh[i] = x1 * c - x2 * s;
          xh[i + half] = x2 * c + x1 * s;
        }
      }
    }

    // Apply steering projections for layer l (kind 0 = attn, 1 = ffn).
    void apply_steering_cpu(session const &s, int32_t const layer, int const kind, float *vec, int32_t const hidden)
    {
      for(auto const &term : s.steering)
      {
        float const scale = (kind == 0) ? term.attn_scales[static_cast<size_t>(layer)]
                                        : term.ffn_scales[static_cast<size_t>(layer)];
        if(scale == 0.0f) continue;
        float const *dir = ((kind == 0) ? term.attn_dir.data() : term.ffn_dir.data()) +
                           static_cast<size_t>(layer) * hidden;
        if(term.additive)
        {
          double norm2 = 0.0;
          for(int32_t i = 0; i < hidden; ++i) norm2 += static_cast<double>(vec[i]) * static_cast<double>(vec[i]);
          float const coeff = scale * static_cast<float>(std::sqrt(norm2));
          for(int32_t i = 0; i < hidden; ++i) vec[i] += coeff * dir[i];
        }
        else
        {
          double dot = 0.0;
          for(int32_t i = 0; i < hidden; ++i) dot += static_cast<double>(vec[i]) * static_cast<double>(dir[i]);
          float const coeff = scale * static_cast<float>(dot);
          for(int32_t i = 0; i < hidden; ++i) vec[i] -= coeff * dir[i];
        }
      }
    }

    void record_trace(session &s, std::string name, std::vector<int64_t> shape, float const *vals, size_t n)
    {
      trace_entry e;
      e.name = std::move(name);
      e.shape = std::move(shape);
      e.values.assign(vals, vals + n);
      s.trace.push_back(std::move(e));
    }

    uint64_t splitmix64(uint64_t x)
    {
      x += 0x9e3779b97f4a7c15ull;
      x = (x ^ (x >> 30)) * 0xbf58476d1ce4e5b9ull;
      x = (x ^ (x >> 27)) * 0x94d049bb133111ebull;
      return x ^ (x >> 31);
    }

    check_row compare_vectors(int32_t layer, std::string field, std::vector<float> const &a, std::vector<float> const &b, float tol)
    {
      check_row r;
      r.layer = layer;
      r.field = std::move(field);
      r.count = static_cast<int64_t>(std::min(a.size(), b.size()));
      double sum_abs = 0.0;
      double dot = 0.0;
      double na = 0.0;
      double nb = 0.0;
      float max_abs = 0.0f;
      for(int64_t i = 0; i < r.count; ++i)
      {
        float const va = a[static_cast<size_t>(i)];
        float const vb = b[static_cast<size_t>(i)];
        float const d = std::fabs(va - vb);
        if(d > max_abs) max_abs = d;
        sum_abs += d;
        dot += static_cast<double>(va) * static_cast<double>(vb);
        na += static_cast<double>(va) * static_cast<double>(va);
        nb += static_cast<double>(vb) * static_cast<double>(vb);
      }
      r.max_abs = max_abs;
      r.mean_abs = r.count > 0 ? static_cast<float>(sum_abs / r.count) : 0.0f;
      double const denom = std::sqrt(na) * std::sqrt(nb);
      r.cosine = denom > 0.0 ? static_cast<float>(dot / denom) : 1.0f;
      r.ok = (max_abs <= tol || r.cosine >= 0.999f);
      return r;
    }
  }

  // ---- Session lifecycle ----

  session::session(model *m_, int32_t const ctx)
    : m(m_), context(ctx), logits(static_cast<size_t>(m_->cfg.vocab), 0.0f)
  {
    auto const &c = m->cfg;
    kv.resize(static_cast<size_t>(c.layers));
    for(int32_t l = 0; l < c.layers; ++l)
    {
      auto &kc = kv[static_cast<size_t>(l)];
      kc.slots = c.sliding_layers[static_cast<size_t>(l)] ? std::min(ctx, c.window + 64) : ctx;
      kc.kv_heads = c.kv_heads;
      kc.head_dim = c.head_dim;
      size_t const elems = static_cast<size_t>(kc.slots) * kc.kv_heads * kc.head_dim;
      kc.k.assign(elems, 0);
      kc.v.assign(elems, 0);
    }
    if(m->gpu)
    {
      gpu = cuda_new_session(*m, ctx);
    }
  }

  session::~session()
  {
    if(gpu)
    {
      cuda_free_session(gpu);
      gpu = nullptr;
    }
  }

  session *new_session(model &m, int32_t const context)
  {
    if(context <= 0) fail("context must be positive");
    return new session(&m, context);
  }

  void free_session(session *s)
  {
    delete s;
  }

  void reset(session &s)
  {
    s.pos = 0;
    s.has_logits = false;
    s.tokens.clear();
    s.trace.clear();
    if(s.gpu) cuda_reset_session(s.gpu);
  }

  void copy_session(session &dst, session const &src)
  {
    if(dst.m != src.m || dst.context != src.context) fail("copy_session: model/context mismatch");
    dst.pos = src.pos;
    dst.has_logits = src.has_logits;
    dst.trace_on = src.trace_on;
    dst.tokens = src.tokens;
    dst.logits = src.logits;
    dst.kv = src.kv;
    dst.trace = src.trace;
    dst.steering = src.steering;
    dst.steering_version = src.steering_version + 1;
    if(dst.gpu && src.gpu)
    {
      cuda_copy_session(dst.gpu, src.gpu, src.pos);
    }
  }

  void truncate(session &s, int32_t const pos)
  {
    if(pos < 0 || pos > s.pos) fail("truncate: pos out of range");
    s.pos = pos;
    s.tokens.resize(static_cast<size_t>(pos));
    s.has_logits = false;
  }

  // ---- CPU forward ----

  void eval_cpu(session &s, int32_t const *ids, size_t const n, stage_capture *cap)
  {
    auto &m = *s.m;
    auto const &c = m.cfg;
    if(s.pos + static_cast<int32_t>(n) > s.context) fail("session context exceeded");
    if(n == 0) return;

    int32_t const H = c.hidden;
    int32_t const I = c.intermediate;
    int32_t const q_dim = c.heads * c.head_dim;
    int32_t const kv_dim = c.kv_heads * c.head_dim;
    int32_t const group_size = c.heads / c.kv_heads;
    float const attn_scale = 1.0f / std::sqrt(static_cast<float>(c.head_dim));

    std::vector<float> x(static_cast<size_t>(H));
    std::vector<float> h(static_cast<size_t>(H));
    std::vector<float> q(static_cast<size_t>(q_dim));
    std::vector<float> k(static_cast<size_t>(kv_dim));
    std::vector<float> v(static_cast<size_t>(kv_dim));
    std::vector<float> gate(static_cast<size_t>(q_dim));
    std::vector<float> attn_out(static_cast<size_t>(q_dim));
    std::vector<float> o_proj(static_cast<size_t>(H));
    std::vector<float> o_norm(static_cast<size_t>(H));
    std::vector<float> mlp_g(static_cast<size_t>(I));
    std::vector<float> mlp_u(static_cast<size_t>(I));
    std::vector<float> mlp_out(static_cast<size_t>(H));
    std::vector<float> mlp_norm(static_cast<size_t>(H));

    if(cap)
    {
      cap->layers.resize(static_cast<size_t>(c.layers));
    }

    for(size_t ti = 0; ti < n; ++ti)
    {
      bool const last = (ti + 1 == n);
      bool const do_trace = s.trace_on && last;
      if(do_trace) s.trace.clear();

      int32_t const tok = ids[ti];
      if(tok < 0 || tok >= c.vocab) fail("token id out of range");
      int32_t const pos = s.pos;

      // 1. Embedding lookup (NVFP4) + weightless RMSNorm (eps = rms_norm_eps)
      dequant_nvfp4_row(m.embed, tok, m.high_nibble_first, h.data());
      rmsnorm_weightless(h.data(), x.data(), H, c.rms_norm_eps);

      if(do_trace) record_trace(s, "embed", { H }, x.data(), static_cast<size_t>(H));
      if(cap && last) cap->embed = x;

      // 2. 52 dense decoder layers
      for(int32_t l = 0; l < c.layers; ++l)
      {
        auto const &lw = m.layers[static_cast<size_t>(l)];
        auto &kc = s.kv[static_cast<size_t>(l)];
        uint8_t const abl = m.ablate[static_cast<size_t>(l)];
        std::string const lp = "l" + std::to_string(l) + ".";

        // Input CenteredRMSNorm (eps = 1e-5)
        rmsnorm_centered(x.data(), m.f32(lw.input_layernorm), h.data(), H, c.rms_norm_eps);
        if(do_trace) record_trace(s, lp + "attn.in", { H }, h.data(), static_cast<size_t>(H));

        // Projections
        matvec_nvfp4(*m.workers, lw.q_proj, m.high_nibble_first, h.data(), q.data());
        matvec_nvfp4(*m.workers, lw.k_proj, m.high_nibble_first, h.data(), k.data());
        matvec_nvfp4(*m.workers, lw.v_proj, m.high_nibble_first, h.data(), v.data());
        matvec_nvfp4(*m.workers, lw.gate_proj, m.high_nibble_first, h.data(), gate.data());

        // Weightless per-head QK-RMSNorm (eps = 1e-5) + qk_scale_factor (3.87) on Q
        for(int32_t hd = 0; hd < c.heads; ++hd)
        {
          float *qh = q.data() + static_cast<size_t>(hd) * c.head_dim;
          rmsnorm_weightless(qh, qh, c.head_dim, c.rms_norm_eps);
          for(int32_t d = 0; d < c.head_dim; ++d) qh[d] *= c.qk_scale_factor;
        }
        for(int32_t kh = 0; kh < c.kv_heads; ++kh)
        {
          float *kh_p = k.data() + static_cast<size_t>(kh) * c.head_dim;
          rmsnorm_weightless(kh_p, kh_p, c.head_dim, c.rms_norm_eps);
        }

        // RoPE on sliding layers, NoPE on global layers (rope_theta == 0)
        if(lw.rope_theta > 0.0f)
        {
          apply_rope(q.data(), c.heads, c.head_dim, pos, lw.rope_theta);
          apply_rope(k.data(), c.kv_heads, c.head_dim, pos, lw.rope_theta);
        }

        // Write K, V to BF16 cache
        int32_t const slot = kc.slot(pos);
        uint16_t *k_dst = kc.k.data() + static_cast<size_t>(slot) * kv_dim;
        uint16_t *v_dst = kc.v.data() + static_cast<size_t>(slot) * kv_dim;
        for(int32_t i = 0; i < kv_dim; ++i)
        {
          k_dst[i] = f32_to_bf16(k[static_cast<size_t>(i)]);
          v_dst[i] = f32_to_bf16(v[static_cast<size_t>(i)]);
        }

        if(do_trace)
        {
          record_trace(s, lp + "attn.q", { c.heads, c.head_dim }, q.data(), static_cast<size_t>(q_dim));
          record_trace(s, lp + "attn.k", { c.kv_heads, c.head_dim }, k.data(), static_cast<size_t>(kv_dim));
          record_trace(s, lp + "attn.v", { c.kv_heads, c.head_dim }, v.data(), static_cast<size_t>(kv_dim));
        }

        // Causal GQA attention
        int32_t const start_pos = lw.sliding ? std::max(0, pos - c.window + 1) : 0;
        int32_t const seq_len = pos - start_pos + 1;
        std::vector<float> trace_weights;
        if(do_trace) trace_weights.assign(static_cast<size_t>(c.heads) * seq_len, 0.0f);

        m.workers->run(c.heads, [&](int32_t h0, int32_t h1) {
          std::vector<float> scores(static_cast<size_t>(seq_len));
          for(int32_t hd = h0; hd < h1; ++hd)
          {
            int32_t const kh = hd / group_size;
            float const *qh = q.data() + static_cast<size_t>(hd) * c.head_dim;
            float max_s = -std::numeric_limits<float>::infinity();
            for(int32_t t = 0; t < seq_len; ++t)
            {
              int32_t const p = start_pos + t;
              uint16_t const *kp = kc.k.data() + static_cast<size_t>(kc.slot(p)) * kv_dim + static_cast<size_t>(kh) * c.head_dim;
              float dot = 0.0f;
              for(int32_t d = 0; d < c.head_dim; ++d) dot += qh[d] * bf16_to_f32(kp[d]);
              float const sc = dot * attn_scale;
              scores[static_cast<size_t>(t)] = sc;
              if(sc > max_s) max_s = sc;
            }
            float sum_e = 0.0f;
            for(int32_t t = 0; t < seq_len; ++t)
            {
              float const e = std::exp(scores[static_cast<size_t>(t)] - max_s);
              scores[static_cast<size_t>(t)] = e;
              sum_e += e;
            }
            float const inv_sum = 1.0f / sum_e;
            float *oh = attn_out.data() + static_cast<size_t>(hd) * c.head_dim;
            std::fill(oh, oh + c.head_dim, 0.0f);
            for(int32_t t = 0; t < seq_len; ++t)
            {
              float const w = scores[static_cast<size_t>(t)] * inv_sum;
              if(do_trace) trace_weights[static_cast<size_t>(hd) * seq_len + static_cast<size_t>(t)] = w;
              int32_t const p = start_pos + t;
              uint16_t const *vp = kc.v.data() + static_cast<size_t>(kc.slot(p)) * kv_dim + static_cast<size_t>(kh) * c.head_dim;
              for(int32_t d = 0; d < c.head_dim; ++d) oh[d] += w * bf16_to_f32(vp[d]);
            }
          }
        });

        if(do_trace)
        {
          record_trace(s, lp + "attn.weights", { c.heads, seq_len }, trace_weights.data(), trace_weights.size());
        }

        // Sigmoid output gate + o_proj + post_attention_layernorm (eps = 1e-8)
        for(int32_t i = 0; i < q_dim; ++i) attn_out[static_cast<size_t>(i)] *= sigmoid(gate[static_cast<size_t>(i)]);
        matvec_nvfp4(*m.workers, lw.o_proj, m.high_nibble_first, attn_out.data(), o_proj.data());
        rmsnorm_centered(o_proj.data(), m.f32(lw.post_attention_layernorm), o_norm.data(), H, c.post_norm_eps);
        apply_steering_cpu(s, l, 0, o_norm.data(), H);

        if(do_trace) record_trace(s, lp + "attn.out", { H }, o_norm.data(), static_cast<size_t>(H));
        if(!(abl & no_attention))
        {
          for(int32_t i = 0; i < H; ++i) x[static_cast<size_t>(i)] += o_norm[static_cast<size_t>(i)];
        }

        // MLP: pre_feedforward_layernorm (1e-5) -> down(silu(gate(h)) * up(h)) -> post_feedforward_layernorm (1e-8)
        rmsnorm_centered(x.data(), m.f32(lw.pre_feedforward_layernorm), h.data(), H, c.rms_norm_eps);
        matvec_nvfp4(*m.workers, lw.mlp_gate, m.high_nibble_first, h.data(), mlp_g.data());
        matvec_nvfp4(*m.workers, lw.mlp_up, m.high_nibble_first, h.data(), mlp_u.data());
        for(int32_t i = 0; i < I; ++i) mlp_g[static_cast<size_t>(i)] = silu(mlp_g[static_cast<size_t>(i)]) * mlp_u[static_cast<size_t>(i)];
        matvec_nvfp4(*m.workers, lw.mlp_down, m.high_nibble_first, mlp_g.data(), mlp_out.data());
        rmsnorm_centered(mlp_out.data(), m.f32(lw.post_feedforward_layernorm), mlp_norm.data(), H, c.post_norm_eps);
        apply_steering_cpu(s, l, 1, mlp_norm.data(), H);

        if(do_trace) record_trace(s, lp + "ffn.out", { H }, mlp_norm.data(), static_cast<size_t>(H));
        if(!(abl & no_feed_forward))
        {
          for(int32_t i = 0; i < H; ++i) x[static_cast<size_t>(i)] += mlp_norm[static_cast<size_t>(i)];
        }

        if(do_trace) record_trace(s, lp + "hidden", { H }, x.data(), static_cast<size_t>(H));
        if(cap && last) cap->layers[static_cast<size_t>(l)] = x;
      }

      s.tokens.push_back(tok);
      ++s.pos;

      // 3. Final norm + lm_head + softcap (only needed on last token)
      if(last)
      {
        rmsnorm_plain(x.data(), m.f32(m.out_norm), h.data(), H, c.rms_norm_eps);
        if(do_trace) record_trace(s, "hidden", { H }, h.data(), static_cast<size_t>(H));
        if(cap) cap->final_hidden = h;

        matvec_nvfp4(*m.workers, m.lm_head, m.high_nibble_first, h.data(), s.logits.data());
        float const mult = c.output_multiplier;
        float const cap_t = c.final_logit_softcapping;
        float const scale = mult / cap_t;
        for(int32_t i = 0; i < c.vocab; ++i)
        {
          s.logits[static_cast<size_t>(i)] = cap_t * std::tanh(s.logits[static_cast<size_t>(i)] * scale);
        }
        s.has_logits = true;
        if(cap) cap->logits = s.logits;
      }
    }
  }

  void eval(session &s, int32_t const *ids, size_t const n)
  {
    if(n == 0) return;
    std::lock_guard lk(s.m->running);
    if(s.m->use_gpu && s.m->gpu && s.gpu)
    {
      cuda_eval(s, ids, n, nullptr);
    }
    else
    {
      eval_cpu(s, ids, n, nullptr);
    }
  }

  void eval(session &s, std::vector<int32_t> const &ids)
  {
    eval(s, ids.data(), ids.size());
  }

  // ---- Sampling & probabilities ----

  std::vector<top_token> top(session const &s, int32_t const n)
  {
    if(!s.has_logits || n <= 0) return {};
    int32_t const V = s.m->cfg.vocab;
    int32_t const k = std::min(n, V);
    float max_l = -std::numeric_limits<float>::infinity();
    for(int32_t i = 0; i < V; ++i)
    {
      if(s.logits[static_cast<size_t>(i)] > max_l) max_l = s.logits[static_cast<size_t>(i)];
    }
    double sum_e = 0.0;
    for(int32_t i = 0; i < V; ++i)
    {
      sum_e += std::exp(static_cast<double>(s.logits[static_cast<size_t>(i)] - max_l));
    }
    double const log_z = static_cast<double>(max_l) + std::log(sum_e);

    std::vector<int32_t> idx(static_cast<size_t>(V));
    std::iota(idx.begin(), idx.end(), 0);
    std::partial_sort(idx.begin(), idx.begin() + k, idx.end(), [&](int32_t a, int32_t b) {
      return s.logits[static_cast<size_t>(a)] > s.logits[static_cast<size_t>(b)];
    });

    std::vector<top_token> out;
    out.reserve(static_cast<size_t>(k));
    for(int32_t i = 0; i < k; ++i)
    {
      int32_t const id = idx[static_cast<size_t>(i)];
      float const l = s.logits[static_cast<size_t>(id)];
      double const lp = static_cast<double>(l) - log_z;
      out.push_back({ id, detokenize(*s.m, &id, 1), l, static_cast<float>(lp), static_cast<float>(std::exp(lp)) });
    }
    return out;
  }

  float logprob(session const &s, int32_t const id)
  {
    if(!s.has_logits) fail("no logits yet");
    int32_t const V = s.m->cfg.vocab;
    if(id < 0 || id >= V) fail("token id out of range");
    float max_l = -std::numeric_limits<float>::infinity();
    for(int32_t i = 0; i < V; ++i)
    {
      if(s.logits[static_cast<size_t>(i)] > max_l) max_l = s.logits[static_cast<size_t>(i)];
    }
    double sum_e = 0.0;
    for(int32_t i = 0; i < V; ++i)
    {
      sum_e += std::exp(static_cast<double>(s.logits[static_cast<size_t>(i)] - max_l));
    }
    return static_cast<float>(static_cast<double>(s.logits[static_cast<size_t>(id)]) - (static_cast<double>(max_l) + std::log(sum_e)));
  }

  int32_t sample(session const &s, double const temperature, double const top_p, int32_t const top_k, uint64_t const seed)
  {
    if(!s.has_logits) fail("sample: no logits yet");
    int32_t const V = s.m->cfg.vocab;
    if(temperature <= 0.0)
    {
      int32_t best = 0;
      float best_v = s.logits[0];
      for(int32_t i = 1; i < V; ++i)
      {
        if(s.logits[static_cast<size_t>(i)] > best_v)
        {
          best_v = s.logits[static_cast<size_t>(i)];
          best = i;
        }
      }
      return best;
    }

    int32_t const k = (top_k > 0 && top_k < V) ? top_k : V;
    std::vector<int32_t> idx(static_cast<size_t>(V));
    std::iota(idx.begin(), idx.end(), 0);
    if(k < V)
    {
      std::partial_sort(idx.begin(), idx.begin() + k, idx.end(), [&](int32_t a, int32_t b) {
        return s.logits[static_cast<size_t>(a)] > s.logits[static_cast<size_t>(b)];
      });
      idx.resize(static_cast<size_t>(k));
    }
    else
    {
      std::sort(idx.begin(), idx.end(), [&](int32_t a, int32_t b) {
        return s.logits[static_cast<size_t>(a)] > s.logits[static_cast<size_t>(b)];
      });
    }

    double const inv_t = 1.0 / temperature;
    double const max_l = static_cast<double>(s.logits[static_cast<size_t>(idx[0])]) * inv_t;
    std::vector<double> probs(idx.size());
    double sum = 0.0;
    for(size_t i = 0; i < idx.size(); ++i)
    {
      double const p = std::exp(static_cast<double>(s.logits[static_cast<size_t>(idx[i])]) * inv_t - max_l);
      probs[i] = p;
      sum += p;
    }
    double const inv_sum = 1.0 / sum;
    size_t cut = probs.size();
    if(top_p > 0.0 && top_p < 1.0)
    {
      double cum = 0.0;
      for(size_t i = 0; i < probs.size(); ++i)
      {
        probs[i] *= inv_sum;
        cum += probs[i];
        if(cum >= top_p)
        {
          cut = i + 1;
          break;
        }
      }
      sum = 0.0;
      for(size_t i = 0; i < cut; ++i) sum += probs[i];
    }
    else
    {
      sum = 1.0;
      for(size_t i = 0; i < cut; ++i) probs[i] *= inv_sum;
    }

    double const u = static_cast<double>(splitmix64(seed) >> 11) * (1.0 / 9007199254740992.0) * sum;
    double acc = 0.0;
    for(size_t i = 0; i < cut; ++i)
    {
      acc += probs[i];
      if(u <= acc) return idx[i];
    }
    return idx[cut - 1];
  }

  // ---- Steering ----

  namespace
  {
    void normalize_directions(std::vector<float> &v, int32_t layers, int32_t hidden)
    {
      for(int32_t l = 0; l < layers; ++l)
      {
        float *p = v.data() + static_cast<size_t>(l) * hidden;
        double norm2 = 0.0;
        for(int32_t i = 0; i < hidden; ++i) norm2 += static_cast<double>(p[i]) * static_cast<double>(p[i]);
        if(norm2 > 1e-12)
        {
          float const inv = static_cast<float>(1.0 / std::sqrt(norm2));
          for(int32_t i = 0; i < hidden; ++i) p[i] *= inv;
        }
      }
    }

    steering_term load_steering_file(model const &m, std::string const &path, float attn_s, float ffn_s, bool additive)
    {
      size_t const each = static_cast<size_t>(m.cfg.layers) * m.cfg.hidden;
      size_t const expected_bytes = 2 * each * sizeof(float);
      std::ifstream in{ path, std::ios::binary };
      if(!in) fail("can't open steering file: " + path);
      std::vector<float> raw(2 * each);
      in.read(reinterpret_cast<char *>(raw.data()), static_cast<std::streamsize>(expected_bytes));
      if(!in) fail("steering file too short (expected [2][layers][hidden] f32): " + path);

      steering_term term;
      term.path = path;
      term.attn_dir.assign(raw.begin(), raw.begin() + static_cast<std::ptrdiff_t>(each));
      term.ffn_dir.assign(raw.begin() + static_cast<std::ptrdiff_t>(each), raw.end());
      normalize_directions(term.attn_dir, m.cfg.layers, m.cfg.hidden);
      normalize_directions(term.ffn_dir, m.cfg.layers, m.cfg.hidden);
      term.attn_scales.assign(static_cast<size_t>(m.cfg.layers), attn_s);
      term.ffn_scales.assign(static_cast<size_t>(m.cfg.layers), ffn_s);
      term.attn_scale = attn_s;
      term.ffn_scale = ffn_s;
      term.additive = additive;
      return term;
    }
  }

  void steer(session &s, std::string const &path, float const attn_scale, float const ffn_scale, bool const additive)
  {
    s.steering.clear();
    s.steering.push_back(load_steering_file(*s.m, path, attn_scale, ffn_scale, additive));
    ++s.steering_version;
  }

  void add_steering(session &s, std::string const &path, float const attn_scale, float const ffn_scale, bool const additive)
  {
    s.steering.push_back(load_steering_file(*s.m, path, attn_scale, ffn_scale, additive));
    ++s.steering_version;
  }

  void steer_vectors(session &s, std::vector<float> const &attn_dir, std::vector<float> const &ffn_dir,
                     float const attn_scale, float const ffn_scale, std::string const &label)
  {
    size_t const each = static_cast<size_t>(s.m->cfg.layers) * s.m->cfg.hidden;
    if(attn_dir.size() != each || ffn_dir.size() != each)
    {
      fail("steer_vectors: expected size layers*hidden");
    }
    steering_term term;
    term.path = label;
    term.attn_dir = attn_dir;
    term.ffn_dir = ffn_dir;
    normalize_directions(term.attn_dir, s.m->cfg.layers, s.m->cfg.hidden);
    normalize_directions(term.ffn_dir, s.m->cfg.layers, s.m->cfg.hidden);
    term.attn_scales.assign(static_cast<size_t>(s.m->cfg.layers), attn_scale);
    term.ffn_scales.assign(static_cast<size_t>(s.m->cfg.layers), ffn_scale);
    term.attn_scale = attn_scale;
    term.ffn_scale = ffn_scale;
    s.steering.clear();
    s.steering.push_back(std::move(term));
    ++s.steering_version;
  }

  void scale_steering(session &s, float const factor)
  {
    for(auto &t : s.steering)
    {
      t.attn_scale *= factor;
      t.ffn_scale *= factor;
      for(auto &v : t.attn_scales) v *= factor;
      for(auto &v : t.ffn_scales) v *= factor;
    }
    ++s.steering_version;
  }

  void set_steering_scales(session &s, std::vector<float> const &attn, std::vector<float> const &ffn)
  {
    if(s.steering.empty()) fail("set_steering_scales: no active steering");
    auto &t = s.steering.back();
    int32_t const L = s.m->cfg.layers;
    if(!attn.empty())
    {
      if(static_cast<int32_t>(attn.size()) != L) fail("set_steering_scales: attn length must equal layers");
      t.attn_scales = attn;
    }
    if(!ffn.empty())
    {
      if(static_cast<int32_t>(ffn.size()) != L) fail("set_steering_scales: ffn length must equal layers");
      t.ffn_scales = ffn;
    }
    ++s.steering_version;
  }

  void clear_steering(session &s)
  {
    s.steering.clear();
    ++s.steering_version;
  }

  // ---- Stage-by-stage GPU verification ----

  check_result check_gpu(session &s, std::vector<int32_t> const &ids)
  {
    if(!s.m->gpu || !s.gpu) fail("check_gpu: no CUDA backend available");
    std::lock_guard lk(s.m->running);

    // Fork a temporary session for CPU reference from the same state.
    session cpu_s(s.m, s.context);
    copy_session(cpu_s, s);
    if(s.pos > 0)
    {
      for(int32_t l = 0; l < s.m->cfg.layers; ++l)
      {
        cuda_sync_kv_to_host(s, l);
        cpu_s.kv[static_cast<size_t>(l)] = s.kv[static_cast<size_t>(l)];
      }
    }

    stage_capture cpu_cap;
    stage_capture gpu_cap;
    eval_cpu(cpu_s, ids.data(), ids.size(), &cpu_cap);
    cuda_eval(s, ids.data(), ids.size(), &gpu_cap);

    check_result res;
    res.ok = true;
    auto push = [&](check_row r) {
      res.compared += r.count;
      if(!r.ok)
      {
        res.ok = false;
        ++res.beyond;
      }
      res.rows.push_back(std::move(r));
    };

    push(compare_vectors(-1, "embed", cpu_cap.embed, gpu_cap.embed, 1e-3f));
    for(int32_t l = 0; l < s.m->cfg.layers; ++l)
    {
      push(compare_vectors(l, "layer", cpu_cap.layers[static_cast<size_t>(l)], gpu_cap.layers[static_cast<size_t>(l)], 5e-2f));
    }
    push(compare_vectors(s.m->cfg.layers, "hidden", cpu_cap.final_hidden, gpu_cap.final_hidden, 5e-2f));
    push(compare_vectors(s.m->cfg.layers + 1, "logits", cpu_cap.logits, gpu_cap.logits, 1e-1f));
    return res;
  }

#ifdef GLIMMER_CUDA
#include "cuda_abi.h"

  namespace
  {
    glimmer_cuda_nvfp4_desc to_desc(nvfp4_linear const &lin)
    {
      return {
        lin.weight->data,
        static_cast<size_t>(lin.weight->nbytes),
        lin.weight_scale->data,
        static_cast<size_t>(lin.weight_scale->nbytes),
        lin.scale2,
        lin.out_features,
        lin.in_features
      };
    }

    void trace_cb_bridge(void *ctx, char const *name, int64_t const *shape, int32_t ndim, float const *vals, size_t n)
    {
      auto *s = static_cast<session *>(ctx);
      trace_entry e;
      e.name = name;
      e.shape.assign(shape, shape + ndim);
      e.values.assign(vals, vals + n);
      s->trace.push_back(std::move(e));
    }
  }

  cuda_backend *cuda_open(model &m)
  {
    auto const &c = m.cfg;
    std::vector<glimmer_cuda_layer_desc> ldescs(static_cast<size_t>(c.layers));
    for(int32_t l = 0; l < c.layers; ++l)
    {
      auto const &lw = m.layers[static_cast<size_t>(l)];
      auto &d = ldescs[static_cast<size_t>(l)];
      d.sliding = lw.sliding ? 1 : 0;
      d.rope_theta = lw.rope_theta;
      d.input_ln = lw.input_layernorm->data;
      d.post_attn_ln = lw.post_attention_layernorm->data;
      d.pre_ffn_ln = lw.pre_feedforward_layernorm->data;
      d.post_ffn_ln = lw.post_feedforward_layernorm->data;
      d.q_proj = to_desc(lw.q_proj);
      d.k_proj = to_desc(lw.k_proj);
      d.v_proj = to_desc(lw.v_proj);
      d.gate_proj = to_desc(lw.gate_proj);
      d.o_proj = to_desc(lw.o_proj);
      d.mlp_gate = to_desc(lw.mlp_gate);
      d.mlp_up = to_desc(lw.mlp_up);
      d.mlp_down = to_desc(lw.mlp_down);
    }
    size_t total_b = 0;
    for(auto const &t : m.tensors) total_b += t.nbytes;

    glimmer_cuda_model_desc md{};
    md.layers = c.layers;
    md.hidden = c.hidden;
    md.intermediate = c.intermediate;
    md.vocab = c.vocab;
    md.heads = c.heads;
    md.kv_heads = c.kv_heads;
    md.head_dim = c.head_dim;
    md.window = c.window;
    md.rms_norm_eps = c.rms_norm_eps;
    md.post_norm_eps = c.post_norm_eps;
    md.qk_scale_factor = c.qk_scale_factor;
    md.output_multiplier = c.output_multiplier;
    md.final_logit_softcapping = c.final_logit_softcapping;
    md.fp4_lut = fp4_e2m1_lut;
    md.fp8_lut = fp8_e4m3_lut;
    md.embed = to_desc(m.embed);
    md.out_norm = m.out_norm->data;
    md.lm_head = to_desc(m.lm_head);
    md.layer_descs = ldescs.data();
    md.total_weights_bytes = total_b;
    md.mmap_base = m.map;
    md.mmap_size = m.map_size;

    char err[256]{};
    auto *b = glimmer_cuda_open(&md, err, sizeof(err));
    if(!b && err[0]) fail(err);
    return reinterpret_cast<cuda_backend *>(b);
  }

  void cuda_close(cuda_backend *b)
  {
    glimmer_cuda_close(reinterpret_cast<glimmer_cuda_backend *>(b));
  }

  cuda_session *cuda_new_session(model &m, int32_t const context)
  {
    char err[256]{};
    auto *gs = glimmer_cuda_new_session(reinterpret_cast<glimmer_cuda_backend const *>(m.gpu), context, err, sizeof(err));
    if(!gs) fail(err[0] ? err : "cuda_new_session failed");
    return reinterpret_cast<cuda_session *>(gs);
  }

  void cuda_free_session(cuda_session *s)
  {
    glimmer_cuda_free_session(reinterpret_cast<glimmer_cuda_session *>(s));
  }

  void cuda_reset_session(cuda_session *) {}

  void cuda_copy_session(cuda_session *dst, cuda_session const *src, int32_t)
  {
    char err[256]{};
    if(glimmer_cuda_copy_session(reinterpret_cast<glimmer_cuda_session *>(dst),
                                 reinterpret_cast<glimmer_cuda_session const *>(src), err, sizeof(err)) != 0)
    {
      fail(err);
    }
  }

  void cuda_sync_kv_to_host(session &s, int32_t const layer)
  {
    if(!s.gpu) return;
    auto &kc = s.kv[static_cast<size_t>(layer)];
    char err[256]{};
    if(glimmer_cuda_sync_kv_to_host(reinterpret_cast<glimmer_cuda_session const *>(s.gpu),
                                    layer, kc.k.data(), kc.v.data(), kc.k.size(), err, sizeof(err)) != 0)
    {
      fail(err);
    }
  }

  void cuda_eval(session &s, int32_t const *ids, size_t const n, stage_capture *cap)
  {
    auto &m = *s.m;
    auto const &c = m.cfg;
    if(s.pos + static_cast<int32_t>(n) > s.context) fail("session context exceeded");
    if(n == 0) return;
    for(size_t i = 0; i < n; ++i)
    {
      if(ids[i] < 0 || ids[i] >= c.vocab) fail("token id out of range");
    }
    if(s.trace_on) s.trace.clear();

    std::vector<glimmer_cuda_steer_desc> steers;
    steers.reserve(s.steering.size());
    for(auto const &t : s.steering)
    {
      steers.push_back({ t.attn_dir.data(), t.ffn_dir.data(), t.attn_scales.data(), t.ffn_scales.data(), t.additive ? uint8_t{ 1 } : uint8_t{ 0 } });
    }

    glimmer_cuda_capture_desc cdesc{};
    std::vector<float *> layer_ptrs;
    if(cap)
    {
      cap->embed.resize(static_cast<size_t>(c.hidden));
      cap->layers.resize(static_cast<size_t>(c.layers));
      layer_ptrs.resize(static_cast<size_t>(c.layers));
      for(int32_t l = 0; l < c.layers; ++l)
      {
        cap->layers[static_cast<size_t>(l)].resize(static_cast<size_t>(c.hidden));
        layer_ptrs[static_cast<size_t>(l)] = cap->layers[static_cast<size_t>(l)].data();
      }
      cap->final_hidden.resize(static_cast<size_t>(c.hidden));
      cap->logits.resize(static_cast<size_t>(c.vocab));
      cdesc.embed = cap->embed.data();
      cdesc.layers = layer_ptrs.data();
      cdesc.final_hidden = cap->final_hidden.data();
      cdesc.logits = cap->logits.data();
    }

    char err[256]{};
    int const rc = glimmer_cuda_eval(
      reinterpret_cast<glimmer_cuda_backend *>(m.gpu),
      reinterpret_cast<glimmer_cuda_session *>(s.gpu),
      s.pos, ids, n,
      m.high_nibble_first ? 1 : 0,
      m.ablate.data(),
      steers.empty() ? nullptr : steers.data(), steers.size(), s.steering_version,
      s.trace_on ? 1 : 0,
      s.trace_on ? &trace_cb_bridge : nullptr,
      &s,
      cap ? &cdesc : nullptr,
      s.logits.data(),
      err, sizeof(err));
    if(rc != 0) fail(err[0] ? err : "cuda_eval failed");

    for(size_t i = 0; i < n; ++i) s.tokens.push_back(ids[i]);
    s.pos += static_cast<int32_t>(n);
    s.has_logits = true;
  }

  std::string cuda_device_name(cuda_backend const *b)
  {
    return glimmer_cuda_device_name(reinterpret_cast<glimmer_cuda_backend const *>(b));
  }

  size_t cuda_device_vram(cuda_backend const *b)
  {
    return glimmer_cuda_device_vram(reinterpret_cast<glimmer_cuda_backend const *>(b));
  }
#else
  cuda_backend *cuda_open(model &) { return nullptr; }
  void cuda_close(cuda_backend *) {}
  cuda_session *cuda_new_session(model &, int32_t) { return nullptr; }
  void cuda_free_session(cuda_session *) {}
  void cuda_reset_session(cuda_session *) {}
  void cuda_copy_session(cuda_session *, cuda_session const *, int32_t) {}
  void cuda_eval(session &, int32_t const *, size_t, stage_capture *) { fail("built without CUDA"); }
  void cuda_sync_kv_to_host(session &, int32_t) {}
  std::string cuda_device_name(cuda_backend const *) { return "none"; }
  size_t cuda_device_vram(cuda_backend const *) { return 0; }
#endif
}
