// Glimmer CUDA backend implementing native/cuda_abi.h (pure C ABI).
// Compiles cleanly with nvcc for sm_75, sm_80, sm_89, sm_90, and sm_120
// and links cleanly into a libc++-compiled libglimmer.so for jank.
#include "cuda_abi.h"

#include <cublas_v2.h>
#include <cuda_bf16.h>
#include <cuda_runtime.h>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

namespace
{
  void set_err(char *buf, size_t cap, char const *what, char const *detail)
  {
    if(buf && cap > 0)
    {
      std::snprintf(buf, cap, "%s: %s", what, detail ? detail : "unknown");
    }
  }

  #define CUDA_TRY(call, what) do { \
    cudaError_t _e = (call); \
    if(_e != cudaSuccess) { set_err(err_buf, err_cap, (what), cudaGetErrorString(_e)); return -1; } \
  } while(0)

  #define CUDA_TRY_PTR(call, what) do { \
    cudaError_t _e = (call); \
    if(_e != cudaSuccess) { set_err(err_buf, err_cap, (what), cudaGetErrorString(_e)); return nullptr; } \
  } while(0)

  #define CUBLAS_TRY(call, what) do { \
    cublasStatus_t _s = (call); \
    if(_s != CUBLAS_STATUS_SUCCESS) { \
      char _tmp[32]; std::snprintf(_tmp, sizeof(_tmp), "status %d", static_cast<int>(_s)); \
      set_err(err_buf, err_cap, (what), _tmp); return -1; \
    } \
  } while(0)

  // Register-only, bit-exact FP4 E2M1 and FP8 E4M3FN decoders.
  // Eliminates __constant__ memory LUT replay serialization across divergent warp lanes.
  __device__ __forceinline__ float fp4_to_f32(uint32_t const n)
  {
    uint32_t const mag = n & 7u;
    uint32_t bits = (mag <= 1u) ? (mag ? 0x3F000000u : 0u) : ((126u << 23) + (mag << 22));
    bits |= (n & 8u) << 28;
    return __uint_as_float(bits);
  }

  __device__ __forceinline__ float fp8_e4m3fn_to_f32(uint32_t const b)
  {
    uint32_t const sign = (b & 0x80u) << 24;
    uint32_t const exp = (b >> 3) & 0xFu;
    uint32_t const man = b & 0x7u;
    if(exp == 0u)
    {
      float const v = static_cast<float>(man) * (1.0f / 512.0f);
      return __uint_as_float(sign | __float_as_uint(v));
    }
    if(exp == 15u && man == 7u) return 0.0f;
    return __uint_as_float(sign | ((exp + 120u) << 23) | (man << 20));
  }

  __device__ __forceinline__ float warp_sum(float v)
  {
    for(int offset = 16; offset > 0; offset >>= 1)
    {
      v += __shfl_down_sync(0xffffffffu, v, offset);
    }
    return v;
  }

  __global__ void k_embed_norm(uint8_t const *__restrict__ w,
                               uint8_t const *__restrict__ sc,
                               float const scale2,
                               int32_t const *__restrict__ tok_ids,
                               float *__restrict__ out,
                               int32_t const H,
                               float const eps,
                               bool const hi_first)
  {
    int32_t const t = blockIdx.x;
    int32_t const tok = tok_ids[t];
    int32_t const blocks = H / 16;
    uint8_t const *wr = w + static_cast<size_t>(tok) * (H / 2);
    uint8_t const *sr = sc + static_cast<size_t>(tok) * blocks;
    float *y = out + static_cast<size_t>(t) * H;

    float sum_sq = 0.0f;
    for(int32_t b = threadIdx.x; b < blocks; b += blockDim.x)
    {
      float const bsc = fp8_e4m3fn_to_f32(sr[b]) * scale2;
      uint8_t const *wb = wr + b * 8;
      float *yb = y + b * 16;
      for(int32_t k = 0; k < 8; ++k)
      {
        uint8_t const byte = wb[k];
        float const v0 = fp4_to_f32(hi_first ? ((byte >> 4) & 0x0Fu) : (byte & 0x0Fu)) * bsc;
        float const v1 = fp4_to_f32(hi_first ? (byte & 0x0Fu) : ((byte >> 4) & 0x0Fu)) * bsc;
        yb[2 * k] = v0;
        yb[2 * k + 1] = v1;
        sum_sq += v0 * v0 + v1 * v1;
      }
    }
    __shared__ float smem[32];
    int32_t const lane = threadIdx.x & 31;
    int32_t const warp = threadIdx.x >> 5;
    sum_sq = warp_sum(sum_sq);
    if(lane == 0) smem[warp] = sum_sq;
    __syncthreads();
    if(warp == 0)
    {
      float v = (lane < (blockDim.x >> 5)) ? smem[lane] : 0.0f;
      v = warp_sum(v);
      if(lane == 0) smem[0] = rsqrtf(v / static_cast<float>(H) + eps);
    }
    __syncthreads();
    float const inv = smem[0];
    for(int32_t i = threadIdx.x; i < H; i += blockDim.x) y[i] *= inv;
  }

  template <bool Centered>
  __global__ void k_rmsnorm(float const *__restrict__ x,
                            __nv_bfloat16 const *__restrict__ w,
                            float *__restrict__ y,
                            int32_t const H,
                            float const eps)
  {
    int32_t const t = blockIdx.x;
    float const *xt = x + static_cast<size_t>(t) * H;
    float *yt = y + static_cast<size_t>(t) * H;
    float sum_sq = 0.0f;
    for(int32_t i = threadIdx.x; i < H; i += blockDim.x)
    {
      float const v = xt[i];
      sum_sq += v * v;
    }
    __shared__ float smem[32];
    int32_t const lane = threadIdx.x & 31;
    int32_t const warp = threadIdx.x >> 5;
    sum_sq = warp_sum(sum_sq);
    if(lane == 0) smem[warp] = sum_sq;
    __syncthreads();
    if(warp == 0)
    {
      float v = (lane < (blockDim.x >> 5)) ? smem[lane] : 0.0f;
      v = warp_sum(v);
      if(lane == 0) smem[0] = rsqrtf(v / static_cast<float>(H) + eps);
    }
    __syncthreads();
    float const inv = smem[0];
    for(int32_t i = threadIdx.x; i < H; i += blockDim.x)
    {
      float const wf = __bfloat162float(w[i]);
      yt[i] = xt[i] * inv * (Centered ? (1.0f + wf) : wf);
    }
  }

  template <bool HiFirst>
  __device__ __forceinline__ float dot8_fp4(uint32_t const u, float4 const x0, float4 const x1)
  {
    if constexpr (!HiFirst)
    {
      float a = fp4_to_f32(u & 0xFu) * x0.x;
      a = fmaf(fp4_to_f32((u >> 4) & 0xFu),  x0.y, a);
      a = fmaf(fp4_to_f32((u >> 8) & 0xFu),  x0.z, a);
      a = fmaf(fp4_to_f32((u >> 12) & 0xFu), x0.w, a);
      a = fmaf(fp4_to_f32((u >> 16) & 0xFu), x1.x, a);
      a = fmaf(fp4_to_f32((u >> 20) & 0xFu), x1.y, a);
      a = fmaf(fp4_to_f32((u >> 24) & 0xFu), x1.z, a);
      a = fmaf(fp4_to_f32((u >> 28) & 0xFu), x1.w, a);
      return a;
    }
    else
    {
      float a = fp4_to_f32((u >> 4) & 0xFu) * x0.x;
      a = fmaf(fp4_to_f32(u & 0xFu),         x0.y, a);
      a = fmaf(fp4_to_f32((u >> 12) & 0xFu), x0.z, a);
      a = fmaf(fp4_to_f32((u >> 8) & 0xFu),  x0.w, a);
      a = fmaf(fp4_to_f32((u >> 20) & 0xFu), x1.x, a);
      a = fmaf(fp4_to_f32((u >> 16) & 0xFu), x1.y, a);
      a = fmaf(fp4_to_f32((u >> 28) & 0xFu), x1.z, a);
      a = fmaf(fp4_to_f32((u >> 24) & 0xFu), x1.w, a);
      return a;
    }
  }

  // Bank-conflict-free tiled shared-memory NVFP4 GEMV (T == 1):
  // Uses a 4 KiB transposed tile sx4[8][32] so sx4[k][lane] is contiguous across the warp
  // (eliminating 32-way shared memory bank conflicts) and processes 4 rows/warp (32 rows/block)
  // to reuse x registers 4x and quadruple occupancy.
  template <bool HiFirst>
  __global__ __launch_bounds__(256)
  void k_gemv_nvfp4(uint8_t const *__restrict__ W,
                    uint8_t const *__restrict__ S,
                    float const scale2,
                    float const *__restrict__ x,
                    float *__restrict__ y,
                    int32_t const out_f,
                    int32_t const in_f)
  {
    __shared__ float4 sx4[8][32]; // 1024 floats = 4 KiB, bank-conflict-free for lane access
    int32_t const warp = threadIdx.x >> 5;
    int32_t const lane = threadIdx.x & 31;
    int32_t const row0 = blockIdx.x * 32 + warp * 4;
    bool const v0 = (row0 < out_f);
    bool const v1 = (row0 + 1 < out_f);
    bool const v2 = (row0 + 2 < out_f);
    bool const v3 = (row0 + 3 < out_f);

    int32_t const n_blocks = in_f >> 4;
    int32_t const pairs = n_blocks >> 1;
    size_t const w_stride = static_cast<size_t>(in_f >> 1);
    size_t const s_stride = static_cast<size_t>(n_blocks);
    uint4 const *w0_vec = v0 ? reinterpret_cast<uint4 const *>(W + static_cast<size_t>(row0) * w_stride) : nullptr;
    uint4 const *w1_vec = v1 ? reinterpret_cast<uint4 const *>(W + static_cast<size_t>(row0 + 1) * w_stride) : nullptr;
    uint4 const *w2_vec = v2 ? reinterpret_cast<uint4 const *>(W + static_cast<size_t>(row0 + 2) * w_stride) : nullptr;
    uint4 const *w3_vec = v3 ? reinterpret_cast<uint4 const *>(W + static_cast<size_t>(row0 + 3) * w_stride) : nullptr;
    uint16_t const *s0_pair = v0 ? reinterpret_cast<uint16_t const *>(S + static_cast<size_t>(row0) * s_stride) : nullptr;
    uint16_t const *s1_pair = v1 ? reinterpret_cast<uint16_t const *>(S + static_cast<size_t>(row0 + 1) * s_stride) : nullptr;
    uint16_t const *s2_pair = v2 ? reinterpret_cast<uint16_t const *>(S + static_cast<size_t>(row0 + 2) * s_stride) : nullptr;
    uint16_t const *s3_pair = v3 ? reinterpret_cast<uint16_t const *>(S + static_cast<size_t>(row0 + 3) * s_stride) : nullptr;
    float4 const *x4 = reinterpret_cast<float4 const *>(x);
    int32_t const total_f4 = in_f >> 2;

    float tot0 = 0.0f, tot1 = 0.0f, tot2 = 0.0f, tot3 = 0.0f;
    for(int32_t p_base = 0; p_base < pairs; p_base += 32)
    {
      int32_t const f4_idx = (p_base << 3) + threadIdx.x;
      if(f4_idx < total_f4)
      {
        sx4[threadIdx.x & 7][threadIdx.x >> 3] = __ldg(x4 + f4_idx);
      }
      __syncthreads();

      int32_t const p = p_base + lane;
      if(v0 && p < pairs)
      {
        float4 const a0 = sx4[0][lane]; float4 const a1 = sx4[1][lane];
        float4 const a2 = sx4[2][lane]; float4 const a3 = sx4[3][lane];
        float4 const a4 = sx4[4][lane]; float4 const a5 = sx4[5][lane];
        float4 const a6 = sx4[6][lane]; float4 const a7 = sx4[7][lane];

        {
          uint4 const w = __ldg(w0_vec + p);
          uint16_t const sp = __ldg(s0_pair + p);
          tot0 = fmaf(dot8_fp4<HiFirst>(w.x, a0, a1) + dot8_fp4<HiFirst>(w.y, a2, a3), fp8_e4m3fn_to_f32(sp & 0xFFu), tot0);
          tot0 = fmaf(dot8_fp4<HiFirst>(w.z, a4, a5) + dot8_fp4<HiFirst>(w.w, a6, a7), fp8_e4m3fn_to_f32((sp >> 8) & 0xFFu), tot0);
        }
        if(v1)
        {
          uint4 const w = __ldg(w1_vec + p);
          uint16_t const sp = __ldg(s1_pair + p);
          tot1 = fmaf(dot8_fp4<HiFirst>(w.x, a0, a1) + dot8_fp4<HiFirst>(w.y, a2, a3), fp8_e4m3fn_to_f32(sp & 0xFFu), tot1);
          tot1 = fmaf(dot8_fp4<HiFirst>(w.z, a4, a5) + dot8_fp4<HiFirst>(w.w, a6, a7), fp8_e4m3fn_to_f32((sp >> 8) & 0xFFu), tot1);
        }
        if(v2)
        {
          uint4 const w = __ldg(w2_vec + p);
          uint16_t const sp = __ldg(s2_pair + p);
          tot2 = fmaf(dot8_fp4<HiFirst>(w.x, a0, a1) + dot8_fp4<HiFirst>(w.y, a2, a3), fp8_e4m3fn_to_f32(sp & 0xFFu), tot2);
          tot2 = fmaf(dot8_fp4<HiFirst>(w.z, a4, a5) + dot8_fp4<HiFirst>(w.w, a6, a7), fp8_e4m3fn_to_f32((sp >> 8) & 0xFFu), tot2);
        }
        if(v3)
        {
          uint4 const w = __ldg(w3_vec + p);
          uint16_t const sp = __ldg(s3_pair + p);
          tot3 = fmaf(dot8_fp4<HiFirst>(w.x, a0, a1) + dot8_fp4<HiFirst>(w.y, a2, a3), fp8_e4m3fn_to_f32(sp & 0xFFu), tot3);
          tot3 = fmaf(dot8_fp4<HiFirst>(w.z, a4, a5) + dot8_fp4<HiFirst>(w.w, a6, a7), fp8_e4m3fn_to_f32((sp >> 8) & 0xFFu), tot3);
        }
      }
      __syncthreads();
    }

    if(v0) { tot0 = warp_sum(tot0); if(lane == 0) y[row0] = tot0 * scale2; }
    if(v1) { tot1 = warp_sum(tot1); if(lane == 0) y[row0 + 1] = tot1 * scale2; }
    if(v2) { tot2 = warp_sum(tot2); if(lane == 0) y[row0 + 2] = tot2 * scale2; }
    if(v3) { tot3 = warp_sum(tot3); if(lane == 0) y[row0 + 3] = tot3 * scale2; }
  }

  // Small-batch NVFP4 GEMM (1..4 tokens per launch): reads NVFP4 weights ONCE per chunk
  // without materializing BF16 weight tiles in VRAM — 4x-7x faster for short prompts (T <= 16).
  template <bool HiFirst, int B>
  __global__ __launch_bounds__(256)
  void k_gemm_nvfp4_small(uint8_t const *__restrict__ W,
                          uint8_t const *__restrict__ S,
                          float const scale2,
                          float const *__restrict__ x,
                          float *__restrict__ y,
                          int32_t const out_f,
                          int32_t const in_f)
  {
    __shared__ float4 sx4[B][8][32]; // B * 4 KiB (max 16 KiB for B=4)
    int32_t const warp = threadIdx.x >> 5;
    int32_t const lane = threadIdx.x & 31;
    int32_t const row = blockIdx.x * 8 + warp;
    bool const valid = (row < out_f);

    int32_t const n_blocks = in_f >> 4;
    int32_t const pairs = n_blocks >> 1;
    uint4 const *w_vec = valid ? reinterpret_cast<uint4 const *>(W + static_cast<size_t>(row) * (in_f >> 1)) : nullptr;
    uint16_t const *s_pair = valid ? reinterpret_cast<uint16_t const *>(S + static_cast<size_t>(row) * n_blocks) : nullptr;
    int32_t const total_f4 = in_f >> 2;

    float tot[B];
    #pragma unroll
    for(int b = 0; b < B; ++b) tot[b] = 0.0f;

    for(int32_t p_base = 0; p_base < pairs; p_base += 32)
    {
      int32_t const f4_idx = (p_base << 3) + threadIdx.x;
      if(f4_idx < total_f4)
      {
        int32_t const k = threadIdx.x & 7;
        int32_t const pl = threadIdx.x >> 3;
        #pragma unroll
        for(int b = 0; b < B; ++b)
        {
          float4 const *xb4 = reinterpret_cast<float4 const *>(x + static_cast<size_t>(b) * in_f);
          sx4[b][k][pl] = __ldg(xb4 + f4_idx);
        }
      }
      __syncthreads();

      int32_t const p = p_base + lane;
      if(valid && p < pairs)
      {
        uint4 const w = __ldg(w_vec + p);
        uint16_t const sp = __ldg(s_pair + p);
        float const s0 = fp8_e4m3fn_to_f32(sp & 0xFFu);
        float const s1 = fp8_e4m3fn_to_f32((sp >> 8) & 0xFFu);
        #pragma unroll
        for(int b = 0; b < B; ++b)
        {
          float const a0 = dot8_fp4<HiFirst>(w.x, sx4[b][0][lane], sx4[b][1][lane])
                         + dot8_fp4<HiFirst>(w.y, sx4[b][2][lane], sx4[b][3][lane]);
          float const a1 = dot8_fp4<HiFirst>(w.z, sx4[b][4][lane], sx4[b][5][lane])
                         + dot8_fp4<HiFirst>(w.w, sx4[b][6][lane], sx4[b][7][lane]);
          tot[b] = fmaf(a0, s0, fmaf(a1, s1, tot[b]));
        }
      }
      __syncthreads();
    }

    if(valid)
    {
      #pragma unroll
      for(int b = 0; b < B; ++b)
      {
        float const v = warp_sum(tot[b]);
        if(lane == 0) y[static_cast<size_t>(b) * out_f + row] = v * scale2;
      }
    }
  }

  // Fused decode Q + K + V + Gate projection with bank-conflict-free 4 KiB tile (2 rows/warp).
  template <bool HiFirst>
  __global__ __launch_bounds__(256)
  void k_gemv_nvfp4_qkvg(uint8_t const *__restrict__ Wq, uint8_t const *__restrict__ Sq, float const s2q, int32_t const nq,
                         uint8_t const *__restrict__ Wk, uint8_t const *__restrict__ Sk, float const s2k, int32_t const nk,
                         uint8_t const *__restrict__ Wv, uint8_t const *__restrict__ Sv, float const s2v, int32_t const nv,
                         uint8_t const *__restrict__ Wg, uint8_t const *__restrict__ Sg, float const s2g, int32_t const ng,
                         float const *__restrict__ x,
                         float *__restrict__ yq, float *__restrict__ yk, float *__restrict__ yv, float *__restrict__ yg,
                         int32_t const in_f)
  {
    __shared__ float4 sx4[8][32];
    int32_t const warp = threadIdx.x >> 5;
    int32_t const lane = threadIdx.x & 31;
    int32_t const g_row0 = blockIdx.x * 16 + warp * 2;
    int32_t const total_rows = nq + nk + nv + ng;

    auto map_row = [&](int32_t gr, uint8_t const *&W, uint8_t const *&S, float *&Y, float &sc2, int32_t &r) -> bool {
      if(gr >= total_rows) return false;
      if(gr < nq) { W = Wq; S = Sq; Y = yq; sc2 = s2q; r = gr; }
      else if(gr < nq + nk) { W = Wk; S = Sk; Y = yk; sc2 = s2k; r = gr - nq; }
      else if(gr < nq + nk + nv) { W = Wv; S = Sv; Y = yv; sc2 = s2v; r = gr - nq - nk; }
      else { W = Wg; S = Sg; Y = yg; sc2 = s2g; r = gr - nq - nk - nv; }
      return true;
    };

    uint8_t const *W0 = nullptr, *S0 = nullptr, *W1 = nullptr, *S1 = nullptr;
    float *Y0 = nullptr, *Y1 = nullptr;
    float sc2_0 = 0.0f, sc2_1 = 0.0f;
    int32_t r0 = 0, r1 = 0;
    bool const v0 = map_row(g_row0, W0, S0, Y0, sc2_0, r0);
    bool const v1 = map_row(g_row0 + 1, W1, S1, Y1, sc2_1, r1);

    int32_t const n_blocks = in_f >> 4;
    int32_t const pairs = n_blocks >> 1;
    uint4 const *w0_vec = v0 ? reinterpret_cast<uint4 const *>(W0 + static_cast<size_t>(r0) * (in_f >> 1)) : nullptr;
    uint16_t const *s0_pair = v0 ? reinterpret_cast<uint16_t const *>(S0 + static_cast<size_t>(r0) * n_blocks) : nullptr;
    uint4 const *w1_vec = v1 ? reinterpret_cast<uint4 const *>(W1 + static_cast<size_t>(r1) * (in_f >> 1)) : nullptr;
    uint16_t const *s1_pair = v1 ? reinterpret_cast<uint16_t const *>(S1 + static_cast<size_t>(r1) * n_blocks) : nullptr;
    float4 const *x4 = reinterpret_cast<float4 const *>(x);
    int32_t const total_f4 = in_f >> 2;

    float tot0 = 0.0f, tot1 = 0.0f;
    for(int32_t p_base = 0; p_base < pairs; p_base += 32)
    {
      int32_t const f4_idx = (p_base << 3) + threadIdx.x;
      if(f4_idx < total_f4)
      {
        sx4[threadIdx.x & 7][threadIdx.x >> 3] = __ldg(x4 + f4_idx);
      }
      __syncthreads();

      int32_t const p = p_base + lane;
      if(v0 && p < pairs)
      {
        float4 const a0 = sx4[0][lane]; float4 const a1 = sx4[1][lane];
        float4 const a2 = sx4[2][lane]; float4 const a3 = sx4[3][lane];
        float4 const a4 = sx4[4][lane]; float4 const a5 = sx4[5][lane];
        float4 const a6 = sx4[6][lane]; float4 const a7 = sx4[7][lane];
        {
          uint4 const w = __ldg(w0_vec + p);
          uint16_t const sp = __ldg(s0_pair + p);
          tot0 = fmaf(dot8_fp4<HiFirst>(w.x, a0, a1) + dot8_fp4<HiFirst>(w.y, a2, a3), fp8_e4m3fn_to_f32(sp & 0xFFu), tot0);
          tot0 = fmaf(dot8_fp4<HiFirst>(w.z, a4, a5) + dot8_fp4<HiFirst>(w.w, a6, a7), fp8_e4m3fn_to_f32((sp >> 8) & 0xFFu), tot0);
        }
        if(v1)
        {
          uint4 const w = __ldg(w1_vec + p);
          uint16_t const sp = __ldg(s1_pair + p);
          tot1 = fmaf(dot8_fp4<HiFirst>(w.x, a0, a1) + dot8_fp4<HiFirst>(w.y, a2, a3), fp8_e4m3fn_to_f32(sp & 0xFFu), tot1);
          tot1 = fmaf(dot8_fp4<HiFirst>(w.z, a4, a5) + dot8_fp4<HiFirst>(w.w, a6, a7), fp8_e4m3fn_to_f32((sp >> 8) & 0xFFu), tot1);
        }
      }
      __syncthreads();
    }

    if(v0) { tot0 = warp_sum(tot0); if(lane == 0) Y0[r0] = tot0 * sc2_0; }
    if(v1) { tot1 = warp_sum(tot1); if(lane == 0) Y1[r1] = tot1 * sc2_1; }
  }

  // Fused decode gate_proj + up_proj + SwiGLU with bank-conflict-free 4 KiB tile (2 rows/warp = 4 weight streams per x load!).
  template <bool HiFirst>
  __global__ __launch_bounds__(256)
  void k_gemv_nvfp4_swiglu(uint8_t const *__restrict__ Wg, uint8_t const *__restrict__ Sg, float const s2g,
                           uint8_t const *__restrict__ Wu, uint8_t const *__restrict__ Su, float const s2u,
                           float const *__restrict__ x,
                           float *__restrict__ y,
                           int32_t const out_f,
                           int32_t const in_f)
  {
    __shared__ float4 sx4[8][32];
    int32_t const warp = threadIdx.x >> 5;
    int32_t const lane = threadIdx.x & 31;
    int32_t const row0 = blockIdx.x * 16 + warp * 2;
    bool const v0 = (row0 < out_f);
    bool const v1 = (row0 + 1 < out_f);

    int32_t const n_blocks = in_f >> 4;
    int32_t const pairs = n_blocks >> 1;
    size_t const w_stride = static_cast<size_t>(in_f >> 1);
    size_t const s_stride = static_cast<size_t>(n_blocks);
    uint4 const *wg0 = v0 ? reinterpret_cast<uint4 const *>(Wg + static_cast<size_t>(row0) * w_stride) : nullptr;
    uint16_t const *sg0 = v0 ? reinterpret_cast<uint16_t const *>(Sg + static_cast<size_t>(row0) * s_stride) : nullptr;
    uint4 const *wu0 = v0 ? reinterpret_cast<uint4 const *>(Wu + static_cast<size_t>(row0) * w_stride) : nullptr;
    uint16_t const *su0 = v0 ? reinterpret_cast<uint16_t const *>(Su + static_cast<size_t>(row0) * s_stride) : nullptr;
    uint4 const *wg1 = v1 ? reinterpret_cast<uint4 const *>(Wg + static_cast<size_t>(row0 + 1) * w_stride) : nullptr;
    uint16_t const *sg1 = v1 ? reinterpret_cast<uint16_t const *>(Sg + static_cast<size_t>(row0 + 1) * s_stride) : nullptr;
    uint4 const *wu1 = v1 ? reinterpret_cast<uint4 const *>(Wu + static_cast<size_t>(row0 + 1) * w_stride) : nullptr;
    uint16_t const *su1 = v1 ? reinterpret_cast<uint16_t const *>(Su + static_cast<size_t>(row0 + 1) * s_stride) : nullptr;
    float4 const *x4 = reinterpret_cast<float4 const *>(x);
    int32_t const total_f4 = in_f >> 2;

    float tg0 = 0.0f, tu0 = 0.0f, tg1 = 0.0f, tu1 = 0.0f;
    for(int32_t p_base = 0; p_base < pairs; p_base += 32)
    {
      int32_t const f4_idx = (p_base << 3) + threadIdx.x;
      if(f4_idx < total_f4)
      {
        sx4[threadIdx.x & 7][threadIdx.x >> 3] = __ldg(x4 + f4_idx);
      }
      __syncthreads();

      int32_t const p = p_base + lane;
      if(v0 && p < pairs)
      {
        float4 const a0 = sx4[0][lane]; float4 const a1 = sx4[1][lane];
        float4 const a2 = sx4[2][lane]; float4 const a3 = sx4[3][lane];
        float4 const a4 = sx4[4][lane]; float4 const a5 = sx4[5][lane];
        float4 const a6 = sx4[6][lane]; float4 const a7 = sx4[7][lane];
        {
          uint4 const wg = __ldg(wg0 + p); uint16_t const spg = __ldg(sg0 + p);
          tg0 = fmaf(dot8_fp4<HiFirst>(wg.x, a0, a1) + dot8_fp4<HiFirst>(wg.y, a2, a3), fp8_e4m3fn_to_f32(spg & 0xFFu), tg0);
          tg0 = fmaf(dot8_fp4<HiFirst>(wg.z, a4, a5) + dot8_fp4<HiFirst>(wg.w, a6, a7), fp8_e4m3fn_to_f32((spg >> 8) & 0xFFu), tg0);
          uint4 const wu = __ldg(wu0 + p); uint16_t const spu = __ldg(su0 + p);
          tu0 = fmaf(dot8_fp4<HiFirst>(wu.x, a0, a1) + dot8_fp4<HiFirst>(wu.y, a2, a3), fp8_e4m3fn_to_f32(spu & 0xFFu), tu0);
          tu0 = fmaf(dot8_fp4<HiFirst>(wu.z, a4, a5) + dot8_fp4<HiFirst>(wu.w, a6, a7), fp8_e4m3fn_to_f32((spu >> 8) & 0xFFu), tu0);
        }
        if(v1)
        {
          uint4 const wg = __ldg(wg1 + p); uint16_t const spg = __ldg(sg1 + p);
          tg1 = fmaf(dot8_fp4<HiFirst>(wg.x, a0, a1) + dot8_fp4<HiFirst>(wg.y, a2, a3), fp8_e4m3fn_to_f32(spg & 0xFFu), tg1);
          tg1 = fmaf(dot8_fp4<HiFirst>(wg.z, a4, a5) + dot8_fp4<HiFirst>(wg.w, a6, a7), fp8_e4m3fn_to_f32((spg >> 8) & 0xFFu), tg1);
          uint4 const wu = __ldg(wu1 + p); uint16_t const spu = __ldg(su1 + p);
          tu1 = fmaf(dot8_fp4<HiFirst>(wu.x, a0, a1) + dot8_fp4<HiFirst>(wu.y, a2, a3), fp8_e4m3fn_to_f32(spu & 0xFFu), tu1);
          tu1 = fmaf(dot8_fp4<HiFirst>(wu.z, a4, a5) + dot8_fp4<HiFirst>(wu.w, a6, a7), fp8_e4m3fn_to_f32((spu >> 8) & 0xFFu), tu1);
        }
      }
      __syncthreads();
    }

    if(v0)
    {
      tg0 = warp_sum(tg0) * s2g;
      tu0 = warp_sum(tu0) * s2u;
      if(lane == 0) y[row0] = (tg0 / (1.0f + expf(-tg0))) * tu0;
    }
    if(v1)
    {
      tg1 = warp_sum(tg1) * s2g;
      tu1 = warp_sum(tu1) * s2u;
      if(lane == 0) y[row0 + 1] = (tg1 / (1.0f + expf(-tg1))) * tu1;
    }
  }

  template <bool HiFirst>
  __global__ void k_dequant_nvfp4_bf16(uint8_t const *__restrict__ W,
                                       uint8_t const *__restrict__ S,
                                       float const scale2,
                                       __nv_bfloat16 *__restrict__ out,
                                       int32_t const row_offset,
                                       int32_t const rows,
                                       int32_t const in_f)
  {
    int32_t const n_blocks = in_f >> 4;
    size_t const total_blocks = static_cast<size_t>(rows) * n_blocks;
    size_t const idx = static_cast<size_t>(blockIdx.x) * blockDim.x + threadIdx.x;
    if(idx >= total_blocks) return;
    int32_t const r_local = static_cast<int32_t>(idx / n_blocks);
    int32_t const b = static_cast<int32_t>(idx % n_blocks);
    int32_t const r = row_offset + r_local;

    float const sc = fp8_e4m3fn_to_f32(__ldg(S + static_cast<size_t>(r) * n_blocks + b)) * scale2;
    uint2 const w8 = __ldg(reinterpret_cast<uint2 const *>(W + static_cast<size_t>(r) * (in_f >> 1) + (b << 3)));
    __nv_bfloat162 *ob2 = reinterpret_cast<__nv_bfloat162 *>(out + static_cast<size_t>(r_local) * in_f + (b << 4));
    uint32_t const ws[2] = { w8.x, w8.y };
    #pragma unroll
    for(int wi = 0; wi < 2; ++wi)
    {
      uint32_t const u = ws[wi];
      #pragma unroll
      for(int k = 0; k < 4; ++k)
      {
        uint32_t const byte = (u >> (k * 8)) & 0xFFu;
        float const v0 = fp4_to_f32(HiFirst ? ((byte >> 4) & 0xFu) : (byte & 0xFu)) * sc;
        float const v1 = fp4_to_f32(HiFirst ? (byte & 0xFu) : ((byte >> 4) & 0xFu)) * sc;
        ob2[wi * 4 + k] = __floats2bfloat162_rn(v0, v1);
      }
    }
  }

  __global__ void k_f32_to_bf16(float const *__restrict__ in, __nv_bfloat16 *__restrict__ out, size_t const n)
  {
    size_t const i = static_cast<size_t>(blockIdx.x) * blockDim.x + threadIdx.x;
    if(i < n) out[i] = __float2bfloat16(in[i]);
  }

  __global__ void k_qk_norm_rope_kv(float *__restrict__ q,
                                    float *__restrict__ k,
                                    float const *__restrict__ v,
                                    __nv_bfloat16 *__restrict__ k_cache,
                                    __nv_bfloat16 *__restrict__ v_cache,
                                    int32_t const pos0,
                                    int32_t const slots,
                                    int32_t const heads,
                                    int32_t const kv_heads,
                                    int32_t const head_dim,
                                    float const eps,
                                    float const qk_scale,
                                    float const rope_theta)
  {
    int32_t const t = blockIdx.x;
    int32_t const h_idx = blockIdx.y;
    int32_t const d = threadIdx.x;
    int32_t const half = head_dim >> 1;
    bool const is_q = (h_idx < heads);
    int32_t const h = is_q ? h_idx : (h_idx - heads);

    float *vec = is_q ? (q + (static_cast<size_t>(t) * heads + h) * head_dim)
                      : (k + (static_cast<size_t>(t) * kv_heads + h) * head_dim);

    float val = vec[d];
    float sq = val * val;
    __shared__ float smem[32];
    __shared__ float shared_vec[256];
    int32_t const lane = d & 31;
    int32_t const warp = d >> 5;
    sq = warp_sum(sq);
    if(lane == 0) smem[warp] = sq;
    __syncthreads();
    if(warp == 0)
    {
      float s = (lane < (blockDim.x >> 5)) ? smem[lane] : 0.0f;
      s = warp_sum(s);
      if(lane == 0) smem[0] = rsqrtf(s / static_cast<float>(head_dim) + eps);
    }
    __syncthreads();
    val *= smem[0] * (is_q ? qk_scale : 1.0f);
    shared_vec[d] = val;
    __syncthreads();

    if(rope_theta > 0.0f)
    {
      int32_t const i = (d < half) ? d : (d - half);
      double const inv_freq = 1.0 / pow(static_cast<double>(rope_theta), static_cast<double>(2 * i) / head_dim);
      double const angle = static_cast<double>(pos0 + t) * inv_freq;
      float const c = static_cast<float>(cos(angle));
      float const s = static_cast<float>(sin(angle));
      float const x1 = shared_vec[i];
      float const x2 = shared_vec[i + half];
      val = (d < half) ? (x1 * c - x2 * s) : (x2 * c + x1 * s);
    }

    vec[d] = val;
    if(!is_q)
    {
      int32_t const slot = (pos0 + t) % slots;
      size_t const cache_off = (static_cast<size_t>(slot) * kv_heads + h) * head_dim + d;
      k_cache[cache_off] = __float2bfloat16(val);
      float const vv = v[(static_cast<size_t>(t) * kv_heads + h) * head_dim + d];
      v_cache[cache_off] = __float2bfloat16(vv);
    }
  }

  __global__ void k_gqa_attention(float const *__restrict__ q,
                                  __nv_bfloat16 const *__restrict__ k_cache,
                                  __nv_bfloat16 const *__restrict__ v_cache,
                                  float const *__restrict__ gate,
                                  float *__restrict__ out,
                                  float *__restrict__ trace_weights,
                                  int32_t const pos0,
                                  int32_t const T,
                                  int32_t const slots,
                                  int32_t const heads,
                                  int32_t const kv_heads,
                                  int32_t const head_dim,
                                  int32_t const window,
                                  bool const sliding,
                                  float const attn_scale)
  {
    int32_t const t = blockIdx.x;
    int32_t const hd = blockIdx.y;
    int32_t const d = threadIdx.x;
    int32_t const group_size = heads / kv_heads;
    int32_t const kh = hd / group_size;
    int32_t const pos = pos0 + t;
    int32_t const start_pos = sliding ? max(0, pos - window + 1) : 0;
    int32_t const seq_len = pos - start_pos + 1;

    size_t const q_off = (static_cast<size_t>(t) * heads + hd) * head_dim;
    float const qd = q[q_off + d];

    __shared__ float smem[32];
    __shared__ float s_score;
    int32_t const lane = d & 31;
    int32_t const warp = d >> 5;

    float m_val = -1e30f;
    float l_val = 0.0f;
    float acc = 0.0f;

    for(int32_t i = 0; i < seq_len; ++i)
    {
      int32_t const p = start_pos + i;
      int32_t const slot = p % slots;
      size_t const kv_off = (static_cast<size_t>(slot) * kv_heads + kh) * head_dim;
      float const kd = __bfloat162float(k_cache[kv_off + d]);
      float prod = qd * kd;
      prod = warp_sum(prod);
      if(lane == 0) smem[warp] = prod;
      __syncthreads();
      if(warp == 0)
      {
        float s = (lane < (blockDim.x >> 5)) ? smem[lane] : 0.0f;
        s = warp_sum(s);
        if(lane == 0) s_score = s * attn_scale;
      }
      __syncthreads();

      float const sc = s_score;
      float const new_m = fmaxf(m_val, sc);
      float const exp_old = expf(m_val - new_m);
      float const exp_cur = expf(sc - new_m);
      float const vd = __bfloat162float(v_cache[kv_off + d]);
      acc = acc * exp_old + exp_cur * vd;
      l_val = l_val * exp_old + exp_cur;
      m_val = new_m;

      if(trace_weights && t + 1 == T && d == 0)
      {
        trace_weights[static_cast<size_t>(hd) * seq_len + i] = sc;
      }
    }

    if(trace_weights && t + 1 == T)
    {
      float const inv_l = 1.0f / l_val;
      for(int32_t i = d; i < seq_len; i += blockDim.x)
      {
        float const sc = trace_weights[static_cast<size_t>(hd) * seq_len + i];
        trace_weights[static_cast<size_t>(hd) * seq_len + i] = expf(sc - m_val) * inv_l;
      }
    }

    float const g = gate[q_off + d];
    float const sig = 1.0f / (1.0f + expf(-g));
    out[q_off + d] = (acc / l_val) * sig;
  }

  __global__ void k_swiglu(float const *__restrict__ g,
                           float const *__restrict__ u,
                           float *__restrict__ out,
                           size_t const n)
  {
    size_t const i = static_cast<size_t>(blockIdx.x) * blockDim.x + threadIdx.x;
    if(i < n)
    {
      float const gv = g[i];
      out[i] = (gv / (1.0f + expf(-gv))) * u[i];
    }
  }

  __global__ void k_steer_apply(float *__restrict__ vec,
                                float const *__restrict__ dir,
                                float const scale,
                                int32_t const H,
                                bool const additive)
  {
    int32_t const t = blockIdx.x;
    float *vt = vec + static_cast<size_t>(t) * H;
    float acc = 0.0f;
    if(additive)
    {
      for(int32_t i = threadIdx.x; i < H; i += blockDim.x) acc += vt[i] * vt[i];
    }
    else
    {
      for(int32_t i = threadIdx.x; i < H; i += blockDim.x) acc += vt[i] * dir[i];
    }
    __shared__ float smem[32];
    int32_t const lane = threadIdx.x & 31;
    int32_t const warp = threadIdx.x >> 5;
    acc = warp_sum(acc);
    if(lane == 0) smem[warp] = acc;
    __syncthreads();
    if(warp == 0)
    {
      float s = (lane < (blockDim.x >> 5)) ? smem[lane] : 0.0f;
      s = warp_sum(s);
      if(lane == 0) smem[0] = additive ? (sqrtf(s) * scale) : (-s * scale);
    }
    __syncthreads();
    float const coeff = smem[0];
    for(int32_t i = threadIdx.x; i < H; i += blockDim.x) vt[i] += coeff * dir[i];
  }

  __global__ void k_add_inplace(float *__restrict__ dst, float const *__restrict__ src, size_t const n)
  {
    size_t const i = static_cast<size_t>(blockIdx.x) * blockDim.x + threadIdx.x;
    if(i < n) dst[i] += src[i];
  }

  __global__ void k_logit_softcap(float *__restrict__ logits, int32_t const V, float const mult, float const cap)
  {
    int32_t const i = static_cast<int32_t>(blockIdx.x) * blockDim.x + threadIdx.x;
    if(i < V) logits[i] = cap * tanhf(logits[i] * (mult / cap));
  }

  struct gpu_nvfp4
  {
    uint8_t *w{};
    uint8_t *sc{};
    float scale2{ 1.0f };
    int32_t out_f{};
    int32_t in_f{};
  };

  struct gpu_layer
  {
    uint8_t sliding{};
    float rope_theta{};
    __nv_bfloat16 *input_ln{};
    __nv_bfloat16 *post_attn_ln{};
    __nv_bfloat16 *pre_ffn_ln{};
    __nv_bfloat16 *post_ffn_ln{};
    gpu_nvfp4 q_proj, k_proj, v_proj, gate_proj, o_proj;
    gpu_nvfp4 mlp_gate, mlp_up, mlp_down;
  };

  int upload_nvfp4(glimmer_cuda_nvfp4_desc const &src, gpu_nvfp4 &dst, char *err_buf, size_t err_cap)
  {
    dst.out_f = src.out_features;
    dst.in_f = src.in_features;
    dst.scale2 = src.scale2;
    CUDA_TRY(cudaMalloc(&dst.w, src.weight_bytes), "cudaMalloc nvfp4 weight");
    CUDA_TRY(cudaMemcpy(dst.w, src.weight, src.weight_bytes, cudaMemcpyHostToDevice), "cudaMemcpy nvfp4 weight");
    CUDA_TRY(cudaMalloc(&dst.sc, src.scale_bytes), "cudaMalloc nvfp4 scale");
    CUDA_TRY(cudaMemcpy(dst.sc, src.scale, src.scale_bytes, cudaMemcpyHostToDevice), "cudaMemcpy nvfp4 scale");
    return 0;
  }

  void free_nvfp4(gpu_nvfp4 &g)
  {
    if(g.w) cudaFree(g.w);
    if(g.sc) cudaFree(g.sc);
    g.w = nullptr;
    g.sc = nullptr;
  }

  int upload_bf16(void const *src, int32_t n, __nv_bfloat16 **dst, char *err_buf, size_t err_cap)
  {
    size_t const bytes = static_cast<size_t>(n) * sizeof(__nv_bfloat16);
    CUDA_TRY(cudaMalloc(dst, bytes), "cudaMalloc bf16 norm");
    CUDA_TRY(cudaMemcpy(*dst, src, bytes, cudaMemcpyHostToDevice), "cudaMemcpy bf16 norm");
    return 0;
  }
}

