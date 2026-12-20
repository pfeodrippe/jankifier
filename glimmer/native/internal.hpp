#pragma once

#include <glimmer/glimmer.hpp>

#include <cmath>
#include <condition_variable>
#include <cstring>
#include <functional>
#include <stdexcept>
#include <thread>

namespace glimmer
{
  [[noreturn]] inline void fail(std::string const &msg)
  {
    throw std::runtime_error("glimmer: " + msg);
  }

  inline float bf16_to_f32(uint16_t const bits)
  {
    uint32_t const u{ static_cast<uint32_t>(bits) << 16 };
    float f{};
    std::memcpy(&f, &u, sizeof(f));
    return f;
  }

  inline uint16_t f32_to_bf16(float const f)
  {
    uint32_t u{};
    std::memcpy(&u, &f, sizeof(u));
    if((u & 0x7fffffffu) > 0x7f800000u)
    {
      return static_cast<uint16_t>((u >> 16) | 0x0040u); // quiet NaN
    }
    uint32_t const lsb{ (u >> 16) & 1u };
    uint32_t const rounding_bias{ 0x7fffu + lsb };
    return static_cast<uint16_t>((u + rounding_bias) >> 16);
  }

  inline float f16_to_f32(uint16_t const h)
  {
    uint32_t const sign{ static_cast<uint32_t>(h & 0x8000u) << 16 };
    uint32_t const exp{ (h >> 10) & 0x1fu };
    uint32_t const mant{ h & 0x03ffu };
    uint32_t out{};
    if(exp == 0)
    {
      if(mant == 0)
      {
        out = sign;
      }
      else
      {
        int32_t e{ -14 };
        uint32_t m{ mant };
        while((m & 0x0400u) == 0)
        {
          m <<= 1;
          --e;
        }
        m &= 0x03ffu;
        out = sign | (static_cast<uint32_t>(e + 127) << 23) | (m << 13);
      }
    }
    else if(exp == 31)
    {
      out = sign | 0x7f800000u | (mant << 13);
    }
    else
    {
      out = sign | ((exp + 112u) << 23) | (mant << 13);
    }
    float f{};
    std::memcpy(&f, &out, sizeof(f));
    return f;
  }

  struct pool
  {
    std::vector<std::thread> threads;
    std::mutex mu;
    std::condition_variable cv;
    std::condition_variable done_cv;
    std::function<void(int32_t, int32_t)> task;
    int32_t count{};
    int32_t next_idx{};
    int32_t active{};
    uint64_t generation{};
    bool stop{};

    explicit pool(int32_t n);
    ~pool();
    void run(int32_t n_items, std::function<void(int32_t, int32_t)> fn);
  };

  void load_tokenizer(model &m);

  // CPU forward with optional per-stage capture for check_gpu.
  struct stage_capture
  {
    std::vector<float> embed;                // [hidden] (last token)
    std::vector<std::vector<float>> layers;  // [L][hidden] (last token)
    std::vector<float> final_hidden;         // [hidden]
    std::vector<float> logits;               // [vocab]
  };

  void eval_cpu(session &s, int32_t const *ids, size_t n, stage_capture *cap = nullptr);

  // CUDA backend hooks (defined in cuda.cu when GLIMMER_CUDA=1, stubbed otherwise).
  cuda_backend *cuda_open(model &m);
  void cuda_close(cuda_backend *b);
  cuda_session *cuda_new_session(model &m, int32_t context);
  void cuda_free_session(cuda_session *s);
  void cuda_reset_session(cuda_session *s);
  void cuda_copy_session(cuda_session *dst, cuda_session const *src, int32_t pos);
  void cuda_eval(session &s, int32_t const *ids, size_t n, stage_capture *cap = nullptr);
  void cuda_sync_kv_to_host(session &s, int32_t layer);
  std::string cuda_device_name(cuda_backend const *b);
  size_t cuda_device_vram(cuda_backend const *b);
}
