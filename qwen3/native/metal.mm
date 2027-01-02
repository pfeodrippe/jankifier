// Qwen3 Apple Silicon Metal backend implementing native/metal_abi.h (pure C ABI).
// Zero-copy wraps 16 KiB-aligned Q4_64 weights from the mmap'd .qwen3 file into
// MTLResourceStorageModeShared buffers and encodes all layers into a single
// Metal command buffer per forward pass.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

#include "metal_abi.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <string>
#include <unistd.h>
#include <vector>

namespace
{
  char const *const k_metal_source =
#include "kernels.metal"
  ;

  void set_err(char *buf, size_t cap, char const *what, char const *detail)
  {
    if(buf && cap > 0) std::snprintf(buf, cap, "%s: %s", what, detail ? detail : "unknown");
  }

  struct embed_params { uint32_t H, _p0, _p1, _p2; };
  struct norm_params  { uint32_t H; float eps; uint32_t _p0, _p1; };
  struct gemv_params  { uint32_t out_f, in_f, add_out, _p1; };
  struct qkv_params   { uint32_t nq, nk, nv, in_f; };
  struct qkv_sg8_params { uint32_t nq, nk, nv, in_f, T, _p0, _p1, _p2; };
  struct batch_params { uint32_t out_f, in_f, B, add_out; };
  struct sgmm_params  { uint32_t out_f, in_f, T, add_out; };
  struct qk_params    { int32_t pos0, heads, kv_heads, head_dim; float eps; uint32_t _p0, _p1, _p2; };
  struct attn_params  { int32_t pos0, T, heads, kv_heads, head_dim; float attn_scale; uint32_t _p0, _p1; };
  struct steer_params { uint32_t H; float scale; uint32_t additive, _p0; };

  struct metal_q4
  {
    id<MTLBuffer> w{ nil };
    id<MTLBuffer> p{ nil };
    int32_t out_f{};
    int32_t in_f{};
  };

  struct metal_layer
  {
    id<MTLBuffer> input_ln{ nil };
    id<MTLBuffer> post_attn_ln{ nil };
    id<MTLBuffer> q_norm{ nil };
    id<MTLBuffer> k_norm{ nil };
    metal_q4 q_proj, k_proj, v_proj, o_proj;
    metal_q4 mlp_gate, mlp_up, mlp_down;
  };

  id<MTLBuffer> wrap_or_copy(id<MTLDevice> dev, void const *ptr, size_t bytes,
                             uintptr_t map_begin, uintptr_t map_end, size_t page)
  {
    auto const addr = reinterpret_cast<uintptr_t>(ptr);
    size_t const aligned_len = (bytes + page - 1) & ~(page - 1);
    if(map_begin != 0 && addr >= map_begin && (addr % page) == 0 && (addr + aligned_len) <= map_end && aligned_len > 0)
    {
      id<MTLBuffer> b = [dev newBufferWithBytesNoCopy:const_cast<void *>(ptr)
                                               length:aligned_len
                                              options:MTLResourceStorageModeShared
                                          deallocator:nil];
      if(b) return b;
    }
    return [dev newBufferWithBytes:ptr length:std::max<size_t>(bytes, 4) options:MTLResourceStorageModeShared];
  }

  metal_q4 make_q4(id<MTLDevice> dev, qwen3_q4_desc const &d, uintptr_t mb, uintptr_t me, size_t pg)
  {
    metal_q4 out;
    out.w = wrap_or_copy(dev, d.weight, d.weight_bytes, mb, me, pg);
    out.p = wrap_or_copy(dev, d.params, d.params_bytes, mb, me, pg);
    out.out_f = d.out_features;
    out.in_f = d.in_features;
    return out;
  }
}

struct qwen3_metal_backend
{
  id<MTLDevice> device{ nil };
  id<MTLCommandQueue> queue{ nil };
  id<MTLLibrary> lib{ nil };

  id<MTLComputePipelineState> p_embed_q4{ nil };
  id<MTLComputePipelineState> p_rmsnorm{ nil };
  id<MTLComputePipelineState> p_gemv_q4{ nil };
  id<MTLComputePipelineState> p_gemv_q4_qkv{ nil };
  id<MTLComputePipelineState> p_gemv_q4_swiglu{ nil };
  id<MTLComputePipelineState> p_gemm_q4_b[9]{ nil };        // index 2..8
  id<MTLComputePipelineState> p_gemm_q4_qkv_b[9]{ nil };    // index 2..8
  id<MTLComputePipelineState> p_gemm_q4_swiglu_b[9]{ nil }; // index 2..8
  id<MTLComputePipelineState> p_gemm_q4_sg8{ nil };
  id<MTLComputePipelineState> p_gemm_q4_qkv_sg8{ nil };
  id<MTLComputePipelineState> p_gemm_q4_swiglu_sg8{ nil };
  id<MTLComputePipelineState> p_gemm_q4_sgmm{ nil };
  id<MTLComputePipelineState> p_qk_norm_rope_kv{ nil };
  id<MTLComputePipelineState> p_gqa_attention{ nil };
  id<MTLComputePipelineState> p_swiglu{ nil };
  id<MTLComputePipelineState> p_add_inplace{ nil };
  id<MTLComputePipelineState> p_steer_apply{ nil };

  std::string name;
  size_t vram_total{};
  int32_t layers{}, hidden{}, intermediate{}, vocab{}, heads{}, kv_heads{}, head_dim{};
  float rms_norm_eps{}, rope_theta{};

  metal_q4 embed;
  id<MTLBuffer> out_norm{ nil };
  metal_q4 lm_head;
  id<MTLBuffer> inv_freq{ nil };
  std::vector<metal_layer> layer_w;

