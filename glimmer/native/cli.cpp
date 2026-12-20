// Standalone CLI for Glimmer: convert, info, tokenize, generate, check-gpu, bench.
#include <glimmer/glimmer.hpp>

#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <string>
#include <vector>

using namespace glimmer;

namespace
{
  void usage()
  {
    std::fprintf(stderr,
                 "usage:\n"
                 "  glimmer convert <hf-safetensors-dir> <out.glim>\n"
                 "  glimmer info <model.glim>\n"
                 "  glimmer tokenize <model.glim> <text>\n"
                 "  glimmer generate <model.glim> <prompt> [--max-tokens N] [--temp T] [--top-p P] [--top-k K] [--seed S] [--cpu] [--chat]\n"
                 "  glimmer check-gpu <model.glim> [text]\n"
                 "  glimmer bench <model.glim> [--prompt-len N] [--gen-len N]\n");
  }

  double now_s()
  {
    return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
  }
}

int main(int argc, char **argv)
{
  if(argc < 2)
  {
    usage();
    return 1;
  }
  std::string const cmd = argv[1];
  try
  {
    if(cmd == "convert")
    {
      if(argc < 4) { usage(); return 1; }
      convert(argv[2], argv[3]);
      return 0;
    }
    if(cmd == "info")
    {
      if(argc < 3) { usage(); return 1; }
      model *m = open(argv[2]);
      auto const &c = m->cfg;
      uint64_t total_b = 0;
      for(auto const &t : m->tensors) total_b += t.nbytes;
      std::printf("model: %s\n", m->path.c_str());
      std::printf("layers: %d  hidden: %d  intermediate: %d  vocab: %d\n", c.layers, c.hidden, c.intermediate, c.vocab);
      std::printf("heads: %d  kv_heads: %d  head_dim: %d  window: %d\n", c.heads, c.kv_heads, c.head_dim, c.window);
      std::printf("qk_scale: %.4f  output_mult: %.8f  softcap: %.1f  rope_theta: %.1f\n",
                  c.qk_scale_factor, c.output_multiplier, c.final_logit_softcapping, c.rope_theta);
      std::printf("tensors: %zu (%.2f GiB)  gpu: %s (%.1f GiB)\n",
                  m->tensors.size(), total_b / 1073741824.0,
                  gpu_name(*m).c_str(), gpu_vram_bytes(*m) / 1073741824.0);
      close(m);
      return 0;
    }
    if(cmd == "tokenize")
    {
      if(argc < 4) { usage(); return 1; }
      model *m = open(argv[2]);
      auto const ids = tokenize(*m, argv[3], true);
      for(size_t i = 0; i < ids.size(); ++i)
      {
        if(i > 0) std::printf(" ");
        std::printf("%d", ids[i]);
      }
      std::printf("\n");
      close(m);
      return 0;
    }
    if(cmd == "generate")
    {
      if(argc < 4) { usage(); return 1; }
      std::string const path = argv[2];
      std::string prompt = argv[3];
      int32_t max_tokens = 128;
      double temp = 0.0;
      double top_p = 1.0;
      int32_t top_k = 0;
      uint64_t seed = 1;
      bool force_cpu = false;
      bool chat = false;
      for(int i = 4; i < argc; ++i)
      {
        std::string const a = argv[i];
        if(a == "--max-tokens" && i + 1 < argc) max_tokens = std::atoi(argv[++i]);
        else if(a == "--temp" && i + 1 < argc) temp = std::atof(argv[++i]);
        else if(a == "--top-p" && i + 1 < argc) top_p = std::atof(argv[++i]);
        else if(a == "--top-k" && i + 1 < argc) top_k = std::atoi(argv[++i]);
        else if(a == "--seed" && i + 1 < argc) seed = std::strtoull(argv[++i], nullptr, 10);
        else if(a == "--cpu") force_cpu = true;
        else if(a == "--chat") chat = true;
      }

      model *m = open(path);
      if(force_cpu) m->use_gpu = false;
      if(chat)
      {
        prompt = "<|begin_of_text|><|start|>user<|message|>" + prompt + "<|eot|><|start|>assistant to=self<|message|>";
      }
      auto ids = tokenize(*m, prompt, true);
      if(ids.empty() || ids[0] != m->cfg.bos_token)
      {
        ids.insert(ids.begin(), m->cfg.bos_token);
      }

      session *s = new_session(*m, std::max<int32_t>(4096, static_cast<int32_t>(ids.size()) + max_tokens + 64));
      double const t0 = now_s();
      eval(*s, ids);
      double const t1 = now_s();

      std::fprintf(stderr, "prefill: %zu tokens in %.3fs (%.1f tok/s, %s)\n",
                   ids.size(), t1 - t0, ids.size() / std::max(1e-6, t1 - t0),
                   (m->use_gpu && m->gpu) ? "GPU" : "CPU");

      int32_t generated = 0;
      double const g0 = now_s();
      for(int32_t i = 0; i < max_tokens; ++i)
      {
        int32_t const tok = sample(*s, temp, top_p, top_k, seed + static_cast<uint64_t>(i));
        if(tok == m->cfg.eos_token || tok == m->cfg.eot_token)
        {
          break;
        }
        std::string const piece = detokenize(*m, &tok, 1);
        std::fwrite(piece.data(), 1, piece.size(), stdout);
        std::fflush(stdout);
        eval(*s, &tok, 1);
        ++generated;
      }
      double const g1 = now_s();
      std::printf("\n");
      std::fprintf(stderr, "decode: %d tokens in %.3fs (%.1f tok/s)\n",
                   generated, g1 - g0, generated / std::max(1e-6, g1 - g0));

      free_session(s);
      close(m);
      return 0;
    }
    if(cmd == "check-gpu")
    {
      if(argc < 3) { usage(); return 1; }
      std::string const text = (argc >= 4) ? argv[3] : "The capital of France is";
      model *m = open(argv[2]);
      auto ids = tokenize(*m, text, true);
      if(ids.empty() || ids[0] != m->cfg.bos_token) ids.insert(ids.begin(), m->cfg.bos_token);
      session *s = new_session(*m, 512);
      auto const r = check_gpu(*s, ids);
      std::printf("check-gpu: ok=%s compared=%lld beyond=%lld\n",
                  r.ok ? "true" : "false", static_cast<long long>(r.compared), static_cast<long long>(r.beyond));
      for(auto const &row : r.rows)
      {
        if(!row.ok || row.layer < 2 || row.layer >= m->cfg.layers - 1)
        {
          std::printf("  layer=%3d field=%-8s max_abs=%.6f mean_abs=%.6f cosine=%.6f %s\n",
                      row.layer, row.field.c_str(), row.max_abs, row.mean_abs, row.cosine,
                      row.ok ? "OK" : "DIFF");
        }
      }
      auto const top5 = top(*s, 5);
      std::printf("top-5 next tokens:\n");
      for(auto const &tk : top5)
      {
        std::printf("  id=%6d prob=%6.2f%% logit=%7.3f piece=%s\n", tk.id, tk.prob * 100.0f, tk.logit, tk.piece.c_str());
      }
      free_session(s);
      close(m);
      return r.ok ? 0 : 2;
    }
    if(cmd == "bench")
    {
      if(argc < 3) { usage(); return 1; }
      int32_t prompt_len = 128;
      int32_t gen_len = 64;
      for(int i = 3; i < argc; ++i)
      {
        std::string const a = argv[i];
        if(a == "--prompt-len" && i + 1 < argc) prompt_len = std::atoi(argv[++i]);
        else if(a == "--gen-len" && i + 1 < argc) gen_len = std::atoi(argv[++i]);
      }
      model *m = open(argv[2]);
      session *s = new_session(*m, prompt_len + gen_len + 64);
      std::vector<int32_t> prompt(static_cast<size_t>(prompt_len), 100);
      prompt[0] = m->cfg.bos_token;
      double const t0 = now_s();
      eval(*s, prompt);
      double const t1 = now_s();
      for(int32_t i = 0; i < gen_len; ++i)
      {
        int32_t const tok = sample(*s, 0.0, 1.0, 0, 1);
        eval(*s, &tok, 1);
      }
      double const t2 = now_s();
      std::printf("prefill %d tok: %.3fs (%.1f tok/s)\n", prompt_len, t1 - t0, prompt_len / std::max(1e-6, t1 - t0));
      std::printf("decode  %d tok: %.3fs (%.1f tok/s)\n", gen_len, t2 - t1, gen_len / std::max(1e-6, t2 - t1));
      free_session(s);
      close(m);
      return 0;
    }
    usage();
    return 1;
  }
  catch(std::exception const &e)
  {
    std::fprintf(stderr, "error: %s\n", e.what());
    return 1;
  }
}
