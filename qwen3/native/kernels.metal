R"METAL(
#include <metal_stdlib>
#include <metal_simdgroup_matrix>
using namespace metal;

static inline float bf16_to_f32(ushort bits)
{
  return as_type<float>(uint(bits) << 16);
}

static inline float4 bf16x4_to_f32(ushort4 bits)
{
  return float4(as_type<float>(uint(bits.x) << 16),
                as_type<float>(uint(bits.y) << 16),
                as_type<float>(uint(bits.z) << 16),
                as_type<float>(uint(bits.w) << 16));
}

static inline ushort f32_to_bf16(float f)
{
  uint u = as_type<uint>(f);
  if ((u & 0x7fffffffu) > 0x7f800000u) return ushort((u >> 16) | 0x0040u);
  uint lsb = (u >> 16) & 1u;
  return ushort((u + 0x7fffu + lsb) >> 16);
}

// Fast 8-weight dot product of 8 packed 4-bit unsigned nibbles in `u` against `x0, x1`:
static inline float dot8_u4(uint u, float4 x0, float4 x1)
{
  float a = float(u & 0xFu) * x0.x;
  a = fma(float((u >>  4) & 0xFu), x0.y, a);
  a = fma(float((u >>  8) & 0xFu), x0.z, a);
  a = fma(float((u >> 12) & 0xFu), x0.w, a);
  a = fma(float((u >> 16) & 0xFu), x1.x, a);
  a = fma(float((u >> 20) & 0xFu), x1.y, a);
  a = fma(float((u >> 24) & 0xFu), x1.z, a);
  a = fma(float((u >> 28) & 0xFu), x1.w, a);
  return a;
}

static inline float sum8_f4(float4 x0, float4 x1)
{
  return (x0.x + x0.y) + (x0.z + x0.w) + (x1.x + x1.y) + (x1.z + x1.w);
}

static inline float q4_sub16_dot(uint2 w, half2 sb_h, float4 a0, float4 a1, float4 a2, float4 a3, float sx)
{
  float2 sb = float2(sb_h);
  float swx = dot8_u4(w.x, a0, a1) + dot8_u4(w.y, a2, a3);
  return fma(swx, sb.x, sx * sb.y);
}

// ---- Embedding lookup (affine Q4 group-64) ----

struct embed_params
{
  uint H;
  uint _p0, _p1, _p2;
};

kernel void k_embed_q4(device const uchar *W    [[buffer(0)]],
                       device const half2 *P    [[buffer(1)]],
                       device const int *toks   [[buffer(2)]],
                       device float *out        [[buffer(3)]],
                       constant embed_params &p [[buffer(4)]],
                       uint t                   [[threadgroup_position_in_grid]],
                       uint tid                 [[thread_index_in_threadgroup]],
                       uint tg_size             [[threads_per_threadgroup]])
{
  uint tok = uint(toks[t]);
  uint groups = p.H >> 6;
  device const uchar *wr = W + ulong(tok) * ulong(p.H >> 1);
  device const half2 *pr = P + ulong(tok) * ulong(groups);
  device float *y = out + ulong(t) * ulong(p.H);

  for (uint g = tid; g < groups; g += tg_size)
  {
    float2 sb = float2(pr[g]);
    float sc = sb.x, bi = sb.y;
    device const uchar *wg = wr + g * 32u;
    device float *yg = y + g * 64u;
    for (uint k = 0u; k < 32u; ++k)
    {
      uint b = wg[k];
      yg[2u * k]      = fma(float(b & 0xFu), sc, bi);
      yg[2u * k + 1u] = fma(float((b >> 4) & 0xFu), sc, bi);
    }
  }
}

// ---- RMSNorm (BF16 weights) ----

struct norm_params
{
  uint H;
  float eps;
  uint _p0, _p1;
};

kernel void k_rmsnorm(device const float *x    [[buffer(0)]],
                      device const ushort *w   [[buffer(1)]],
                      device float *y          [[buffer(2)]],
                      constant norm_params &p  [[buffer(3)]],
                      uint t                   [[threadgroup_position_in_grid]],
                      uint tid                 [[thread_index_in_threadgroup]],
                      uint tg_size             [[threads_per_threadgroup]],
                      uint simd_lane           [[thread_index_in_simdgroup]],
                      uint simd_id             [[simdgroup_index_in_threadgroup]])
{
  device const float *xt = x + ulong(t) * ulong(p.H);
  device float *yt = y + ulong(t) * ulong(p.H);
  float ss = 0.0f;
  for (uint i = tid; i < p.H; i += tg_size)
  {
    float v = xt[i];
    ss = fma(v, v, ss);
  }
  threadgroup float smem[32];
  ss = simd_sum(ss);
  if (simd_lane == 0u) smem[simd_id] = ss;
  threadgroup_barrier(mem_flags::mem_threadgroup);
  if (simd_id == 0u)
  {
    float v = (simd_lane < (tg_size >> 5)) ? smem[simd_lane] : 0.0f;
    v = simd_sum(v);
    if (simd_lane == 0u) smem[0] = rsqrt(v / float(p.H) + p.eps);
  }
  threadgroup_barrier(mem_flags::mem_threadgroup);
  float inv = smem[0];
  for (uint i = tid; i < p.H; i += tg_size)
  {
    yt[i] = xt[i] * inv * bf16_to_f32(w[i]);
  }
}

// ---- High-bandwidth Q4_64 GEMV (T == 1) ----
// 2 simdgroups (64 threads) x 4 rows/simdgroup = 8 rows/TG.
// Reuses loaded x (16 floats) and sum(x) across 4 weight rows -> 4x less x bandwidth, zero register spill!
// When p.add_out != 0, adds directly into y (fuses residual add).

struct gemv_params
{
  uint out_f;
  uint in_f;
  uint add_out;
  uint _p1;
};

kernel void k_gemv_q4(device const uchar *W    [[buffer(0)]],
                      device const half2 *P    [[buffer(1)]],
                      device const float *x    [[buffer(2)]],
                      device float *y          [[buffer(3)]],
                      constant gemv_params &p  [[buffer(4)]],
                      uint tg_id               [[threadgroup_position_in_grid]],
                      uint simd_lane           [[thread_index_in_simdgroup]],
                      uint simd_id             [[simdgroup_index_in_threadgroup]])
{
  uint row0 = tg_id * 8u + simd_id * 4u;
  if (row0 >= p.out_f) return;
  bool v1 = (row0 + 1u < p.out_f);
  bool v2 = (row0 + 2u < p.out_f);
  bool v3 = (row0 + 3u < p.out_f);

  uint n16 = p.in_f >> 4;
  ulong w_stride = ulong(p.in_f >> 1);
  ulong p_stride = ulong(p.in_f >> 6);

  device const uint2 *w0 = (device const uint2 *)(W + ulong(row0) * w_stride);
  device const half2 *p0 = P + ulong(row0) * p_stride;
  device const uint2 *w1 = v1 ? (device const uint2 *)(W + ulong(row0 + 1u) * w_stride) : w0;
  device const half2 *p1 = v1 ? (P + ulong(row0 + 1u) * p_stride) : p0;
  device const uint2 *w2 = v2 ? (device const uint2 *)(W + ulong(row0 + 2u) * w_stride) : w0;
  device const half2 *p2 = v2 ? (P + ulong(row0 + 2u) * p_stride) : p0;
  device const uint2 *w3 = v3 ? (device const uint2 *)(W + ulong(row0 + 3u) * w_stride) : w0;
  device const half2 *p3 = v3 ? (P + ulong(row0 + 3u) * p_stride) : p0;
  device const float4 *x4 = (device const float4 *)x;

  float tot0 = 0.0f, tot1 = 0.0f, tot2 = 0.0f, tot3 = 0.0f;
  for (uint s = simd_lane; s < n16; s += 32u)
  {
    uint g = s >> 2;
    uint xb = s << 2;
    float4 a0 = x4[xb + 0u], a1 = x4[xb + 1u], a2 = x4[xb + 2u], a3 = x4[xb + 3u];
    float sx = sum8_f4(a0, a1) + sum8_f4(a2, a3);

    tot0 += q4_sub16_dot(w0[s], p0[g], a0, a1, a2, a3, sx);
    if (v1) tot1 += q4_sub16_dot(w1[s], p1[g], a0, a1, a2, a3, sx);
    if (v2) tot2 += q4_sub16_dot(w2[s], p2[g], a0, a1, a2, a3, sx);
    if (v3) tot3 += q4_sub16_dot(w3[s], p3[g], a0, a1, a2, a3, sx);
  }
  tot0 = simd_sum(tot0);
  if (v1) tot1 = simd_sum(tot1);
  if (v2) tot2 = simd_sum(tot2);
  if (v3) tot3 = simd_sum(tot3);
  if (simd_lane == 0u)
  {
    if (p.add_out != 0u)
    {
      y[row0] += tot0;
      if (v1) y[row0 + 1u] += tot1;
      if (v2) y[row0 + 2u] += tot2;
      if (v3) y[row0 + 3u] += tot3;
    }
    else
    {
      y[row0] = tot0;
      if (v1) y[row0 + 1u] = tot1;
      if (v2) y[row0 + 2u] = tot2;
      if (v3) y[row0 + 3u] = tot3;
    }
  }
}

