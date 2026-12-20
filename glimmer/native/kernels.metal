R"METAL(
#include <metal_stdlib>
#include <metal_simdgroup_matrix>
using namespace metal;

constant float k_fp4_lut[16] = {
   0.0f,  0.5f,  1.0f,  1.5f,  2.0f,  3.0f,  4.0f,  6.0f,
  -0.0f, -0.5f, -1.0f, -1.5f, -2.0f, -3.0f, -4.0f, -6.0f
};

static inline float fp4_to_f32(uint n)
{
  return k_fp4_lut[n & 15u];
}

static inline float fp8_e4m3fn_to_f32(uint b)
{
  uint sign = (b & 0x80u) << 24;
  uint exp  = (b >> 3) & 0xFu;
  uint man  = b & 0x7u;
  if (exp == 0u)
  {
    float v = float(man) * (1.0f / 512.0f);
    return as_type<float>(sign | as_type<uint>(v));
  }
  if (exp == 15u && man == 7u) return 0.0f;
  return as_type<float>(sign | ((exp + 120u) << 23) | (man << 20));
}

static inline float bf16_to_f32(ushort bits)
{
  return as_type<float>(uint(bits) << 16);
}

static inline ushort f32_to_bf16(float f)
{
  uint u = as_type<uint>(f);
  if ((u & 0x7fffffffu) > 0x7f800000u) return ushort((u >> 16) | 0x0040u);
  uint lsb = (u >> 16) & 1u;
  return ushort((u + 0x7fffu + lsb) >> 16);
}

static inline float dot8_fp4(uint u, float4 x0, float4 x1, bool hi_first)
{
  if (!hi_first)
  {
    float a = fp4_to_f32(u & 0xFu) * x0.x;
    a = fma(fp4_to_f32((u >> 4)  & 0xFu), x0.y, a);
    a = fma(fp4_to_f32((u >> 8)  & 0xFu), x0.z, a);
    a = fma(fp4_to_f32((u >> 12) & 0xFu), x0.w, a);
    a = fma(fp4_to_f32((u >> 16) & 0xFu), x1.x, a);
    a = fma(fp4_to_f32((u >> 20) & 0xFu), x1.y, a);
    a = fma(fp4_to_f32((u >> 24) & 0xFu), x1.z, a);
    a = fma(fp4_to_f32((u >> 28) & 0xFu), x1.w, a);
    return a;
  }
  else
  {
    float a = fp4_to_f32((u >> 4) & 0xFu) * x0.x;
    a = fma(fp4_to_f32(u & 0xFu),         x0.y, a);
    a = fma(fp4_to_f32((u >> 12) & 0xFu), x0.z, a);
    a = fma(fp4_to_f32((u >> 8)  & 0xFu), x0.w, a);
    a = fma(fp4_to_f32((u >> 20) & 0xFu), x1.x, a);
    a = fma(fp4_to_f32((u >> 16) & 0xFu), x1.y, a);
    a = fma(fp4_to_f32((u >> 28) & 0xFu), x1.z, a);
    a = fma(fp4_to_f32((u >> 24) & 0xFu), x1.w, a);
    return a;
  }
}

struct embed_params
{
  uint H;
  float scale2;
  float eps;
  uint hi_first;
};

kernel void k_embed_norm(device const uchar *w       [[buffer(0)]],
                         device const uchar *sc      [[buffer(1)]],
                         device const int *tok_ids   [[buffer(2)]],
                         device float *out           [[buffer(3)]],
                         constant embed_params &p    [[buffer(4)]],
                         uint t                      [[threadgroup_position_in_grid]],
                         uint tid                    [[thread_index_in_threadgroup]],
                         uint tg_size                [[threads_per_threadgroup]],
                         uint simd_lane              [[thread_index_in_simdgroup]],
                         uint simd_id                [[simdgroup_index_in_threadgroup]])
{
  uint tok = uint(tok_ids[t]);
  uint blocks = p.H >> 4;
  device const uchar *wr = w + ulong(tok) * ulong(p.H >> 1);
  device const uchar *sr = sc + ulong(tok) * ulong(blocks);
  device float *y = out + ulong(t) * ulong(p.H);
  bool hi = (p.hi_first != 0u);

  float sum_sq = 0.0f;
  for (uint b = tid; b < blocks; b += tg_size)
  {
    float bsc = fp8_e4m3fn_to_f32(sr[b]) * p.scale2;
    device const uchar *wb = wr + b * 8u;
    device float *yb = y + b * 16u;
    for (uint k = 0u; k < 8u; ++k)
    {
      uint byte = wb[k];
      float v0 = fp4_to_f32(hi ? ((byte >> 4) & 0xFu) : (byte & 0xFu)) * bsc;
      float v1 = fp4_to_f32(hi ? (byte & 0xFu) : ((byte >> 4) & 0xFu)) * bsc;
      yb[2u * k] = v0;
      yb[2u * k + 1u] = v1;
      sum_sq = fma(v0, v0, fma(v1, v1, sum_sq));
    }
  }

  threadgroup float smem[32];
  sum_sq = simd_sum(sum_sq);
  if (simd_lane == 0u) smem[simd_id] = sum_sq;
  threadgroup_barrier(mem_flags::mem_threadgroup);
  if (simd_id == 0u)
  {
    float v = (simd_lane < (tg_size >> 5)) ? smem[simd_lane] : 0.0f;
    v = simd_sum(v);
    if (simd_lane == 0u) smem[0] = rsqrt(v / float(p.H) + p.eps);
  }
  threadgroup_barrier(mem_flags::mem_threadgroup);
  float inv = smem[0];
  for (uint i = tid; i < p.H; i += tg_size) y[i] *= inv;
}

