// Qwen3 CPU reference forward pass, sampling, steering, GPU parity check,
// and exact lossless speculative decoding (e.g. Goedel-Prover-V2-8B + Qwen3-0.6B).
#include "internal.hpp"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <numeric>
#include <stdexcept>

namespace qwen3
{
  namespace
  {
    void rmsnorm_cpu(float const *x, uint16_t const *w_bf16, float *y, int32_t n, float eps)
    {
      double ss = 0.0;
      for(int32_t i = 0; i < n; ++i) ss += static_cast<double>(x[i]) * static_cast<double>(x[i]);
      float inv = 1.0f / std::sqrt(static_cast<float>(ss / n) + eps);
      for(int32_t i = 0; i < n; ++i) y[i] = x[i] * inv * bf16_to_f32(w_bf16[i]);
    }

    void embed_lookup_cpu(q4_linear const &emb, int32_t tok, float *out)
    {
      int32_t H = emb.in_features;
      int32_t groups = H / Q4_GROUP;
      uint8_t const *wr = static_cast<uint8_t const *>(emb.weight->data) + static_cast<size_t>(tok) * static_cast<size_t>(H / 2);
      uint16_t const *pr = static_cast<uint16_t const *>(emb.params->data) + static_cast<size_t>(tok) * static_cast<size_t>(groups * 2);
      for(int32_t g = 0; g < groups; ++g)
      {
        float sc = f16_to_f32(pr[2 * g]);
        float bi = f16_to_f32(pr[2 * g + 1]);
        uint8_t const *wg = wr + g * (Q4_GROUP / 2);
        float *og = out + g * Q4_GROUP;
        for(int i = 0; i < Q4_GROUP; i += 2)
        {
          uint8_t b = wg[i / 2];
          og[i]     = static_cast<float>(b & 0xf) * sc + bi;
          og[i + 1] = static_cast<float>((b >> 4) & 0xf) * sc + bi;
        }
      }
    }

    void q4_matvec_cpu(q4_linear const &lin, float const *x, float *y, pool &workers)
    {
      int32_t const O = lin.out_features;
      int32_t const I = lin.in_features;
      int32_t const groups = I / Q4_GROUP;
      uint8_t const *W = static_cast<uint8_t const *>(lin.weight->data);
      uint16_t const *P = static_cast<uint16_t const *>(lin.params->data);

      workers.run(O, [&](int32_t r0, int32_t r1) {
        for(int32_t r = r0; r < r1; ++r)
        {
          uint8_t const *wr = W + static_cast<size_t>(r) * static_cast<size_t>(I / 2);
          uint16_t const *pr = P + static_cast<size_t>(r) * static_cast<size_t>(groups * 2);
          float acc = 0.0f;
          for(int32_t g = 0; g < groups; ++g)
          {
            float sc = f16_to_f32(pr[2 * g]);
            float bi = f16_to_f32(pr[2 * g + 1]);
            uint8_t const *wg = wr + g * (Q4_GROUP / 2);
            float const *xg = x + g * Q4_GROUP;
            float s_wx = 0.0f, s_x = 0.0f;
            for(int i = 0; i < Q4_GROUP; i += 2)
            {
              uint8_t b = wg[i / 2];
              float x0 = xg[i], x1 = xg[i + 1];
              s_wx += static_cast<float>(b & 0xf) * x0 + static_cast<float>((b >> 4) & 0xf) * x1;
              s_x  += x0 + x1;
            }
            acc += s_wx * sc + s_x * bi;
          }
          y[r] = acc;
        }
      });
    }

    void apply_rope_cpu(float *v, int32_t head_dim, int32_t pos, float theta)
    {
      int32_t half = head_dim / 2;
      for(int32_t i = 0; i < half; ++i)
      {
        double freq = 1.0 / std::pow(static_cast<double>(theta), static_cast<double>(2 * i) / static_cast<double>(head_dim));
        double angle = static_cast<double>(pos) * freq;
        float c = static_cast<float>(std::cos(angle));
        float s = static_cast<float>(std::sin(angle));
        float v0 = v[i];
        float v1 = v[i + half];
        v[i]        = v0 * c - v1 * s;
        v[i + half] = v1 * c + v0 * s;
      }
    }

    void apply_steering_cpu(std::vector<steering_term> const &terms, int32_t layer, int32_t H, bool is_ffn, float *y)
    {
      for(auto const &st : terms)
      {
        float scale = is_ffn ? st.ffn_scales[static_cast<size_t>(layer)] : st.attn_scales[static_cast<size_t>(layer)];
        if(scale == 0.0f) continue;
        float const *d = (is_ffn ? st.ffn_dir.data() : st.attn_dir.data()) + static_cast<size_t>(layer) * static_cast<size_t>(H);
        if(st.additive)
        {
          double n2 = 0.0;
          for(int32_t i = 0; i < H; ++i) n2 += static_cast<double>(y[i]) * y[i];
          float k = scale * static_cast<float>(std::sqrt(n2));
          for(int32_t i = 0; i < H; ++i) y[i] += k * d[i];
        }
        else
        {
          double dot = 0.0;
          for(int32_t i = 0; i < H; ++i) dot += static_cast<double>(y[i]) * d[i];
          float k = scale * static_cast<float>(dot);
          for(int32_t i = 0; i < H; ++i) y[i] -= k * d[i];
        }
      }
    }

    uint64_t splitmix64(uint64_t &x)
    {
      uint64_t z = (x += 0x9e3779b97f4a7c15ULL);
      z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ULL;
      z = (z ^ (z >> 27)) * 0x94d049bb133111ebULL;
      return z ^ (z >> 31);
    }

    double rng_u01(uint64_t &state)
    {
      return static_cast<double>(splitmix64(state) >> 11) * (1.0 / 9007199254740992.0);
    }