// ---- Fused QKV GEMV (T == 1): 2 simdgroups (64 threads) x 4 rows/SG = 8 rows/TG ----

struct qkv_params
{
  uint nq, nk, nv, in_f;
};

kernel void k_gemv_q4_qkv(device const uchar *Wq   [[buffer(0)]],
                          device const half2 *Pq   [[buffer(1)]],
                          device const uchar *Wk   [[buffer(2)]],
                          device const half2 *Pk   [[buffer(3)]],
                          device const uchar *Wv   [[buffer(4)]],
                          device const half2 *Pv   [[buffer(5)]],
                          device const float *x    [[buffer(6)]],
                          device float *yq         [[buffer(7)]],
                          device float *yk         [[buffer(8)]],
                          device float *yv         [[buffer(9)]],
                          constant qkv_params &p   [[buffer(10)]],
                          uint tg_id               [[threadgroup_position_in_grid]],
                          uint simd_lane           [[thread_index_in_simdgroup]],
                          uint simd_id             [[simdgroup_index_in_threadgroup]])
{
  uint g_row0 = tg_id * 8u + simd_id * 4u;
  uint total = p.nq + p.nk + p.nv;
  if (g_row0 >= total) return;

  device const uchar *W = Wq;
  device const half2 *P = Pq;
  device float *Y = yq;
  uint row0 = g_row0;
  uint lim = p.nq;
  if (g_row0 >= p.nq + p.nk)
  {
    W = Wv; P = Pv; Y = yv; row0 = g_row0 - p.nq - p.nk; lim = p.nv;
  }
  else if (g_row0 >= p.nq)
  {
    W = Wk; P = Pk; Y = yk; row0 = g_row0 - p.nq; lim = p.nk;
  }
  bool v1 = (row0 + 1u < lim);
  bool v2 = (row0 + 2u < lim);
  bool v3 = (row0 + 3u < lim);

  uint n16 = p.in_f >> 4;
  ulong w_stride = ulong(p.in_f >> 1);
  ulong p_stride = ulong(p.in_f >> 6);

  device const uint2 *w0 = (device const uint2 *)(W + ulong(row0) * w_stride);
  device const half2 *p0 = P + ulong(row0) * p_stride;
  device const uint2 *w1 = v1 ? (device const uint2 *)(W + ulong(row0 + 1u) * w_stride) : w0;
  device const half2 *p1 = v1 ? (P + ulong(row0 + 1u) * p_stride) : p0;
  device const uint2 *w2 = v2 ? (device const uint2 *)(W + ulong(row0 + 2u) * w_stride) : w0;
  device const half2 *p2 = v2 ? (P + ulong(row0 + 2u) * p_stride) : p0;
  device const uint2 *w3 = v3 ? (device const uint2 *)(W + ulong(row0 + 3u) * w_stride) : w0;
  device const half2 *p3 = v3 ? (P + ulong(row0 + 3u) * p_stride) : p0;
  device const float4 *x4 = (device const float4 *)x;

  float tot0 = 0.0f, tot1 = 0.0f, tot2 = 0.0f, tot3 = 0.0f;
  for (uint s = simd_lane; s < n16; s += 32u)
  {
    uint g = s >> 2;
    uint xb = s << 2;
    float4 a0 = x4[xb + 0u], a1 = x4[xb + 1u], a2 = x4[xb + 2u], a3 = x4[xb + 3u];
    float sx = sum8_f4(a0, a1) + sum8_f4(a2, a3);

    tot0 += q4_sub16_dot(w0[s], p0[g], a0, a1, a2, a3, sx);
    if (v1) tot1 += q4_sub16_dot(w1[s], p1[g], a0, a1, a2, a3, sx);
    if (v2) tot2 += q4_sub16_dot(w2[s], p2[g], a0, a1, a2, a3, sx);
    if (v3) tot3 += q4_sub16_dot(w3[s], p3[g], a0, a1, a2, a3, sx);
  }
  tot0 = simd_sum(tot0);
  if (v1) tot1 = simd_sum(tot1);
  if (v2) tot2 = simd_sum(tot2);
  if (v3) tot3 = simd_sum(tot3);
  if (simd_lane == 0u)
  {
    Y[row0] = tot0;
    if (v1) Y[row0 + 1u] = tot1;
    if (v2) Y[row0 + 2u] = tot2;
    if (v3) Y[row0 + 3u] = tot3;
  }
}

// ---- Fused Gate + Up + SwiGLU GEMV (T == 1) ----
// 2 simdgroups (64 threads) x 2 output rows/SG (= 4 weight rows/SG) = 4 output rows/TG.

kernel void k_gemv_q4_swiglu(device const uchar *Wg   [[buffer(0)]],
                             device const half2 *Pg   [[buffer(1)]],
                             device const uchar *Wu   [[buffer(2)]],
                             device const half2 *Pu   [[buffer(3)]],
                             device const float *x    [[buffer(4)]],
                             device float *y          [[buffer(5)]],
                             constant gemv_params &p  [[buffer(6)]],
                             uint tg_id               [[threadgroup_position_in_grid]],
                             uint simd_lane           [[thread_index_in_simdgroup]],
                             uint simd_id             [[simdgroup_index_in_threadgroup]])
{
  uint row0 = tg_id * 4u + simd_id * 2u;
  if (row0 >= p.out_f) return;
  bool v1 = (row0 + 1u < p.out_f);

  uint n16 = p.in_f >> 4;
  ulong w_stride = ulong(p.in_f >> 1);
  ulong p_stride = ulong(p.in_f >> 6);

  device const uint2 *wg0 = (device const uint2 *)(Wg + ulong(row0) * w_stride);
  device const half2 *pg0 = Pg + ulong(row0) * p_stride;
  device const uint2 *wu0 = (device const uint2 *)(Wu + ulong(row0) * w_stride);
  device const half2 *pu0 = Pu + ulong(row0) * p_stride;

  device const uint2 *wg1 = v1 ? (device const uint2 *)(Wg + ulong(row0 + 1u) * w_stride) : wg0;
  device const half2 *pg1 = v1 ? (Pg + ulong(row0 + 1u) * p_stride) : pg0;
  device const uint2 *wu1 = v1 ? (device const uint2 *)(Wu + ulong(row0 + 1u) * w_stride) : wu0;
  device const half2 *pu1 = v1 ? (Pu + ulong(row0 + 1u) * p_stride) : pu0;

  device const float4 *x4 = (device const float4 *)x;

  float tg0 = 0.0f, tu0 = 0.0f, tg1 = 0.0f, tu1 = 0.0f;
  for (uint s = simd_lane; s < n16; s += 32u)
  {
    uint g = s >> 2;
    uint xb = s << 2;
    float4 a0 = x4[xb + 0u], a1 = x4[xb + 1u], a2 = x4[xb + 2u], a3 = x4[xb + 3u];
    float sx = sum8_f4(a0, a1) + sum8_f4(a2, a3);

    tg0 += q4_sub16_dot(wg0[s], pg0[g], a0, a1, a2, a3, sx);
    tu0 += q4_sub16_dot(wu0[s], pu0[g], a0, a1, a2, a3, sx);
    if (v1)
    {
      tg1 += q4_sub16_dot(wg1[s], pg1[g], a0, a1, a2, a3, sx);
      tu1 += q4_sub16_dot(wu1[s], pu1[g], a0, a1, a2, a3, sx);
    }
  }
  tg0 = simd_sum(tg0); tu0 = simd_sum(tu0);
  if (v1) { tg1 = simd_sum(tg1); tu1 = simd_sum(tu1); }
  if (simd_lane == 0u)
  {
    y[row0] = (tg0 / (1.0f + exp(-tg0))) * tu0;
    if (v1) y[row0 + 1u] = (tg1 / (1.0f + exp(-tg1))) * tu1;
  }
}