  static constexpr int32_t max_chunk = 64;
  id<MTLBuffer> d_tok_ids{ nil };
  id<MTLBuffer> d_x{ nil };
  id<MTLBuffer> d_h{ nil };
  id<MTLBuffer> d_o{ nil };
  id<MTLBuffer> d_q{ nil };
  id<MTLBuffer> d_k{ nil };
  id<MTLBuffer> d_v{ nil };
  id<MTLBuffer> d_attn_out{ nil };
  id<MTLBuffer> d_mlp_g{ nil };
  id<MTLBuffer> d_mlp_u{ nil };
  id<MTLBuffer> d_logits{ nil };
};

struct qwen3_metal_session
{
  int32_t context{};
  int32_t layers{};
  int32_t kv_heads{};
  int32_t head_dim{};
  std::vector<id<MTLBuffer>> k_cache;
  std::vector<id<MTLBuffer>> v_cache;
  uint64_t synced_steering_version{};
  struct gpu_steer
  {
    id<MTLBuffer> d_attn{ nil };
    id<MTLBuffer> d_ffn{ nil };
  };
  std::vector<gpu_steer> steering;
};

namespace
{
  void encode_linear(qwen3_metal_backend *b, id<MTLComputeCommandEncoder> enc,
                     metal_q4 const &lin, id<MTLBuffer> x, id<MTLBuffer> y, int32_t T, bool add_out = false)
  {
    uint32_t ao = add_out ? 1u : 0u;
    if(T == 1)
    {
      gemv_params gp{ static_cast<uint32_t>(lin.out_f), static_cast<uint32_t>(lin.in_f), ao, 0 };
      [enc setComputePipelineState:b->p_gemv_q4];
      [enc setBuffer:lin.w offset:0 atIndex:0];
      [enc setBuffer:lin.p offset:0 atIndex:1];
      [enc setBuffer:x offset:0 atIndex:2];
      [enc setBuffer:y offset:0 atIndex:3];
      [enc setBytes:&gp length:sizeof(gp) atIndex:4];
      NSUInteger tgs = static_cast<NSUInteger>((lin.out_f + 7) / 8);
      [enc dispatchThreadgroups:MTLSizeMake(tgs, 1, 1) threadsPerThreadgroup:MTLSizeMake(64, 1, 1)];
    }
    else if(T <= 3)
    {
      batch_params bp{ static_cast<uint32_t>(lin.out_f), static_cast<uint32_t>(lin.in_f), static_cast<uint32_t>(T), ao };
      [enc setComputePipelineState:b->p_gemm_q4_b[T]];
      [enc setBuffer:lin.w offset:0 atIndex:0];
      [enc setBuffer:lin.p offset:0 atIndex:1];
      [enc setBuffer:x offset:0 atIndex:2];
      [enc setBuffer:y offset:0 atIndex:3];
      [enc setBytes:&bp length:sizeof(bp) atIndex:4];
      NSUInteger tgs = static_cast<NSUInteger>((lin.out_f + 3) / 4);
      [enc dispatchThreadgroups:MTLSizeMake(tgs, 1, 1) threadsPerThreadgroup:MTLSizeMake(128, 1, 1)];
    }
    else if(T <= 8)
    {
      sgmm_params sp{ static_cast<uint32_t>(lin.out_f), static_cast<uint32_t>(lin.in_f), static_cast<uint32_t>(T), ao };
      [enc setComputePipelineState:b->p_gemm_q4_sg8];
      [enc setBuffer:lin.w offset:0 atIndex:0];
      [enc setBuffer:lin.p offset:0 atIndex:1];
      [enc setBuffer:x offset:0 atIndex:2];
      [enc setBuffer:y offset:0 atIndex:3];
      [enc setBytes:&sp length:sizeof(sp) atIndex:4];
      NSUInteger gx = static_cast<NSUInteger>((lin.out_f + 31) / 32);
      [enc dispatchThreadgroups:MTLSizeMake(gx, 1, 1) threadsPerThreadgroup:MTLSizeMake(128, 1, 1)];
    }
    else
    {
      sgmm_params sp{ static_cast<uint32_t>(lin.out_f), static_cast<uint32_t>(lin.in_f), static_cast<uint32_t>(T), ao };
      [enc setComputePipelineState:b->p_gemm_q4_sgmm];
      [enc setBuffer:lin.w offset:0 atIndex:0];
      [enc setBuffer:lin.p offset:0 atIndex:1];
      [enc setBuffer:x offset:0 atIndex:2];
      [enc setBuffer:y offset:0 atIndex:3];
      [enc setBytes:&sp length:sizeof(sp) atIndex:4];
      NSUInteger gx = static_cast<NSUInteger>((lin.out_f + 31) / 32);
      NSUInteger gy = static_cast<NSUInteger>((T + 31) / 32);
      [enc dispatchThreadgroups:MTLSizeMake(gx, gy, 1) threadsPerThreadgroup:MTLSizeMake(128, 1, 1)];
    }
  }