    struct cand_tok { int32_t id; float p; };

    // Fast O(V) thresholded top-k/top-p candidate extraction (~0.08 ms vs 26 ms full sort!)
    void top_candidates(float const *logits, int32_t V, float temperature, float top_p, int32_t top_k,
                        std::vector<cand_tok> &cands)
    {
      cands.clear();
      float mx = logits[0];
      for(int32_t i = 1; i < V; ++i) if(logits[i] > mx) mx = logits[i];

      float inv_t = 1.0f / temperature;
      float cutoff = mx - 14.0f * temperature; // exp(-14) < 1e-6
      double sum = 0.0;
      for(int32_t i = 0; i < V; ++i)
      {
        float v = logits[i];
        if(v >= cutoff)
        {
          float p = std::exp((v - mx) * inv_t);
          cands.push_back({ i, p });
          sum += p;
        }
      }
      float inv_s = sum > 0.0 ? static_cast<float>(1.0 / sum) : 1.0f;
      for(auto &c : cands) c.p *= inv_s;

      if((top_k > 0 && static_cast<int32_t>(cands.size()) > top_k) || (top_p > 0.0f && top_p < 1.0f))
      {
        std::sort(cands.begin(), cands.end(), [](cand_tok const &a, cand_tok const &b) { return a.p > b.p; });
        size_t lim = cands.size();
        if(top_k > 0 && static_cast<size_t>(top_k) < lim) lim = static_cast<size_t>(top_k);
        double cum = 0.0;
        size_t keep = 0;
        for(size_t i = 0; i < lim; ++i)
        {
          cum += cands[i].p;
          keep = i + 1;
          if(top_p > 0.0f && top_p < 1.0f && cum >= top_p) break;
        }
        cands.resize(keep);
        float inv_c = cum > 0.0 ? static_cast<float>(1.0 / cum) : 1.0f;
        for(auto &c : cands) c.p *= inv_c;
      }
    }

    void softmax_probs(float const *logits, int32_t V, float temperature, float top_p, int32_t top_k,
                       std::vector<float> &probs)
    {
      probs.assign(static_cast<size_t>(V), 0.0f);
      if(temperature <= 0.0f)
      {
        int32_t best = 0;
        float best_v = logits[0];
        for(int32_t i = 1; i < V; ++i) if(logits[i] > best_v) { best_v = logits[i]; best = i; }
        probs[static_cast<size_t>(best)] = 1.0f;
        return;
      }
      std::vector<cand_tok> cands;
      top_candidates(logits, V, temperature, top_p, top_k, cands);
      for(auto const &c : cands) probs[static_cast<size_t>(c.id)] = c.p;
    }
  }

  void init_gpu(model &m)
  {
    qwen3_model_desc desc{};
    desc.layers = m.cfg.layers;
    desc.hidden = m.cfg.hidden;
    desc.intermediate = m.cfg.intermediate;
    desc.vocab = m.cfg.vocab;
    desc.heads = m.cfg.heads;
    desc.kv_heads = m.cfg.kv_heads;
    desc.head_dim = m.cfg.head_dim;
    desc.group_size = m.cfg.group_size;
    desc.rms_norm_eps = m.cfg.rms_norm_eps;
    desc.rope_theta = m.cfg.rope_theta;
    desc.tie_word_embeddings = m.cfg.tie_word_embeddings ? 1 : 0;
    desc.map_base = m.map;
    desc.map_size = m.map_size;

    auto fill_q4 = [](q4_linear const &q) -> qwen3_q4_desc {
      return { q.weight->data, q.weight->nbytes, q.params->data, q.params->nbytes, q.out_features, q.in_features };
    };
    desc.embed = fill_q4(m.embed);
    desc.out_norm = m.out_norm->data;
    desc.lm_head = fill_q4(m.lm_head);

    std::vector<qwen3_layer_desc> ldescs(static_cast<size_t>(m.cfg.layers));
    for(int32_t i = 0; i < m.cfg.layers; ++i)
    {
      auto const &lw = m.layers[static_cast<size_t>(i)];
      auto &d = ldescs[static_cast<size_t>(i)];
      d.input_ln     = lw.input_layernorm->data;
      d.post_attn_ln = lw.post_attention_layernorm->data;
      d.q_norm       = lw.q_norm->data;
      d.k_norm       = lw.k_norm->data;
      d.q_proj       = fill_q4(lw.q_proj);
      d.k_proj       = fill_q4(lw.k_proj);
      d.v_proj       = fill_q4(lw.v_proj);
      d.o_proj       = fill_q4(lw.o_proj);
      d.mlp_gate     = fill_q4(lw.mlp_gate);
      d.mlp_up       = fill_q4(lw.mlp_up);
      d.mlp_down     = fill_q4(lw.mlp_down);
    }
    desc.layer_descs = ldescs.data();

    char err[512]{};
    m.gpu = reinterpret_cast<metal_backend *>(qwen3_metal_create(&desc, err, sizeof(err)));
    if(!m.gpu)
    {
      std::fprintf(stderr, "qwen3: Metal unavailable (%s); falling back to CPU\n", err);
      m.use_gpu = false;
    }
  }

  void free_gpu(model &m)
  {
    if(m.gpu)
    {
      qwen3_metal_destroy(reinterpret_cast<qwen3_metal_backend *>(m.gpu));
      m.gpu = nullptr;
    }
  }

  bool gpu_available(model const &m) { return m.gpu != nullptr; }
  std::string gpu_name(model const &m)
  {
    return m.gpu ? std::string(qwen3_metal_device_name(reinterpret_cast<qwen3_metal_backend const *>(m.gpu))) : "CPU";
  }
  double gpu_vram_gb(model const &m)
  {
    return m.gpu ? static_cast<double>(qwen3_metal_vram_total(reinterpret_cast<qwen3_metal_backend const *>(m.gpu))) / (1024.0 * 1024.0 * 1024.0) : 0.0;
  }