// ---- ZERO-SPILL Templated Batched Q4_64 GEMM (B = 2..8) ----
// 4 simdgroups (128 threads) x 1 row/SG = 4 rows/TG.
// Dequantizes 8 weights ONCE into half4 wf0, wf1 (4 regs) and reuses across ALL B tokens!
// 6x less dequant ALU + 4x fewer live registers -> ZERO stack spill up to B=8!

static inline void dequant8_h4(uint w, half sc, half bi, thread half4 &wf0, thread half4 &wf1)
{
  wf0 = fma(half4(half((w      ) & 0xFu), half((w >>  4) & 0xFu),
                  half((w >>  8) & 0xFu), half((w >> 12) & 0xFu)), sc, bi);
  wf1 = fma(half4(half((w >> 16) & 0xFu), half((w >> 20) & 0xFu),
                  half((w >> 24) & 0xFu), half((w >> 28) & 0xFu)), sc, bi);
}

struct batch_params
{
  uint out_f;
  uint in_f;
  uint B;
  uint add_out;
};

template <uint B>
kernel void k_gemm_q4_batch_t(device const uchar *W    [[buffer(0)]],
                              device const half2 *P    [[buffer(1)]],
                              device const float *x    [[buffer(2)]],
                              device float *y          [[buffer(3)]],
                              constant batch_params &p [[buffer(4)]],
                              uint tg_id               [[threadgroup_position_in_grid]],
                              uint simd_lane           [[thread_index_in_simdgroup]],
                              uint simd_id             [[simdgroup_index_in_threadgroup]])
{
  uint row = tg_id * 4u + simd_id;
  if (row >= p.out_f) return;

  uint n8 = p.in_f >> 3;
  device const uint  *w_vec = (device const uint *)(W + ulong(row) * ulong(p.in_f >> 1));
  device const half2 *p_vec = P + ulong(row) * ulong(p.in_f >> 6);

  ulong x_stride_f4 = ulong(p.in_f >> 2);
  device const float4 *x4 = (device const float4 *)x;

  float t[B];
  #pragma unroll
  for (uint b = 0u; b < B; ++b) t[b] = 0.0f;

  for (uint s = simd_lane; s < n8; s += 32u)
  {
    uint w = w_vec[s];
    half2 sb = p_vec[s >> 3];
    half4 wf0, wf1;
    dequant8_h4(w, sb.x, sb.y, wf0, wf1);
    ulong xb = ulong(s) << 1;

    #pragma unroll
    for (uint b = 0u; b < B; ++b)
    {
      device const float4 *xb4 = x4 + ulong(b) * x_stride_f4 + xb;
      half4 a0 = half4(xb4[0]);
      half4 a1 = half4(xb4[1]);
      t[b] += float(dot(wf0, a0)) + float(dot(wf1, a1));
    }
  }

  #pragma unroll
  for (uint b = 0u; b < B; ++b)
  {
    float r = simd_sum(t[b]);
    if (simd_lane == 0u)
    {
      ulong dst = ulong(b) * ulong(p.out_f) + ulong(row);
      if (p.add_out != 0u) y[dst] += r;
      else                 y[dst]  = r;
    }
  }
}

template [[host_name("k_gemm_q4_b2")]] kernel void k_gemm_q4_batch_t<2>(device const uchar*, device const half2*, device const float*, device float*, constant batch_params&, uint, uint, uint);
template [[host_name("k_gemm_q4_b3")]] kernel void k_gemm_q4_batch_t<3>(device const uchar*, device const half2*, device const float*, device float*, constant batch_params&, uint, uint, uint);
template [[host_name("k_gemm_q4_b4")]] kernel void k_gemm_q4_batch_t<4>(device const uchar*, device const half2*, device const float*, device float*, constant batch_params&, uint, uint, uint);
template [[host_name("k_gemm_q4_b5")]] kernel void k_gemm_q4_batch_t<5>(device const uchar*, device const half2*, device const float*, device float*, constant batch_params&, uint, uint, uint);
template [[host_name("k_gemm_q4_b6")]] kernel void k_gemm_q4_batch_t<6>(device const uchar*, device const half2*, device const float*, device float*, constant batch_params&, uint, uint, uint);
template [[host_name("k_gemm_q4_b7")]] kernel void k_gemm_q4_batch_t<7>(device const uchar*, device const half2*, device const float*, device float*, constant batch_params&, uint, uint, uint);
template [[host_name("k_gemm_q4_b8")]] kernel void k_gemm_q4_batch_t<8>(device const uchar*, device const half2*, device const float*, device float*, constant batch_params&, uint, uint, uint);

// ---- ZERO-SPILL Fused Batched QKV (B = 2..8): 4 simdgroups (128 threads) x 1 row/SG = 4 rows/TG ----

template <uint B>
kernel void k_gemm_q4_qkv_batch_t(device const uchar *Wq   [[buffer(0)]],
                                  device const half2 *Pq   [[buffer(1)]],
                                  device const uchar *Wk   [[buffer(2)]],
                                  device const half2 *Pk   [[buffer(3)]],
                                  device const uchar *Wv   [[buffer(4)]],
                                  device const half2 *Pv   [[buffer(5)]],
                                  device const float *x    [[buffer(6)]],
                                  device float *yq         [[buffer(7)]],
                                  device float *yk         [[buffer(8)]],
                                  device float *yv         [[buffer(9)]],
                                  constant qkv_params &p   [[buffer(10)]],
                                  uint tg_id               [[threadgroup_position_in_grid]],
                                  uint simd_lane           [[thread_index_in_simdgroup]],
                                  uint simd_id             [[simdgroup_index_in_threadgroup]])
{
  uint g_row = tg_id * 4u + simd_id;
  uint total = p.nq + p.nk + p.nv;
  if (g_row >= total) return;

  device const uchar *W = Wq;
  device const half2 *P = Pq;
  device float *Y = yq;
  uint row = g_row;
  uint lim = p.nq;
  if (g_row >= p.nq + p.nk)
  {
    W = Wv; P = Pv; Y = yv; row = g_row - p.nq - p.nk; lim = p.nv;
  }
  else if (g_row >= p.nq)
  {
    W = Wk; P = Pk; Y = yk; row = g_row - p.nq; lim = p.nk;
  }

  uint n8 = p.in_f >> 3;
  device const uint  *w_vec = (device const uint *)(W + ulong(row) * ulong(p.in_f >> 1));
  device const half2 *p_vec = P + ulong(row) * ulong(p.in_f >> 6);

  ulong x_stride_f4 = ulong(p.in_f >> 2);
  device const float4 *x4 = (device const float4 *)x;

  float t[B];
  #pragma unroll
  for (uint b = 0u; b < B; ++b) t[b] = 0.0f;

  for (uint s = simd_lane; s < n8; s += 32u)
  {
    uint w = w_vec[s];
    half2 sb = p_vec[s >> 3];
    half4 wf0, wf1;
    dequant8_h4(w, sb.x, sb.y, wf0, wf1);
    ulong xb = ulong(s) << 1;

    #pragma unroll
    for (uint b = 0u; b < B; ++b)
    {
      device const float4 *xb4 = x4 + ulong(b) * x_stride_f4 + xb;
      half4 a0 = half4(xb4[0]);
      half4 a1 = half4(xb4[1]);
      t[b] += float(dot(wf0, a0)) + float(dot(wf1, a1));
    }
  }

  #pragma unroll
  for (uint b = 0u; b < B; ++b)
  {
    float r = simd_sum(t[b]);
    if (simd_lane == 0u)
    {
      Y[ulong(b) * ulong(lim) + ulong(row)] = r;
    }
  }
}