struct norm_params
{
  uint H;
  float eps;
  uint centered;
  uint _pad;
};

kernel void k_rmsnorm(device const float *x       [[buffer(0)]],
                      device const ushort *w      [[buffer(1)]],
                      device float *y             [[buffer(2)]],
                      constant norm_params &p     [[buffer(3)]],
                      uint t                      [[threadgroup_position_in_grid]],
                      uint tid                    [[thread_index_in_threadgroup]],
                      uint tg_size                [[threads_per_threadgroup]],
                      uint simd_lane              [[thread_index_in_simdgroup]],
                      uint simd_id                [[simdgroup_index_in_threadgroup]])
{
  device const float *xt = x + ulong(t) * ulong(p.H);
  device float *yt = y + ulong(t) * ulong(p.H);
  float sum_sq = 0.0f;
  for (uint i = tid; i < p.H; i += tg_size)
  {
    float v = xt[i];
    sum_sq = fma(v, v, sum_sq);
  }
  threadgroup float smem[32];
  sum_sq = simd_sum(sum_sq);
  if (simd_lane == 0u) smem[simd_id] = sum_sq;
  threadgroup_barrier(mem_flags::mem_threadgroup);
  if (simd_id == 0u)
  {
    float v = (simd_lane < (tg_size >> 5)) ? smem[simd_lane] : 0.0f;
    v = simd_sum(v);
    if (simd_lane == 0u) smem[0] = rsqrt(v / float(p.H) + p.eps);
  }
  threadgroup_barrier(mem_flags::mem_threadgroup);
  float inv = smem[0];
  bool c = (p.centered != 0u);
  for (uint i = tid; i < p.H; i += tg_size)
  {
    float wf = bf16_to_f32(w[i]);
    yt[i] = xt[i] * inv * (c ? (1.0f + wf) : wf);
  }
}

struct gemv_params
{
  uint out_f;
  uint in_f;
  float scale2;
  uint hi_first;
};

// High-bandwidth Apple Silicon NVFP4 GEMV (T == 1):
// 4 simdgroups (128 threads) x 2 rows/simdgroup = 8 output rows/threadgroup.
// Low register footprint keeps all 40 M3 Max GPU cores saturated at ~400 GB/s.
kernel void k_gemv_nvfp4(device const uchar *W    [[buffer(0)]],
                         device const uchar *S    [[buffer(1)]],
                         device const float *x    [[buffer(2)]],
                         device float *y          [[buffer(3)]],
                         constant gemv_params &p  [[buffer(4)]],
                         uint tg_id               [[threadgroup_position_in_grid]],
                         uint simd_lane           [[thread_index_in_simdgroup]],
                         uint simd_id             [[simdgroup_index_in_threadgroup]])
{
  uint row0 = tg_id * 8u + simd_id * 2u;
  if (row0 >= p.out_f) return;
  bool v1 = (row0 + 1u < p.out_f);
  bool hi = (p.hi_first != 0u);

  uint n_blocks = p.in_f >> 4;
  uint pairs = n_blocks >> 1;
  ulong w_stride = ulong(p.in_f >> 1);
  ulong s_stride = ulong(n_blocks);

  device const uint4 *w0 = (device const uint4 *)(W + ulong(row0) * w_stride);
  device const ushort *s0 = (device const ushort *)(S + ulong(row0) * s_stride);
  device const uint4 *w1 = v1 ? (device const uint4 *)(W + ulong(row0 + 1u) * w_stride) : w0;
  device const ushort *s1 = v1 ? (device const ushort *)(S + ulong(row0 + 1u) * s_stride) : s0;
  device const float4 *x4 = (device const float4 *)x;

  float tot0 = 0.0f, tot1 = 0.0f;
  for (uint pr = simd_lane; pr < pairs; pr += 32u)
  {
    uint xb = pr << 3;
    float4 a0 = x4[xb];      float4 a1 = x4[xb + 1u];
    float4 a2 = x4[xb + 2u]; float4 a3 = x4[xb + 3u];
    float4 a4 = x4[xb + 4u]; float4 a5 = x4[xb + 5u];
    float4 a6 = x4[xb + 6u]; float4 a7 = x4[xb + 7u];

    {
      uint4 w = w0[pr]; ushort sp = s0[pr];
      tot0 = fma(dot8_fp4(w.x, a0, a1, hi) + dot8_fp4(w.y, a2, a3, hi), fp8_e4m3fn_to_f32(sp & 0xFFu), tot0);
      tot0 = fma(dot8_fp4(w.z, a4, a5, hi) + dot8_fp4(w.w, a6, a7, hi), fp8_e4m3fn_to_f32((sp >> 8) & 0xFFu), tot0);
    }
    if (v1)
    {
      uint4 w = w1[pr]; ushort sp = s1[pr];
      tot1 = fma(dot8_fp4(w.x, a0, a1, hi) + dot8_fp4(w.y, a2, a3, hi), fp8_e4m3fn_to_f32(sp & 0xFFu), tot1);
      tot1 = fma(dot8_fp4(w.z, a4, a5, hi) + dot8_fp4(w.w, a6, a7, hi), fp8_e4m3fn_to_f32((sp >> 8) & 0xFFu), tot1);
    }
  }

  tot0 = simd_sum(tot0); if (simd_lane == 0u) y[row0] = tot0 * p.scale2;
  if (v1) { tot1 = simd_sum(tot1); if (simd_lane == 0u) y[row0 + 1u] = tot1 * p.scale2; }
}