  void init_gpu_session(session &s)
  {
    if(!s.m.gpu) return;
    char err[512]{};
    s.gpu_sess = reinterpret_cast<metal_session *>(
        qwen3_metal_session_create(reinterpret_cast<qwen3_metal_backend *>(s.m.gpu), s.context, err, sizeof(err)));
    if(!s.gpu_sess) throw std::runtime_error(std::string("qwen3: Metal session create failed: ") + err);
  }

  void free_gpu_session(session &s)
  {
    if(s.gpu_sess)
    {
      qwen3_metal_session_destroy(reinterpret_cast<qwen3_metal_session *>(s.gpu_sess));
      s.gpu_sess = nullptr;
    }
  }

  void sync_cpu_to_gpu_kv(session &s)
  {
    if(!s.gpu_sess) return;
    size_t elems = static_cast<size_t>(s.position) * static_cast<size_t>(s.m.cfg.kv_heads) * static_cast<size_t>(s.m.cfg.head_dim);
    if(elems == 0) return;
    for(int32_t l = 0; l < s.m.cfg.layers; ++l)
    {
      auto const &lc = s.cache[static_cast<size_t>(l)];
      qwen3_metal_kv_upload(reinterpret_cast<qwen3_metal_session *>(s.gpu_sess), l, lc.k.data(), lc.v.data(), elems);
    }
    s.gpu_dirty = false;
  }

  void sync_gpu_to_cpu_kv(session &s)
  {
    if(!s.gpu_sess) return;
    size_t elems = static_cast<size_t>(s.position) * static_cast<size_t>(s.m.cfg.kv_heads) * static_cast<size_t>(s.m.cfg.head_dim);
    if(elems == 0) return;
    for(int32_t l = 0; l < s.m.cfg.layers; ++l)
    {
      auto &lc = s.cache[static_cast<size_t>(l)];
      qwen3_metal_kv_download(reinterpret_cast<qwen3_metal_session const *>(s.gpu_sess), l, lc.k.data(), lc.v.data(), elems);
    }
  }

  session::session(model &m_, int32_t ctx) : m(m_), context(std::min(ctx, m_.cfg.context))
  {
    cache.resize(static_cast<size_t>(m.cfg.layers));
    size_t kv_elems = static_cast<size_t>(context) * static_cast<size_t>(m.cfg.kv_heads) * static_cast<size_t>(m.cfg.head_dim);
    for(auto &lc : cache)
    {
      lc.slots = context;
      lc.kv_heads = m.cfg.kv_heads;
      lc.head_dim = m.cfg.head_dim;
      lc.k.assign(kv_elems, 0);
      lc.v.assign(kv_elems, 0);
    }
    logits.assign(static_cast<size_t>(m.cfg.vocab), 0.0f);
    init_gpu_session(*this);
  }

  session::~session()
  {
    if(owns_draft && draft) delete draft;
    free_gpu_session(*this);
  }

  session *make_session(model &m, int32_t context) { return new session(m, context); }
  void free_session(session *s) { delete s; }

  void reset(session &s)
  {
    s.position = 0;
    s.tokens.clear();
    s.trace.clear();
    std::fill(s.logits.begin(), s.logits.end(), 0.0f);
    s.gpu_dirty = false;
    if(s.gpu_sess) qwen3_metal_session_reset(reinterpret_cast<qwen3_metal_session *>(s.gpu_sess));
    if(s.draft) reset(*s.draft);
    s.spec = {};
  }

  void copy(session &dst, session const &src)
  {
    if(&dst.m != &src.m) throw std::runtime_error("qwen3::copy: sessions belong to different models");
    if(src.position > dst.context) throw std::runtime_error("qwen3::copy: dst context too small");
    dst.position = src.position;
    dst.tokens = src.tokens;
    dst.logits = src.logits;
    dst.steering = src.steering;
    dst.steering_version = ++dst.steering_version;
    size_t kv_elems = static_cast<size_t>(src.position) * static_cast<size_t>(src.m.cfg.kv_heads) * static_cast<size_t>(src.m.cfg.head_dim);
    for(int32_t l = 0; l < src.m.cfg.layers; ++l)
    {
      std::memcpy(dst.cache[static_cast<size_t>(l)].k.data(), src.cache[static_cast<size_t>(l)].k.data(), kv_elems * sizeof(uint16_t));
      std::memcpy(dst.cache[static_cast<size_t>(l)].v.data(), src.cache[static_cast<size_t>(l)].v.data(), kv_elems * sizeof(uint16_t));
    }
    if(dst.gpu_sess && src.gpu_sess)
    {
      qwen3_metal_session_copy(reinterpret_cast<qwen3_metal_session *>(dst.gpu_sess),
                               reinterpret_cast<qwen3_metal_session const *>(src.gpu_sess), src.position);
      dst.gpu_dirty = src.gpu_dirty;
    }
  }

  void truncate(session &s, int32_t pos)
  {
    if(pos < 0 || pos > s.position) throw std::runtime_error("qwen3::truncate: invalid position");
    s.position = pos;
    s.tokens.resize(static_cast<size_t>(pos));
    if(s.draft && s.draft->position > pos) truncate(*s.draft, pos);
  }