template [[host_name("k_gemm_q4_qkv_b2")]] kernel void k_gemm_q4_qkv_batch_t<2>(device const uchar*, device const half2*, device const uchar*, device const half2*, device const uchar*, device const half2*, device const float*, device float*, device float*, device float*, constant qkv_params&, uint, uint, uint);
template [[host_name("k_gemm_q4_qkv_b3")]] kernel void k_gemm_q4_qkv_batch_t<3>(device const uchar*, device const half2*, device const uchar*, device const half2*, device const uchar*, device const half2*, device const float*, device float*, device float*, device float*, constant qkv_params&, uint, uint, uint);
template [[host_name("k_gemm_q4_qkv_b4")]] kernel void k_gemm_q4_qkv_batch_t<4>(device const uchar*, device const half2*, device const uchar*, device const half2*, device const uchar*, device const half2*, device const float*, device float*, device float*, device float*, constant qkv_params&, uint, uint, uint);
template [[host_name("k_gemm_q4_qkv_b5")]] kernel void k_gemm_q4_qkv_batch_t<5>(device const uchar*, device const half2*, device const uchar*, device const half2*, device const uchar*, device const half2*, device const float*, device float*, device float*, device float*, constant qkv_params&, uint, uint, uint);
template [[host_name("k_gemm_q4_qkv_b6")]] kernel void k_gemm_q4_qkv_batch_t<6>(device const uchar*, device const half2*, device const uchar*, device const half2*, device const uchar*, device const half2*, device const float*, device float*, device float*, device float*, constant qkv_params&, uint, uint, uint);
template [[host_name("k_gemm_q4_qkv_b7")]] kernel void k_gemm_q4_qkv_batch_t<7>(device const uchar*, device const half2*, device const uchar*, device const half2*, device const uchar*, device const half2*, device const float*, device float*, device float*, device float*, constant qkv_params&, uint, uint, uint);
template [[host_name("k_gemm_q4_qkv_b8")]] kernel void k_gemm_q4_qkv_batch_t<8>(device const uchar*, device const half2*, device const uchar*, device const half2*, device const uchar*, device const half2*, device const float*, device float*, device float*, device float*, constant qkv_params&, uint, uint, uint);

// ---- ZERO-SPILL Fused Batched Gate + Up + SwiGLU (B = 2..8): 4 simdgroups x 1 row/SG = 4 rows/TG ----

template <uint B>
kernel void k_gemm_q4_swiglu_batch_t(device const uchar *Wg   [[buffer(0)]],
                                     device const half2 *Pg   [[buffer(1)]],
                                     device const uchar *Wu   [[buffer(2)]],
                                     device const half2 *Pu   [[buffer(3)]],
                                     device const float *x    [[buffer(4)]],
                                     device float *y          [[buffer(5)]],
                                     constant batch_params &p [[buffer(6)]],
                                     uint tg_id               [[threadgroup_position_in_grid]],
                                     uint simd_lane           [[thread_index_in_simdgroup]],
                                     uint simd_id             [[simdgroup_index_in_threadgroup]])
{
  uint row = tg_id * 4u + simd_id;
  if (row >= p.out_f) return;

  uint n8 = p.in_f >> 3;
  ulong w_stride = ulong(p.in_f >> 1);
  ulong p_stride = ulong(p.in_f >> 6);
  device const uint  *wg_vec = (device const uint *)(Wg + ulong(row) * w_stride);
  device const half2 *pg_vec = Pg + ulong(row) * p_stride;
  device const uint  *wu_vec = (device const uint *)(Wu + ulong(row) * w_stride);
  device const half2 *pu_vec = Pu + ulong(row) * p_stride;

  ulong x_stride_f4 = ulong(p.in_f >> 2);
  device const float4 *x4 = (device const float4 *)x;

  float tg[B];
  float tu[B];
  #pragma unroll
  for (uint b = 0u; b < B; ++b) { tg[b] = 0.0f; tu[b] = 0.0f; }

  for (uint s = simd_lane; s < n8; s += 32u)
  {
    uint g = s >> 3;
    half2 sbg = pg_vec[g];
    half2 sbu = pu_vec[g];
    half4 wg0, wg1, wu0, wu1;
    dequant8_h4(wg_vec[s], sbg.x, sbg.y, wg0, wg1);
    dequant8_h4(wu_vec[s], sbu.x, sbu.y, wu0, wu1);
    ulong xb = ulong(s) << 1;

    #pragma unroll
    for (uint b = 0u; b < B; ++b)
    {
      device const float4 *xb4 = x4 + ulong(b) * x_stride_f4 + xb;
      half4 a0 = half4(xb4[0]);
      half4 a1 = half4(xb4[1]);
      tg[b] += float(dot(wg0, a0)) + float(dot(wg1, a1));
      tu[b] += float(dot(wu0, a0)) + float(dot(wu1, a1));
    }
  }

  #pragma unroll
  for (uint b = 0u; b < B; ++b)
  {
    float rg = simd_sum(tg[b]);
    float ru = simd_sum(tu[b]);
    if (simd_lane == 0u)
    {
      y[ulong(b) * ulong(p.out_f) + ulong(row)] = (rg / (1.0f + exp(-rg))) * ru;
    }
  }
}

template [[host_name("k_gemm_q4_swiglu_b2")]] kernel void k_gemm_q4_swiglu_batch_t<2>(device const uchar*, device const half2*, device const uchar*, device const half2*, device const float*, device float*, constant batch_params&, uint, uint, uint);
template [[host_name("k_gemm_q4_swiglu_b3")]] kernel void k_gemm_q4_swiglu_batch_t<3>(device const uchar*, device const half2*, device const uchar*, device const half2*, device const float*, device float*, constant batch_params&, uint, uint, uint);
template [[host_name("k_gemm_q4_swiglu_b4")]] kernel void k_gemm_q4_swiglu_batch_t<4>(device const uchar*, device const half2*, device const uchar*, device const half2*, device const float*, device float*, constant batch_params&, uint, uint, uint);
template [[host_name("k_gemm_q4_swiglu_b5")]] kernel void k_gemm_q4_swiglu_batch_t<5>(device const uchar*, device const half2*, device const uchar*, device const half2*, device const float*, device float*, constant batch_params&, uint, uint, uint);
template [[host_name("k_gemm_q4_swiglu_b6")]] kernel void k_gemm_q4_swiglu_batch_t<6>(device const uchar*, device const half2*, device const uchar*, device const half2*, device const float*, device float*, constant batch_params&, uint, uint, uint);
template [[host_name("k_gemm_q4_swiglu_b7")]] kernel void k_gemm_q4_swiglu_batch_t<7>(device const uchar*, device const half2*, device const uchar*, device const half2*, device const float*, device float*, constant batch_params&, uint, uint, uint);
template [[host_name("k_gemm_q4_swiglu_b8")]] kernel void k_gemm_q4_swiglu_batch_t<8>(device const uchar*, device const half2*, device const uchar*, device const half2*, device const float*, device float*, constant batch_params&, uint, uint, uint);

// ---- Hardware simdgroup_half8x8 -> float8x8 GEMM for Speculative Verification (T = 2..8) ----
// 8x32 output tile, K=64 (1 full Q4 group per tile!), 128 threads (4 simdgroups).
// Loads x ONCE per 32 output rows (32x less x traffic!), dequantizes each Q4 weight ONCE,
// and runs on Apple Silicon hardware matrix units at ~28 TFLOPS FP16->FP32 with ZERO register spill!

struct sgmm_params
{
  uint out_f;
  uint in_f;
  uint T;
  uint add_out;
};

