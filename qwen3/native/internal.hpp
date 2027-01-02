#pragma once

#include <qwen3/qwen3.hpp>
#include "metal_abi.h"

#include <condition_variable>
#include <functional>
#include <mutex>
#include <thread>
#include <vector>

namespace qwen3
{
  inline float bf16_to_f32(uint16_t bits)
  {
    uint32_t u = static_cast<uint32_t>(bits) << 16;
    float f;
    std::memcpy(&f, &u, sizeof(f));
    return f;
  }

  inline uint16_t f32_to_bf16(float f)
  {
    uint32_t u;
    std::memcpy(&u, &f, sizeof(u));
    if((u & 0x7fffffffu) > 0x7f800000u) return static_cast<uint16_t>((u >> 16) | 0x0040u);
    uint32_t lsb = (u >> 16) & 1u;
    return static_cast<uint16_t>((u + 0x7fffu + lsb) >> 16);
  }

  inline float f16_to_f32(uint16_t h)
  {
    uint32_t sign = static_cast<uint32_t>(h & 0x8000u) << 16;
    uint32_t exp  = (h >> 10) & 0x1fu;
    uint32_t man  = h & 0x03ffu;
    uint32_t u;
    if(exp == 0)
    {
      if(man == 0)
      {
        u = sign;
      }
      else
      {
        exp = 1;
        while((man & 0x0400u) == 0) { man <<= 1; exp--; }
        man &= 0x03ffu;
        u = sign | ((exp + 112u) << 23) | (man << 13);
      }
    }
    else if(exp == 31)
    {
      u = sign | 0x7f800000u | (man << 13);
    }
    else
    {
      u = sign | ((exp + 112u) << 23) | (man << 13);
    }
    float f;
    std::memcpy(&f, &u, sizeof(f));
    return f;
  }

  inline uint16_t f32_to_f16(float f)
  {
    uint32_t x;
    std::memcpy(&x, &f, sizeof(x));
    uint32_t sign = (x >> 16) & 0x8000u;
    int32_t exp = static_cast<int32_t>((x >> 23) & 0xffu) - 127;
    uint32_t man = x & 0x007fffffu;
    if(exp == 128)
    {
      return static_cast<uint16_t>(sign | 0x7c00u | (man ? 0x0200u : 0u));
    }
    if(exp > 15) return static_cast<uint16_t>(sign | 0x7bffu);
    if(exp < -24) return static_cast<uint16_t>(sign);
    if(exp < -14)
    {
      man |= 0x00800000u;
      int32_t shift = -14 - exp;
      uint32_t sub = man >> (shift + 13);
      uint32_t rem = man & ((1u << (shift + 13)) - 1u);
      uint32_t half = 1u << (shift + 12);
      if(rem > half || (rem == half && (sub & 1u))) sub++;
      return static_cast<uint16_t>(sign | sub);
    }
    uint32_t h_exp = static_cast<uint32_t>(exp + 15) << 10;
    uint32_t h_man = man >> 13;
    uint32_t rem = man & 0x1fffu;
    if(rem > 0x1000u || (rem == 0x1000u && (h_man & 1u)))
    {
      h_man++;
      if(h_man == 0x0400u) { h_man = 0; h_exp += 0x0400u; }
    }
    return static_cast<uint16_t>(sign | h_exp | h_man);
  }

  struct pool
  {
    std::vector<std::thread> workers;
    std::mutex mu;
    std::condition_variable cv_work;
    std::condition_variable cv_done;
    std::function<void(int32_t, int32_t)> task;
    int32_t total{};
    int32_t next{};
    int32_t active{};
    uint64_t gen{};
    bool stop{};

    explicit pool(int32_t n);
    ~pool();
    void run(int32_t n, std::function<void(int32_t, int32_t)> fn);
  };

  void load_tokenizer(model &m);
  void init_gpu(model &m);
  void free_gpu(model &m);
  void init_gpu_session(session &s);
  void free_gpu_session(session &s);
  void sync_cpu_to_gpu_kv(session &s);
  void sync_gpu_to_cpu_kv(session &s);
  void eval_cpu(session &s, int32_t const *ids, size_t n, bool all_logits, std::vector<trace_entry> *capture_out);
  void eval_gpu(session &s, int32_t const *ids, size_t n, bool all_logits, std::vector<trace_entry> *capture_out);
}