  void encode_rmsnorm(qwen3_metal_backend *b, id<MTLComputeCommandEncoder> enc,
                      id<MTLBuffer> x, NSUInteger x_off, id<MTLBuffer> w,
                      id<MTLBuffer> y, int32_t H, int32_t T)
  {
    norm_params np{ static_cast<uint32_t>(H), b->rms_norm_eps, 0, 0 };
    [enc setComputePipelineState:b->p_rmsnorm];
    [enc setBuffer:x offset:x_off atIndex:0];
    [enc setBuffer:w offset:0 atIndex:1];
    [enc setBuffer:y offset:0 atIndex:2];
    [enc setBytes:&np length:sizeof(np) atIndex:3];
    [enc dispatchThreadgroups:MTLSizeMake(static_cast<NSUInteger>(T), 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
  }
}

extern "C" {

qwen3_metal_backend *qwen3_metal_create(qwen3_model_desc const *desc, char *err_buf, size_t err_cap)
{
  @autoreleasepool
  {
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
    if(!dev) { set_err(err_buf, err_cap, "metal", "no Metal device"); return nullptr; }
    id<MTLCommandQueue> q = [dev newCommandQueue];
    if(!q) { set_err(err_buf, err_cap, "metal", "failed to create command queue"); return nullptr; }

    NSError *err = nil;
    MTLCompileOptions *opts = [[MTLCompileOptions alloc] init];
    if(@available(macOS 15.0, *))
      opts.mathMode = MTLMathModeFast;
    else
    {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
      opts.fastMathEnabled = YES;
#pragma clang diagnostic pop
    }
    NSString *src = [NSString stringWithUTF8String:k_metal_source];
    id<MTLLibrary> lib = [dev newLibraryWithSource:src options:opts error:&err];
    if(!lib)
    {
      set_err(err_buf, err_cap, "metal compile", err ? [[err localizedDescription] UTF8String] : "unknown");
      return nullptr;
    }

    auto make_pso = [&](char const *fn_name) -> id<MTLComputePipelineState> {
      id<MTLFunction> fn = [lib newFunctionWithName:[NSString stringWithUTF8String:fn_name]];
      if(!fn) { set_err(err_buf, err_cap, "metal fn missing", fn_name); return nil; }
      NSError *pe = nil;
      id<MTLComputePipelineState> pso = [dev newComputePipelineStateWithFunction:fn error:&pe];
      if(!pso) set_err(err_buf, err_cap, fn_name, pe ? [[pe localizedDescription] UTF8String] : "pso failed");
      return pso;
    };

    auto *b = new qwen3_metal_backend();
    b->device = dev;
    b->queue = q;
    b->lib = lib;
    b->name = [[dev name] UTF8String];
    b->vram_total = static_cast<size_t>([dev recommendedMaxWorkingSetSize]);

    b->p_embed_q4        = make_pso("k_embed_q4");
    b->p_rmsnorm         = make_pso("k_rmsnorm");
    b->p_gemv_q4         = make_pso("k_gemv_q4");
    b->p_gemv_q4_qkv     = make_pso("k_gemv_q4_qkv");
    b->p_gemv_q4_swiglu  = make_pso("k_gemv_q4_swiglu");
    b->p_gemm_q4_sg8        = make_pso("k_gemm_q4_sg8");
    b->p_gemm_q4_qkv_sg8    = make_pso("k_gemm_q4_qkv_sg8");
    b->p_gemm_q4_swiglu_sg8 = make_pso("k_gemm_q4_swiglu_sg8");
    b->p_gemm_q4_sgmm       = make_pso("k_gemm_q4_sgmm");
    b->p_qk_norm_rope_kv    = make_pso("k_qk_norm_rope_kv");
    b->p_gqa_attention      = make_pso("k_gqa_attention");
    b->p_swiglu             = make_pso("k_swiglu");
    b->p_add_inplace        = make_pso("k_add_inplace");
    b->p_steer_apply        = make_pso("k_steer_apply");

    bool ok = b->p_embed_q4 && b->p_rmsnorm && b->p_gemv_q4 && b->p_gemv_q4_qkv && b->p_gemv_q4_swiglu &&
              b->p_gemm_q4_sg8 && b->p_gemm_q4_qkv_sg8 && b->p_gemm_q4_swiglu_sg8 && b->p_gemm_q4_sgmm &&
              b->p_qk_norm_rope_kv && b->p_gqa_attention &&
              b->p_swiglu && b->p_add_inplace && b->p_steer_apply;

    for(int k = 2; k <= 8; ++k)
    {
      char n1[64], n2[64], n3[64];
      std::snprintf(n1, sizeof(n1), "k_gemm_q4_b%d", k);
      std::snprintf(n2, sizeof(n2), "k_gemm_q4_qkv_b%d", k);
      std::snprintf(n3, sizeof(n3), "k_gemm_q4_swiglu_b%d", k);
      b->p_gemm_q4_b[k]        = make_pso(n1);
      b->p_gemm_q4_qkv_b[k]    = make_pso(n2);
      b->p_gemm_q4_swiglu_b[k] = make_pso(n3);
      if(!b->p_gemm_q4_b[k] || !b->p_gemm_q4_qkv_b[k] || !b->p_gemm_q4_swiglu_b[k]) ok = false;
    }

    if(!ok) { delete b; return nullptr; }

    b->layers = desc->layers;
    b->hidden = desc->hidden;
    b->intermediate = desc->intermediate;
    b->vocab = desc->vocab;
    b->heads = desc->heads;
    b->kv_heads = desc->kv_heads;
    b->head_dim = desc->head_dim;
    b->rms_norm_eps = desc->rms_norm_eps;
    b->rope_theta = desc->rope_theta;

    size_t const pg = static_cast<size_t>(sysconf(_SC_PAGESIZE));
    uintptr_t const mb = reinterpret_cast<uintptr_t>(desc->map_base);
    uintptr_t const me = mb + desc->map_size;

    b->embed    = make_q4(dev, desc->embed, mb, me, pg);
    b->out_norm = wrap_or_copy(dev, desc->out_norm, static_cast<size_t>(b->hidden) * 2, mb, me, pg);
    b->lm_head  = desc->tie_word_embeddings ? b->embed : make_q4(dev, desc->lm_head, mb, me, pg);

    int32_t halfD = b->head_dim / 2;
    std::vector<float> invf(static_cast<size_t>(halfD));
    for(int32_t i = 0; i < halfD; ++i)
      invf[static_cast<size_t>(i)] = static_cast<float>(1.0 / std::pow(static_cast<double>(b->rope_theta), static_cast<double>(2 * i) / static_cast<double>(b->head_dim)));
    b->inv_freq = [dev newBufferWithBytes:invf.data() length:invf.size() * sizeof(float) options:MTLResourceStorageModeShared];

    b->layer_w.resize(static_cast<size_t>(b->layers));
    for(int32_t i = 0; i < b->layers; ++i)
    {
      auto const &ld = desc->layer_descs[i];
      auto &ml = b->layer_w[static_cast<size_t>(i)];
      ml.input_ln     = wrap_or_copy(dev, ld.input_ln,     static_cast<size_t>(b->hidden) * 2, mb, me, pg);
      ml.post_attn_ln = wrap_or_copy(dev, ld.post_attn_ln, static_cast<size_t>(b->hidden) * 2, mb, me, pg);
      ml.q_norm       = wrap_or_copy(dev, ld.q_norm,       static_cast<size_t>(b->head_dim) * 2, mb, me, pg);
      ml.k_norm       = wrap_or_copy(dev, ld.k_norm,       static_cast<size_t>(b->head_dim) * 2, mb, me, pg);
      ml.q_proj       = make_q4(dev, ld.q_proj, mb, me, pg);
      ml.k_proj       = make_q4(dev, ld.k_proj, mb, me, pg);
      ml.v_proj       = make_q4(dev, ld.v_proj, mb, me, pg);
      ml.o_proj       = make_q4(dev, ld.o_proj, mb, me, pg);
      ml.mlp_gate     = make_q4(dev, ld.mlp_gate, mb, me, pg);
      ml.mlp_up       = make_q4(dev, ld.mlp_up, mb, me, pg);
      ml.mlp_down     = make_q4(dev, ld.mlp_down, mb, me, pg);
    }

    auto alloc_buf = [&](size_t bytes) -> id<MTLBuffer> {
      return [dev newBufferWithLength:std::max<size_t>(bytes, 16) options:MTLResourceStorageModeShared];
    };
    int32_t C = qwen3_metal_backend::max_chunk;
    b->d_tok_ids  = alloc_buf(static_cast<size_t>(C) * sizeof(int32_t));
    b->d_x        = alloc_buf(static_cast<size_t>(C) * b->hidden * sizeof(float));
    b->d_h        = alloc_buf(static_cast<size_t>(C) * b->hidden * sizeof(float));
    b->d_o        = alloc_buf(static_cast<size_t>(C) * b->hidden * sizeof(float));
    b->d_q        = alloc_buf(static_cast<size_t>(C) * b->heads * b->head_dim * sizeof(float));
    b->d_k        = alloc_buf(static_cast<size_t>(C) * b->kv_heads * b->head_dim * sizeof(float));
    b->d_v        = alloc_buf(static_cast<size_t>(C) * b->kv_heads * b->head_dim * sizeof(float));
    b->d_attn_out = alloc_buf(static_cast<size_t>(C) * b->heads * b->head_dim * sizeof(float));
    b->d_mlp_g    = alloc_buf(static_cast<size_t>(C) * b->intermediate * sizeof(float));
    b->d_mlp_u    = alloc_buf(static_cast<size_t>(C) * b->intermediate * sizeof(float));
    b->d_logits   = alloc_buf(static_cast<size_t>(16) * b->vocab * sizeof(float));

    return b;
  }
}

void qwen3_metal_destroy(qwen3_metal_backend *b)
{
  @autoreleasepool { delete b; }
}

char const *qwen3_metal_device_name(qwen3_metal_backend const *b) { return b ? b->name.c_str() : "none"; }
size_t qwen3_metal_vram_total(qwen3_metal_backend const *b) { return b ? b->vram_total : 0; }

qwen3_metal_session *qwen3_metal_session_create(qwen3_metal_backend *b, int32_t context, char *err_buf, size_t err_cap)
{
  @autoreleasepool
  {
    auto *s = new qwen3_metal_session();
    s->context = context;
    s->layers = b->layers;
    s->kv_heads = b->kv_heads;
    s->head_dim = b->head_dim;
    size_t kv_bytes = static_cast<size_t>(context) * static_cast<size_t>(b->kv_heads) * static_cast<size_t>(b->head_dim) * sizeof(uint16_t);
    s->k_cache.resize(static_cast<size_t>(b->layers));
    s->v_cache.resize(static_cast<size_t>(b->layers));
    for(int32_t l = 0; l < b->layers; ++l)
    {
      s->k_cache[static_cast<size_t>(l)] = [b->device newBufferWithLength:kv_bytes options:MTLResourceStorageModeShared];
      s->v_cache[static_cast<size_t>(l)] = [b->device newBufferWithLength:kv_bytes options:MTLResourceStorageModeShared];
      if(!s->k_cache[static_cast<size_t>(l)] || !s->v_cache[static_cast<size_t>(l)])
      {
        set_err(err_buf, err_cap, "metal kv alloc", "out of memory");
        delete s;
        return nullptr;
      }
    }
    return s;
  }
}

void qwen3_metal_session_destroy(qwen3_metal_session *s)
{
  @autoreleasepool { delete s; }
}

void qwen3_metal_session_reset(qwen3_metal_session *s)
{
  (void)s;
}

void qwen3_metal_session_copy(qwen3_metal_session *dst, qwen3_metal_session const *src, int32_t pos)
{
  if(pos <= 0) return;
  size_t bytes = static_cast<size_t>(pos) * static_cast<size_t>(src->kv_heads) * static_cast<size_t>(src->head_dim) * sizeof(uint16_t);
  for(int32_t l = 0; l < src->layers; ++l)
  {
    std::memcpy([dst->k_cache[static_cast<size_t>(l)] contents], [src->k_cache[static_cast<size_t>(l)] contents], bytes);
    std::memcpy([dst->v_cache[static_cast<size_t>(l)] contents], [src->v_cache[static_cast<size_t>(l)] contents], bytes);
  }
}

void qwen3_metal_kv_upload(qwen3_metal_session *s, int32_t layer, uint16_t const *k, uint16_t const *v, size_t elems)
{
  size_t bytes = elems * sizeof(uint16_t);
  std::memcpy([s->k_cache[static_cast<size_t>(layer)] contents], k, bytes);
  std::memcpy([s->v_cache[static_cast<size_t>(layer)] contents], v, bytes);
}

void qwen3_metal_kv_download(qwen3_metal_session const *s, int32_t layer, uint16_t *k, uint16_t *v, size_t elems)
{
  size_t bytes = elems * sizeof(uint16_t);
  std::memcpy(k, [s->k_cache[static_cast<size_t>(layer)] contents], bytes);
  std::memcpy(v, [s->v_cache[static_cast<size_t>(layer)] contents], bytes);
}

int qwen3_metal_forward(qwen3_metal_backend *b,
                        qwen3_metal_session *s,
                        int32_t const *tok_ids,
                        int32_t n,
                        int32_t pos0,
                        uint8_t const *ablate_masks,
                        qwen3_steer_desc const *steers,
                        int32_t n_steers,
                        uint64_t steer_version,
                        int32_t all_logits,
                        float *out_logits,
                        qwen3_trace_cb const *trace_cb,
                        char *err_buf,
                        size_t err_cap)
{
  @autoreleasepool
  {
    if(n <= 0) return 0;

    if(s->synced_steering_version != steer_version)
    {
      s->steering.clear();
      size_t bytes = static_cast<size_t>(b->layers) * static_cast<size_t>(b->hidden) * sizeof(float);
      s->steering.resize(static_cast<size_t>(n_steers));
      for(int32_t k = 0; k < n_steers; ++k)
      {
        s->steering[static_cast<size_t>(k)].d_attn = [b->device newBufferWithBytes:steers[k].attn_dir length:bytes options:MTLResourceStorageModeShared];
        s->steering[static_cast<size_t>(k)].d_ffn  = [b->device newBufferWithBytes:steers[k].ffn_dir  length:bytes options:MTLResourceStorageModeShared];
      }
      s->synced_steering_version = steer_version;
    }

    int32_t const max_c = all_logits ? 8 : qwen3_metal_backend::max_chunk;
    int32_t offset = 0;
    while(offset < n)
    {
      int32_t T = std::min(max_c, n - offset);
      int32_t cur_pos = pos0 + offset;
      bool is_last_chunk = (offset + T == n);
      bool want_trace = (trace_cb != nullptr && is_last_chunk);

      std::memcpy([b->d_tok_ids contents], tok_ids + offset, static_cast<size_t>(T) * sizeof(int32_t));

      id<MTLCommandBuffer> cmd = [b->queue commandBuffer];
      id<MTLComputeCommandEncoder> enc = [cmd computeCommandEncoder];

      // 1. Embedding lookup
      {
        embed_params ep{ static_cast<uint32_t>(b->hidden), 0, 0, 0 };
        [enc setComputePipelineState:b->p_embed_q4];
        [enc setBuffer:b->embed.w offset:0 atIndex:0];
        [enc setBuffer:b->embed.p offset:0 atIndex:1];
        [enc setBuffer:b->d_tok_ids offset:0 atIndex:2];
        [enc setBuffer:b->d_x offset:0 atIndex:3];
        [enc setBytes:&ep length:sizeof(ep) atIndex:4];
        [enc dispatchThreadgroups:MTLSizeMake(static_cast<NSUInteger>(T), 1, 1) threadsPerThreadgroup:MTLSizeMake(64, 1, 1)];
      }

      if(want_trace)
      {
        [enc endEncoding]; [cmd commit]; [cmd waitUntilCompleted];
        int64_t sh[2] = { 1, b->hidden };
        float const *xp = static_cast<float const *>([b->d_x contents]) + static_cast<size_t>(T - 1) * b->hidden;
        trace_cb->emit(trace_cb->ctx, "embed", 2, sh, xp, static_cast<size_t>(b->hidden));
        cmd = [b->queue commandBuffer];
        enc = [cmd computeCommandEncoder];
      }

      int32_t const nq = b->heads * b->head_dim;
      int32_t const nkv = b->kv_heads * b->head_dim;
      uint32_t const N_H = static_cast<uint32_t>(T * b->hidden);
      uint32_t const N_I = static_cast<uint32_t>(T * b->intermediate);

      for(int32_t l = 0; l < b->layers; ++l)
      {
        auto const &ml = b->layer_w[static_cast<size_t>(l)];
        uint8_t ab = ablate_masks ? ablate_masks[l] : 0;

        bool has_attn_steer = false;
        bool has_ffn_steer = false;
        for(int32_t k = 0; k < n_steers; ++k)
        {
          if(steers[k].attn_scales[l] != 0.0f) has_attn_steer = true;
          if(steers[k].ffn_scales[l]  != 0.0f) has_ffn_steer  = true;
        }

        if(!(ab & 1u))
        {
          // input_layernorm
          encode_rmsnorm(b, enc, b->d_x, 0, ml.input_ln, b->d_h, b->hidden, T);

          // Q, K, V projections
          if(T == 1)
          {
            qkv_params qp{ static_cast<uint32_t>(nq), static_cast<uint32_t>(nkv), static_cast<uint32_t>(nkv), static_cast<uint32_t>(b->hidden) };
            [enc setComputePipelineState:b->p_gemv_q4_qkv];
            [enc setBuffer:ml.q_proj.w offset:0 atIndex:0];
            [enc setBuffer:ml.q_proj.p offset:0 atIndex:1];
            [enc setBuffer:ml.k_proj.w offset:0 atIndex:2];
            [enc setBuffer:ml.k_proj.p offset:0 atIndex:3];
            [enc setBuffer:ml.v_proj.w offset:0 atIndex:4];
            [enc setBuffer:ml.v_proj.p offset:0 atIndex:5];
            [enc setBuffer:b->d_h offset:0 atIndex:6];
            [enc setBuffer:b->d_q offset:0 atIndex:7];
            [enc setBuffer:b->d_k offset:0 atIndex:8];
            [enc setBuffer:b->d_v offset:0 atIndex:9];
            [enc setBytes:&qp length:sizeof(qp) atIndex:10];
            NSUInteger tgs = static_cast<NSUInteger>((nq + 2 * nkv + 7) / 8);
            [enc dispatchThreadgroups:MTLSizeMake(tgs, 1, 1) threadsPerThreadgroup:MTLSizeMake(64, 1, 1)];
          }
          else if(T <= 3)
          {
            qkv_params qp{ static_cast<uint32_t>(nq), static_cast<uint32_t>(nkv), static_cast<uint32_t>(nkv), static_cast<uint32_t>(b->hidden) };
            [enc setComputePipelineState:b->p_gemm_q4_qkv_b[T]];
            [enc setBuffer:ml.q_proj.w offset:0 atIndex:0];
            [enc setBuffer:ml.q_proj.p offset:0 atIndex:1];
            [enc setBuffer:ml.k_proj.w offset:0 atIndex:2];
            [enc setBuffer:ml.k_proj.p offset:0 atIndex:3];
            [enc setBuffer:ml.v_proj.w offset:0 atIndex:4];
            [enc setBuffer:ml.v_proj.p offset:0 atIndex:5];
            [enc setBuffer:b->d_h offset:0 atIndex:6];
            [enc setBuffer:b->d_q offset:0 atIndex:7];
            [enc setBuffer:b->d_k offset:0 atIndex:8];
            [enc setBuffer:b->d_v offset:0 atIndex:9];
            [enc setBytes:&qp length:sizeof(qp) atIndex:10];
            NSUInteger tgs = static_cast<NSUInteger>((nq + 2 * nkv + 3) / 4);
            [enc dispatchThreadgroups:MTLSizeMake(tgs, 1, 1) threadsPerThreadgroup:MTLSizeMake(128, 1, 1)];
          }
          else if(T <= 8)
          {
            qkv_sg8_params qp{ static_cast<uint32_t>(nq), static_cast<uint32_t>(nkv), static_cast<uint32_t>(nkv), static_cast<uint32_t>(b->hidden), static_cast<uint32_t>(T), 0, 0, 0 };
            [enc setComputePipelineState:b->p_gemm_q4_qkv_sg8];
            [enc setBuffer:ml.q_proj.w offset:0 atIndex:0];
            [enc setBuffer:ml.q_proj.p offset:0 atIndex:1];
            [enc setBuffer:ml.k_proj.w offset:0 atIndex:2];
            [enc setBuffer:ml.k_proj.p offset:0 atIndex:3];
            [enc setBuffer:ml.v_proj.w offset:0 atIndex:4];
            [enc setBuffer:ml.v_proj.p offset:0 atIndex:5];
            [enc setBuffer:b->d_h offset:0 atIndex:6];
            [enc setBuffer:b->d_q offset:0 atIndex:7];
            [enc setBuffer:b->d_k offset:0 atIndex:8];
            [enc setBuffer:b->d_v offset:0 atIndex:9];
            [enc setBytes:&qp length:sizeof(qp) atIndex:10];
            NSUInteger tgs = static_cast<NSUInteger>((nq + 2 * nkv + 31) / 32);
            [enc dispatchThreadgroups:MTLSizeMake(tgs, 1, 1) threadsPerThreadgroup:MTLSizeMake(128, 1, 1)];
          }
          else
          {
            encode_linear(b, enc, ml.q_proj, b->d_h, b->d_q, T);
            encode_linear(b, enc, ml.k_proj, b->d_h, b->d_k, T);
            encode_linear(b, enc, ml.v_proj, b->d_h, b->d_v, T);
          }

          // QK-Norm + RoPE + KV cache store
          {
            qk_params qkp{ cur_pos, b->heads, b->kv_heads, b->head_dim, b->rms_norm_eps, 0, 0, 0 };
            [enc setComputePipelineState:b->p_qk_norm_rope_kv];
            [enc setBuffer:b->d_q offset:0 atIndex:0];
            [enc setBuffer:b->d_k offset:0 atIndex:1];
            [enc setBuffer:b->d_v offset:0 atIndex:2];
            [enc setBuffer:ml.q_norm offset:0 atIndex:3];
            [enc setBuffer:ml.k_norm offset:0 atIndex:4];
            [enc setBuffer:b->inv_freq offset:0 atIndex:5];
            [enc setBuffer:s->k_cache[static_cast<size_t>(l)] offset:0 atIndex:6];
            [enc setBuffer:s->v_cache[static_cast<size_t>(l)] offset:0 atIndex:7];
            [enc setBytes:&qkp length:sizeof(qkp) atIndex:8];
            [enc dispatchThreadgroups:MTLSizeMake(static_cast<NSUInteger>(b->heads + b->kv_heads), static_cast<NSUInteger>(T), 1)
                threadsPerThreadgroup:MTLSizeMake(static_cast<NSUInteger>(b->head_dim / 2), 1, 1)];
          }

          // GQA causal attention (8-simdgroup split-K Flash-Decoding = 256 threads per head!)
          {
            attn_params ap{ cur_pos, T, b->heads, b->kv_heads, b->head_dim, 1.0f / std::sqrt(static_cast<float>(b->head_dim)), 0, 0 };
            [enc setComputePipelineState:b->p_gqa_attention];
            [enc setBuffer:b->d_q offset:0 atIndex:0];
            [enc setBuffer:s->k_cache[static_cast<size_t>(l)] offset:0 atIndex:1];
            [enc setBuffer:s->v_cache[static_cast<size_t>(l)] offset:0 atIndex:2];
            [enc setBuffer:b->d_attn_out offset:0 atIndex:3];
            [enc setBytes:&ap length:sizeof(ap) atIndex:4];
            [enc dispatchThreadgroups:MTLSizeMake(static_cast<NSUInteger>(b->heads), static_cast<NSUInteger>(T), 1)
                threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
          }

          // o_proj (fused residual add directly into d_x when no steering!)
          if(!has_attn_steer)
          {
            encode_linear(b, enc, ml.o_proj, b->d_attn_out, b->d_x, T, true);
          }
          else
          {
            encode_linear(b, enc, ml.o_proj, b->d_attn_out, b->d_o, T, false);
            for(int32_t k = 0; k < n_steers; ++k)
            {
              float sc = steers[k].attn_scales[l];
              if(sc == 0.0f) continue;
              steer_params sp{ static_cast<uint32_t>(b->hidden), sc, static_cast<uint32_t>(steers[k].additive), 0 };
              NSUInteger off = static_cast<NSUInteger>(l) * static_cast<NSUInteger>(b->hidden) * sizeof(float);
              [enc setComputePipelineState:b->p_steer_apply];
              [enc setBuffer:b->d_o offset:0 atIndex:0];
              [enc setBuffer:s->steering[static_cast<size_t>(k)].d_attn offset:off atIndex:1];
              [enc setBytes:&sp length:sizeof(sp) atIndex:2];
              [enc dispatchThreadgroups:MTLSizeMake(static_cast<NSUInteger>(T), 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
            }
            [enc setComputePipelineState:b->p_add_inplace];
            [enc setBuffer:b->d_x offset:0 atIndex:0];
            [enc setBuffer:b->d_o offset:0 atIndex:1];
            [enc setBytes:&N_H length:sizeof(N_H) atIndex:2];
            [enc dispatchThreads:MTLSizeMake(N_H, 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
          }
        }

        if(!(ab & 2u))
        {
          // post_attention_layernorm
          encode_rmsnorm(b, enc, b->d_x, 0, ml.post_attn_ln, b->d_h, b->hidden, T);

          // SwiGLU MLP
          if(T == 1)
          {
            gemv_params gp{ static_cast<uint32_t>(b->intermediate), static_cast<uint32_t>(b->hidden), 0, 0 };
            [enc setComputePipelineState:b->p_gemv_q4_swiglu];
            [enc setBuffer:ml.mlp_gate.w offset:0 atIndex:0];
            [enc setBuffer:ml.mlp_gate.p offset:0 atIndex:1];
            [enc setBuffer:ml.mlp_up.w offset:0 atIndex:2];
            [enc setBuffer:ml.mlp_up.p offset:0 atIndex:3];
            [enc setBuffer:b->d_h offset:0 atIndex:4];
            [enc setBuffer:b->d_mlp_g offset:0 atIndex:5];
            [enc setBytes:&gp length:sizeof(gp) atIndex:6];
            NSUInteger tgs = static_cast<NSUInteger>((b->intermediate + 3) / 4);
            [enc dispatchThreadgroups:MTLSizeMake(tgs, 1, 1) threadsPerThreadgroup:MTLSizeMake(64, 1, 1)];
          }
          else if(T <= 3)
          {
            batch_params bp{ static_cast<uint32_t>(b->intermediate), static_cast<uint32_t>(b->hidden), static_cast<uint32_t>(T), 0 };
            [enc setComputePipelineState:b->p_gemm_q4_swiglu_b[T]];
            [enc setBuffer:ml.mlp_gate.w offset:0 atIndex:0];
            [enc setBuffer:ml.mlp_gate.p offset:0 atIndex:1];
            [enc setBuffer:ml.mlp_up.w offset:0 atIndex:2];
            [enc setBuffer:ml.mlp_up.p offset:0 atIndex:3];
            [enc setBuffer:b->d_h offset:0 atIndex:4];
            [enc setBuffer:b->d_mlp_g offset:0 atIndex:5];
            [enc setBytes:&bp length:sizeof(bp) atIndex:6];
            NSUInteger tgs = static_cast<NSUInteger>((b->intermediate + 3) / 4);
            [enc dispatchThreadgroups:MTLSizeMake(tgs, 1, 1) threadsPerThreadgroup:MTLSizeMake(128, 1, 1)];
          }
          else if(T <= 8)
          {
            sgmm_params sp{ static_cast<uint32_t>(b->intermediate), static_cast<uint32_t>(b->hidden), static_cast<uint32_t>(T), 0 };
            [enc setComputePipelineState:b->p_gemm_q4_swiglu_sg8];
            [enc setBuffer:ml.mlp_gate.w offset:0 atIndex:0];
            [enc setBuffer:ml.mlp_gate.p offset:0 atIndex:1];
            [enc setBuffer:ml.mlp_up.w offset:0 atIndex:2];
            [enc setBuffer:ml.mlp_up.p offset:0 atIndex:3];
            [enc setBuffer:b->d_h offset:0 atIndex:4];
            [enc setBuffer:b->d_mlp_g offset:0 atIndex:5];
            [enc setBytes:&sp length:sizeof(sp) atIndex:6];
            NSUInteger tgs = static_cast<NSUInteger>((b->intermediate + 31) / 32);
            [enc dispatchThreadgroups:MTLSizeMake(tgs, 1, 1) threadsPerThreadgroup:MTLSizeMake(128, 1, 1)];
          }
          else
          {
            encode_linear(b, enc, ml.mlp_gate, b->d_h, b->d_mlp_g, T);
            encode_linear(b, enc, ml.mlp_up,   b->d_h, b->d_mlp_u, T);
            [enc setComputePipelineState:b->p_swiglu];
            [enc setBuffer:b->d_mlp_g offset:0 atIndex:0];
            [enc setBuffer:b->d_mlp_u offset:0 atIndex:1];
            [enc setBytes:&N_I length:sizeof(N_I) atIndex:2];
            [enc dispatchThreads:MTLSizeMake(N_I, 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
          }

          // mlp_down (fused residual add directly into d_x when no steering!)
          if(!has_ffn_steer)
          {
            encode_linear(b, enc, ml.mlp_down, b->d_mlp_g, b->d_x, T, true);
          }
          else
          {
            encode_linear(b, enc, ml.mlp_down, b->d_mlp_g, b->d_o, T, false);
            for(int32_t k = 0; k < n_steers; ++k)
            {
              float sc = steers[k].ffn_scales[l];
              if(sc == 0.0f) continue;
              steer_params sp{ static_cast<uint32_t>(b->hidden), sc, static_cast<uint32_t>(steers[k].additive), 0 };
              NSUInteger off = static_cast<NSUInteger>(l) * static_cast<NSUInteger>(b->hidden) * sizeof(float);
              [enc setComputePipelineState:b->p_steer_apply];
              [enc setBuffer:b->d_o offset:0 atIndex:0];
              [enc setBuffer:s->steering[static_cast<size_t>(k)].d_ffn offset:off atIndex:1];
              [enc setBytes:&sp length:sizeof(sp) atIndex:2];
              [enc dispatchThreadgroups:MTLSizeMake(static_cast<NSUInteger>(T), 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
            }
            [enc setComputePipelineState:b->p_add_inplace];
            [enc setBuffer:b->d_x offset:0 atIndex:0];
            [enc setBuffer:b->d_o offset:0 atIndex:1];
            [enc setBytes:&N_H length:sizeof(N_H) atIndex:2];
            [enc dispatchThreads:MTLSizeMake(N_H, 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
          }
        }

        if(want_trace)
        {
          [enc endEncoding]; [cmd commit]; [cmd waitUntilCompleted];
          std::string lname = "layer." + std::to_string(l);
          int64_t sh[2] = { 1, b->hidden };
          float const *xp = static_cast<float const *>([b->d_x contents]) + static_cast<size_t>(T - 1) * b->hidden;
          trace_cb->emit(trace_cb->ctx, lname.c_str(), 2, sh, xp, static_cast<size_t>(b->hidden));
          cmd = [b->queue commandBuffer];
          enc = [cmd computeCommandEncoder];
        }
      }

      // Final norm & lm_head
      if(all_logits || is_last_chunk)
      {
        int32_t out_T = all_logits ? T : 1;
        NSUInteger x_off = all_logits ? 0 : (static_cast<NSUInteger>(T - 1) * static_cast<NSUInteger>(b->hidden) * sizeof(float));
        encode_rmsnorm(b, enc, b->d_x, x_off, b->out_norm, b->d_h, b->hidden, out_T);
        if(want_trace)
        {
          [enc endEncoding]; [cmd commit]; [cmd waitUntilCompleted];
          int64_t sh[2] = { 1, b->hidden };
          float const *hp = static_cast<float const *>([b->d_h contents]) + static_cast<size_t>(out_T - 1) * b->hidden;
          trace_cb->emit(trace_cb->ctx, "final_hidden", 2, sh, hp, static_cast<size_t>(b->hidden));
          cmd = [b->queue commandBuffer];
          enc = [cmd computeCommandEncoder];
        }
        encode_linear(b, enc, b->lm_head, b->d_h, b->d_logits, out_T);
      }

      [enc endEncoding];
      [cmd commit];
      [cmd waitUntilCompleted];
      if([cmd status] != MTLCommandBufferStatusCompleted)
      {
        NSError *ce = [cmd error];
        set_err(err_buf, err_cap, "metal exec", ce ? [[ce localizedDescription] UTF8String] : "command buffer failed");
        return -1;
      }

      if(all_logits)
      {
        std::memcpy(out_logits + static_cast<size_t>(offset) * b->vocab, [b->d_logits contents],
                    static_cast<size_t>(T) * b->vocab * sizeof(float));
      }
      else if(is_last_chunk)
      {
        std::memcpy(out_logits, [b->d_logits contents], static_cast<size_t>(b->vocab) * sizeof(float));
        if(want_trace)
        {
          int64_t sh[2] = { 1, b->vocab };
          trace_cb->emit(trace_cb->ctx, "logits", 2, sh, out_logits, static_cast<size_t>(b->vocab));
        }
      }

      offset += T;
    }
    return 0;
  }
}

} // extern "C"