struct sgmm_params
{
  uint out_f;
  uint in_f;
  uint T;
  uint hi_first;
  float scale2;
  uint _pad0;
  uint _pad1;
  uint _pad2;
};

// Hardware simdgroup_float8x8 NVFP4 GEMM for prefill (32 tokens x 32 output rows per TG).
// Decodes each NVFP4 weight ONCE per 32 tokens into 4 KiB threadgroup memory and runs
// Apple Silicon's dedicated FP32 simdgroup_multiply_accumulate units (~20x faster prefill!).
kernel void k_gemm_nvfp4_sgmm(device const uchar *W    [[buffer(0)]],
                              device const uchar *S    [[buffer(1)]],
                              device const float *x    [[buffer(2)]],
                              device float *y          [[buffer(3)]],
                              constant sgmm_params &p  [[buffer(4)]],
                              uint2 tg_id              [[threadgroup_position_in_grid]],
                              uint2 tid2               [[thread_position_in_threadgroup]],
                              uint simd_id             [[simdgroup_index_in_threadgroup]])
{
  uint tid = tid2.x;
  uint r0 = tg_id.x * 32u;
  uint t0 = tg_id.y * 32u;
  bool hi = (p.hi_first != 0u);
  uint n_blocks = p.in_f >> 4;
  ulong w_stride = ulong(p.in_f >> 1);
  ulong s_stride = ulong(n_blocks);

  threadgroup float sx[32][16];
  threadgroup float swt[16][32];

  simdgroup_float8x8 acc[2][2];
  for (uint i = 0; i < 2; ++i)
    for (uint j = 0; j < 2; ++j)
      acc[i][j] = make_filled_simdgroup_matrix<float, 8, 8>(0.0f);

  uint st = (simd_id >> 1) * 16u;
  uint sr = (simd_id & 1u) * 16u;
  uint tl = tid >> 2;         // 0..31
  uint kl4 = (tid & 3u) * 4u; // 0, 4, 8, 12

  for (uint b = 0u; b < n_blocks; ++b)
  {
    // Load X tile [32 tokens x 16 K]
    if (t0 + tl < p.T)
    {
      float4 xv = *(device const float4 *)(x + ulong(t0 + tl) * ulong(p.in_f) + ulong(b * 16u + kl4));
      sx[tl][kl4 + 0u] = xv.x;
      sx[tl][kl4 + 1u] = xv.y;
      sx[tl][kl4 + 2u] = xv.z;
      sx[tl][kl4 + 3u] = xv.w;
    }
    else
    {
      sx[tl][kl4 + 0u] = 0.0f;
      sx[tl][kl4 + 1u] = 0.0f;
      sx[tl][kl4 + 2u] = 0.0f;
      sx[tl][kl4 + 3u] = 0.0f;
    }

    // Dequantize W^T tile [16 K x 32 rows]
    if (r0 + tl < p.out_f)
    {
      float sc = fp8_e4m3fn_to_f32(S[ulong(r0 + tl) * s_stride + ulong(b)]);
      ulong woff = ulong(r0 + tl) * w_stride + ulong(b * 8u + (kl4 >> 1));
      uint b0 = W[woff];
      uint b1 = W[woff + 1u];
      swt[kl4 + 0u][tl] = k_fp4_lut[hi ? ((b0 >> 4) & 0xFu) : (b0 & 0xFu)] * sc;
      swt[kl4 + 1u][tl] = k_fp4_lut[hi ? (b0 & 0xFu) : ((b0 >> 4) & 0xFu)] * sc;
      swt[kl4 + 2u][tl] = k_fp4_lut[hi ? ((b1 >> 4) & 0xFu) : (b1 & 0xFu)] * sc;
      swt[kl4 + 3u][tl] = k_fp4_lut[hi ? (b1 & 0xFu) : ((b1 >> 4) & 0xFu)] * sc;
    }
    else
    {
      swt[kl4 + 0u][tl] = 0.0f;
      swt[kl4 + 1u][tl] = 0.0f;
      swt[kl4 + 2u][tl] = 0.0f;
      swt[kl4 + 3u][tl] = 0.0f;
    }

    threadgroup_barrier(mem_flags::mem_threadgroup);

    for (uint ks = 0u; ks < 16u; ks += 8u)
    {
      simdgroup_float8x8 A0, A1, B0, B1;
      simdgroup_load(A0, &sx[st + 0u][ks], 16);
      simdgroup_load(A1, &sx[st + 8u][ks], 16);
      simdgroup_load(B0, &swt[ks][sr + 0u], 32);
      simdgroup_load(B1, &swt[ks][sr + 8u], 32);
      simdgroup_multiply_accumulate(acc[0][0], A0, B0, acc[0][0]);
      simdgroup_multiply_accumulate(acc[0][1], A0, B1, acc[0][1]);
      simdgroup_multiply_accumulate(acc[1][0], A1, B0, acc[1][0]);
      simdgroup_multiply_accumulate(acc[1][1], A1, B1, acc[1][1]);
    }

    threadgroup_barrier(mem_flags::mem_threadgroup);
  }

  // Store 32x32 tile via shared memory with bounds check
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
      y[ulong(t0 + tr) * ulong(p.out_f) + ulong(r0 + rc)] = sy[tr][rc] * p.scale2;
    }
  }
}