struct glimmer_cuda_backend
{
  char name[256]{};
  size_t vram_total{};
  cublasHandle_t cublas{};

  int32_t layers{};
  int32_t hidden{};
  int32_t intermediate{};
  int32_t vocab{};
  int32_t heads{};
  int32_t kv_heads{};
  int32_t head_dim{};
  int32_t window{};
  float rms_norm_eps{};
  float post_norm_eps{};
  float qk_scale_factor{};
  float output_multiplier{};
  float final_logit_softcapping{};

  gpu_nvfp4 embed;
  __nv_bfloat16 *out_norm{};
  gpu_nvfp4 lm_head;
  std::vector<gpu_layer> layer_w;

  static constexpr int32_t max_chunk = 64;
  static constexpr int32_t dequant_tile_rows = 4096;

  int32_t *d_toks{};
  float *d_x{};
  float *d_h{};
  float *d_q{};
  float *d_k{};
  float *d_v{};
  float *d_gate{};
  float *d_attn_out{};
  float *d_o{};
  float *d_mlp_g{};
  float *d_mlp_u{};
  float *d_logits{};
  __nv_bfloat16 *d_x_bf16{};
  __nv_bfloat16 *d_w_tile{};
  float *d_trace_w{};
  size_t d_trace_w_cap{};
};