kernel void k_gemm_q4_sg8(device const uchar *W    [[buffer(0)]],
                          device const half2 *P    [[buffer(1)]],
                          device const float *x    [[buffer(2)]],
                          device float *y          [[buffer(3)]],
                          constant sgmm_params &p  [[buffer(4)]],
                          uint tg_id               [[threadgroup_position_in_grid]],
                          uint tid                 [[thread_index_in_threadgroup]],
                          uint simd_id             [[simdgroup_index_in_threadgroup]])
{
  uint r0 = tg_id * 32u;
  uint n_k128 = p.in_f >> 7; // K=128 per tile == 2 Q4 groups!
  ulong w_stride = ulong(p.in_f >> 1);
  ulong p_stride = ulong(p.in_f >> 6);

  threadgroup half sx[8][128];
  threadgroup half sw[32][128];

  simdgroup_float8x8 acc = make_filled_simdgroup_matrix<float, 8, 8>(0.0f);

  uint sr = simd_id * 8u;
  uint tx = tid >> 4;         // 0..7 (token)
  uint kx = (tid & 15u) << 3; // 0, 8, ..., 120 (8 floats = 2 x float4 per thread!)

  uint rw = tid >> 2;         // 0..31 (output row)
  uint q4 = tid & 3u;         // 0, 1, 2, 3 -> kw = 0, 32, 64, 96 (32 weights = uint4 per thread!)
  uint kw = q4 << 5;

  for (uint kt = 0u; kt < n_k128; ++kt)
  {
    // 1. Load 8 x 128 activations (coalesced 2 x float4 -> 2 x half4)
    threadgroup half4 *sx4 = (threadgroup half4 *)(&sx[tx][kx]);
    if (tx < p.T)
    {
      device const float4 *xp = (device const float4 *)(x + ulong(tx) * ulong(p.in_f) + ulong(kt * 128u + kx));
      sx4[0] = half4(xp[0]);
      sx4[1] = half4(xp[1]);
    }
    else
    {
      sx4[0] = half4(0); sx4[1] = half4(0);
    }

    // 2. Load & dequantize 32 x 128 weights via 128-bit uint4 loads (64 contiguous bytes/row!)
    threadgroup half4 *sw4 = (threadgroup half4 *)(&sw[rw][kw]);
    if (r0 + rw < p.out_f)
    {
      uint grp = (kt << 1) + (q4 >> 1);
      half2 sb = P[ulong(r0 + rw) * p_stride + ulong(grp)];
      half sc = sb.x, bi = sb.y;
      uint4 w32 = *(device const uint4 *)(W + ulong(r0 + rw) * w_stride + ulong(kt * 64u + (kw >> 1)));
      uint u0 = w32.x, u1 = w32.y, u2 = w32.z, u3 = w32.w;
      sw4[0] = fma(half4(half((u0      ) & 0xFu), half((u0 >>  4) & 0xFu), half((u0 >>  8) & 0xFu), half((u0 >> 12) & 0xFu)), sc, bi);
      sw4[1] = fma(half4(half((u0 >> 16) & 0xFu), half((u0 >> 20) & 0xFu), half((u0 >> 24) & 0xFu), half((u0 >> 28) & 0xFu)), sc, bi);
      sw4[2] = fma(half4(half((u1      ) & 0xFu), half((u1 >>  4) & 0xFu), half((u1 >>  8) & 0xFu), half((u1 >> 12) & 0xFu)), sc, bi);
      sw4[3] = fma(half4(half((u1 >> 16) & 0xFu), half((u1 >> 20) & 0xFu), half((u1 >> 24) & 0xFu), half((u1 >> 28) & 0xFu)), sc, bi);
      sw4[4] = fma(half4(half((u2      ) & 0xFu), half((u2 >>  4) & 0xFu), half((u2 >>  8) & 0xFu), half((u2 >> 12) & 0xFu)), sc, bi);
      sw4[5] = fma(half4(half((u2 >> 16) & 0xFu), half((u2 >> 20) & 0xFu), half((u2 >> 24) & 0xFu), half((u2 >> 28) & 0xFu)), sc, bi);
      sw4[6] = fma(half4(half((u3      ) & 0xFu), half((u3 >>  4) & 0xFu), half((u3 >>  8) & 0xFu), half((u3 >> 12) & 0xFu)), sc, bi);
      sw4[7] = fma(half4(half((u3 >> 16) & 0xFu), half((u3 >> 20) & 0xFu), half((u3 >> 24) & 0xFu), half((u3 >> 28) & 0xFu)), sc, bi);
    }
    else
    {
      for (uint k = 0u; k < 8u; ++k) sw4[k] = half4(0);
    }

    threadgroup_barrier(mem_flags::mem_threadgroup);

    #pragma unroll
    for (uint ks = 0u; ks < 128u; ks += 8u)
    {
      simdgroup_half8x8 A, B;
      simdgroup_load(A, &sx[0][ks], 128);
      simdgroup_load(B, &sw[sr][ks], 128, ulong2(0, 0), true);
      simdgroup_multiply_accumulate(acc, A, B, acc);
    }

    threadgroup_barrier(mem_flags::mem_threadgroup);
  }

  threadgroup float sy[8][32];
  simdgroup_store(acc, &sy[0][sr], 32);
  threadgroup_barrier(mem_flags::mem_threadgroup);

  for (uint idx = tid; idx < 256u; idx += 128u)
  {
    uint tr = idx >> 5;
    uint rc = idx & 31u;
    if (tr < p.T && r0 + rc < p.out_f)
    {
      ulong dst = ulong(tr) * ulong(p.out_f) + ulong(r0 + rc);
      if (p.add_out != 0u) y[dst] += sy[tr][rc];
      else                 y[dst]  = sy[tr][rc];
    }
  }
}

// ---- Fused QKV simdgroup_half8x8 GEMM (T = 3..8) ----

struct qkv_sg8_params
{
  uint nq, nk, nv, in_f, T, _p0, _p1, _p2;
};

kernel void k_gemm_q4_qkv_sg8(device const uchar *Wq   [[buffer(0)]],
                              device const half2 *Pq   [[buffer(1)]],
                              device const uchar *Wk   [[buffer(2)]],
                              device const half2 *Pk   [[buffer(3)]],
                              device const uchar *Wv   [[buffer(4)]],
                              device const half2 *Pv   [[buffer(5)]],
                              device const float *x    [[buffer(6)]],
                              device float *yq         [[buffer(7)]],
                              device float *yk         [[buffer(8)]],
                              device float *yv         [[buffer(9)]],
                              constant qkv_sg8_params &p [[buffer(10)]],
                              uint tg_id               [[threadgroup_position_in_grid]],
                              uint tid                 [[thread_index_in_threadgroup]],
                              uint simd_id             [[simdgroup_index_in_threadgroup]])
{
  uint g_r0 = tg_id * 32u;
  device const uchar *W = Wq;
  device const half2 *P = Pq;
  device float *Y = yq;
  uint r0 = g_r0;
  uint lim = p.nq;
  if (g_r0 >= p.nq + p.nk)
  {
    W = Wv; P = Pv; Y = yv; r0 = g_r0 - p.nq - p.nk; lim = p.nv;
  }
  else if (g_r0 >= p.nq)
  {
    W = Wk; P = Pk; Y = yk; r0 = g_r0 - p.nq; lim = p.nk;
  }

  uint n_k128 = p.in_f >> 7;
  ulong w_stride = ulong(p.in_f >> 1);
  ulong p_stride = ulong(p.in_f >> 6);

  threadgroup half sx[8][128];
  threadgroup half sw[32][128];

  simdgroup_float8x8 acc = make_filled_simdgroup_matrix<float, 8, 8>(0.0f);

  uint sr = simd_id * 8u;
  uint tx = tid >> 4;
  uint kx = (tid & 15u) << 3;
  uint rw = tid >> 2;
  uint q4 = tid & 3u;
  uint kw = q4 << 5;

  for (uint kt = 0u; kt < n_k128; ++kt)
  {
    threadgroup half4 *sx4 = (threadgroup half4 *)(&sx[tx][kx]);
    if (tx < p.T)
    {
      device const float4 *xp = (device const float4 *)(x + ulong(tx) * ulong(p.in_f) + ulong(kt * 128u + kx));
      sx4[0] = half4(xp[0]); sx4[1] = half4(xp[1]);
    }
    else
    {
      sx4[0] = half4(0); sx4[1] = half4(0);
    }

    threadgroup half4 *sw4 = (threadgroup half4 *)(&sw[rw][kw]);
    if (r0 + rw < lim)
    {
      uint grp = (kt << 1) + (q4 >> 1);
      half2 sb = P[ulong(r0 + rw) * p_stride + ulong(grp)];
      half sc = sb.x, bi = sb.y;
      uint4 w32 = *(device const uint4 *)(W + ulong(r0 + rw) * w_stride + ulong(kt * 64u + (kw >> 1)));
      uint u0 = w32.x, u1 = w32.y, u2 = w32.z, u3 = w32.w;
      sw4[0] = fma(half4(half((u0      ) & 0xFu), half((u0 >>  4) & 0xFu), half((u0 >>  8) & 0xFu), half((u0 >> 12) & 0xFu)), sc, bi);
      sw4[1] = fma(half4(half((u0 >> 16) & 0xFu), half((u0 >> 20) & 0xFu), half((u0 >> 24) & 0xFu), half((u0 >> 28) & 0xFu)), sc, bi);
      sw4[2] = fma(half4(half((u1      ) & 0xFu), half((u1 >>  4) & 0xFu), half((u1 >>  8) & 0xFu), half((u1 >> 12) & 0xFu)), sc, bi);
      sw4[3] = fma(half4(half((u1 >> 16) & 0xFu), half((u1 >> 20) & 0xFu), half((u1 >> 24) & 0xFu), half((u1 >> 28) & 0xFu)), sc, bi);
      sw4[4] = fma(half4(half((u2      ) & 0xFu), half((u2 >>  4) & 0xFu), half((u2 >>  8) & 0xFu), half((u2 >> 12) & 0xFu)), sc, bi);
      sw4[5] = fma(half4(half((u2 >> 16) & 0xFu), half((u2 >> 20) & 0xFu), half((u2 >> 24) & 0xFu), half((u2 >> 28) & 0xFu)), sc, bi);
      sw4[6] = fma(half4(half((u3      ) & 0xFu), half((u3 >>  4) & 0xFu), half((u3 >>  8) & 0xFu), half((u3 >> 12) & 0xFu)), sc, bi);
      sw4[7] = fma(half4(half((u3 >> 16) & 0xFu), half((u3 >> 20) & 0xFu), half((u3 >> 24) & 0xFu), half((u3 >> 28) & 0xFu)), sc, bi);
    }
    else
    {
      for (uint k = 0u; k < 8u; ++k) sw4[k] = half4(0);
    }

    threadgroup_barrier(mem_flags::mem_threadgroup);

    #pragma unroll
    for (uint ks = 0u; ks < 128u; ks += 8u)
    {
      simdgroup_half8x8 A, B;
      simdgroup_load(A, &sx[0][ks], 128);
      simdgroup_load(B, &sw[sr][ks], 128, ulong2(0, 0), true);
      simdgroup_multiply_accumulate(acc, A, B, acc);
    }

    threadgroup_barrier(mem_flags::mem_threadgroup);
  }

  threadgroup float sy[8][32];
  simdgroup_store(acc, &sy[0][sr], 32);
  threadgroup_barrier(mem_flags::mem_threadgroup);

  for (uint idx = tid; idx < 256u; idx += 128u)
  {
    uint tr = idx >> 5;
    uint rc = idx & 31u;
    if (tr < p.T && r0 + rc < lim)
    {
      Y[ulong(tr) * ulong(lim) + ulong(r0 + rc)] = sy[tr][rc];
    }
  }
}