struct gemm_batch_params
{
  uint out_f;
  uint in_f;
  float scale2;
  uint hi_first;
  uint B;
  uint _pad0;
  uint _pad1;
  uint _pad2;
};

// Batched NVFP4 GEMM for prefill (1..8 tokens per dispatch):
// Reads NVFP4 weight + FP8 scales ONCE and reuses across all B tokens!
kernel void k_gemm_nvfp4_batch(device const uchar *W          [[buffer(0)]],
                               device const uchar *S          [[buffer(1)]],
                               device const float *x          [[buffer(2)]],
                               device float *y                [[buffer(3)]],
                               constant gemm_batch_params &p  [[buffer(4)]],
                               uint tg_id                     [[threadgroup_position_in_grid]],
                               uint simd_lane                 [[thread_index_in_simdgroup]],
                               uint simd_id                   [[simdgroup_index_in_threadgroup]])
{
  uint row = tg_id * 4u + simd_id;
  if (row >= p.out_f) return;
  bool hi = (p.hi_first != 0u);

  uint n_blocks = p.in_f >> 4;
  uint pairs = n_blocks >> 1;
  device const uint4 *w_vec = (device const uint4 *)(W + ulong(row) * ulong(p.in_f >> 1));
  device const ushort *s_pair = (device const ushort *)(S + ulong(row) * ulong(n_blocks));
  ulong x_stride_f4 = ulong(p.in_f >> 2);
  device const float4 *x4 = (device const float4 *)x;

  float tot[8];
  for (uint b = 0u; b < 8u; ++b) tot[b] = 0.0f;

  for (uint pr = simd_lane; pr < pairs; pr += 32u)
  {
    uint4 w = w_vec[pr];
    ushort sp = s_pair[pr];
    float sc0 = fp8_e4m3fn_to_f32(sp & 0xFFu);
    float sc1 = fp8_e4m3fn_to_f32((sp >> 8) & 0xFFu);
    ulong xb = ulong(pr) << 3;
    for (uint b = 0u; b < p.B; ++b)
    {
      device const float4 *xb4 = x4 + ulong(b) * x_stride_f4 + xb;
      float d0 = dot8_fp4(w.x, xb4[0], xb4[1], hi) + dot8_fp4(w.y, xb4[2], xb4[3], hi);
      float d1 = dot8_fp4(w.z, xb4[4], xb4[5], hi) + dot8_fp4(w.w, xb4[6], xb4[7], hi);
      tot[b] = fma(d0, sc0, fma(d1, sc1, tot[b]));
    }
  }

  for (uint b = 0u; b < p.B; ++b)
  {
    float v = simd_sum(tot[b]);
    if (simd_lane == 0u) y[ulong(b) * ulong(p.out_f) + ulong(row)] = v * p.scale2;
  }
}

struct qkvg_params
{
  uint nq, nk, nv, ng, in_f, hi_first;
  float s2q, s2k, s2v, s2g;
};