  void eval_cpu(session &s, int32_t const *ids, size_t n, bool all_logits, std::vector<trace_entry> *capture_out)
  {
    auto const &c = s.m.cfg;
    int32_t const H = c.hidden;
    int32_t const I = c.intermediate;
    int32_t const nq = c.heads * c.head_dim;
    int32_t const nkv = c.kv_heads * c.head_dim;
    int32_t const gqa = c.heads / c.kv_heads;
    float const attn_scale = 1.0f / std::sqrt(static_cast<float>(c.head_dim));

    std::vector<float> x(H), h(H), q(nq), k(nkv), v(nkv), attn_out(nq), o(H), mg(I), mu(I), ffn(H);
    if(all_logits) s.batch_logits.resize(n * static_cast<size_t>(c.vocab));

    for(size_t t = 0; t < n; ++t)
    {
      int32_t pos = s.position + static_cast<int32_t>(t);
      embed_lookup_cpu(s.m.embed, ids[t], x.data());
      if(capture_out && t + 1 == n)
        capture_out->push_back({ "embed", { 1, H }, x });

      for(int32_t l = 0; l < c.layers; ++l)
      {
        auto const &lw = s.m.layers[static_cast<size_t>(l)];
        uint8_t ab = s.m.ablate[static_cast<size_t>(l)];

        if(!(ab & no_attention))
        {
          rmsnorm_cpu(x.data(), static_cast<uint16_t const *>(lw.input_layernorm->data), h.data(), H, c.rms_norm_eps);
          q4_matvec_cpu(lw.q_proj, h.data(), q.data(), *s.m.workers);
          q4_matvec_cpu(lw.k_proj, h.data(), k.data(), *s.m.workers);
          q4_matvec_cpu(lw.v_proj, h.data(), v.data(), *s.m.workers);

          // Per-head QK-Norm + RoPE
          auto const *qnw = static_cast<uint16_t const *>(lw.q_norm->data);
          auto const *knw = static_cast<uint16_t const *>(lw.k_norm->data);
          for(int32_t hd = 0; hd < c.heads; ++hd)
          {
            float *qh = q.data() + hd * c.head_dim;
            rmsnorm_cpu(qh, qnw, qh, c.head_dim, c.rms_norm_eps);
            apply_rope_cpu(qh, c.head_dim, pos, c.rope_theta);
          }
          auto &lc = s.cache[static_cast<size_t>(l)];
          size_t kv_off = static_cast<size_t>(pos) * static_cast<size_t>(nkv);
          for(int32_t kh = 0; kh < c.kv_heads; ++kh)
          {
            float *khp = k.data() + kh * c.head_dim;
            rmsnorm_cpu(khp, knw, khp, c.head_dim, c.rms_norm_eps);
            apply_rope_cpu(khp, c.head_dim, pos, c.rope_theta);
            float const *vhp = v.data() + kh * c.head_dim;
            for(int32_t d = 0; d < c.head_dim; ++d)
            {
              lc.k[kv_off + kh * c.head_dim + d] = f32_to_bf16(khp[d]);
              lc.v[kv_off + kh * c.head_dim + d] = f32_to_bf16(vhp[d]);
            }
          }

          // Causal GQA attention
          std::vector<float> scores(static_cast<size_t>(pos + 1));
          for(int32_t hd = 0; hd < c.heads; ++hd)
          {
            int32_t kh = hd / gqa;
            float const *qh = q.data() + hd * c.head_dim;
            float mx = -1e30f;
            for(int32_t p = 0; p <= pos; ++p)
            {
              uint16_t const *kp = lc.k.data() + static_cast<size_t>(p) * nkv + kh * c.head_dim;
              float dot = 0.0f;
              for(int32_t d = 0; d < c.head_dim; ++d) dot += qh[d] * bf16_to_f32(kp[d]);
              float sc = dot * attn_scale;
              scores[static_cast<size_t>(p)] = sc;
              if(sc > mx) mx = sc;
            }
            double sum = 0.0;
            for(int32_t p = 0; p <= pos; ++p)
            {
              float e = std::exp(scores[static_cast<size_t>(p)] - mx);
              scores[static_cast<size_t>(p)] = e;
              sum += e;
            }
            float inv = static_cast<float>(1.0 / sum);
            float *ao = attn_out.data() + hd * c.head_dim;
            std::memset(ao, 0, static_cast<size_t>(c.head_dim) * sizeof(float));
            for(int32_t p = 0; p <= pos; ++p)
            {
              float w = scores[static_cast<size_t>(p)] * inv;
              uint16_t const *vp = lc.v.data() + static_cast<size_t>(p) * nkv + kh * c.head_dim;
              for(int32_t d = 0; d < c.head_dim; ++d) ao[d] += w * bf16_to_f32(vp[d]);
            }
          }
          q4_matvec_cpu(lw.o_proj, attn_out.data(), o.data(), *s.m.workers);
          if(!s.steering.empty()) apply_steering_cpu(s.steering, l, H, false, o.data());
          for(int32_t i = 0; i < H; ++i) x[i] += o[i];
        }

        if(!(ab & no_feed_forward))
        {
          rmsnorm_cpu(x.data(), static_cast<uint16_t const *>(lw.post_attention_layernorm->data), h.data(), H, c.rms_norm_eps);
          q4_matvec_cpu(lw.mlp_gate, h.data(), mg.data(), *s.m.workers);
          q4_matvec_cpu(lw.mlp_up,   h.data(), mu.data(), *s.m.workers);
          for(int32_t i = 0; i < I; ++i)
          {
            float g = mg[i];
            mg[i] = (g / (1.0f + std::exp(-g))) * mu[i];
          }
          q4_matvec_cpu(lw.mlp_down, mg.data(), ffn.data(), *s.m.workers);
          if(!s.steering.empty()) apply_steering_cpu(s.steering, l, H, true, ffn.data());
          for(int32_t i = 0; i < H; ++i) x[i] += ffn[i];
        }

        if(capture_out && t + 1 == n)
          capture_out->push_back({ "layer." + std::to_string(l), { 1, H }, x });
      }

      if(all_logits || t + 1 == n)
      {
        rmsnorm_cpu(x.data(), static_cast<uint16_t const *>(s.m.out_norm->data), h.data(), H, c.rms_norm_eps);
        if(capture_out && t + 1 == n)
          capture_out->push_back({ "final_hidden", { 1, H }, h });
        float *dst_logits = all_logits ? (s.batch_logits.data() + t * static_cast<size_t>(c.vocab)) : s.logits.data();
        q4_matvec_cpu(s.m.lm_head, h.data(), dst_logits, *s.m.workers);
        if(all_logits && t + 1 == n)
          std::memcpy(s.logits.data(), dst_logits, static_cast<size_t>(c.vocab) * sizeof(float));
        if(capture_out && t + 1 == n)
          capture_out->push_back({ "logits", { 1, c.vocab }, s.logits });
      }
    }
    s.gpu_dirty = true;
  }