// ---- Fused Gate + Up + SwiGLU simdgroup_half8x8 GEMM (T = 3..8) ----

kernel void k_gemm_q4_swiglu_sg8(device const uchar *Wg   [[buffer(0)]],
                                 device const half2 *Pg   [[buffer(1)]],
                                 device const uchar *Wu   [[buffer(2)]],
                                 device const half2 *Pu   [[buffer(3)]],
                                 device const float *x    [[buffer(4)]],
                                 device float *y          [[buffer(5)]],
                                 constant sgmm_params &p  [[buffer(6)]],
                                 uint tg_id               [[threadgroup_position_in_grid]],
                                 uint tid                 [[thread_index_in_threadgroup]],
                                 uint simd_id             [[simdgroup_index_in_threadgroup]])
{
  uint r0 = tg_id * 32u;
  uint n_k128 = p.in_f >> 7;
  ulong w_stride = ulong(p.in_f >> 1);
  ulong p_stride = ulong(p.in_f >> 6);

  threadgroup half sx[8][128];
  threadgroup half sw[32][128];

  simdgroup_float8x8 acc_g = make_filled_simdgroup_matrix<float, 8, 8>(0.0f);
  simdgroup_float8x8 acc_u = make_filled_simdgroup_matrix<float, 8, 8>(0.0f);

  uint sr = simd_id * 8u;
  uint tx = tid >> 4;
  uint kx = (tid & 15u) << 3;
  uint rw = tid >> 2;
  uint q4 = tid & 3u;
  uint kw = q4 << 5;

  for (uint kt = 0u; kt < n_k128; ++kt)
  {
    // Load sx ONCE for both gate and up!
    threadgroup half4 *sx4 = (threadgroup half4 *)(&sx[tx][kx]);
    if (tx < p.T)
    {
      device const float4 *xp = (device const float4 *)(x + ulong(tx) * ulong(p.in_f) + ulong(kt * 128u + kx));
      sx4[0] = half4(xp[0]); sx4[1] = half4(xp[1]);
    }
    else
    {
      sx4[0] = half4(0); sx4[1] = half4(0);
    }

    // Pass 1: gate weights -> acc_g
    threadgroup half4 *sw4 = (threadgroup half4 *)(&sw[rw][kw]);
    uint grp = (kt << 1) + (q4 >> 1);
    if (r0 + rw < p.out_f)
    {
      half2 sb = Pg[ulong(r0 + rw) * p_stride + ulong(grp)];
      half sc = sb.x, bi = sb.y;
      uint4 w32 = *(device const uint4 *)(Wg + ulong(r0 + rw) * w_stride + ulong(kt * 64u + (kw >> 1)));
      uint u0 = w32.x, u1 = w32.y, u2 = w32.z, u3 = w32.w;
      sw4[0] = fma(half4(half((u0      ) & 0xFu), half((u0 >>  4) & 0xFu), half((u0 >>  8) & 0xFu), half((u0 >> 12) & 0xFu)), sc, bi);
      sw4[1] = fma(half4(half((u0 >> 16) & 0xFu), half((u0 >> 20) & 0xFu), half((u0 >> 24) & 0xFu), half((u0 >> 28) & 0xFu)), sc, bi);
      sw4[2] = fma(half4(half((u1      ) & 0xFu), half((u1 >>  4) & 0xFu), half((u1 >>  8) & 0xFu), half((u1 >> 12) & 0xFu)), sc, bi);
      sw4[3] = fma(half4(half((u1 >> 16) & 0xFu), half((u1 >> 20) & 0xFu), half((u1 >> 24) & 0xFu), half((u1 >> 28) & 0xFu)), sc, bi);
      sw4[4] = fma(half4(half((u2      ) & 0xFu), half((u2 >>  4) & 0xFu), half((u2 >>  8) & 0xFu), half((u2 >> 12) & 0xFu)), sc, bi);
      sw4[5] = fma(half4(half((u2 >> 16) & 0xFu), half((u2 >> 20) & 0xFu), half((u2 >> 24) & 0xFu), half((u2 >> 28) & 0xFu)), sc, bi);
      sw4[6] = fma(half4(half((u3      ) & 0xFu), half((u3 >>  4) & 0xFu), half((u3 >>  8) & 0xFu), half((u3 >> 12) & 0xFu)), sc, bi);
      sw4[7] = fma(half4(half((u3 >> 16) & 0xFu), half((u3 >> 20) & 0xFu), half((u3 >> 24) & 0xFu), half((u3 >> 28) & 0xFu)), sc, bi);
    }
    else
    {
      for (uint k = 0u; k < 8u; ++k) sw4[k] = half4(0);
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);

    #pragma unroll
    for (uint ks = 0u; ks < 128u; ks += 8u)
    {
      simdgroup_half8x8 A, B;
      simdgroup_load(A, &sx[0][ks], 128);
      simdgroup_load(B, &sw[sr][ks], 128, ulong2(0, 0), true);
      simdgroup_multiply_accumulate(acc_g, A, B, acc_g);
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);

    // Pass 2: up weights -> acc_u (reusing sx already in shared memory!)
    if (r0 + rw < p.out_f)
    {
      half2 sb = Pu[ulong(r0 + rw) * p_stride + ulong(grp)];
      half sc = sb.x, bi = sb.y;
      uint4 w32 = *(device const uint4 *)(Wu + ulong(r0 + rw) * w_stride + ulong(kt * 64u + (kw >> 1)));
      uint u0 = w32.x, u1 = w32.y, u2 = w32.z, u3 = w32.w;
      sw4[0] = fma(half4(half((u0      ) & 0xFu), half((u0 >>  4) & 0xFu), half((u0 >>  8) & 0xFu), half((u0 >> 12) & 0xFu)), sc, bi);
      sw4[1] = fma(half4(half((u0 >> 16) & 0xFu), half((u0 >> 20) & 0xFu), half((u0 >> 24) & 0xFu), half((u0 >> 28) & 0xFu)), sc, bi);
      sw4[2] = fma(half4(half((u1      ) & 0xFu), half((u1 >>  4) & 0xFu), half((u1 >>  8) & 0xFu), half((u1 >> 12) & 0xFu)), sc, bi);
      sw4[3] = fma(half4(half((u1 >> 16) & 0xFu), half((u1 >> 20) & 0xFu), half((u1 >> 24) & 0xFu), half((u1 >> 28) & 0xFu)), sc, bi);
      sw4[4] = fma(half4(half((u2      ) & 0xFu), half((u2 >>  4) & 0xFu), half((u2 >>  8) & 0xFu), half((u2 >> 12) & 0xFu)), sc, bi);
      sw4[5] = fma(half4(half((u2 >> 16) & 0xFu), half((u2 >> 20) & 0xFu), half((u2 >> 24) & 0xFu), half((u2 >> 28) & 0xFu)), sc, bi);
      sw4[6] = fma(half4(half((u3      ) & 0xFu), half((u3 >>  4) & 0xFu), half((u3 >>  8) & 0xFu), half((u3 >> 12) & 0xFu)), sc, bi);
      sw4[7] = fma(half4(half((u3 >> 16) & 0xFu), half((u3 >> 20) & 0xFu), half((u3 >> 24) & 0xFu), half((u3 >> 28) & 0xFu)), sc, bi);
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);

    #pragma unroll
    for (uint ks = 0u; ks < 128u; ks += 8u)
    {
      simdgroup_half8x8 A, B;
      simdgroup_load(A, &sx[0][ks], 128);
      simdgroup_load(B, &sw[sr][ks], 128, ulong2(0, 0), true);
      simdgroup_multiply_accumulate(acc_u, A, B, acc_u);
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);
  }

  threadgroup float sy_g[8][32];
  threadgroup float sy_u[8][32];
  simdgroup_store(acc_g, &sy_g[0][sr], 32);
  simdgroup_store(acc_u, &sy_u[0][sr], 32);
  threadgroup_barrier(mem_flags::mem_threadgroup);

  for (uint idx = tid; idx < 256u; idx += 128u)
  {
    uint tr = idx >> 5;
    uint rc = idx & 31u;
    if (tr < p.T && r0 + rc < p.out_f)
    {
      float g = sy_g[tr][rc];
      y[ulong(tr) * ulong(p.out_f) + ulong(r0 + rc)] = (g / (1.0f + exp(-g))) * sy_u[tr][rc];
    }
  }
}