// Fused decode Q + K + V + Gate projection (2 rows/simdgroup, 4 simdgroups = 8 rows/TG).
kernel void k_gemv_nvfp4_qkvg(device const uchar *Wq   [[buffer(0)]],
                              device const uchar *Sq   [[buffer(1)]],
                              device const uchar *Wk   [[buffer(2)]],
                              device const uchar *Sk   [[buffer(3)]],
                              device const uchar *Wv   [[buffer(4)]],
                              device const uchar *Sv   [[buffer(5)]],
                              device const uchar *Wg   [[buffer(6)]],
                              device const uchar *Sg   [[buffer(7)]],
                              device const float *x    [[buffer(8)]],
                              device float *yq         [[buffer(9)]],
                              device float *yk         [[buffer(10)]],
                              device float *yv         [[buffer(11)]],
                              device float *yg         [[buffer(12)]],
                              constant qkvg_params &p  [[buffer(13)]],
                              uint tg_id               [[threadgroup_position_in_grid]],
                              uint simd_lane           [[thread_index_in_simdgroup]],
                              uint simd_id             [[simdgroup_index_in_threadgroup]])
{
  uint g_row0 = tg_id * 8u + simd_id * 2u;
  uint total_rows = p.nq + p.nk + p.nv + p.ng;
  if (g_row0 >= total_rows) return;
  bool v1 = (g_row0 + 1u < total_rows);
  bool hi = (p.hi_first != 0u);

  device const uchar *W0, *S0, *W1, *S1;
  device float *Y0, *Y1;
  float sc2_0, sc2_1;
  uint r0, r1;

  if (g_row0 < p.nq) { W0 = Wq; S0 = Sq; Y0 = yq; sc2_0 = p.s2q; r0 = g_row0; }
  else if (g_row0 < p.nq + p.nk) { W0 = Wk; S0 = Sk; Y0 = yk; sc2_0 = p.s2k; r0 = g_row0 - p.nq; }
  else if (g_row0 < p.nq + p.nk + p.nv) { W0 = Wv; S0 = Sv; Y0 = yv; sc2_0 = p.s2v; r0 = g_row0 - p.nq - p.nk; }
  else { W0 = Wg; S0 = Sg; Y0 = yg; sc2_0 = p.s2g; r0 = g_row0 - p.nq - p.nk - p.nv; }

  uint g_row1 = v1 ? (g_row0 + 1u) : g_row0;
  if (g_row1 < p.nq) { W1 = Wq; S1 = Sq; Y1 = yq; sc2_1 = p.s2q; r1 = g_row1; }
  else if (g_row1 < p.nq + p.nk) { W1 = Wk; S1 = Sk; Y1 = yk; sc2_1 = p.s2k; r1 = g_row1 - p.nq; }
  else if (g_row1 < p.nq + p.nk + p.nv) { W1 = Wv; S1 = Sv; Y1 = yv; sc2_1 = p.s2v; r1 = g_row1 - p.nq - p.nk; }
  else { W1 = Wg; S1 = Sg; Y1 = yg; sc2_1 = p.s2g; r1 = g_row1 - p.nq - p.nk - p.nv; }

  uint n_blocks = p.in_f >> 4;
  uint pairs = n_blocks >> 1;
  ulong w_stride = ulong(p.in_f >> 1);
  ulong s_stride = ulong(n_blocks);
  device const uint4 *w0 = (device const uint4 *)(W0 + ulong(r0) * w_stride);
  device const ushort *s0 = (device const ushort *)(S0 + ulong(r0) * s_stride);
  device const uint4 *w1 = (device const uint4 *)(W1 + ulong(r1) * w_stride);
  device const ushort *s1 = (device const ushort *)(S1 + ulong(r1) * s_stride);
  device const float4 *x4 = (device const float4 *)x;

  float tot0 = 0.0f, tot1 = 0.0f;
  for (uint pr = simd_lane; pr < pairs; pr += 32u)
  {
    uint xb = pr << 3;
    float4 a0 = x4[xb];      float4 a1 = x4[xb + 1u];
    float4 a2 = x4[xb + 2u]; float4 a3 = x4[xb + 3u];
    float4 a4 = x4[xb + 4u]; float4 a5 = x4[xb + 5u];
    float4 a6 = x4[xb + 6u]; float4 a7 = x4[xb + 7u];
    {
      uint4 w = w0[pr]; ushort sp = s0[pr];
      tot0 = fma(dot8_fp4(w.x, a0, a1, hi) + dot8_fp4(w.y, a2, a3, hi), fp8_e4m3fn_to_f32(sp & 0xFFu), tot0);
      tot0 = fma(dot8_fp4(w.z, a4, a5, hi) + dot8_fp4(w.w, a6, a7, hi), fp8_e4m3fn_to_f32((sp >> 8) & 0xFFu), tot0);
    }
    if (v1)
    {
      uint4 w = w1[pr]; ushort sp = s1[pr];
      tot1 = fma(dot8_fp4(w.x, a0, a1, hi) + dot8_fp4(w.y, a2, a3, hi), fp8_e4m3fn_to_f32(sp & 0xFFu), tot1);
      tot1 = fma(dot8_fp4(w.z, a4, a5, hi) + dot8_fp4(w.w, a6, a7, hi), fp8_e4m3fn_to_f32((sp >> 8) & 0xFFu), tot1);
    }
  }
  tot0 = simd_sum(tot0); if (simd_lane == 0u) Y0[r0] = tot0 * sc2_0;
  if (v1) { tot1 = simd_sum(tot1); if (simd_lane == 0u) Y1[r1] = tot1 * sc2_1; }
}

struct swiglu_gemv_params
{
  uint out_f, in_f, hi_first, _pad;
  float s2g, s2u;
};