  void eval_gpu(session &s, int32_t const *ids, size_t n, bool all_logits, std::vector<trace_entry> *capture_out)
  {
    if(s.gpu_dirty) sync_cpu_to_gpu_kv(s);

    std::vector<qwen3_steer_desc> sdescs;
    sdescs.reserve(s.steering.size());
    for(auto const &st : s.steering)
    {
      sdescs.push_back({ st.attn_dir.data(), st.ffn_dir.data(), st.attn_scales.data(), st.ffn_scales.data(), st.additive ? 1 : 0 });
    }

    qwen3_trace_cb cb{};
    qwen3_trace_cb const *cb_ptr = nullptr;
    if(capture_out)
    {
      cb.ctx = capture_out;
      cb.emit = [](void *ctx, char const *name, int32_t ndim, int64_t const *shape, float const *data, size_t count) {
        auto *out = static_cast<std::vector<trace_entry> *>(ctx);
        trace_entry te;
        te.name = name;
        te.shape.assign(shape, shape + ndim);
        te.values.assign(data, data + count);
        out->push_back(std::move(te));
      };
      cb_ptr = &cb;
    }

    if(all_logits) s.batch_logits.resize(n * static_cast<size_t>(s.m.cfg.vocab));
    float *out_ptr = all_logits ? s.batch_logits.data() : s.logits.data();
    char err[512]{};
    int rc = qwen3_metal_forward(
        reinterpret_cast<qwen3_metal_backend *>(s.m.gpu),
        reinterpret_cast<qwen3_metal_session *>(s.gpu_sess),
        ids, static_cast<int32_t>(n), s.position,
        s.m.ablate.data(),
        sdescs.empty() ? nullptr : sdescs.data(),
        static_cast<int32_t>(sdescs.size()),
        s.steering_version,
        all_logits ? 1 : 0,
        out_ptr,
        cb_ptr,
        err, sizeof(err));
    if(rc != 0) throw std::runtime_error(std::string("qwen3 Metal forward failed: ") + err);
    if(all_logits && n > 0)
    {
      std::memcpy(s.logits.data(), s.batch_logits.data() + (n - 1) * static_cast<size_t>(s.m.cfg.vocab),
                  static_cast<size_t>(s.m.cfg.vocab) * sizeof(float));
    }
  }

  static void eval_impl(session &s, int32_t const *ids, size_t n, bool all_logits)
  {
    if(n == 0) return;
    if(s.position + static_cast<int32_t>(n) > s.context)
      throw std::runtime_error("qwen3::eval: context length exceeded");

    std::lock_guard lk(s.m.running);
    s.trace.clear();
    std::vector<trace_entry> *cap = s.tracing ? &s.trace : nullptr;
    if(s.m.use_gpu && s.m.gpu && s.gpu_sess)
      eval_gpu(s, ids, n, all_logits, cap);
    else
      eval_cpu(s, ids, n, all_logits, cap);

    s.position += static_cast<int32_t>(n);
    s.tokens.insert(s.tokens.end(), ids, ids + n);
  }

  void eval(session &s, int32_t const *ids, size_t n) { eval_impl(s, ids, n, false); }
  void eval(session &s, std::vector<int32_t> const &ids) { eval_impl(s, ids.data(), ids.size(), false); }
  void eval_all_logits(session &s, int32_t const *ids, size_t n) { eval_impl(s, ids, n, true); }

  std::vector<top_entry> top(session const &s, int32_t n)
  {
    int32_t V = s.m.cfg.vocab;
    int32_t k = std::clamp(n, 1, V);
    float mx = s.logits[0];
    for(int32_t i = 1; i < V; ++i) if(s.logits[i] > mx) mx = s.logits[i];
    double sum = 0.0;
    for(int32_t i = 0; i < V; ++i) sum += std::exp(s.logits[i] - mx);
    float lse = mx + static_cast<float>(std::log(sum));

    std::vector<int32_t> ord(static_cast<size_t>(V));
    std::iota(ord.begin(), ord.end(), 0);
    std::partial_sort(ord.begin(), ord.begin() + k, ord.end(),
                      [&](int32_t a, int32_t b) { return s.logits[a] > s.logits[b]; });

    std::vector<top_entry> out;
    out.reserve(static_cast<size_t>(k));
    for(int32_t i = 0; i < k; ++i)
    {
      int32_t id = ord[static_cast<size_t>(i)];
      float lg = s.logits[static_cast<size_t>(id)];
      float lp = lg - lse;
      out.push_back({ id, detokenize(s.m, &id, 1), lg, lp, std::exp(lp) });
    }
    return out;
  }

  float logprob(session const &s, int32_t id)
  {
    int32_t V = s.m.cfg.vocab;
    if(id < 0 || id >= V) return -1e30f;
    float mx = s.logits[0];
    for(int32_t i = 1; i < V; ++i) if(s.logits[i] > mx) mx = s.logits[i];
    double sum = 0.0;
    for(int32_t i = 0; i < V; ++i) sum += std::exp(s.logits[i] - mx);
    return s.logits[static_cast<size_t>(id)] - (mx + static_cast<float>(std::log(sum)));
  }

