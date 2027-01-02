// Standalone CLI for qwen3: convert, info, check-gpu, bench, generate, speculate.
#include <qwen3/qwen3.hpp>

#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <string>
#include <vector>

static void usage()
{
  std::fprintf(stderr,
               "Usage:\n"
               "  qwen3 convert <hf_dir> <out.qwen3>\n"
               "  qwen3 info <model.qwen3>\n"
               "  qwen3 check-gpu <model.qwen3> [prompt]\n"
               "  qwen3 bench <model.qwen3> [--draft <draft.qwen3>] [--depth 5] [--tokens 128] [--prompt <text>]\n");
}

int main(int argc, char **argv)
{
  if(argc < 2) { usage(); return 1; }
  std::string cmd = argv[1];
  try
  {
    if(cmd == "convert" && argc >= 4)
    {
      qwen3::convert(argv[2], argv[3]);
      return 0;
    }
    if(cmd == "info" && argc >= 3)
    {
      auto *m = qwen3::open(argv[2]);
      auto const &c = m->cfg;
      std::printf("path: %s\n", m->path.c_str());
      std::printf("gpu:  %s (%.2f GiB recommended)\n", qwen3::gpu_name(*m).c_str(), qwen3::gpu_vram_gb(*m));
      std::printf("arch: layers=%d hidden=%d inter=%d heads=%d kv_heads=%d head_dim=%d vocab=%d tie=%d\n",
                  c.layers, c.hidden, c.intermediate, c.heads, c.kv_heads, c.head_dim, c.vocab, c.tie_word_embeddings ? 1 : 0);
      std::printf("tensors: %zu\n", m->tensors.size());
      qwen3::close(m);
      return 0;
    }
    if(cmd == "check-gpu" && argc >= 3)
    {
      auto *m = qwen3::open(argv[2]);
      auto *s = qwen3::make_session(*m, 512);
      std::string prompt = (argc >= 4) ? argv[3] : "theorem add_comm_test (a b : Nat) : a + b = b + a := by\n";
      auto ids = qwen3::tokenize(*m, prompt, true);
      std::printf("Checking GPU vs CPU parity on %zu tokens (%s)...\n", ids.size(), prompt.c_str());
      auto res = qwen3::check_gpu(*s, ids);
      std::printf("ok=%s compared=%lld beyond=%lld\n", res.ok ? "true" : "false",
                  (long long)res.compared, (long long)res.beyond);
      for(auto const &r : res.rows)
      {
        if(r.layer < 2 || r.layer >= m->cfg.layers - 1 || !r.ok)
        {
          std::printf("  %-14s count=%-7lld max_abs=%.5f mean_abs=%.6f cos=%.6f ok=%d\n",
                      r.field.c_str(), (long long)r.count, r.max_abs, r.mean_abs, r.cosine, r.ok ? 1 : 0);
        }
      }
      qwen3::free_session(s);
      qwen3::close(m);
      return res.ok ? 0 : 2;
    }
    if(cmd == "bench" && argc >= 3)
    {
      std::string model_path = argv[2];
      std::string draft_path;
      int32_t depth = 5;
      int32_t n_tok = 128;
      std::string prompt = "<|im_start|>user\nComplete the following Lean 4 code:\n```lean4\ntheorem add_zero_comm (n m : Nat) : n + m + 0 = m + n := by\n  sorry\n```<|im_end|>\n<|im_start|>assistant\n<think>\n";
      bool use_ngram = false;
      for(int i = 3; i < argc; ++i)
      {
        std::string a = argv[i];
        if(a == "--draft" && i + 1 < argc) draft_path = argv[++i];
        else if(a == "--depth" && i + 1 < argc) depth = std::atoi(argv[++i]);
        else if(a == "--tokens" && i + 1 < argc) n_tok = std::atoi(argv[++i]);
        else if(a == "--prompt" && i + 1 < argc) prompt = argv[++i];
        else if(a == "--ngram") use_ngram = true;
      }

      auto *m = qwen3::open(model_path);
      qwen3::model *dm = draft_path.empty() ? nullptr : qwen3::open(draft_path);
      auto *s = qwen3::make_session(*m, 4096);
      if(dm) qwen3::attach_draft(*s, dm, depth);
      else if(use_ngram) qwen3::set_draft_depth(*s, depth);

      auto ids = qwen3::tokenize(*m, prompt, true);
      using clk = std::chrono::steady_clock;

      auto t_pf0 = clk::now();
      qwen3::eval(*s, ids);
      auto t_pf1 = clk::now();
      double pf_s = std::chrono::duration<double>(t_pf1 - t_pf0).count();
      std::printf("Prefill: %zu tokens in %.3fs (%.1f tok/s)\n", ids.size(), pf_s, ids.size() / pf_s);

      std::vector<int32_t> out;
      out.reserve(static_cast<size_t>(n_tok));
      auto t_d0 = clk::now();
      while(static_cast<int32_t>(out.size()) < n_tok)
      {
        int32_t rem = n_tok - static_cast<int32_t>(out.size());
        std::vector<int32_t> step;
        if((dm || use_ngram) && depth > 0)
          step = qwen3::speculate(*s, 0.0f, 1.0f, 0, 1 + out.size(), rem);
        else
        {
          int32_t id = qwen3::sample(*s, 0.0f, 1.0f, 0, 1 + out.size());
          qwen3::eval(*s, &id, 1);
          step = { id };
        }
        bool stopped = false;
        for(int32_t id : step)
        {
          out.push_back(id);
          if(id == m->cfg.eos_token || id == m->cfg.im_end_token) { stopped = true; break; }
        }
        if(stopped) break;
      }
      auto t_d1 = clk::now();
      double dec_s = std::chrono::duration<double>(t_d1 - t_d0).count();
      std::printf("Decode:  %zu tokens in %.3fs => %.1f tok/s\n", out.size(), dec_s, out.size() / dec_s);
      if((dm || use_ngram) && s->spec.steps > 0)
      {
        std::printf("Spec:    steps=%llu drafted=%llu accepted=%llu (%.1f%% accept, %.2f tok/step) draft=%.1fms verify=%.1fms\n",
                    (unsigned long long)s->spec.steps,
                    (unsigned long long)s->spec.drafted,
                    (unsigned long long)s->spec.accepted,
                    100.0 * s->spec.accepted / std::max<uint64_t>(1, s->spec.drafted),
                    double(s->spec.emitted) / s->spec.steps,
                    s->spec.draft_ms, s->spec.verify_ms);
      }
      std::printf("\n--- OUTPUT ---\n%s\n", qwen3::detokenize(*m, out).c_str());

      qwen3::free_session(s);
      if(dm) qwen3::close(dm);
      qwen3::close(m);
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
