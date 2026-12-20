// Glimmer Apple Silicon Metal backend implementing native/cuda_abi.h (pure C ABI).
// Zero-copy wraps 16 KiB-aligned NVFP4 weights from the mmap'd .glim file into
// MTLResourceStorageModeShared buffers and encodes all 52 layers into a single
// Metal command buffer per forward pass.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

#include "cuda_abi.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <string>
#include <unordered_map>
#include <unistd.h>
#include <vector>

namespace
{
  char const *const k_metal_source =
#include "kernels.metal"
  ;

  void set_err(char *buf, size_t cap, char const *what, char const *detail)
  {
    if(buf && cap > 0)
    {
      std::snprintf(buf, cap, "%s: %s", what, detail ? detail : "unknown");
    }
  }

  struct embed_params
  {
    uint32_t H;
    float scale2;
    float eps;
    uint32_t hi_first;
  };

  struct norm_params
  {
    uint32_t H;
    float eps;
    uint32_t centered;
    uint32_t _pad;
  };

  struct gemv_params
  {
    uint32_t out_f;
    uint32_t in_f;
    float scale2;
    uint32_t hi_first;
  };

  struct sgmm_params
  {
    uint32_t out_f;
    uint32_t in_f;
    uint32_t T;
    uint32_t hi_first;
    float scale2;
    uint32_t _pad0;
    uint32_t _pad1;
    uint32_t _pad2;
  };

  struct gemm_batch_params
  {
    uint32_t out_f;
    uint32_t in_f;
    float scale2;
    uint32_t hi_first;
    uint32_t B;
    uint32_t _pad0;
    uint32_t _pad1;
    uint32_t _pad2;
  };

  struct qkvg_params
  {
    uint32_t nq, nk, nv, ng, in_f, hi_first;
    float s2q, s2k, s2v, s2g;
  };

  struct swiglu_gemv_params
  {
    uint32_t out_f, in_f, hi_first, _pad;
    float s2g, s2u;
  };

  struct qk_params
  {
    int32_t pos0, slots, heads, kv_heads, head_dim;
    float eps, qk_scale;
    uint32_t has_rope;
  };

  struct attn_params
  {
    int32_t pos0, T, slots, heads, kv_heads, head_dim, window;
    uint32_t sliding, trace_w;
    float attn_scale;
  };

  struct steer_params
  {
    uint32_t H;
    float scale;
    uint32_t additive;
    uint32_t _pad;
  };

  struct softcap_params
  {
    uint32_t V;
    float mult;
    float cap;
    uint32_t _pad;
  };

  struct metal_nvfp4
  {
    id<MTLBuffer> w{ nil };
    id<MTLBuffer> sc{ nil };
    float scale2{};
    int32_t out_f{};
    int32_t in_f{};
  };

  struct metal_layer
  {
    uint8_t sliding{};
    float rope_theta{};
    id<MTLBuffer> inv_freq{ nil };
    id<MTLBuffer> input_ln{ nil };
    id<MTLBuffer> post_attn_ln{ nil };
    id<MTLBuffer> pre_ffn_ln{ nil };
    id<MTLBuffer> post_ffn_ln{ nil };
    metal_nvfp4 q_proj, k_proj, v_proj, gate_proj, o_proj;
    metal_nvfp4 mlp_gate, mlp_up, mlp_down;
  };
}

struct glimmer_cuda_backend
{
  id<MTLDevice> device{ nil };
  id<MTLCommandQueue> queue{ nil };
  id<MTLLibrary> lib{ nil };

  id<MTLComputePipelineState> p_embed_norm{ nil };
  id<MTLComputePipelineState> p_rmsnorm{ nil };
  id<MTLComputePipelineState> p_gemv_nvfp4{ nil };
  id<MTLComputePipelineState> p_gemm_nvfp4_sgmm{ nil };
  id<MTLComputePipelineState> p_gemm_nvfp4_batch{ nil };
  id<MTLComputePipelineState> p_gemv_nvfp4_qkvg{ nil };
  id<MTLComputePipelineState> p_gemv_nvfp4_swiglu{ nil };
  id<MTLComputePipelineState> p_qk_norm_rope_kv{ nil };
  id<MTLComputePipelineState> p_gqa_attention{ nil };
  id<MTLComputePipelineState> p_swiglu{ nil };
  id<MTLComputePipelineState> p_steer_apply{ nil };
  id<MTLComputePipelineState> p_add_inplace{ nil };
  id<MTLComputePipelineState> p_logit_softcap{ nil };

  std::string name;
  size_t vram_total{};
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

  metal_nvfp4 embed;
  id<MTLBuffer> out_norm{ nil };
  metal_nvfp4 lm_head;
  std::vector<metal_layer> layer_w;

  static constexpr int32_t max_chunk = 64;
  id<MTLBuffer> d_tok_ids{ nil };
  id<MTLBuffer> d_x{ nil };
  id<MTLBuffer> d_h{ nil };
  id<MTLBuffer> d_o{ nil };
  id<MTLBuffer> d_q{ nil };
  id<MTLBuffer> d_k{ nil };
  id<MTLBuffer> d_v{ nil };
  id<MTLBuffer> d_gate{ nil };
  id<MTLBuffer> d_attn_out{ nil };
  id<MTLBuffer> d_mlp_g{ nil };
  id<MTLBuffer> d_mlp_u{ nil };
  id<MTLBuffer> d_logits{ nil };
  id<MTLBuffer> d_dummy{ nil };
  id<MTLBuffer> d_trace_w{ nil };
  size_t d_trace_w_cap{};
};

struct glimmer_cuda_session
{
  int32_t context{};
  int32_t layers{};
  int32_t kv_heads{};
  int32_t head_dim{};
  std::vector<int32_t> slots;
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