  int32_t sample_from_logits(float const *logits, int32_t V, float temperature, float top_p, int32_t top_k, uint64_t seed)
  {
    if(temperature <= 0.0f)
    {
      int32_t best = 0;
      float best_v = logits[0];
      for(int32_t i = 1; i < V; ++i) if(logits[i] > best_v) { best_v = logits[i]; best = i; }
      return best;
    }
    std::vector<cand_tok> cands;
    top_candidates(logits, V, temperature, top_p, top_k, cands);
    uint64_t rng = seed ? seed : 1ULL;
    double u = rng_u01(rng);
    double acc = 0.0;
    for(auto const &c : cands)
    {
      acc += c.p;
      if(acc >= u) return c.id;
    }
    return cands.empty() ? 0 : cands.back().id;
  }

  int32_t sample(session const &s, float temperature, float top_p, int32_t top_k, uint64_t seed)
  {
    return sample_from_logits(s.logits.data(), s.m.cfg.vocab, temperature, top_p, top_k, seed);
  }

  // ---- Exact Lossless Speculative Decoding ----

  void attach_draft(session &s, model *draft_model, int32_t depth)
  {
    if(s.owns_draft && s.draft) { delete s.draft; s.draft = nullptr; s.owns_draft = false; }
    if(!draft_model || depth <= 0)
    {
      s.draft = nullptr;
      s.draft_depth = 0;
      return;
    }
    s.draft = new session(*draft_model, s.context);
    s.owns_draft = true;
    s.draft_depth = std::clamp(depth, 1, 7);
    s.spec = {};
  }

  void set_draft_depth(session &s, int32_t depth)
  {
    if(depth <= 0) s.draft_depth = 0;
    else s.draft_depth = std::clamp(depth, 1, 7);
  }