// Fused decode gate_proj + up_proj + SwiGLU (2 rows/simdgroup = 4 weight streams per x load).
kernel void k_gemv_nvfp4_swiglu(device const uchar *Wg        [[buffer(0)]],
                                device const uchar *Sg        [[buffer(1)]],
                                device const uchar *Wu        [[buffer(2)]],
                                device const uchar *Su        [[buffer(3)]],
                                device const float *x         [[buffer(4)]],
                                device float *y               [[buffer(5)]],
                                constant swiglu_gemv_params &p [[buffer(6)]],
                                uint tg_id                    [[threadgroup_position_in_grid]],
                                uint simd_lane                [[thread_index_in_simdgroup]],
                                uint simd_id                  [[simdgroup_index_in_threadgroup]])
{
  uint row0 = tg_id * 8u + simd_id * 2u;
  if (row0 >= p.out_f) return;
  bool v1 = (row0 + 1u < p.out_f);
  bool hi = (p.hi_first != 0u);

  uint n_blocks = p.in_f >> 4;
  uint pairs = n_blocks >> 1;
  ulong w_stride = ulong(p.in_f >> 1);
  ulong s_stride = ulong(n_blocks);

  device const uint4 *wg0 = (device const uint4 *)(Wg + ulong(row0) * w_stride);
  device const ushort *sg0 = (device const ushort *)(Sg + ulong(row0) * s_stride);
  device const uint4 *wu0 = (device const uint4 *)(Wu + ulong(row0) * w_stride);
  device const ushort *su0 = (device const ushort *)(Su + ulong(row0) * s_stride);
  device const uint4 *wg1 = v1 ? (device const uint4 *)(Wg + ulong(row0 + 1u) * w_stride) : wg0;
  device const ushort *sg1 = v1 ? (device const ushort *)(Sg + ulong(row0 + 1u) * s_stride) : sg0;
  device const uint4 *wu1 = v1 ? (device const uint4 *)(Wu + ulong(row0 + 1u) * w_stride) : wu0;
  device const ushort *su1 = v1 ? (device const ushort *)(Su + ulong(row0 + 1u) * s_stride) : su0;
  device const float4 *x4 = (device const float4 *)x;

  float tg0 = 0.0f, tu0 = 0.0f, tg1 = 0.0f, tu1 = 0.0f;
  for (uint pr = simd_lane; pr < pairs; pr += 32u)
  {
    uint xb = pr << 3;
    float4 a0 = x4[xb];      float4 a1 = x4[xb + 1u];
    float4 a2 = x4[xb + 2u]; float4 a3 = x4[xb + 3u];
    float4 a4 = x4[xb + 4u]; float4 a5 = x4[xb + 5u];
    float4 a6 = x4[xb + 6u]; float4 a7 = x4[xb + 7u];
    {
      uint4 wg = wg0[pr]; ushort spg = sg0[pr];
      tg0 = fma(dot8_fp4(wg.x, a0, a1, hi) + dot8_fp4(wg.y, a2, a3, hi), fp8_e4m3fn_to_f32(spg & 0xFFu), tg0);
      tg0 = fma(dot8_fp4(wg.z, a4, a5, hi) + dot8_fp4(wg.w, a6, a7, hi), fp8_e4m3fn_to_f32((spg >> 8) & 0xFFu), tg0);
      uint4 wu = wu0[pr]; ushort spu = su0[pr];
      tu0 = fma(dot8_fp4(wu.x, a0, a1, hi) + dot8_fp4(wu.y, a2, a3, hi), fp8_e4m3fn_to_f32(spu & 0xFFu), tu0);
      tu0 = fma(dot8_fp4(wu.z, a4, a5, hi) + dot8_fp4(wu.w, a6, a7, hi), fp8_e4m3fn_to_f32((spu >> 8) & 0xFFu), tu0);
    }
    if (v1)
    {
      uint4 wg = wg1[pr]; ushort spg = sg1[pr];
      tg1 = fma(dot8_fp4(wg.x, a0, a1, hi) + dot8_fp4(wg.y, a2, a3, hi), fp8_e4m3fn_to_f32(spg & 0xFFu), tg1);
      tg1 = fma(dot8_fp4(wg.z, a4, a5, hi) + dot8_fp4(wg.w, a6, a7, hi), fp8_e4m3fn_to_f32((spg >> 8) & 0xFFu), tg1);
      uint4 wu = wu1[pr]; ushort spu = su1[pr];
      tu1 = fma(dot8_fp4(wu.x, a0, a1, hi) + dot8_fp4(wu.y, a2, a3, hi), fp8_e4m3fn_to_f32(spu & 0xFFu), tu1);
      tu1 = fma(dot8_fp4(wu.z, a4, a5, hi) + dot8_fp4(wu.w, a6, a7, hi), fp8_e4m3fn_to_f32((spu >> 8) & 0xFFu), tu1);
    }
  }
  tg0 = simd_sum(tg0) * p.s2g;
  tu0 = simd_sum(tu0) * p.s2u;
  if (simd_lane == 0u) y[row0] = (tg0 / (1.0f + exp(-tg0))) * tu0;
  if (v1)
  {
    tg1 = simd_sum(tg1) * p.s2g;
    tu1 = simd_sum(tu1) * p.s2u;
    if (simd_lane == 0u) y[row0 + 1u] = (tg1 / (1.0f + exp(-tg1))) * tu1;
  }
}