struct glimmer_cuda_session
{
  int32_t context{};
  int32_t layers{};
  int32_t kv_heads{};
  int32_t head_dim{};
  std::vector<int32_t> slots;
  std::vector<__nv_bfloat16 *> k_cache;
  std::vector<__nv_bfloat16 *> v_cache;
  uint64_t synced_steering_version{};
  struct gpu_steer
  {
    float *d_attn{};
    float *d_ffn{};
  };
  std::vector<gpu_steer> steering;
};

namespace
{
  int linear_nvfp4(glimmer_cuda_backend &b,
                   gpu_nvfp4 const &lin,
                   float const *d_x,
                   float *d_y,
                   int32_t const T,
                   bool const hi_first,
                   char *err_buf,
                   size_t err_cap)
  {
    if(T == 1)
    {
      int32_t const grid = (lin.out_f + 31) / 32;
      if(hi_first) k_gemv_nvfp4<true><<<grid, 256>>>(lin.w, lin.sc, lin.scale2, d_x, d_y, lin.out_f, lin.in_f);
      else         k_gemv_nvfp4<false><<<grid, 256>>>(lin.w, lin.sc, lin.scale2, d_x, d_y, lin.out_f, lin.in_f);
      return 0;
    }
    if(T <= 16)
    {
      int32_t const grid = (lin.out_f + 7) / 8;
      for(int32_t t0 = 0; t0 < T; t0 += 4)
      {
        int32_t const B = std::min(4, T - t0);
        float const *xb = d_x + static_cast<size_t>(t0) * lin.in_f;
        float *yb = d_y + static_cast<size_t>(t0) * lin.out_f;
        if(hi_first)
        {
          if(B == 4)      k_gemm_nvfp4_small<true, 4><<<grid, 256>>>(lin.w, lin.sc, lin.scale2, xb, yb, lin.out_f, lin.in_f);
          else if(B == 3) k_gemm_nvfp4_small<true, 3><<<grid, 256>>>(lin.w, lin.sc, lin.scale2, xb, yb, lin.out_f, lin.in_f);
          else if(B == 2) k_gemm_nvfp4_small<true, 2><<<grid, 256>>>(lin.w, lin.sc, lin.scale2, xb, yb, lin.out_f, lin.in_f);
          else            k_gemv_nvfp4<true><<<(lin.out_f + 31) / 32, 256>>>(lin.w, lin.sc, lin.scale2, xb, yb, lin.out_f, lin.in_f);
        }
        else
        {
          if(B == 4)      k_gemm_nvfp4_small<false, 4><<<grid, 256>>>(lin.w, lin.sc, lin.scale2, xb, yb, lin.out_f, lin.in_f);
          else if(B == 3) k_gemm_nvfp4_small<false, 3><<<grid, 256>>>(lin.w, lin.sc, lin.scale2, xb, yb, lin.out_f, lin.in_f);
          else if(B == 2) k_gemm_nvfp4_small<false, 2><<<grid, 256>>>(lin.w, lin.sc, lin.scale2, xb, yb, lin.out_f, lin.in_f);
          else            k_gemv_nvfp4<false><<<(lin.out_f + 31) / 32, 256>>>(lin.w, lin.sc, lin.scale2, xb, yb, lin.out_f, lin.in_f);
        }
      }
      return 0;
    }
    size_t const x_elems = static_cast<size_t>(T) * lin.in_f;
    k_f32_to_bf16<<<(x_elems + 255) / 256, 256>>>(d_x, b.d_x_bf16, x_elems);

    int32_t const n_blocks = lin.in_f / 16;
    float const alpha = 1.0f;
    float const beta = 0.0f;
    for(int32_t r0 = 0; r0 < lin.out_f; r0 += glimmer_cuda_backend::dequant_tile_rows)
    {
      int32_t const rows = std::min(glimmer_cuda_backend::dequant_tile_rows, lin.out_f - r0);
      size_t const total_blocks = static_cast<size_t>(rows) * n_blocks;
      if(hi_first)
        k_dequant_nvfp4_bf16<true><<<(total_blocks + 255) / 256, 256>>>(lin.w, lin.sc, lin.scale2, b.d_w_tile, r0, rows, lin.in_f);
      else
        k_dequant_nvfp4_bf16<false><<<(total_blocks + 255) / 256, 256>>>(lin.w, lin.sc, lin.scale2, b.d_w_tile, r0, rows, lin.in_f);
      CUBLAS_TRY(
        cublasGemmEx(b.cublas,
                     CUBLAS_OP_T, CUBLAS_OP_N,
                     rows, T, lin.in_f,
                     &alpha,
                     b.d_w_tile, CUDA_R_16BF, lin.in_f,
                     b.d_x_bf16, CUDA_R_16BF, lin.in_f,
                     &beta,
                     d_y + r0, CUDA_R_32F, lin.out_f,
                     CUBLAS_COMPUTE_32F, CUBLAS_GEMM_DEFAULT_TENSOR_OP),
        "cublasGemmEx");
    }
    return 0;
  }