  metal_nvfp4 make_nvfp4(id<MTLDevice> dev, glimmer_cuda_nvfp4_desc const &d,
                         uintptr_t map_begin, uintptr_t map_end, size_t page)
  {
    metal_nvfp4 out;
    out.w = wrap_or_copy(dev, d.weight, d.weight_bytes, map_begin, map_end, page);
    out.sc = wrap_or_copy(dev, d.scale, d.scale_bytes, map_begin, map_end, page);
    out.scale2 = d.scale2;
    out.out_f = d.out_features;
    out.in_f = d.in_features;
    return out;
  }

  id<MTLComputePipelineState> make_pipeline(id<MTLDevice> dev, id<MTLLibrary> lib, char const *fn_name,
                                            char *err_buf, size_t err_cap)
  {
    id<MTLFunction> fn = [lib newFunctionWithName:[NSString stringWithUTF8String:fn_name]];
    if(!fn)
    {
      set_err(err_buf, err_cap, "metal function missing", fn_name);
      return nil;
    }
    NSError *err = nil;
    id<MTLComputePipelineState> ps = [dev newComputePipelineStateWithFunction:fn error:&err];
    if(!ps)
    {
      set_err(err_buf, err_cap, fn_name, err ? err.localizedDescription.UTF8String : "pipeline creation failed");
      return nil;
    }
    return ps;
  }

  void encode_linear_nvfp4(id<MTLComputeCommandEncoder> enc,
                           glimmer_cuda_backend &b,
                           metal_nvfp4 const &lin,
                           id<MTLBuffer> d_x,
                           size_t x_byte_off,
                           id<MTLBuffer> d_y,
                           size_t y_byte_off,
                           int32_t const T,
                           uint32_t const hi_first)
  {
    if(T == 1)
    {
      gemv_params p{ static_cast<uint32_t>(lin.out_f), static_cast<uint32_t>(lin.in_f), lin.scale2, hi_first };
      [enc setComputePipelineState:b.p_gemv_nvfp4];
      [enc setBuffer:lin.w offset:0 atIndex:0];
      [enc setBuffer:lin.sc offset:0 atIndex:1];
      [enc setBuffer:d_x offset:x_byte_off atIndex:2];
      [enc setBuffer:d_y offset:y_byte_off atIndex:3];
      [enc setBytes:&p length:sizeof(p) atIndex:4];
      NSUInteger const groups = static_cast<NSUInteger>((lin.out_f + 7) / 8);
      [enc dispatchThreadgroups:MTLSizeMake(groups, 1, 1) threadsPerThreadgroup:MTLSizeMake(128, 1, 1)];
      return;
    }
    if(T >= 4)
    {
      sgmm_params p{ static_cast<uint32_t>(lin.out_f), static_cast<uint32_t>(lin.in_f),
                     static_cast<uint32_t>(T), hi_first, lin.scale2, 0u, 0u, 0u };
      [enc setComputePipelineState:b.p_gemm_nvfp4_sgmm];
      [enc setBuffer:lin.w offset:0 atIndex:0];
      [enc setBuffer:lin.sc offset:0 atIndex:1];
      [enc setBuffer:d_x offset:x_byte_off atIndex:2];
      [enc setBuffer:d_y offset:y_byte_off atIndex:3];
      [enc setBytes:&p length:sizeof(p) atIndex:4];
      NSUInteger const gx = static_cast<NSUInteger>((lin.out_f + 31) / 32);
      NSUInteger const gy = static_cast<NSUInteger>((T + 31) / 32);
      [enc dispatchThreadgroups:MTLSizeMake(gx, gy, 1) threadsPerThreadgroup:MTLSizeMake(128, 1, 1)];
      return;
    }
    for(int32_t t0 = 0; t0 < T; t0 += 8)
    {
      int32_t const B = std::min(8, T - t0);
      size_t const xb = x_byte_off + static_cast<size_t>(t0) * static_cast<size_t>(lin.in_f) * sizeof(float);
      size_t const yb = y_byte_off + static_cast<size_t>(t0) * static_cast<size_t>(lin.out_f) * sizeof(float);
      if(B == 1)
      {
        gemv_params p{ static_cast<uint32_t>(lin.out_f), static_cast<uint32_t>(lin.in_f), lin.scale2, hi_first };
        [enc setComputePipelineState:b.p_gemv_nvfp4];
        [enc setBuffer:lin.w offset:0 atIndex:0];
        [enc setBuffer:lin.sc offset:0 atIndex:1];
        [enc setBuffer:d_x offset:xb atIndex:2];
        [enc setBuffer:d_y offset:yb atIndex:3];
        [enc setBytes:&p length:sizeof(p) atIndex:4];
        NSUInteger const groups = static_cast<NSUInteger>((lin.out_f + 7) / 8);
        [enc dispatchThreadgroups:MTLSizeMake(groups, 1, 1) threadsPerThreadgroup:MTLSizeMake(128, 1, 1)];
      }
      else
      {
        gemm_batch_params p{ static_cast<uint32_t>(lin.out_f), static_cast<uint32_t>(lin.in_f),
                             lin.scale2, hi_first, static_cast<uint32_t>(B), 0, 0, 0 };
        [enc setComputePipelineState:b.p_gemm_nvfp4_batch];
        [enc setBuffer:lin.w offset:0 atIndex:0];
        [enc setBuffer:lin.sc offset:0 atIndex:1];
        [enc setBuffer:d_x offset:xb atIndex:2];
        [enc setBuffer:d_y offset:yb atIndex:3];
        [enc setBytes:&p length:sizeof(p) atIndex:4];
        NSUInteger const groups = static_cast<NSUInteger>((lin.out_f + 3) / 4);
        [enc dispatchThreadgroups:MTLSizeMake(groups, 1, 1) threadsPerThreadgroup:MTLSizeMake(128, 1, 1)];
      }
    }
  }

  void emit_trace_shared(glimmer_trace_cb cb, void *ctx, char const *name, int64_t d0, int64_t d1, int32_t ndim,
                         id<MTLBuffer> buf, size_t float_off, size_t n)
  {
    float const *ptr = static_cast<float const *>(buf.contents) + float_off;
    int64_t shape[2] = { d0, d1 };
    cb(ctx, name, shape, ndim, ptr, n);
  }
}