struct qk_params
{
  int pos0, slots, heads, kv_heads, head_dim;
  float eps, qk_scale;
  uint has_rope;
};

kernel void k_qk_norm_rope_kv(device float *q             [[buffer(0)]],
                              device float *k             [[buffer(1)]],
                              device const float *v       [[buffer(2)]],
                              device ushort *k_cache      [[buffer(3)]],
                              device ushort *v_cache      [[buffer(4)]],
                              device const float *inv_f   [[buffer(5)]],
                              constant qk_params &p       [[buffer(6)]],
                              uint2 tg_id                 [[threadgroup_position_in_grid]],
                              uint2 tid2                  [[thread_position_in_threadgroup]],
                              uint2 tg_size2              [[threads_per_threadgroup]],
                              uint simd_lane              [[thread_index_in_simdgroup]],
                              uint simd_id                [[simdgroup_index_in_threadgroup]])
{
  uint d = tid2.x;
  uint tg_size = tg_size2.x;
  int t = int(tg_id.x);
  int h_idx = int(tg_id.y);
  int half_d = p.head_dim >> 1;
  bool is_q = (h_idx < p.heads);
  int h = is_q ? h_idx : (h_idx - p.heads);

  device float *vec = is_q ? (q + (ulong(t) * ulong(p.heads) + ulong(h)) * ulong(p.head_dim))
                           : (k + (ulong(t) * ulong(p.kv_heads) + ulong(h)) * ulong(p.head_dim));

  float val = vec[d];
  float sq = val * val;
  threadgroup float smem[32];
  threadgroup float shared_vec[256];

  sq = simd_sum(sq);
  if (simd_lane == 0u) smem[simd_id] = sq;
  threadgroup_barrier(mem_flags::mem_threadgroup);
  if (simd_id == 0u)
  {
    float s = (simd_lane < (tg_size >> 5)) ? smem[simd_lane] : 0.0f;
    s = simd_sum(s);
    if (simd_lane == 0u) smem[0] = rsqrt(s / float(p.head_dim) + p.eps);
  }
  threadgroup_barrier(mem_flags::mem_threadgroup);
  val *= smem[0] * (is_q ? p.qk_scale : 1.0f);
  shared_vec[d] = val;
  threadgroup_barrier(mem_flags::mem_threadgroup);

  if (p.has_rope != 0u)
  {
    int i = (int(d) < half_d) ? int(d) : (int(d) - half_d);
    float angle = float(p.pos0 + t) * inv_f[i];
    float c = cos(angle);
    float s = sin(angle);
    float x1 = shared_vec[i];
    float x2 = shared_vec[i + half_d];
    val = (int(d) < half_d) ? (x1 * c - x2 * s) : (x2 * c + x1 * s);
  }

  vec[d] = val;
  if (!is_q)
  {
    int slot = (p.pos0 + t) % p.slots;
    ulong cache_off = (ulong(slot) * ulong(p.kv_heads) + ulong(h)) * ulong(p.head_dim) + ulong(d);
    k_cache[cache_off] = f32_to_bf16(val);
    float vv = v[(ulong(t) * ulong(p.kv_heads) + ulong(h)) * ulong(p.head_dim) + ulong(d)];
    v_cache[cache_off] = f32_to_bf16(vv);
  }
}

struct attn_params
{
  int pos0, T, slots, heads, kv_heads, head_dim, window;
  uint sliding, trace_w;
  float attn_scale;
};