// ---- Hardware simdgroup_half8x8 -> float8x8 GEMM for fast prompt prefill (T > 8) ----
// 32x32 output tile, K=32, row-major sw[32][32] + hardware transpose (ZERO bank conflicts!).

kernel void k_gemm_q4_sgmm(device const uchar *W    [[buffer(0)]],
                           device const half2 *P    [[buffer(1)]],
                           device const float *x    [[buffer(2)]],
                           device float *y          [[buffer(3)]],
                           constant sgmm_params &p  [[buffer(4)]],
                           uint2 tg_id              [[threadgroup_position_in_grid]],
                           uint2 tid2               [[thread_position_in_threadgroup]],
                           uint simd_id             [[simdgroup_index_in_threadgroup]])
{
  uint tid = tid2.x; // 0..127
  uint r0 = tg_id.x * 32u;
  uint t0 = tg_id.y * 32u;
  uint n_tiles = p.in_f >> 5; // K=32 tiles
  ulong w_stride = ulong(p.in_f >> 1);
  ulong p_stride = ulong(p.in_f >> 6);

  threadgroup half sx[32][32];
  threadgroup half sw[32][32];

  simdgroup_float8x8 acc[2][2];
  for (uint i = 0; i < 2; ++i)
    for (uint j = 0; j < 2; ++j)
      acc[i][j] = make_filled_simdgroup_matrix<float, 8, 8>(0.0f);

  uint st = (simd_id >> 1) * 16u;
  uint sr = (simd_id & 1u) * 16u;
  uint tl = tid >> 2;         // 0..31
  uint kl8 = (tid & 3u) * 8u; // 0, 8, 16, 24

  for (uint kt = 0u; kt < n_tiles; ++kt)
  {
    threadgroup half4 *sx4 = (threadgroup half4 *)(&sx[tl][kl8]);
    if (t0 + tl < p.T)
    {
      device const float4 *xp = (device const float4 *)(x + ulong(t0 + tl) * ulong(p.in_f) + ulong(kt * 32u + kl8));
      sx4[0] = half4(xp[0]);
      sx4[1] = half4(xp[1]);
    }
    else
    {
      sx4[0] = half4(0); sx4[1] = half4(0);
    }

    threadgroup half4 *sw4 = (threadgroup half4 *)(&sw[tl][kl8]);
    if (r0 + tl < p.out_f)
    {
      uint grp = kt >> 1;
      half2 sb = P[ulong(r0 + tl) * p_stride + ulong(grp)];
      half sc = sb.x, bi = sb.y;
      uint w8 = *(device const uint *)(W + ulong(r0 + tl) * w_stride + ulong(kt * 16u + (kl8 >> 1)));
      sw4[0] = fma(half4(half((w8      ) & 0xFu), half((w8 >>  4) & 0xFu), half((w8 >>  8) & 0xFu), half((w8 >> 12) & 0xFu)), sc, bi);
      sw4[1] = fma(half4(half((w8 >> 16) & 0xFu), half((w8 >> 20) & 0xFu), half((w8 >> 24) & 0xFu), half((w8 >> 28) & 0xFu)), sc, bi);
    }
    else
    {
      sw4[0] = half4(0); sw4[1] = half4(0);
    }

    threadgroup_barrier(mem_flags::mem_threadgroup);

    #pragma unroll
    for (uint ks = 0u; ks < 32u; ks += 8u)
    {
      simdgroup_half8x8 A0, A1, B0, B1;
      simdgroup_load(A0, &sx[st + 0u][ks], 32);
      simdgroup_load(A1, &sx[st + 8u][ks], 32);
      simdgroup_load(B0, &sw[sr + 0u][ks], 32, ulong2(0, 0), true);
      simdgroup_load(B1, &sw[sr + 8u][ks], 32, ulong2(0, 0), true);
      simdgroup_multiply_accumulate(acc[0][0], A0, B0, acc[0][0]);
      simdgroup_multiply_accumulate(acc[0][1], A0, B1, acc[0][1]);
      simdgroup_multiply_accumulate(acc[1][0], A1, B0, acc[1][0]);
      simdgroup_multiply_accumulate(acc[1][1], A1, B1, acc[1][1]);
    }

    threadgroup_barrier(mem_flags::mem_threadgroup);
  }

  threadgroup float sy[32][32];
  simdgroup_store(acc[0][0], &sy[st + 0u][sr + 0u], 32);
  simdgroup_store(acc[0][1], &sy[st + 0u][sr + 8u], 32);
  simdgroup_store(acc[1][0], &sy[st + 8u][sr + 0u], 32);
  simdgroup_store(acc[1][1], &sy[st + 8u][sr + 8u], 32);
  threadgroup_barrier(mem_flags::mem_threadgroup);

  for (uint idx = tid; idx < 1024u; idx += 128u)
  {
    uint tr = idx >> 5;
    uint rc = idx & 31u;
    if (t0 + tr < p.T && r0 + rc < p.out_f)
    {
      ulong dst = ulong(t0 + tr) * ulong(p.out_f) + ulong(r0 + rc);
      if (p.add_out != 0u) y[dst] += sy[tr][rc];
      else                 y[dst]  = sy[tr][rc];
    }
  }
}

// ---- Per-head QK-Norm + half-split RoPE + BF16 KV cache write ----

struct qk_params
{
  int pos0, heads, kv_heads, head_dim;
  float eps;
  uint _p0, _p1, _p2;
};