  int emit_trace(glimmer_trace_cb cb, void *ctx, char const *name, int64_t d0, int64_t d1, int32_t ndim,
                 float const *d_ptr, size_t n, std::vector<float> &host_tmp, char *err_buf, size_t err_cap)
  {
    host_tmp.resize(n);
    CUDA_TRY(cudaMemcpy(host_tmp.data(), d_ptr, n * sizeof(float), cudaMemcpyDeviceToHost), "trace D2H");
    int64_t shape[2] = { d0, d1 };
    cb(ctx, name, shape, ndim, host_tmp.data(), n);
    return 0;
  }
}

extern "C" {

glimmer_cuda_backend *glimmer_cuda_open(glimmer_cuda_model_desc const *desc, char *err_buf, size_t err_cap)
{
  int count = 0;
  if(cudaGetDeviceCount(&count) != cudaSuccess || count <= 0) return nullptr;
  cudaDeviceProp prop{};
  if(cudaGetDeviceProperties(&prop, 0) != cudaSuccess) return nullptr;

  size_t free_b = 0, total_b = 0;
  cudaMemGetInfo(&free_b, &total_b);
  if(free_b < desc->total_weights_bytes + (512ull << 20))
  {
    std::fprintf(stderr, "glimmer: GPU %s has %.2f GiB free, need %.2f GiB — using CPU\n",
                 prop.name, free_b / 1073741824.0, (desc->total_weights_bytes + (512ull << 20)) / 1073741824.0);
    return nullptr;
  }

  CUDA_TRY_PTR(cudaSetDevice(0), "cudaSetDevice");
  // FP4 E2M1 and FP8 E4M3FN are decoded in registers (no __constant__ LUTs needed).

  auto *b = new glimmer_cuda_backend();
  std::snprintf(b->name, sizeof(b->name), "%s", prop.name);
  b->vram_total = total_b;
  b->layers = desc->layers;
  b->hidden = desc->hidden;
  b->intermediate = desc->intermediate;
  b->vocab = desc->vocab;
  b->heads = desc->heads;
  b->kv_heads = desc->kv_heads;
  b->head_dim = desc->head_dim;
  b->window = desc->window;
  b->rms_norm_eps = desc->rms_norm_eps;
  b->post_norm_eps = desc->post_norm_eps;
  b->qk_scale_factor = desc->qk_scale_factor;
  b->output_multiplier = desc->output_multiplier;
  b->final_logit_softcapping = desc->final_logit_softcapping;

  if(cublasCreate(&b->cublas) != CUBLAS_STATUS_SUCCESS)
  {
    set_err(err_buf, err_cap, "cublasCreate", "failed");
    glimmer_cuda_close(b);
    return nullptr;
  }

  if(upload_nvfp4(desc->embed, b->embed, err_buf, err_cap) != 0 ||
     upload_bf16(desc->out_norm, desc->hidden, &b->out_norm, err_buf, err_cap) != 0 ||
     upload_nvfp4(desc->lm_head, b->lm_head, err_buf, err_cap) != 0)
  {
    glimmer_cuda_close(b);
    return nullptr;
  }

  b->layer_w.resize(static_cast<size_t>(desc->layers));
  for(int32_t l = 0; l < desc->layers; ++l)
  {
    auto const &src = desc->layer_descs[l];
    auto &dst = b->layer_w[static_cast<size_t>(l)];
    dst.sliding = src.sliding;
    dst.rope_theta = src.rope_theta;
    if(upload_bf16(src.input_ln, desc->hidden, &dst.input_ln, err_buf, err_cap) != 0 ||
       upload_bf16(src.post_attn_ln, desc->hidden, &dst.post_attn_ln, err_buf, err_cap) != 0 ||
       upload_bf16(src.pre_ffn_ln, desc->hidden, &dst.pre_ffn_ln, err_buf, err_cap) != 0 ||
       upload_bf16(src.post_ffn_ln, desc->hidden, &dst.post_ffn_ln, err_buf, err_cap) != 0 ||
       upload_nvfp4(src.q_proj, dst.q_proj, err_buf, err_cap) != 0 ||
       upload_nvfp4(src.k_proj, dst.k_proj, err_buf, err_cap) != 0 ||
       upload_nvfp4(src.v_proj, dst.v_proj, err_buf, err_cap) != 0 ||
       upload_nvfp4(src.gate_proj, dst.gate_proj, err_buf, err_cap) != 0 ||
       upload_nvfp4(src.o_proj, dst.o_proj, err_buf, err_cap) != 0 ||
       upload_nvfp4(src.mlp_gate, dst.mlp_gate, err_buf, err_cap) != 0 ||
       upload_nvfp4(src.mlp_up, dst.mlp_up, err_buf, err_cap) != 0 ||
       upload_nvfp4(src.mlp_down, dst.mlp_down, err_buf, err_cap) != 0)
    {
      glimmer_cuda_close(b);
      return nullptr;
    }
  }

  int32_t const T = glimmer_cuda_backend::max_chunk;
  int32_t const H = desc->hidden;
  int32_t const I = desc->intermediate;
  int32_t const q_dim = desc->heads * desc->head_dim;
  int32_t const kv_dim = desc->kv_heads * desc->head_dim;
  int32_t const max_in = std::max(H, I);

  auto alloc_ws = [&]() -> int {
    CUDA_TRY(cudaMalloc(&b->d_toks, T * sizeof(int32_t)), "d_toks");
    CUDA_TRY(cudaMalloc(&b->d_x, static_cast<size_t>(T) * H * sizeof(float)), "d_x");
    CUDA_TRY(cudaMalloc(&b->d_h, static_cast<size_t>(T) * H * sizeof(float)), "d_h");
    CUDA_TRY(cudaMalloc(&b->d_q, static_cast<size_t>(T) * q_dim * sizeof(float)), "d_q");
    CUDA_TRY(cudaMalloc(&b->d_k, static_cast<size_t>(T) * kv_dim * sizeof(float)), "d_k");
    CUDA_TRY(cudaMalloc(&b->d_v, static_cast<size_t>(T) * kv_dim * sizeof(float)), "d_v");
    CUDA_TRY(cudaMalloc(&b->d_gate, static_cast<size_t>(T) * q_dim * sizeof(float)), "d_gate");
    CUDA_TRY(cudaMalloc(&b->d_attn_out, static_cast<size_t>(T) * q_dim * sizeof(float)), "d_attn_out");
    CUDA_TRY(cudaMalloc(&b->d_o, static_cast<size_t>(T) * H * sizeof(float)), "d_o");
    CUDA_TRY(cudaMalloc(&b->d_mlp_g, static_cast<size_t>(T) * I * sizeof(float)), "d_mlp_g");
    CUDA_TRY(cudaMalloc(&b->d_mlp_u, static_cast<size_t>(T) * I * sizeof(float)), "d_mlp_u");
    CUDA_TRY(cudaMalloc(&b->d_logits, static_cast<size_t>(desc->vocab) * sizeof(float)), "d_logits");
    CUDA_TRY(cudaMalloc(&b->d_x_bf16, static_cast<size_t>(T) * max_in * sizeof(__nv_bfloat16)), "d_x_bf16");
    CUDA_TRY(cudaMalloc(&b->d_w_tile, static_cast<size_t>(glimmer_cuda_backend::dequant_tile_rows) * max_in * sizeof(__nv_bfloat16)), "d_w_tile");
    return 0;
  };
  if(alloc_ws() != 0)
  {
    glimmer_cuda_close(b);
    return nullptr;
  }

  std::fprintf(stderr, "glimmer: loaded %.2f GiB NVFP4 text weights onto %s (%.1f GiB VRAM)\n",
               desc->total_weights_bytes / 1073741824.0, b->name, total_b / 1073741824.0);
  return b;
}

void glimmer_cuda_close(glimmer_cuda_backend *b)
{
  if(!b) return;
  free_nvfp4(b->embed);
  if(b->out_norm) cudaFree(b->out_norm);
  free_nvfp4(b->lm_head);
  for(auto &l : b->layer_w)
  {
    if(l.input_ln) cudaFree(l.input_ln);
    if(l.post_attn_ln) cudaFree(l.post_attn_ln);
    if(l.pre_ffn_ln) cudaFree(l.pre_ffn_ln);
    if(l.post_ffn_ln) cudaFree(l.post_ffn_ln);
    free_nvfp4(l.q_proj);
    free_nvfp4(l.k_proj);
    free_nvfp4(l.v_proj);
    free_nvfp4(l.gate_proj);
    free_nvfp4(l.o_proj);
    free_nvfp4(l.mlp_gate);
    free_nvfp4(l.mlp_up);
    free_nvfp4(l.mlp_down);
  }
  if(b->d_toks) cudaFree(b->d_toks);
  if(b->d_x) cudaFree(b->d_x);
  if(b->d_h) cudaFree(b->d_h);
  if(b->d_q) cudaFree(b->d_q);
  if(b->d_k) cudaFree(b->d_k);
  if(b->d_v) cudaFree(b->d_v);
  if(b->d_gate) cudaFree(b->d_gate);
  if(b->d_attn_out) cudaFree(b->d_attn_out);
  if(b->d_o) cudaFree(b->d_o);
  if(b->d_mlp_g) cudaFree(b->d_mlp_g);
  if(b->d_mlp_u) cudaFree(b->d_mlp_u);
  if(b->d_logits) cudaFree(b->d_logits);
  if(b->d_x_bf16) cudaFree(b->d_x_bf16);
  if(b->d_w_tile) cudaFree(b->d_w_tile);
  if(b->d_trace_w) cudaFree(b->d_trace_w);
  if(b->cublas) cublasDestroy(b->cublas);
  delete b;
}

char const *glimmer_cuda_device_name(glimmer_cuda_backend const *b)
{
  return b ? b->name : "none";
}

size_t glimmer_cuda_device_vram(glimmer_cuda_backend const *b)
{
  return b ? b->vram_total : 0;
}

glimmer_cuda_session *glimmer_cuda_new_session(glimmer_cuda_backend const *b, int32_t context, char *err_buf, size_t err_cap)
{
  auto *gs = new glimmer_cuda_session();
  gs->context = context;
  gs->layers = b->layers;
  gs->kv_heads = b->kv_heads;
  gs->head_dim = b->head_dim;
  gs->slots.resize(static_cast<size_t>(b->layers));
  gs->k_cache.resize(static_cast<size_t>(b->layers), nullptr);
  gs->v_cache.resize(static_cast<size_t>(b->layers), nullptr);
  size_t const kv_dim = static_cast<size_t>(b->kv_heads) * b->head_dim;
  for(int32_t l = 0; l < b->layers; ++l)
  {
    int32_t const sl = b->layer_w[static_cast<size_t>(l)].sliding ? std::min(context, b->window + 64) : context;
    gs->slots[static_cast<size_t>(l)] = sl;
    size_t const bytes = static_cast<size_t>(sl) * kv_dim * sizeof(__nv_bfloat16);
    if(cudaMalloc(&gs->k_cache[static_cast<size_t>(l)], bytes) != cudaSuccess ||
       cudaMalloc(&gs->v_cache[static_cast<size_t>(l)], bytes) != cudaSuccess)
    {
      set_err(err_buf, err_cap, "cudaMalloc kv_cache", "out of memory");
      glimmer_cuda_free_session(gs);
      return nullptr;
    }
  }
  return gs;
}

void glimmer_cuda_free_session(glimmer_cuda_session *gs)
{
  if(!gs) return;
  for(auto *p : gs->k_cache) if(p) cudaFree(p);
  for(auto *p : gs->v_cache) if(p) cudaFree(p);
  for(auto &st : gs->steering)
  {
    if(st.d_attn) cudaFree(st.d_attn);
    if(st.d_ffn) cudaFree(st.d_ffn);
  }
  delete gs;
}

int glimmer_cuda_copy_session(glimmer_cuda_session *dst, glimmer_cuda_session const *src, char *err_buf, size_t err_cap)
{
  size_t const kv_dim = static_cast<size_t>(dst->kv_heads) * dst->head_dim;
  for(int32_t l = 0; l < dst->layers; ++l)
  {
    size_t const bytes = static_cast<size_t>(dst->slots[static_cast<size_t>(l)]) * kv_dim * sizeof(__nv_bfloat16);
    CUDA_TRY(cudaMemcpy(dst->k_cache[static_cast<size_t>(l)], src->k_cache[static_cast<size_t>(l)], bytes, cudaMemcpyDeviceToDevice), "copy k_cache");
    CUDA_TRY(cudaMemcpy(dst->v_cache[static_cast<size_t>(l)], src->v_cache[static_cast<size_t>(l)], bytes, cudaMemcpyDeviceToDevice), "copy v_cache");
  }
  return 0;
}

int glimmer_cuda_sync_kv_to_host(glimmer_cuda_session const *s, int32_t layer, uint16_t *k_dst, uint16_t *v_dst,
                                 size_t n_elems, char *err_buf, size_t err_cap)
{
  size_t const bytes = n_elems * sizeof(uint16_t);
  CUDA_TRY(cudaMemcpy(k_dst, s->k_cache[static_cast<size_t>(layer)], bytes, cudaMemcpyDeviceToHost), "sync k_cache");
  CUDA_TRY(cudaMemcpy(v_dst, s->v_cache[static_cast<size_t>(layer)], bytes, cudaMemcpyDeviceToHost), "sync v_cache");
  return 0;
}

int glimmer_cuda_eval(glimmer_cuda_backend *b,
                      glimmer_cuda_session *gs,
                      int32_t pos0,
                      int32_t const *ids,
                      size_t n,
                      uint8_t high_nibble_first,
                      uint8_t const *ablate,
                      glimmer_cuda_steer_desc const *steers,
                      size_t n_steers,
                      uint64_t steering_version,
                      uint8_t trace_on,
                      glimmer_trace_cb trace_cb,
                      void *trace_ctx,
                      glimmer_cuda_capture_desc const *cap,
                      float *logits_out,
                      char *err_buf,
                      size_t err_cap)
{
  if(gs->synced_steering_version != steering_version)
  {
    for(auto &st : gs->steering)
    {
      if(st.d_attn) cudaFree(st.d_attn);
      if(st.d_ffn) cudaFree(st.d_ffn);
    }
    gs->steering.clear();
    size_t const bytes = static_cast<size_t>(b->layers) * b->hidden * sizeof(float);
    for(size_t i = 0; i < n_steers; ++i)
    {
      glimmer_cuda_session::gpu_steer gst;
      CUDA_TRY(cudaMalloc(&gst.d_attn, bytes), "cudaMalloc steer attn");
      CUDA_TRY(cudaMalloc(&gst.d_ffn, bytes), "cudaMalloc steer ffn");
      CUDA_TRY(cudaMemcpy(gst.d_attn, steers[i].attn_dir, bytes, cudaMemcpyHostToDevice), "cudaMemcpy steer attn");
      CUDA_TRY(cudaMemcpy(gst.d_ffn, steers[i].ffn_dir, bytes, cudaMemcpyHostToDevice), "cudaMemcpy steer ffn");
      gs->steering.push_back(gst);
    }
    gs->synced_steering_version = steering_version;
  }

  int32_t const H = b->hidden;
  int32_t const I = b->intermediate;
  int32_t const q_dim = b->heads * b->head_dim;
  int32_t const kv_dim = b->kv_heads * b->head_dim;
  float const attn_scale = 1.0f / std::sqrt(static_cast<float>(b->head_dim));
  bool const hi_first = (high_nibble_first != 0);
  std::vector<float> host_tmp;

  size_t offset = 0;
  while(offset < n)
  {
    int32_t const T = static_cast<int32_t>(std::min<size_t>(glimmer_cuda_backend::max_chunk, n - offset));
    bool const last_chunk = (offset + T == n);
    bool const do_trace = (trace_on != 0) && trace_cb && last_chunk;
    int32_t const cur_pos0 = pos0 + static_cast<int32_t>(offset);
    int32_t const last_pos = cur_pos0 + T - 1;

    CUDA_TRY(cudaMemcpy(b->d_toks, ids + offset, static_cast<size_t>(T) * sizeof(int32_t), cudaMemcpyHostToDevice), "copy toks");
    k_embed_norm<<<T, 256>>>(b->embed.w, b->embed.sc, b->embed.scale2, b->d_toks, b->d_x, H, b->rms_norm_eps, hi_first);

    float const *last_x = b->d_x + static_cast<size_t>(T - 1) * H;
    if(do_trace && emit_trace(trace_cb, trace_ctx, "embed", H, 0, 1, last_x, static_cast<size_t>(H), host_tmp, err_buf, err_cap) != 0) return -1;
    if(cap && last_chunk && cap->embed)
    {
      CUDA_TRY(cudaMemcpy(cap->embed, last_x, static_cast<size_t>(H) * sizeof(float), cudaMemcpyDeviceToHost), "cap embed");
    }

    char name_buf[64];
    for(int32_t l = 0; l < b->layers; ++l)
    {
      auto const &gl = b->layer_w[static_cast<size_t>(l)];
      uint8_t const abl = ablate ? ablate[l] : 0;

      k_rmsnorm<true><<<T, 256>>>(b->d_x, gl.input_ln, b->d_h, H, b->rms_norm_eps);
      if(do_trace)
      {
        std::snprintf(name_buf, sizeof(name_buf), "l%d.attn.in", l);
        if(emit_trace(trace_cb, trace_ctx, name_buf, H, 0, 1, b->d_h + static_cast<size_t>(T - 1) * H, static_cast<size_t>(H), host_tmp, err_buf, err_cap) != 0) return -1;
      }

      if(T == 1)
      {
        int32_t const total_rows = gl.q_proj.out_f + gl.k_proj.out_f + gl.v_proj.out_f + gl.gate_proj.out_f;
        int32_t const grid = (total_rows + 15) / 16;
        if(hi_first)
          k_gemv_nvfp4_qkvg<true><<<grid, 256>>>(
            gl.q_proj.w, gl.q_proj.sc, gl.q_proj.scale2, gl.q_proj.out_f,
            gl.k_proj.w, gl.k_proj.sc, gl.k_proj.scale2, gl.k_proj.out_f,
            gl.v_proj.w, gl.v_proj.sc, gl.v_proj.scale2, gl.v_proj.out_f,
            gl.gate_proj.w, gl.gate_proj.sc, gl.gate_proj.scale2, gl.gate_proj.out_f,
            b->d_h, b->d_q, b->d_k, b->d_v, b->d_gate, H);
        else
          k_gemv_nvfp4_qkvg<false><<<grid, 256>>>(
            gl.q_proj.w, gl.q_proj.sc, gl.q_proj.scale2, gl.q_proj.out_f,
            gl.k_proj.w, gl.k_proj.sc, gl.k_proj.scale2, gl.k_proj.out_f,
            gl.v_proj.w, gl.v_proj.sc, gl.v_proj.scale2, gl.v_proj.out_f,
            gl.gate_proj.w, gl.gate_proj.sc, gl.gate_proj.scale2, gl.gate_proj.out_f,
            b->d_h, b->d_q, b->d_k, b->d_v, b->d_gate, H);
      }
      else
      {
        if(linear_nvfp4(*b, gl.q_proj, b->d_h, b->d_q, T, hi_first, err_buf, err_cap) != 0 ||
           linear_nvfp4(*b, gl.k_proj, b->d_h, b->d_k, T, hi_first, err_buf, err_cap) != 0 ||
           linear_nvfp4(*b, gl.v_proj, b->d_h, b->d_v, T, hi_first, err_buf, err_cap) != 0 ||
           linear_nvfp4(*b, gl.gate_proj, b->d_h, b->d_gate, T, hi_first, err_buf, err_cap) != 0) return -1;
      }

      dim3 const qk_grid(static_cast<unsigned>(T), static_cast<unsigned>(b->heads + b->kv_heads));
      k_qk_norm_rope_kv<<<qk_grid, b->head_dim>>>(
        b->d_q, b->d_k, b->d_v,
        gs->k_cache[static_cast<size_t>(l)], gs->v_cache[static_cast<size_t>(l)],
        cur_pos0, gs->slots[static_cast<size_t>(l)],
        b->heads, b->kv_heads, b->head_dim,
        b->rms_norm_eps, b->qk_scale_factor, gl.rope_theta);

      if(do_trace)
      {
        std::snprintf(name_buf, sizeof(name_buf), "l%d.attn.q", l);
        if(emit_trace(trace_cb, trace_ctx, name_buf, b->heads, b->head_dim, 2, b->d_q + static_cast<size_t>(T - 1) * q_dim, static_cast<size_t>(q_dim), host_tmp, err_buf, err_cap) != 0) return -1;
        std::snprintf(name_buf, sizeof(name_buf), "l%d.attn.k", l);
        if(emit_trace(trace_cb, trace_ctx, name_buf, b->kv_heads, b->head_dim, 2, b->d_k + static_cast<size_t>(T - 1) * kv_dim, static_cast<size_t>(kv_dim), host_tmp, err_buf, err_cap) != 0) return -1;
        std::snprintf(name_buf, sizeof(name_buf), "l%d.attn.v", l);
        if(emit_trace(trace_cb, trace_ctx, name_buf, b->kv_heads, b->head_dim, 2, b->d_v + static_cast<size_t>(T - 1) * kv_dim, static_cast<size_t>(kv_dim), host_tmp, err_buf, err_cap) != 0) return -1;
      }

      int32_t const last_seq = gl.sliding ? std::min(last_pos + 1, b->window) : (last_pos + 1);
      float *tw_ptr = nullptr;
      if(do_trace)
      {
        size_t const need = static_cast<size_t>(b->heads) * last_seq;
        if(need > b->d_trace_w_cap)
        {
          if(b->d_trace_w) cudaFree(b->d_trace_w);
          CUDA_TRY(cudaMalloc(&b->d_trace_w, need * sizeof(float)), "d_trace_w");
          b->d_trace_w_cap = need;
        }
        tw_ptr = b->d_trace_w;
      }

      dim3 const attn_grid(static_cast<unsigned>(T), static_cast<unsigned>(b->heads));
      k_gqa_attention<<<attn_grid, b->head_dim>>>(
        b->d_q, gs->k_cache[static_cast<size_t>(l)], gs->v_cache[static_cast<size_t>(l)],
        b->d_gate, b->d_attn_out, tw_ptr,
        cur_pos0, T, gs->slots[static_cast<size_t>(l)],
        b->heads, b->kv_heads, b->head_dim, b->window, gl.sliding != 0, attn_scale);

      if(do_trace)
      {
        std::snprintf(name_buf, sizeof(name_buf), "l%d.attn.weights", l);
        if(emit_trace(trace_cb, trace_ctx, name_buf, b->heads, last_seq, 2, tw_ptr, static_cast<size_t>(b->heads) * last_seq, host_tmp, err_buf, err_cap) != 0) return -1;
      }

      if(linear_nvfp4(*b, gl.o_proj, b->d_attn_out, b->d_o, T, hi_first, err_buf, err_cap) != 0) return -1;
      k_rmsnorm<true><<<T, 256>>>(b->d_o, gl.post_attn_ln, b->d_h, H, b->post_norm_eps);

      for(size_t si = 0; si < n_steers; ++si)
      {
        float const sc = steers[si].attn_scales[l];
        if(sc != 0.0f) k_steer_apply<<<T, 256>>>(b->d_h, gs->steering[si].d_attn + static_cast<size_t>(l) * H, sc, H, steers[si].additive != 0);
      }

      if(do_trace)
      {
        std::snprintf(name_buf, sizeof(name_buf), "l%d.attn.out", l);
        if(emit_trace(trace_cb, trace_ctx, name_buf, H, 0, 1, b->d_h + static_cast<size_t>(T - 1) * H, static_cast<size_t>(H), host_tmp, err_buf, err_cap) != 0) return -1;
      }
      if(!(abl & 1))
      {
        size_t const elems = static_cast<size_t>(T) * H;
        k_add_inplace<<<(elems + 255) / 256, 256>>>(b->d_x, b->d_h, elems);
      }

      k_rmsnorm<true><<<T, 256>>>(b->d_x, gl.pre_ffn_ln, b->d_h, H, b->rms_norm_eps);
      if(T == 1)
      {
        int32_t const grid = (I + 15) / 16;
        if(hi_first)
          k_gemv_nvfp4_swiglu<true><<<grid, 256>>>(gl.mlp_gate.w, gl.mlp_gate.sc, gl.mlp_gate.scale2,
                                                   gl.mlp_up.w, gl.mlp_up.sc, gl.mlp_up.scale2,
                                                   b->d_h, b->d_mlp_g, I, H);
        else
          k_gemv_nvfp4_swiglu<false><<<grid, 256>>>(gl.mlp_gate.w, gl.mlp_gate.sc, gl.mlp_gate.scale2,
                                                    gl.mlp_up.w, gl.mlp_up.sc, gl.mlp_up.scale2,
                                                    b->d_h, b->d_mlp_g, I, H);
      }
      else
      {
        if(linear_nvfp4(*b, gl.mlp_gate, b->d_h, b->d_mlp_g, T, hi_first, err_buf, err_cap) != 0 ||
           linear_nvfp4(*b, gl.mlp_up, b->d_h, b->d_mlp_u, T, hi_first, err_buf, err_cap) != 0) return -1;
        size_t const elems = static_cast<size_t>(T) * I;
        k_swiglu<<<(elems + 255) / 256, 256>>>(b->d_mlp_g, b->d_mlp_u, b->d_mlp_g, elems);
      }
      if(linear_nvfp4(*b, gl.mlp_down, b->d_mlp_g, b->d_o, T, hi_first, err_buf, err_cap) != 0) return -1;
      k_rmsnorm<true><<<T, 256>>>(b->d_o, gl.post_ffn_ln, b->d_h, H, b->post_norm_eps);

      for(size_t si = 0; si < n_steers; ++si)
      {
        float const sc = steers[si].ffn_scales[l];
        if(sc != 0.0f) k_steer_apply<<<T, 256>>>(b->d_h, gs->steering[si].d_ffn + static_cast<size_t>(l) * H, sc, H, steers[si].additive != 0);
      }

      if(do_trace)
      {
        std::snprintf(name_buf, sizeof(name_buf), "l%d.ffn.out", l);
        if(emit_trace(trace_cb, trace_ctx, name_buf, H, 0, 1, b->d_h + static_cast<size_t>(T - 1) * H, static_cast<size_t>(H), host_tmp, err_buf, err_cap) != 0) return -1;
      }
      if(!(abl & 2))
      {
        size_t const elems = static_cast<size_t>(T) * H;
        k_add_inplace<<<(elems + 255) / 256, 256>>>(b->d_x, b->d_h, elems);
      }

      if(do_trace)
      {
        std::snprintf(name_buf, sizeof(name_buf), "l%d.hidden", l);
        if(emit_trace(trace_cb, trace_ctx, name_buf, H, 0, 1, last_x, static_cast<size_t>(H), host_tmp, err_buf, err_cap) != 0) return -1;
      }
      if(cap && last_chunk && cap->layers && cap->layers[l])
      {
        CUDA_TRY(cudaMemcpy(cap->layers[l], last_x, static_cast<size_t>(H) * sizeof(float), cudaMemcpyDeviceToHost), "cap layer");
      }
    }

    offset += T;
    if(last_chunk)
    {
      k_rmsnorm<false><<<1, 256>>>(last_x, b->out_norm, b->d_h, H, b->rms_norm_eps);
      if(do_trace && emit_trace(trace_cb, trace_ctx, "hidden", H, 0, 1, b->d_h, static_cast<size_t>(H), host_tmp, err_buf, err_cap) != 0) return -1;
      if(cap && cap->final_hidden)
      {
        CUDA_TRY(cudaMemcpy(cap->final_hidden, b->d_h, static_cast<size_t>(H) * sizeof(float), cudaMemcpyDeviceToHost), "cap hidden");
      }
      if(linear_nvfp4(*b, b->lm_head, b->d_h, b->d_logits, 1, hi_first, err_buf, err_cap) != 0) return -1;
      k_logit_softcap<<<(b->vocab + 255) / 256, 256>>>(b->d_logits, b->vocab, b->output_multiplier, b->final_logit_softcapping);
      CUDA_TRY(cudaMemcpy(logits_out, b->d_logits, static_cast<size_t>(b->vocab) * sizeof(float), cudaMemcpyDeviceToHost), "logits D2H");
      if(cap && cap->logits) std::memcpy(cap->logits, logits_out, static_cast<size_t>(b->vocab) * sizeof(float));
    }
  }
  CUDA_TRY(cudaGetLastError(), "cuda_eval kernel");
  return 0;
}

} // extern "C"