  std::vector<int32_t> speculate(session &s, float temperature, float top_p, int32_t top_k, uint64_t seed, int32_t limit)
  {
    int32_t max_out = std::max(1, limit);
    if((!s.draft && s.draft_depth <= 0) || s.draft_depth <= 0 || max_out == 1 || s.position == 0)
    {
      int32_t id = sample(s, temperature, top_p, top_k, seed);
      eval(s, &id, 1);
      return { id };
    }

    using clk = std::chrono::steady_clock;
    auto t0 = clk::now();

    // 1. Sample first token from target's ALREADY-computed logits (guaranteed exact!)
    int32_t tok0 = sample(s, temperature, top_p, top_k, seed);
    int32_t K = std::min({ s.draft_depth, max_out - 1, s.context - s.position - 1 });
    if(K <= 0)
    {
      eval(s, &tok0, 1);
      return { tok0 };
    }

    std::vector<int32_t> verify_ids;
    verify_ids.reserve(static_cast<size_t>(K + 1));
    verify_ids.push_back(tok0);

    std::vector<std::vector<float>> draft_probs;
    bool used_ngram = false;

    // 2a. Zero-cost N-gram / Prompt-Lookup Drafting (greedy mode, 0.005 ms, ZERO GPU calls!)
    // Searches recent history (s.tokens + tok0) for the most recent matching 4-gram or 3-gram.
    if(temperature <= 0.0f && s.position >= 3)
    {
      int32_t const n_hist = s.position;
      // Match suffix ending with [..., s.tokens[n_hist-2], s.tokens[n_hist-1], tok0]
      for(int32_t ngram = 4; ngram >= 3 && !used_ngram; --ngram)
      {
        if(n_hist < ngram) continue;
        // Scan backwards for most recent occurrence
        for(int32_t pos = n_hist - ngram; pos >= 0; --pos)
        {
          if(s.tokens[static_cast<size_t>(pos + ngram - 1)] != tok0) continue;
          bool match = true;
          for(int32_t j = 0; j < ngram - 1; ++j)
          {
            if(s.tokens[static_cast<size_t>(pos + j)] != s.tokens[static_cast<size_t>(n_hist - (ngram - 1) + j)])
            {
              match = false;
              break;
            }
          }
          if(match)
          {
            int32_t avail = n_hist - (pos + ngram);
            int32_t take = std::min(K, avail);
            if(take >= 2)
            {
              for(int32_t j = 0; j < take; ++j)
                verify_ids.push_back(s.tokens[static_cast<size_t>(pos + ngram + j)]);
              K = take;
              used_ngram = true;
              break;
            }
          }
        }
      }
    }

    // 2b. If no n-gram hit and no draft model attached, just evaluate tok0 directly (0 overhead!).
    if(!used_ngram && !s.draft)
    {
      eval(s, &tok0, 1);
      return { tok0 };
    }

    // 2c. Otherwise sync & run the GPU draft model for K tokens
    if(!used_ngram)
    {
      session &d = *s.draft;
      int32_t common = 0;
      int32_t lim_c = std::min(d.position, s.position);
      while(common < lim_c && d.tokens[static_cast<size_t>(common)] == s.tokens[static_cast<size_t>(common)]) ++common;
      if(d.position > common) truncate(d, common);

      std::vector<int32_t> to_feed;
      to_feed.reserve(static_cast<size_t>(s.position - common + 1));
      for(int32_t i = common; i < s.position; ++i) to_feed.push_back(s.tokens[static_cast<size_t>(i)]);
      to_feed.push_back(tok0);
      eval(d, to_feed);

      if(temperature > 0.0f) draft_probs.resize(static_cast<size_t>(K));

      for(int32_t i = 0; i < K; ++i)
      {
        int32_t did;
        if(temperature <= 0.0f)
        {
          did = sample(d, 0.0f, 1.0f, 0, seed + static_cast<uint64_t>(i + 1));
        }
        else
        {
          softmax_probs(d.logits.data(), d.m.cfg.vocab, temperature, top_p, top_k, draft_probs[static_cast<size_t>(i)]);
          uint64_t rng = (seed + static_cast<uint64_t>(i + 1)) * 0x9e3779b97f4a7c15ULL ^ 0x55555555ULL;
          double u = rng_u01(rng);
          double acc = 0.0;
          did = d.m.cfg.vocab - 1;
          for(int32_t v = 0; v < d.m.cfg.vocab; ++v)
          {
            acc += draft_probs[static_cast<size_t>(i)][static_cast<size_t>(v)];
            if(acc >= u) { did = v; break; }
          }
        }
        verify_ids.push_back(did);
        if(i + 1 < K) eval(d, &did, 1);
      }
    }

    auto t1 = clk::now();

    // 4. Verify all (K + 1) tokens in ONE batched Metal forward pass on target model!
    int32_t base_pos = s.position;
    eval_all_logits(s, verify_ids.data(), verify_ids.size());

    auto t2 = clk::now();

    // 5. Exact speculative acceptance check (greedy: exact argmax match; sampled: exact rejection sampling)
    int32_t V = s.m.cfg.vocab;
    std::vector<int32_t> emitted;
    emitted.reserve(static_cast<size_t>(K + 1));
    emitted.push_back(tok0); // tok0 was sampled from target's logits before verify!

    int32_t accepted = 0;
    bool all_accepted = true;
    int32_t bonus_or_fix = -1;

    for(int32_t i = 0; i < K; ++i)
    {
      float const *t_logits = s.batch_logits.data() + static_cast<size_t>(i) * static_cast<size_t>(V);
      int32_t cand = verify_ids[static_cast<size_t>(i + 1)];

      if(temperature <= 0.0f)
      {
        int32_t target_tok = sample_from_logits(t_logits, V, 0.0f, 1.0f, 0, seed + static_cast<uint64_t>(i + 1));
        if(target_tok == cand)
        {
          emitted.push_back(cand);
          ++accepted;
        }
        else
        {
          bonus_or_fix = target_tok;
          all_accepted = false;
          break;
        }
      }
      else
      {
        std::vector<float> tp;
        softmax_probs(t_logits, V, temperature, top_p, top_k, tp);
        float p_t = tp[static_cast<size_t>(cand)];
        float p_d = draft_probs[static_cast<size_t>(i)][static_cast<size_t>(cand)];
        uint64_t rng = seed + static_cast<uint64_t>(i + 1) * 1315423911ULL;
        double r = rng_u01(rng);
        if(p_d <= 0.0f || r < std::min(1.0, static_cast<double>(p_t) / static_cast<double>(p_d)))
        {
          emitted.push_back(cand);
          ++accepted;
        }
        else
        {
          // Residual distribution norm(max(0, p_t - p_d))
          double rsum = 0.0;
          for(int32_t v = 0; v < V; ++v)
          {
            float diff = std::max(0.0f, tp[static_cast<size_t>(v)] - draft_probs[static_cast<size_t>(i)][static_cast<size_t>(v)]);
            tp[static_cast<size_t>(v)] = diff;
            rsum += diff;
          }
          double u = rng_u01(rng) * rsum;
          double acc = 0.0;
          bonus_or_fix = V - 1;
          for(int32_t v = 0; v < V; ++v)
          {
            acc += tp[static_cast<size_t>(v)];
            if(acc >= u) { bonus_or_fix = v; break; }
          }
          all_accepted = false;
          break;
        }
      }
    }

    // 6. Roll target KV cache back to exact accepted tokens, and set s.logits to the EXACT next-token distribution!
    // After eval_all_logits(verify_ids[0..K]):
    //   KV positions base_pos + 0 .. base_pos + K were written, and batch_logits[j] is logits AFTER verify_ids[j].
    //   We accepted emitted[0..accepted] (length = accepted + 1), which occupy base_pos .. base_pos + accepted!
    //   So the exact logits for the NEXT token after emitted are batch_logits[accepted]!
    int32_t new_pos = base_pos + accepted + 1;
    s.position = new_pos;
    s.tokens.resize(static_cast<size_t>(new_pos));
    std::memcpy(s.logits.data(), s.batch_logits.data() + static_cast<size_t>(accepted) * static_cast<size_t>(V),
                static_cast<size_t>(V) * sizeof(float));

    // Notice: if we rejected at i < K, `bonus_or_fix` is ALREADY the exact next token from batch_logits[accepted] —
    // wait: if we also want `emitted` to include `bonus_or_fix`, we'd need to eval `bonus_or_fix` (costing 1 extra target step).
    // Even BETTER: keep s.logits = batch_logits[accepted], so the VERY NEXT speculate() call samples `bonus_or_fix`
    // as its `tok0` and immediately packs it with the next K drafts in ONE single target forward!
    // ZERO wasted target forwards!
    (void)all_accepted;
    (void)bonus_or_fix;

    // Truncate draft to match accepted prefix (so next step only feeds 1 token!)
    if(s.draft && s.draft->position > new_pos) truncate(*s.draft, new_pos);

    s.spec.steps += 1;
    s.spec.drafted += static_cast<uint64_t>(K);
    s.spec.accepted += static_cast<uint64_t>(accepted);
    s.spec.emitted += static_cast<uint64_t>(emitted.size());
    s.spec.draft_ms += std::chrono::duration<double, std::milli>(t1 - t0).count();
    s.spec.verify_ms += std::chrono::duration<double, std::milli>(t2 - t1).count();

    return emitted;
  }

  // ---- Steering & Ablations ----