extern "C" {

glimmer_cuda_backend *glimmer_cuda_open(glimmer_cuda_model_desc const *desc, char *err_buf, size_t err_cap)
{
  @autoreleasepool
  {
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
    if(!dev) return nullptr;

    uint64_t const rec_mem = dev.recommendedMaxWorkingSetSize;
    if(rec_mem > 0 && rec_mem < desc->total_weights_bytes + (256ull << 20))
    {
      std::fprintf(stderr, "glimmer: Metal GPU %s has %.2f GiB working set, need %.2f GiB — using CPU\n",
                   dev.name.UTF8String, rec_mem / 1073741824.0, (desc->total_weights_bytes + (256ull << 20)) / 1073741824.0);
      return nullptr;
    }

    NSError *err = nil;
    MTLCompileOptions *opts = [[MTLCompileOptions alloc] init];
    if(@available(macOS 15.0, *))
    {
      opts.mathMode = MTLMathModeSafe;
    }
    else
    {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
      opts.fastMathEnabled = NO;
#pragma clang diagnostic pop
    }
    id<MTLLibrary> lib = [dev newLibraryWithSource:[NSString stringWithUTF8String:k_metal_source]
                                           options:opts
                                             error:&err];
    if(!lib)
    {
      set_err(err_buf, err_cap, "metal shader compile", err ? err.localizedDescription.UTF8String : "failed");
      return nullptr;
    }

    auto *b = new glimmer_cuda_backend();
    b->device = dev;
    b->queue = [dev newCommandQueue];
    b->lib = lib;
    b->name = dev.name.UTF8String;
    b->vram_total = static_cast<size_t>(rec_mem);

    b->p_embed_norm       = make_pipeline(dev, lib, "k_embed_norm", err_buf, err_cap);
    b->p_rmsnorm          = make_pipeline(dev, lib, "k_rmsnorm", err_buf, err_cap);
    b->p_gemv_nvfp4       = make_pipeline(dev, lib, "k_gemv_nvfp4", err_buf, err_cap);
    b->p_gemm_nvfp4_sgmm  = make_pipeline(dev, lib, "k_gemm_nvfp4_sgmm", err_buf, err_cap);
    b->p_gemm_nvfp4_batch = make_pipeline(dev, lib, "k_gemm_nvfp4_batch", err_buf, err_cap);
    b->p_gemv_nvfp4_qkvg  = make_pipeline(dev, lib, "k_gemv_nvfp4_qkvg", err_buf, err_cap);
    b->p_gemv_nvfp4_swiglu= make_pipeline(dev, lib, "k_gemv_nvfp4_swiglu", err_buf, err_cap);
    b->p_qk_norm_rope_kv  = make_pipeline(dev, lib, "k_qk_norm_rope_kv", err_buf, err_cap);
    b->p_gqa_attention    = make_pipeline(dev, lib, "k_gqa_attention", err_buf, err_cap);
    b->p_swiglu           = make_pipeline(dev, lib, "k_swiglu", err_buf, err_cap);
    b->p_steer_apply      = make_pipeline(dev, lib, "k_steer_apply", err_buf, err_cap);
    b->p_add_inplace      = make_pipeline(dev, lib, "k_add_inplace", err_buf, err_cap);
    b->p_logit_softcap    = make_pipeline(dev, lib, "k_logit_softcap", err_buf, err_cap);
    if(!b->p_embed_norm || !b->p_rmsnorm || !b->p_gemv_nvfp4 || !b->p_gemm_nvfp4_sgmm || !b->p_gemm_nvfp4_batch ||
       !b->p_gemv_nvfp4_qkvg || !b->p_gemv_nvfp4_swiglu || !b->p_qk_norm_rope_kv ||
       !b->p_gqa_attention || !b->p_swiglu || !b->p_steer_apply || !b->p_add_inplace || !b->p_logit_softcap)
    {
      delete b;
      return nullptr;
    }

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

    size_t const page = static_cast<size_t>(getpagesize());
    uintptr_t const map_begin = reinterpret_cast<uintptr_t>(desc->mmap_base);
    uintptr_t const map_end = map_begin + desc->mmap_size;

    b->embed = make_nvfp4(dev, desc->embed, map_begin, map_end, page);
    b->out_norm = wrap_or_copy(dev, desc->out_norm, static_cast<size_t>(b->hidden) * sizeof(uint16_t), map_begin, map_end, page);
    b->lm_head = make_nvfp4(dev, desc->lm_head, map_begin, map_end, page);

    std::unordered_map<float, id<MTLBuffer>> inv_freq_cache;
    int32_t const half_d = b->head_dim >> 1;
    std::vector<float> zero_inv(static_cast<size_t>(half_d), 0.0f);
    id<MTLBuffer> dummy_inv = [dev newBufferWithBytes:zero_inv.data()
                                               length:static_cast<size_t>(half_d) * sizeof(float)
                                              options:MTLResourceStorageModeShared];

    b->layer_w.resize(static_cast<size_t>(b->layers));
    size_t const ln_bytes = static_cast<size_t>(b->hidden) * sizeof(uint16_t);
    for(int32_t l = 0; l < b->layers; ++l)
    {
      auto const &ld = desc->layer_descs[l];
      auto &gl = b->layer_w[static_cast<size_t>(l)];
      gl.sliding = ld.sliding;
      gl.rope_theta = ld.rope_theta;
      if(ld.rope_theta > 0.0f)
      {
        auto it = inv_freq_cache.find(ld.rope_theta);
        if(it == inv_freq_cache.end())
        {
          std::vector<float> inv_f(static_cast<size_t>(half_d));
          for(int32_t i = 0; i < half_d; ++i)
          {
            inv_f[static_cast<size_t>(i)] = static_cast<float>(
              1.0 / std::pow(static_cast<double>(ld.rope_theta), static_cast<double>(2 * i) / b->head_dim));
          }
          id<MTLBuffer> buf = [dev newBufferWithBytes:inv_f.data()
                                               length:inv_f.size() * sizeof(float)
                                              options:MTLResourceStorageModeShared];
          inv_freq_cache[ld.rope_theta] = buf;
          gl.inv_freq = buf;
        }
        else
        {
          gl.inv_freq = it->second;
        }
      }
      else
      {
        gl.inv_freq = dummy_inv;
      }

      gl.input_ln     = wrap_or_copy(dev, ld.input_ln, ln_bytes, map_begin, map_end, page);
      gl.post_attn_ln = wrap_or_copy(dev, ld.post_attn_ln, ln_bytes, map_begin, map_end, page);
      gl.pre_ffn_ln   = wrap_or_copy(dev, ld.pre_ffn_ln, ln_bytes, map_begin, map_end, page);
      gl.post_ffn_ln  = wrap_or_copy(dev, ld.post_ffn_ln, ln_bytes, map_begin, map_end, page);
      gl.q_proj       = make_nvfp4(dev, ld.q_proj, map_begin, map_end, page);
      gl.k_proj       = make_nvfp4(dev, ld.k_proj, map_begin, map_end, page);
      gl.v_proj       = make_nvfp4(dev, ld.v_proj, map_begin, map_end, page);
      gl.gate_proj    = make_nvfp4(dev, ld.gate_proj, map_begin, map_end, page);
      gl.o_proj       = make_nvfp4(dev, ld.o_proj, map_begin, map_end, page);
      gl.mlp_gate     = make_nvfp4(dev, ld.mlp_gate, map_begin, map_end, page);
      gl.mlp_up       = make_nvfp4(dev, ld.mlp_up, map_begin, map_end, page);
      gl.mlp_down     = make_nvfp4(dev, ld.mlp_down, map_begin, map_end, page);
    }

    size_t const Tmax = static_cast<size_t>(glimmer_cuda_backend::max_chunk);
    size_t const H = static_cast<size_t>(b->hidden);
    size_t const I = static_cast<size_t>(b->intermediate);
    size_t const q_dim = static_cast<size_t>(b->heads) * static_cast<size_t>(b->head_dim);
    size_t const kv_dim = static_cast<size_t>(b->kv_heads) * static_cast<size_t>(b->head_dim);

    auto alloc = [&](size_t bytes) -> id<MTLBuffer> {
      return [dev newBufferWithLength:std::max<size_t>(bytes, 16) options:MTLResourceStorageModeShared];
    };
    b->d_tok_ids  = alloc(Tmax * sizeof(int32_t));
    b->d_x        = alloc(Tmax * H * sizeof(float));
    b->d_h        = alloc(Tmax * H * sizeof(float));
    b->d_o        = alloc(Tmax * H * sizeof(float));
    b->d_q        = alloc(Tmax * q_dim * sizeof(float));
    b->d_k        = alloc(Tmax * kv_dim * sizeof(float));
    b->d_v        = alloc(Tmax * kv_dim * sizeof(float));
    b->d_gate     = alloc(Tmax * q_dim * sizeof(float));
    b->d_attn_out = alloc(Tmax * q_dim * sizeof(float));
    b->d_mlp_g    = alloc(Tmax * I * sizeof(float));
    b->d_mlp_u    = alloc(Tmax * I * sizeof(float));
    b->d_logits   = alloc(static_cast<size_t>(b->vocab) * sizeof(float));
    b->d_dummy    = alloc(64);

    if(desc->total_weights_bytes > (64ull << 20))
    {
      std::fprintf(stderr, "glimmer: zero-copy mapped %.2f GiB NVFP4 weights on %s (%.1f GiB Metal working set)\n",
                   desc->total_weights_bytes / 1073741824.0, b->name.c_str(), b->vram_total / 1073741824.0);
    }
    return b;
  }
}

void glimmer_cuda_close(glimmer_cuda_backend *b)
{
  @autoreleasepool
  {
    delete b;
  }
}

char const *glimmer_cuda_device_name(glimmer_cuda_backend const *b)
{
  return b ? b->name.c_str() : "none";
}

size_t glimmer_cuda_device_vram(glimmer_cuda_backend const *b)
{
  return b ? b->vram_total : 0;
}

glimmer_cuda_session *glimmer_cuda_new_session(glimmer_cuda_backend const *b, int32_t context, char *err_buf, size_t err_cap)
{
  @autoreleasepool
  {
    auto *gs = new glimmer_cuda_session();
    gs->context = context;
    gs->layers = b->layers;
    gs->kv_heads = b->kv_heads;
    gs->head_dim = b->head_dim;
    gs->slots.resize(static_cast<size_t>(b->layers));
    gs->k_cache.resize(static_cast<size_t>(b->layers));
    gs->v_cache.resize(static_cast<size_t>(b->layers));

    size_t const kv_dim = static_cast<size_t>(b->kv_heads) * static_cast<size_t>(b->head_dim);
    for(int32_t l = 0; l < b->layers; ++l)
    {
      int32_t const sl = b->layer_w[static_cast<size_t>(l)].sliding ? std::min(context, b->window + 64) : context;
      gs->slots[static_cast<size_t>(l)] = sl;
      size_t const bytes = static_cast<size_t>(sl) * kv_dim * sizeof(uint16_t);
      gs->k_cache[static_cast<size_t>(l)] = [b->device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
      gs->v_cache[static_cast<size_t>(l)] = [b->device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
      if(!gs->k_cache[static_cast<size_t>(l)] || !gs->v_cache[static_cast<size_t>(l)])
      {
        set_err(err_buf, err_cap, "metal kv_cache", "allocation failed");
        delete gs;
        return nullptr;
      }
      std::memset(gs->k_cache[static_cast<size_t>(l)].contents, 0, bytes);
      std::memset(gs->v_cache[static_cast<size_t>(l)].contents, 0, bytes);
    }
    return gs;
  }
}

void glimmer_cuda_free_session(glimmer_cuda_session *gs)
{
  @autoreleasepool
  {
    delete gs;
  }
}

int glimmer_cuda_copy_session(glimmer_cuda_session *dst, glimmer_cuda_session const *src, char *, size_t)
{
  size_t const kv_dim = static_cast<size_t>(dst->kv_heads) * static_cast<size_t>(dst->head_dim);
  for(int32_t l = 0; l < dst->layers; ++l)
  {
    size_t const bytes = static_cast<size_t>(dst->slots[static_cast<size_t>(l)]) * kv_dim * sizeof(uint16_t);
    std::memcpy(dst->k_cache[static_cast<size_t>(l)].contents, src->k_cache[static_cast<size_t>(l)].contents, bytes);
    std::memcpy(dst->v_cache[static_cast<size_t>(l)].contents, src->v_cache[static_cast<size_t>(l)].contents, bytes);
  }
  return 0;
}

int glimmer_cuda_sync_kv_to_host(glimmer_cuda_session const *s, int32_t layer, uint16_t *k_dst, uint16_t *v_dst,
                                 size_t n_elems, char *, size_t)
{
  size_t const bytes = n_elems * sizeof(uint16_t);
  std::memcpy(k_dst, s->k_cache[static_cast<size_t>(layer)].contents, bytes);
  std::memcpy(v_dst, s->v_cache[static_cast<size_t>(layer)].contents, bytes);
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
  @autoreleasepool
  {
    if(gs->synced_steering_version != steering_version)
    {
      gs->steering.clear();
      size_t const dir_bytes = static_cast<size_t>(b->layers) * static_cast<size_t>(b->hidden) * sizeof(float);
      gs->steering.resize(n_steers);
      for(size_t i = 0; i < n_steers; ++i)
      {
        gs->steering[i].d_attn = [b->device newBufferWithBytes:steers[i].attn_dir length:dir_bytes options:MTLResourceStorageModeShared];
        gs->steering[i].d_ffn  = [b->device newBufferWithBytes:steers[i].ffn_dir  length:dir_bytes options:MTLResourceStorageModeShared];
      }
      gs->synced_steering_version = steering_version;
    }

    int32_t const H = b->hidden;
    int32_t const I = b->intermediate;
    int32_t const q_dim = b->heads * b->head_dim;
    int32_t const kv_dim = b->kv_heads * b->head_dim;
    float const attn_scale = 1.0f / std::sqrt(static_cast<float>(b->head_dim));
    uint32_t const hi_first = high_nibble_first ? 1u : 0u;
    bool const step_sync = (trace_on != 0) || (cap != nullptr);
    char name_buf[64];

    size_t offset = 0;
    while(offset < n)
    {
      int32_t const T = static_cast<int32_t>(std::min<size_t>(glimmer_cuda_backend::max_chunk, n - offset));
      int32_t const cur_pos0 = pos0 + static_cast<int32_t>(offset);
      bool const last_chunk = (offset + static_cast<size_t>(T) == n);
      bool const do_trace = (trace_on != 0) && last_chunk && (trace_cb != nullptr);
      int32_t const last_pos = cur_pos0 + T - 1;
      size_t const last_x_float = static_cast<size_t>(T - 1) * static_cast<size_t>(H);

      std::memcpy(b->d_tok_ids.contents, ids + offset, static_cast<size_t>(T) * sizeof(int32_t));

      id<MTLCommandBuffer> cmd = [b->queue commandBuffer];
      id<MTLComputeCommandEncoder> enc = [cmd computeCommandEncoder];

      auto flush_sync = [&]() -> int {
        [enc endEncoding];
        [cmd commit];
        [cmd waitUntilCompleted];
        if(cmd.status == MTLCommandBufferStatusError)
        {
          set_err(err_buf, err_cap, "metal command error", cmd.error ? cmd.error.localizedDescription.UTF8String : "unknown");
          return -1;
        }
        cmd = [b->queue commandBuffer];
        enc = [cmd computeCommandEncoder];
        return 0;
      };

      // 1. Embedding + RMSNorm
      {
        embed_params ep{ static_cast<uint32_t>(H), b->embed.scale2, b->rms_norm_eps, hi_first };
        [enc setComputePipelineState:b->p_embed_norm];
        [enc setBuffer:b->embed.w offset:0 atIndex:0];
        [enc setBuffer:b->embed.sc offset:0 atIndex:1];
        [enc setBuffer:b->d_tok_ids offset:0 atIndex:2];
        [enc setBuffer:b->d_x offset:0 atIndex:3];
        [enc setBytes:&ep length:sizeof(ep) atIndex:4];
        [enc dispatchThreadgroups:MTLSizeMake(static_cast<NSUInteger>(T), 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
      }

      if(do_trace || (cap && last_chunk && cap->embed))
      {
        if(flush_sync() != 0) return -1;
        if(do_trace) emit_trace_shared(trace_cb, trace_ctx, "embed", H, 0, 1, b->d_x, last_x_float, static_cast<size_t>(H));
        if(cap && last_chunk && cap->embed)
        {
          std::memcpy(cap->embed, static_cast<float const *>(b->d_x.contents) + last_x_float, static_cast<size_t>(H) * sizeof(float));
        }
      }

      // 2. Transformer layers
      for(int32_t l = 0; l < b->layers; ++l)
      {
        auto const &gl = b->layer_w[static_cast<size_t>(l)];
        uint8_t const abl = ablate ? ablate[l] : 0;

        // input_layernorm (centered 1 + w)
        {
          norm_params np{ static_cast<uint32_t>(H), b->rms_norm_eps, 1u, 0u };
          [enc setComputePipelineState:b->p_rmsnorm];
          [enc setBuffer:b->d_x offset:0 atIndex:0];
          [enc setBuffer:gl.input_ln offset:0 atIndex:1];
          [enc setBuffer:b->d_h offset:0 atIndex:2];
          [enc setBytes:&np length:sizeof(np) atIndex:3];
          [enc dispatchThreadgroups:MTLSizeMake(static_cast<NSUInteger>(T), 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
        }

        if(do_trace)
        {
          if(flush_sync() != 0) return -1;
          std::snprintf(name_buf, sizeof(name_buf), "l%d.attn.in", l);
          emit_trace_shared(trace_cb, trace_ctx, name_buf, H, 0, 1, b->d_h, last_x_float, static_cast<size_t>(H));
        }

        // Q, K, V, Gate projections
        if(T == 1)
        {
          int32_t const total_rows = gl.q_proj.out_f + gl.k_proj.out_f + gl.v_proj.out_f + gl.gate_proj.out_f;
          qkvg_params qp{ static_cast<uint32_t>(gl.q_proj.out_f), static_cast<uint32_t>(gl.k_proj.out_f),
                          static_cast<uint32_t>(gl.v_proj.out_f), static_cast<uint32_t>(gl.gate_proj.out_f),
                          static_cast<uint32_t>(H), hi_first,
                          gl.q_proj.scale2, gl.k_proj.scale2, gl.v_proj.scale2, gl.gate_proj.scale2 };
          [enc setComputePipelineState:b->p_gemv_nvfp4_qkvg];
          [enc setBuffer:gl.q_proj.w offset:0 atIndex:0];
          [enc setBuffer:gl.q_proj.sc offset:0 atIndex:1];
          [enc setBuffer:gl.k_proj.w offset:0 atIndex:2];
          [enc setBuffer:gl.k_proj.sc offset:0 atIndex:3];
          [enc setBuffer:gl.v_proj.w offset:0 atIndex:4];
          [enc setBuffer:gl.v_proj.sc offset:0 atIndex:5];
          [enc setBuffer:gl.gate_proj.w offset:0 atIndex:6];
          [enc setBuffer:gl.gate_proj.sc offset:0 atIndex:7];
          [enc setBuffer:b->d_h offset:0 atIndex:8];
          [enc setBuffer:b->d_q offset:0 atIndex:9];
          [enc setBuffer:b->d_k offset:0 atIndex:10];
          [enc setBuffer:b->d_v offset:0 atIndex:11];
          [enc setBuffer:b->d_gate offset:0 atIndex:12];
          [enc setBytes:&qp length:sizeof(qp) atIndex:13];
          [enc dispatchThreadgroups:MTLSizeMake(static_cast<NSUInteger>((total_rows + 7) / 8), 1, 1)
              threadsPerThreadgroup:MTLSizeMake(128, 1, 1)];
        }
        else
        {
          encode_linear_nvfp4(enc, *b, gl.q_proj, b->d_h, 0, b->d_q, 0, T, hi_first);
          encode_linear_nvfp4(enc, *b, gl.k_proj, b->d_h, 0, b->d_k, 0, T, hi_first);
          encode_linear_nvfp4(enc, *b, gl.v_proj, b->d_h, 0, b->d_v, 0, T, hi_first);
          encode_linear_nvfp4(enc, *b, gl.gate_proj, b->d_h, 0, b->d_gate, 0, T, hi_first);
        }

        // QK-norm + RoPE + KV cache store
        {
          qk_params qkp{ cur_pos0, gs->slots[static_cast<size_t>(l)], b->heads, b->kv_heads, b->head_dim,
                         b->rms_norm_eps, b->qk_scale_factor, gl.rope_theta > 0.0f ? 1u : 0u };
          [enc setComputePipelineState:b->p_qk_norm_rope_kv];
          [enc setBuffer:b->d_q offset:0 atIndex:0];
          [enc setBuffer:b->d_k offset:0 atIndex:1];
          [enc setBuffer:b->d_v offset:0 atIndex:2];
          [enc setBuffer:gs->k_cache[static_cast<size_t>(l)] offset:0 atIndex:3];
          [enc setBuffer:gs->v_cache[static_cast<size_t>(l)] offset:0 atIndex:4];
          [enc setBuffer:gl.inv_freq offset:0 atIndex:5];
          [enc setBytes:&qkp length:sizeof(qkp) atIndex:6];
          [enc dispatchThreadgroups:MTLSizeMake(static_cast<NSUInteger>(T), static_cast<NSUInteger>(b->heads + b->kv_heads), 1)
              threadsPerThreadgroup:MTLSizeMake(static_cast<NSUInteger>(b->head_dim), 1, 1)];
        }

        if(do_trace)
        {
          if(flush_sync() != 0) return -1;
          std::snprintf(name_buf, sizeof(name_buf), "l%d.attn.q", l);
          emit_trace_shared(trace_cb, trace_ctx, name_buf, b->heads, b->head_dim, 2, b->d_q, static_cast<size_t>(T - 1) * q_dim, static_cast<size_t>(q_dim));
          std::snprintf(name_buf, sizeof(name_buf), "l%d.attn.k", l);
          emit_trace_shared(trace_cb, trace_ctx, name_buf, b->kv_heads, b->head_dim, 2, b->d_k, static_cast<size_t>(T - 1) * kv_dim, static_cast<size_t>(kv_dim));
          std::snprintf(name_buf, sizeof(name_buf), "l%d.attn.v", l);
          emit_trace_shared(trace_cb, trace_ctx, name_buf, b->kv_heads, b->head_dim, 2, b->d_v, static_cast<size_t>(T - 1) * kv_dim, static_cast<size_t>(kv_dim));
        }

        int32_t const last_seq = gl.sliding ? std::min(last_pos + 1, b->window) : (last_pos + 1);
        id<MTLBuffer> tw_buf = b->d_dummy;
        if(do_trace)
        {
          size_t const need = static_cast<size_t>(b->heads) * static_cast<size_t>(last_seq);
          if(need > b->d_trace_w_cap)
          {
            b->d_trace_w = [b->device newBufferWithLength:need * sizeof(float) options:MTLResourceStorageModeShared];
            b->d_trace_w_cap = need;
          }
          tw_buf = b->d_trace_w;
        }

        // GQA attention + sigmoid gate
        {
          attn_params ap{ cur_pos0, T, gs->slots[static_cast<size_t>(l)], b->heads, b->kv_heads, b->head_dim,
                          b->window, gl.sliding ? 1u : 0u, do_trace ? 1u : 0u, attn_scale };
          [enc setComputePipelineState:b->p_gqa_attention];
          [enc setBuffer:b->d_q offset:0 atIndex:0];
          [enc setBuffer:gs->k_cache[static_cast<size_t>(l)] offset:0 atIndex:1];
          [enc setBuffer:gs->v_cache[static_cast<size_t>(l)] offset:0 atIndex:2];
          [enc setBuffer:b->d_gate offset:0 atIndex:3];
          [enc setBuffer:b->d_attn_out offset:0 atIndex:4];
          [enc setBuffer:tw_buf offset:0 atIndex:5];
          [enc setBytes:&ap length:sizeof(ap) atIndex:6];
          [enc dispatchThreadgroups:MTLSizeMake(static_cast<NSUInteger>(T), static_cast<NSUInteger>(b->heads), 1)
              threadsPerThreadgroup:MTLSizeMake(static_cast<NSUInteger>(b->head_dim), 1, 1)];
        }

        if(do_trace)
        {
          if(flush_sync() != 0) return -1;
          std::snprintf(name_buf, sizeof(name_buf), "l%d.attn.weights", l);
          emit_trace_shared(trace_cb, trace_ctx, name_buf, b->heads, last_seq, 2, tw_buf, 0, static_cast<size_t>(b->heads) * static_cast<size_t>(last_seq));
        }

        // o_proj + post_attn_ln + steering + residual add
        encode_linear_nvfp4(enc, *b, gl.o_proj, b->d_attn_out, 0, b->d_o, 0, T, hi_first);
        {
          norm_params np{ static_cast<uint32_t>(H), b->post_norm_eps, 1u, 0u };
          [enc setComputePipelineState:b->p_rmsnorm];
          [enc setBuffer:b->d_o offset:0 atIndex:0];
          [enc setBuffer:gl.post_attn_ln offset:0 atIndex:1];
          [enc setBuffer:b->d_h offset:0 atIndex:2];
          [enc setBytes:&np length:sizeof(np) atIndex:3];
          [enc dispatchThreadgroups:MTLSizeMake(static_cast<NSUInteger>(T), 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
        }

        for(size_t si = 0; si < n_steers; ++si)
        {
          float const sc = steers[si].attn_scales[l];
          if(sc != 0.0f)
          {
            steer_params sp{ static_cast<uint32_t>(H), sc, steers[si].additive ? 1u : 0u, 0u };
            [enc setComputePipelineState:b->p_steer_apply];
            [enc setBuffer:b->d_h offset:0 atIndex:0];
            [enc setBuffer:gs->steering[si].d_attn offset:static_cast<size_t>(l) * static_cast<size_t>(H) * sizeof(float) atIndex:1];
            [enc setBytes:&sp length:sizeof(sp) atIndex:2];
            [enc dispatchThreadgroups:MTLSizeMake(static_cast<NSUInteger>(T), 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
          }
        }

        if(do_trace)
        {
          if(flush_sync() != 0) return -1;
          std::snprintf(name_buf, sizeof(name_buf), "l%d.attn.out", l);
          emit_trace_shared(trace_cb, trace_ctx, name_buf, H, 0, 1, b->d_h, last_x_float, static_cast<size_t>(H));
        }

        if(!(abl & 1))
        {
          uint32_t const elems = static_cast<uint32_t>(T * H);
          [enc setComputePipelineState:b->p_add_inplace];
          [enc setBuffer:b->d_x offset:0 atIndex:0];
          [enc setBuffer:b->d_h offset:0 atIndex:1];
          [enc setBytes:&elems length:sizeof(elems) atIndex:2];
          [enc dispatchThreads:MTLSizeMake(elems, 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
        }

        // pre_ffn_ln + SwiGLU MLP + post_ffn_ln + steering + residual add
        {
          norm_params np{ static_cast<uint32_t>(H), b->rms_norm_eps, 1u, 0u };
          [enc setComputePipelineState:b->p_rmsnorm];
          [enc setBuffer:b->d_x offset:0 atIndex:0];
          [enc setBuffer:gl.pre_ffn_ln offset:0 atIndex:1];
          [enc setBuffer:b->d_h offset:0 atIndex:2];
          [enc setBytes:&np length:sizeof(np) atIndex:3];
          [enc dispatchThreadgroups:MTLSizeMake(static_cast<NSUInteger>(T), 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
        }

        if(T == 1)
        {
          swiglu_gemv_params sp{ static_cast<uint32_t>(I), static_cast<uint32_t>(H), hi_first, 0u,
                                 gl.mlp_gate.scale2, gl.mlp_up.scale2 };
          [enc setComputePipelineState:b->p_gemv_nvfp4_swiglu];
          [enc setBuffer:gl.mlp_gate.w offset:0 atIndex:0];
          [enc setBuffer:gl.mlp_gate.sc offset:0 atIndex:1];
          [enc setBuffer:gl.mlp_up.w offset:0 atIndex:2];
          [enc setBuffer:gl.mlp_up.sc offset:0 atIndex:3];
          [enc setBuffer:b->d_h offset:0 atIndex:4];
          [enc setBuffer:b->d_mlp_g offset:0 atIndex:5];
          [enc setBytes:&sp length:sizeof(sp) atIndex:6];
          [enc dispatchThreadgroups:MTLSizeMake(static_cast<NSUInteger>((I + 7) / 8), 1, 1)
              threadsPerThreadgroup:MTLSizeMake(128, 1, 1)];
        }
        else
        {
          encode_linear_nvfp4(enc, *b, gl.mlp_gate, b->d_h, 0, b->d_mlp_g, 0, T, hi_first);
          encode_linear_nvfp4(enc, *b, gl.mlp_up, b->d_h, 0, b->d_mlp_u, 0, T, hi_first);
          uint32_t const elems = static_cast<uint32_t>(T * I);
          [enc setComputePipelineState:b->p_swiglu];
          [enc setBuffer:b->d_mlp_g offset:0 atIndex:0];
          [enc setBuffer:b->d_mlp_u offset:0 atIndex:1];
          [enc setBuffer:b->d_mlp_g offset:0 atIndex:2];
          [enc setBytes:&elems length:sizeof(elems) atIndex:3];
          [enc dispatchThreads:MTLSizeMake(elems, 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
        }

        encode_linear_nvfp4(enc, *b, gl.mlp_down, b->d_mlp_g, 0, b->d_o, 0, T, hi_first);
        {
          norm_params np{ static_cast<uint32_t>(H), b->post_norm_eps, 1u, 0u };
          [enc setComputePipelineState:b->p_rmsnorm];
          [enc setBuffer:b->d_o offset:0 atIndex:0];
          [enc setBuffer:gl.post_ffn_ln offset:0 atIndex:1];
          [enc setBuffer:b->d_h offset:0 atIndex:2];
          [enc setBytes:&np length:sizeof(np) atIndex:3];
          [enc dispatchThreadgroups:MTLSizeMake(static_cast<NSUInteger>(T), 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
        }

        for(size_t si = 0; si < n_steers; ++si)
        {
          float const sc = steers[si].ffn_scales[l];
          if(sc != 0.0f)
          {
            steer_params sp{ static_cast<uint32_t>(H), sc, steers[si].additive ? 1u : 0u, 0u };
            [enc setComputePipelineState:b->p_steer_apply];
            [enc setBuffer:b->d_h offset:0 atIndex:0];
            [enc setBuffer:gs->steering[si].d_ffn offset:static_cast<size_t>(l) * static_cast<size_t>(H) * sizeof(float) atIndex:1];
            [enc setBytes:&sp length:sizeof(sp) atIndex:2];
            [enc dispatchThreadgroups:MTLSizeMake(static_cast<NSUInteger>(T), 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
          }
        }

        if(do_trace)
        {
          if(flush_sync() != 0) return -1;
          std::snprintf(name_buf, sizeof(name_buf), "l%d.ffn.out", l);
          emit_trace_shared(trace_cb, trace_ctx, name_buf, H, 0, 1, b->d_h, last_x_float, static_cast<size_t>(H));
        }

        if(!(abl & 2))
        {
          uint32_t const elems = static_cast<uint32_t>(T * H);
          [enc setComputePipelineState:b->p_add_inplace];
          [enc setBuffer:b->d_x offset:0 atIndex:0];
          [enc setBuffer:b->d_h offset:0 atIndex:1];
          [enc setBytes:&elems length:sizeof(elems) atIndex:2];
          [enc dispatchThreads:MTLSizeMake(elems, 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
        }

        if(do_trace || (cap && last_chunk && cap->layers && cap->layers[l]))
        {
          if(flush_sync() != 0) return -1;
          if(do_trace)
          {
            std::snprintf(name_buf, sizeof(name_buf), "l%d.hidden", l);
            emit_trace_shared(trace_cb, trace_ctx, name_buf, H, 0, 1, b->d_x, last_x_float, static_cast<size_t>(H));
          }
          if(cap && last_chunk && cap->layers && cap->layers[l])
          {
            std::memcpy(cap->layers[l], static_cast<float const *>(b->d_x.contents) + last_x_float, static_cast<size_t>(H) * sizeof(float));
          }
        }
      }

      // 3. Final out_norm (plain RMSNorm, NOT 1+w) + lm_head + logit softcap on last chunk
      if(last_chunk)
      {
        {
          norm_params np{ static_cast<uint32_t>(H), b->rms_norm_eps, 0u, 0u };
          [enc setComputePipelineState:b->p_rmsnorm];
          [enc setBuffer:b->d_x offset:last_x_float * sizeof(float) atIndex:0];
          [enc setBuffer:b->out_norm offset:0 atIndex:1];
          [enc setBuffer:b->d_h offset:0 atIndex:2];
          [enc setBytes:&np length:sizeof(np) atIndex:3];
          [enc dispatchThreadgroups:MTLSizeMake(1, 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
        }
        if(do_trace || (cap && cap->final_hidden))
        {
          if(flush_sync() != 0) return -1;
          if(do_trace) emit_trace_shared(trace_cb, trace_ctx, "hidden", H, 0, 1, b->d_h, 0, static_cast<size_t>(H));
          if(cap && cap->final_hidden)
          {
            std::memcpy(cap->final_hidden, b->d_h.contents, static_cast<size_t>(H) * sizeof(float));
          }
        }
        encode_linear_nvfp4(enc, *b, b->lm_head, b->d_h, 0, b->d_logits, 0, 1, hi_first);
        {
          softcap_params sp{ static_cast<uint32_t>(b->vocab), b->output_multiplier, b->final_logit_softcapping, 0u };
          [enc setComputePipelineState:b->p_logit_softcap];
          [enc setBuffer:b->d_logits offset:0 atIndex:0];
          [enc setBytes:&sp length:sizeof(sp) atIndex:1];
          [enc dispatchThreads:MTLSizeMake(static_cast<NSUInteger>(b->vocab), 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
        }
      }

      [enc endEncoding];
      [cmd commit];
      [cmd waitUntilCompleted];
      if(cmd.status == MTLCommandBufferStatusError)
      {
        set_err(err_buf, err_cap, "metal command error", cmd.error ? cmd.error.localizedDescription.UTF8String : "unknown");
        return -1;
      }

      if(last_chunk)
      {
        std::memcpy(logits_out, b->d_logits.contents, static_cast<size_t>(b->vocab) * sizeof(float));
        if(cap && cap->logits) std::memcpy(cap->logits, b->d_logits.contents, static_cast<size_t>(b->vocab) * sizeof(float));
      }
      offset += static_cast<size_t>(T);
    }
    (void)step_sync;
    return 0;
  }
}

} // extern "C"