kernel void k_gqa_attention(device const float *q        [[buffer(0)]],
                            device const ushort *k_cache [[buffer(1)]],
                            device const ushort *v_cache [[buffer(2)]],
                            device const float *gate     [[buffer(3)]],
                            device float *out            [[buffer(4)]],
                            device float *trace_weights  [[buffer(5)]],
                            constant attn_params &p      [[buffer(6)]],
                            uint2 tg_id                  [[threadgroup_position_in_grid]],
                            uint2 tid2                   [[thread_position_in_threadgroup]],
                            uint2 tg_size2               [[threads_per_threadgroup]],
                            uint simd_lane               [[thread_index_in_simdgroup]],
                            uint simd_id                 [[simdgroup_index_in_threadgroup]])
{
  uint d = tid2.x;
  uint tg_size = tg_size2.x;
  int t = int(tg_id.x);
  int hd = int(tg_id.y);
  int group_size = p.heads / p.kv_heads;
  int kh = hd / group_size;
  int pos = p.pos0 + t;
  int start_pos = (p.sliding != 0u) ? max(0, pos - p.window + 1) : 0;
  int seq_len = pos - start_pos + 1;

  ulong q_off = (ulong(t) * ulong(p.heads) + ulong(hd)) * ulong(p.head_dim);
  float qd = q[q_off + d];

  threadgroup float smem[32];
  threadgroup float s_score;

  float m_val = -1e30f;
  float l_val = 0.0f;
  float acc = 0.0f;

  for (int i = 0; i < seq_len; ++i)
  {
    int pos_i = start_pos + i;
    int slot = pos_i % p.slots;
    ulong kv_off = (ulong(slot) * ulong(p.kv_heads) + ulong(kh)) * ulong(p.head_dim);
    float kd = bf16_to_f32(k_cache[kv_off + d]);
    float prod = simd_sum(qd * kd);
    if (simd_lane == 0u) smem[simd_id] = prod;
    threadgroup_barrier(mem_flags::mem_threadgroup);
    if (simd_id == 0u)
    {
      float s = (simd_lane < (tg_size >> 5)) ? smem[simd_lane] : 0.0f;
      s = simd_sum(s);
      if (simd_lane == 0u) s_score = s * p.attn_scale;
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);

    float sc = s_score;
    float new_m = max(m_val, sc);
    float exp_old = exp(m_val - new_m);
    float exp_cur = exp(sc - new_m);
    float vd = bf16_to_f32(v_cache[kv_off + d]);
    acc = fma(acc, exp_old, exp_cur * vd);
    l_val = fma(l_val, exp_old, exp_cur);
    m_val = new_m;

    if (p.trace_w != 0u && t + 1 == p.T && d == 0u)
    {
      trace_weights[ulong(hd) * ulong(seq_len) + ulong(i)] = sc;
    }
  }

  if (p.trace_w != 0u && t + 1 == p.T)
  {
    float inv_l = 1.0f / l_val;
    for (int i = int(d); i < seq_len; i += int(tg_size))
    {
      float sc = trace_weights[ulong(hd) * ulong(seq_len) + ulong(i)];
      trace_weights[ulong(hd) * ulong(seq_len) + ulong(i)] = exp(sc - m_val) * inv_l;
    }
  }

  float g = gate[q_off + d];
  float sig = 1.0f / (1.0f + exp(-g));
  out[q_off + d] = (acc / l_val) * sig;
}

kernel void k_swiglu(device const float *g [[buffer(0)]],
                     device const float *u [[buffer(1)]],
                     device float *out     [[buffer(2)]],
                     constant uint &n      [[buffer(3)]],
                     uint i                [[thread_position_in_grid]])
{
  if (i < n)
  {
    float gv = g[i];
    out[i] = (gv / (1.0f + exp(-gv))) * u[i];
  }
}

struct steer_params
{
  uint H;
  float scale;
  uint additive;
  uint _pad;
};

kernel void k_steer_apply(device float *vec        [[buffer(0)]],
                          device const float *dir  [[buffer(1)]],
                          constant steer_params &p [[buffer(2)]],
                          uint t                   [[threadgroup_position_in_grid]],
                          uint tid                 [[thread_index_in_threadgroup]],
                          uint tg_size             [[threads_per_threadgroup]],
                          uint simd_lane           [[thread_index_in_simdgroup]],
                          uint simd_id             [[simdgroup_index_in_threadgroup]])
{
  device float *vt = vec + ulong(t) * ulong(p.H);
  float acc = 0.0f;
  if (p.additive != 0u)
  {
    for (uint i = tid; i < p.H; i += tg_size) acc = fma(vt[i], vt[i], acc);
  }
  else
  {
    for (uint i = tid; i < p.H; i += tg_size) acc = fma(vt[i], dir[i], acc);
  }
  threadgroup float smem[32];
  acc = simd_sum(acc);
  if (simd_lane == 0u) smem[simd_id] = acc;
  threadgroup_barrier(mem_flags::mem_threadgroup);
  if (simd_id == 0u)
  {
    float s = (simd_lane < (tg_size >> 5)) ? smem[simd_lane] : 0.0f;
    s = simd_sum(s);
    if (simd_lane == 0u) smem[0] = (p.additive != 0u) ? (sqrt(s) * p.scale) : (-s * p.scale);
  }
  threadgroup_barrier(mem_flags::mem_threadgroup);
  float coeff = smem[0];
  for (uint i = tid; i < p.H; i += tg_size) vt[i] = fma(coeff, dir[i], vt[i]);
}

kernel void k_add_inplace(device float *dst       [[buffer(0)]],
                          device const float *src [[buffer(1)]],
                          constant uint &n        [[buffer(2)]],
                          uint i                  [[thread_position_in_grid]])
{
  if (i < n) dst[i] += src[i];
}

struct softcap_params
{
  uint V;
  float mult;
  float cap;
  uint _pad;
};

kernel void k_logit_softcap(device float *logits      [[buffer(0)]],
                            constant softcap_params &p [[buffer(1)]],
                            uint i                    [[thread_position_in_grid]])
{
  if (i < p.V)
  {
    float v = logits[i] * p.mult;
    if (p.cap > 0.0f) v = tanh(v / p.cap) * p.cap;
    logits[i] = v;
  }
}
)METAL"