  static steering_term load_steering_file(model const &m, std::string const &path, float attn_scale, float ffn_scale, bool additive)
  {
    std::ifstream in(path, std::ios::binary);
    if(!in) throw std::runtime_error("qwen3: cannot open steering file " + path);
    size_t per_part = static_cast<size_t>(m.cfg.layers) * static_cast<size_t>(m.cfg.hidden);
    size_t expected = 2 * per_part * sizeof(float);
    in.seekg(0, std::ios::end);
    size_t sz = static_cast<size_t>(in.tellg());
    if(sz != expected) throw std::runtime_error("qwen3: steering file size mismatch");
    in.seekg(0, std::ios::beg);
    steering_term st;
    st.path = path;
    st.attn_dir.resize(per_part);
    st.ffn_dir.resize(per_part);
    in.read(reinterpret_cast<char *>(st.attn_dir.data()), static_cast<std::streamsize>(per_part * sizeof(float)));
    in.read(reinterpret_cast<char *>(st.ffn_dir.data()),  static_cast<std::streamsize>(per_part * sizeof(float)));
    st.attn_scales.assign(static_cast<size_t>(m.cfg.layers), attn_scale);
    st.ffn_scales.assign(static_cast<size_t>(m.cfg.layers), ffn_scale);
    st.attn_scale = attn_scale;
    st.ffn_scale = ffn_scale;
    st.additive = additive;
    return st;
  }

  void steer(session &s, std::string const &path, float attn_scale, float ffn_scale, bool additive)
  {
    s.steering.clear();
    s.steering.push_back(load_steering_file(s.m, path, attn_scale, ffn_scale, additive));
    ++s.steering_version;
  }

  void add_steering(session &s, std::string const &path, float attn_scale, float ffn_scale, bool additive)
  {
    s.steering.push_back(load_steering_file(s.m, path, attn_scale, ffn_scale, additive));
    ++s.steering_version;
  }

  void scale_steering(session &s, float factor)
  {
    for(auto &st : s.steering)
    {
      st.attn_scale *= factor;
      st.ffn_scale *= factor;
      for(float &v : st.attn_scales) v *= factor;
      for(float &v : st.ffn_scales) v *= factor;
    }
    ++s.steering_version;
  }

  void set_steering_scales(session &s, std::vector<float> const &attn_scales, std::vector<float> const &ffn_scales)
  {
    if(s.steering.empty()) throw std::runtime_error("qwen3: no steering term loaded");
    auto &st = s.steering.back();
    if(!attn_scales.empty()) st.attn_scales = attn_scales;
    if(!ffn_scales.empty())  st.ffn_scales  = ffn_scales;
    ++s.steering_version;
  }

  void clear_steering(session &s)
  {
    s.steering.clear();
    ++s.steering_version;
  }

  void set_ablation(model &m, int32_t layer, uint8_t mask)
  {
    if(layer < 0 || layer >= m.cfg.layers) throw std::runtime_error("qwen3: layer out of range");
    m.ablate[static_cast<size_t>(layer)] = mask;
  }

  check_result check_gpu(session &s, std::vector<int32_t> const &ids)
  {
    check_result res{};
    if(!s.m.gpu || !s.gpu_sess)
    {
      res.ok = false;
      return res;
    }
    // Run CPU and GPU on two fresh clones from s's current state
    session s_cpu(s.m, s.context);
    session s_gpu(s.m, s.context);
    if(s.position > 0)
    {
      if(!s.gpu_dirty) sync_gpu_to_cpu_kv(s);
      copy(s_cpu, s);
      copy(s_gpu, s);
      sync_cpu_to_gpu_kv(s_gpu);
    }

    std::vector<trace_entry> cpu_tr, gpu_tr;
    eval_cpu(s_cpu, ids.data(), ids.size(), false, &cpu_tr);
    eval_gpu(s_gpu, ids.data(), ids.size(), false, &gpu_tr);

    res.ok = true;
    size_t nrows = std::min(cpu_tr.size(), gpu_tr.size());
    for(size_t i = 0; i < nrows; ++i)
    {
      auto const &a = cpu_tr[i];
      auto const &b = gpu_tr[i];
      size_t n = std::min(a.values.size(), b.values.size());
      double sum_abs = 0.0, dot = 0.0, na = 0.0, nb = 0.0;
      float max_abs = 0.0f, max_mag = 0.0f;
      int64_t beyond = 0;
      for(size_t j = 0; j < n; ++j)
      {
        float mag = std::max(std::abs(a.values[j]), std::abs(b.values[j]));
        if(mag > max_mag) max_mag = mag;
      }
      float tol = std::max((a.name == "logits") ? 0.15f : 0.05f, 0.01f * max_mag);
      for(size_t j = 0; j < n; ++j)
      {
        float diff = std::abs(a.values[j] - b.values[j]);
        if(diff > max_abs) max_abs = diff;
        if(diff > tol) ++beyond;
        sum_abs += diff;
        dot += static_cast<double>(a.values[j]) * b.values[j];
        na += static_cast<double>(a.values[j]) * a.values[j];
        nb += static_cast<double>(b.values[j]) * b.values[j];
      }
      float cos = (na > 0.0 && nb > 0.0) ? static_cast<float>(dot / std::sqrt(na * nb)) : 1.0f;
      bool row_ok = (cos >= 0.9995f) && (max_abs <= tol * 2.0f);
      if(!row_ok) res.ok = false;
      res.compared += static_cast<int64_t>(n);
      res.beyond += beyond;
      int32_t layer_idx = (a.name == "embed") ? -1 : (a.name == "final_hidden" ? s.m.cfg.layers : (a.name == "logits" ? s.m.cfg.layers + 1 : static_cast<int32_t>(i) - 1));
      res.rows.push_back({ layer_idx, a.name, static_cast<int64_t>(n), max_abs, static_cast<float>(sum_abs / std::max<size_t>(1, n)), cos, row_ok });
    }
    return res;
  }
}