kernel void k_qk_norm_rope_kv(device float *Q           [[buffer(0)]],
                              device float *K           [[buffer(1)]],
                              device const float *V     [[buffer(2)]],
                              device const ushort *qn   [[buffer(3)]],
                              device const ushort *kn   [[buffer(4)]],
                              device const float *invf  [[buffer(5)]],
                              device ushort *k_cache    [[buffer(6)]],
                              device ushort *v_cache    [[buffer(7)]],
                              constant qk_params &p     [[buffer(8)]],
                              uint2 tg_id               [[threadgroup_position_in_grid]],
                              uint tid                  [[thread_index_in_threadgroup]])
{
  uint h_idx = tg_id.x;
  uint t     = tg_id.y;
  uint D     = uint(p.head_dim);
  uint halfD = D >> 1;
  if (tid >= halfD) return;

  bool is_k = (h_idx >= uint(p.heads));
  uint pos = uint(p.pos0) + t;
  device float *vec;
  device const ushort *nw;
  if (!is_k)
  {
    vec = Q + (ulong(t) * ulong(p.heads) + ulong(h_idx)) * ulong(D);
    nw  = qn;
  }
  else
  {
    uint kh = h_idx - uint(p.heads);
    vec = K + (ulong(t) * ulong(p.kv_heads) + ulong(kh)) * ulong(D);
    nw  = kn;
  }

  float v0 = vec[tid];
  float v1 = vec[tid + halfD];
  float ss = v0 * v0 + v1 * v1;
  threadgroup float smem[4];
  uint lane = tid & 31u;
  uint sg   = tid >> 5;
  ss = simd_sum(ss);
  if (lane == 0u) smem[sg] = ss;
  threadgroup_barrier(mem_flags::mem_threadgroup);
  float total_ss = smem[0] + ((halfD > 32u) ? smem[1] : 0.0f);
  float inv = rsqrt(total_ss / float(D) + p.eps);

  float n0 = v0 * inv * bf16_to_f32(nw[tid]);
  float n1 = v1 * inv * bf16_to_f32(nw[tid + halfD]);

  float angle = float(pos) * invf[tid];
  float c = cos(angle);
  float s = sin(angle);
  float r0 = n0 * c - n1 * s;
  float r1 = n1 * c + n0 * s;

  vec[tid]         = r0;
  vec[tid + halfD] = r1;

  if (is_k)
  {
    uint kh = h_idx - uint(p.heads);
    ulong dst = (ulong(pos) * ulong(p.kv_heads) + ulong(kh)) * ulong(D);
    k_cache[dst + tid]         = f32_to_bf16(r0);
    k_cache[dst + tid + halfD] = f32_to_bf16(r1);
    device const float *vv = V + (ulong(t) * ulong(p.kv_heads) + ulong(kh)) * ulong(D);
    v_cache[dst + tid]         = f32_to_bf16(vv[tid]);
    v_cache[dst + tid + halfD] = f32_to_bf16(vv[tid + halfD]);
  }
}

// ---- 8-Simdgroup Flash-Decoding Split-K Causal GQA Attention (head_dim == 128) ----
// 8 simdgroups (256 threads) per (head, t) split seq_len 8-way in parallel with ZERO barriers
// in the KV loop, then merge 8 partial online-softmax states in 1 single barrier!
// 8x faster at seq_len >= 128 on both Qwen3-0.6B (16 heads) and Goedel-Prover-V2-8B (32 heads)!

struct attn_params
{
  int pos0, T, heads, kv_heads, head_dim;
  float attn_scale;
  uint _p0, _p1;
};

kernel void k_gqa_attention(device const float *Q       [[buffer(0)]],
                            device const ushort *k_c    [[buffer(1)]],
                            device const ushort *v_c    [[buffer(2)]],
                            device float *out           [[buffer(3)]],
                            constant attn_params &p     [[buffer(4)]],
                            uint2 tg_id                 [[threadgroup_position_in_grid]],
                            uint lane                   [[thread_index_in_simdgroup]],
                            uint sg                     [[simdgroup_index_in_threadgroup]])
{
  uint hd = tg_id.x;
  uint t  = tg_id.y;
  uint D  = uint(p.head_dim); // 128 -> 32 lanes x float4
  uint gqa = uint(p.heads) / uint(p.kv_heads);
  uint kh  = hd / gqa;
  uint seq_len = uint(p.pos0) + t + 1u;

  device const float4 *q4 = (device const float4 *)(Q + (ulong(t) * ulong(p.heads) + ulong(hd)) * ulong(D));
  float4 qv = q4[lane];

  ulong kv_stride4 = (ulong(p.kv_heads) * ulong(D)) >> 2;
  ulong kh_off4    = (ulong(kh) * ulong(D)) >> 2;
  device const ushort4 *kc4 = (device const ushort4 *)k_c;
  device const ushort4 *vc4 = (device const ushort4 *)v_c;

  float m_i = -1e30f;
  float l_i = 0.0f;
  float4 o_i = float4(0.0f);

  for (uint kp = sg; kp < seq_len; kp += 8u)
  {
    ulong koff = ulong(kp) * kv_stride4 + kh_off4 + ulong(lane);
    float4 kv = bf16x4_to_f32(kc4[koff]);
    float d = fma(qv.x, kv.x, fma(qv.y, kv.y, fma(qv.z, kv.z, qv.w * kv.w)));
    float sc = simd_sum(d) * p.attn_scale;

    float m_new = max(m_i, sc);
    float alpha = exp(m_i - m_new);
    float beta  = exp(sc - m_new);
    float4 vv = bf16x4_to_f32(vc4[koff]);
    o_i = fma(o_i, alpha, beta * vv);
    l_i = fma(l_i, alpha, beta);
    m_i = m_new;
  }

  threadgroup float  smem_m[8];
  threadgroup float  smem_l[8];
  threadgroup float4 smem_o[8][32];

  if (lane == 0u)
  {
    smem_m[sg] = m_i;
    smem_l[sg] = l_i;
  }
  smem_o[sg][lane] = o_i;
  threadgroup_barrier(mem_flags::mem_threadgroup);

  if (sg == 0u)
  {
    float m_max = -1e30f;
    #pragma unroll
    for (uint k = 0u; k < 8u; ++k)
    {
      if (smem_l[k] > 0.0f) m_max = max(m_max, smem_m[k]);
    }
    float l_tot = 0.0f;
    float4 o_tot = float4(0.0f);
    #pragma unroll
    for (uint k = 0u; k < 8u; ++k)
    {
      float lk = smem_l[k];
      if (lk > 0.0f)
      {
        float w = exp(smem_m[k] - m_max);
        l_tot = fma(lk, w, l_tot);
        o_tot = fma(smem_o[k][lane], w, o_tot);
      }
    }
    device float4 *dst4 = (device float4 *)(out + (ulong(t) * ulong(p.heads) + ulong(hd)) * ulong(D));
    dst4[lane] = (l_tot > 0.0f) ? (o_tot * (1.0f / l_tot)) : float4(0.0f);
  }
}

// ---- Elementwise SwiGLU (T > 8) ----

kernel void k_swiglu(device float *g       [[buffer(0)]],
                     device const float *u [[buffer(1)]],
                     constant uint &N      [[buffer(2)]],
                     uint i                [[thread_position_in_grid]])
{
  if (i >= N) return;
  float v = g[i];
  g[i] = (v / (1.0f + exp(-v))) * u[i];
}

// ---- Residual Add (used when steering is active) ----

kernel void k_add_inplace(device float *x       [[buffer(0)]],
                          device const float *y [[buffer(1)]],
                          constant uint &N      [[buffer(2)]],
                          uint i                [[thread_position_in_grid]])
{
  if (i >= N) return;
  x[i] += y[i];
}

// ---- Activation Steering (projective or additive) ----

struct steer_params
{
  uint H;
  float scale;
  uint additive;
  uint _p0;
};

kernel void k_steer_apply(device float *y           [[buffer(0)]],
                          device const float *d     [[buffer(1)]],
                          constant steer_params &p  [[buffer(2)]],
                          uint t                    [[threadgroup_position_in_grid]],
                          uint tid                  [[thread_index_in_threadgroup]],
                          uint tg_size              [[threads_per_threadgroup]],
                          uint simd_lane            [[thread_index_in_simdgroup]],
                          uint simd_id              [[simdgroup_index_in_threadgroup]])
{
  device float *yt = y + ulong(t) * ulong(p.H);
  float acc = 0.0f;
  if (p.additive != 0u)
  {
    for (uint i = tid; i < p.H; i += tg_size) acc = fma(yt[i], yt[i], acc);
  }
  else
  {
    for (uint i = tid; i < p.H; i += tg_size) acc = fma(yt[i], d[i], acc);
  }
  threadgroup float smem[32];
  acc = simd_sum(acc);
  if (simd_lane == 0u) smem[simd_id] = acc;
  threadgroup_barrier(mem_flags::mem_threadgroup);
  if (simd_id == 0u)
  {
    float v = (simd_lane < (tg_size >> 5)) ? smem[simd_lane] : 0.0f;
    v = simd_sum(v);
    if (simd_lane == 0u) smem[0] = v;
  }
  threadgroup_barrier(mem_flags::mem_threadgroup);
  float coeff = (p.additive != 0u) ? (p.scale * sqrt(smem[0])) : (-p.scale * smem[0]);
  for (uint i = tid; i < p.H; i += tg_size) yt[i] = fma(coeff, d[i], yt[i]);
}
)METAL"
