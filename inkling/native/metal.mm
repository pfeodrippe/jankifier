// The Metal backend: the forward pass of a chunk of tokens as one command
// buffer of compute kernels (kernels.metal), following cpu.cpp step by step.
//
// Weights are Metal buffers over the mapped model file (no copies). A
// session's caches are shared-memory Metal buffers, so the CPU path can read
// and continue them: tracing a token runs it on the CPU over the same state.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

#include "internal.hpp"

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <map>

namespace inkling
{
  namespace
  {
    char const *const kernel_source{
#include "kernels.metal"
    };

    // Mirrors of the kernels' parameter structs.
    struct embed_params
    {
      uint32_t h, slot, tmax;
      float eps;
    };

    struct vec_params
    {
      uint32_t t0, dst_t0, h, tmax, nsrc, src[6], has_query, query_row[3], nprev, prev[2], msg_row[3], tmp_in[3], tmp_msg[3],
        from_tmp;
      float eps;
    };

    struct ctl_params
    {
      uint32_t h, rank, tmax, tmp_in[3], tmp_msg[3];
    };

    struct lin_params
    {
      uint32_t rows, in, nt, mode;
      float cap;
    };

    struct conv_params
    {
      uint32_t ch, nt, mode, dst, tmax, h, heads;
      float norm;
      uint32_t keep;
    };

    struct steer_params
    {
      uint32_t h;
      float scale;
    };

    struct kvs_params
    {
      uint32_t p0, slots, kvh;
      float clip, eps;
    };

    struct qp_params
    {
      uint32_t p0, heads, kvh, tmax, global;
      float qclip, rclip, log_floor, log_alpha;
    };

    struct rb_params
    {
      uint32_t heads, extent;
    };

    struct ab_params
    {
      uint32_t p0, nt, t0, tn, heads, kvh, slots, window, extent, nkp, rows, tmax;
      float scale;
    };

    struct att_params
    {
      uint32_t p0, heads, kvh, slots, window, extent;
      float scale;
    };

    struct rows_params
    {
      uint32_t p0, heads, kvh, slots, window, extent, most;
      float scale;
    };

    struct grp_params
    {
      uint32_t routes, experts;
    };
    struct ggu_params
    {
      uint32_t topk, rows, cols;
      float gate_cap, up_cap, den;
    };
    struct gdn_params
    {
      uint32_t rows, cols;
      float den;
    };
    struct gcomb_params
    {
      uint32_t topk, rows;
    };

    struct tap_params
    {
      uint32_t h, p0, slots, ntaps, tap, src_row;
    };

    // A matrix of linear_multi with its input and output.
    struct lin_part
    {
      tensor const *w;
      id<MTLBuffer> x, y;
    };

    struct multi_params
    {
      uint32_t in, nt, mode;
      float cap;
      uint32_t count;
      uint32_t ends[6];
    };

    struct split_params
    {
      uint32_t p0, heads, kvh, slots, extent, chunk, splits;
      float scale;
    };

    // att_split: at most this many chunks of keys, each at least this many keys.
    constexpr uint32_t split_most{ 64 };
    constexpr uint32_t split_least{ 512 };
    // Where the split starts (keys): measured faster alone from 2,000 tokens on (34.0
    // against 35.9 tokens a second), slower under contention at 1,364; four chunks.
    constexpr uint32_t split_from{ 4 * split_least };

    struct route_params
    {
      uint32_t h, ne, topk, mode, has_bias;
      float route_scale;
    };

    struct gu_params
    {
      uint32_t topk, rows, cols, quant;
      float gate_cap, up_cap, den;
    };

    struct aq_params
    {
      uint32_t width, mode;
    };

    struct dn_params
    {
      uint32_t topk, rows, cols, quant;
      float den;
    };

    // Residual stream slots, plus two for each controller's input and message
    // (up to 3 inputs computed together).
    constexpr uint32_t stream_slots{ 12 };
    constexpr uint32_t tmp_in_slot(uint32_t const z)
    {
      return stream_slots + 2 * z;
    }
    constexpr uint32_t tmp_msg_slot(uint32_t const z)
    {
      return stream_slots + 2 * z + 1;
    }
  }

  struct metal_scratch;

  struct metal_backend
  {
    id<MTLDevice> device;
    id<MTLCommandQueue> queue;
    id<MTLComputePipelineState> embed, mix_norm, mix_pair, controller, linear1, linear4, linear_mm, multi1, multi4, tap_store, conv_fixed, conv_dyn, kv_store, steer,
      q_prep, att1, att8, att32, att_split, att_merge, att_rows, att_rows_merge, rel_bias, att_scores, att_softmax, att_pv, route, gu_nv, gu_mx, act_quant, dn_nv,
      dn_mx;
    // The draft model's Markov head's fold of the output head (made once).
    id<MTLBuffer> fold, fold_b;
    // A batch's routes by expert.
    id<MTLComputePipelineState> conv_fixed_par, conv_history;
    id<MTLComputePipelineState> route_count, route_place, gate_up_grouped, down_grouped, down_combine, gate_up_grouped_mx, down_grouped_mx;
    // The draft model's kernels.
    id<MTLComputePipelineState> draft_fold, draft_mix, draft_norm, draft_block, draft_head, draft_attention, draft_elementwise,
      draft_mk_input, draft_mk_gates, draft_mk_pick, draft_mk_choose;
    std::unordered_map<void const *, id<MTLBuffer>> weights;
    // Half-float copies of projection weights, for the batched kernels.
    std::unordered_map<void const *, id<MTLBuffer>> halves;
    std::vector<id<MTLBuffer>> message_queries;
    // Per layer: the relative-position projection transposed, F32 [extent, 16].
    std::vector<id<MTLBuffer>> rel;
    id<MTLBuffer> e4m3;
    id<MTLBuffer> dummy;
    // The forwards' working buffers, one set for the model (its forwards run one at a time),
    // made at the first forward and made again larger for a larger context.
    std::unique_ptr<metal_scratch> scratch;
    ~metal_backend();
  };

  // A session's own buffers: its caches, its convolutions' histories, what a draft's check
  // keeps, its taps.
  struct metal_session
  {
    metal_backend *backend{};
    uint32_t tmax{};
    std::vector<id<MTLBuffer>> k, v;
    std::vector<std::array<id<MTLBuffer>, 4>> conv;
    // A draft's check's inputs to each convolution (visit_cache::kept).
    std::vector<std::array<id<MTLBuffer>, 4>> kept;
    // The taps' ring for a draft model (session::tap_ring), when kept.
    id<MTLBuffer> taps;
    // The session's steering directions, one entry a layer, uploaded when its
    // version changes.
    std::vector<id<MTLBuffer>> steer_attn, steer_ffn;
    uint64_t steer_version{};
  };

  // A forward's working buffers, for chunks of up to `tmax` tokens, batches of up to
  // max_batch sessions, and contexts of up to `context` tokens (the batched attention's
  // scores).
  struct metal_scratch
  {
    uint32_t tmax{};
    int64_t context{};
    id<MTLBuffer> ids, stream, q, r, gate, sink, kraw, vraw, dynk, dynv, kc, vc, attended, out, ffn_in, xq, xmax, chosen,
      cw, act, amax, ffn, hidden, logits, rlogits, qg, bias, scores, inv, part;
    // A controller's normalized pair and its projection, for each of 3 inputs.
    id<MTLBuffer> pair[3], cmp[3];
    // A batch's routes by expert: their order, tiles and count, and each
    // route's down projection.
    id<MTLBuffer> order, tiles, ntiles, route_out, counts;
    uint32_t max_tiles{};
    // Bytes of `scores`: the batched attention's scratch.
    size_t scores_bytes{};
    id<MTLBuffer> normed[3];
  };

  metal_backend::~metal_backend() = default;

  namespace
  {
    id<MTLLibrary> compile(id<MTLDevice> device, int tb, int nsg)
    {
      MTLCompileOptions *const options{ [MTLCompileOptions new] };
      options.preprocessorMacros = @{ @"TB" : @(tb), @"NSG" : @(nsg) };
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
      // The quantizers and the running softmax rely on IEEE behaviour.
      options.fastMathEnabled = NO;
#pragma clang diagnostic pop
      NSError *error{ nil };
      id<MTLLibrary> const lib{ [device newLibraryWithSource:@(kernel_source) options:options error:&error] };
      if(!lib)
      {
        fail(std::string{ "Metal kernels don't compile: " } + error.localizedDescription.UTF8String);
      }
      return lib;
    }

    id<MTLComputePipelineState> pipeline(id<MTLDevice> device, id<MTLLibrary> lib, char const *name, uint32_t threads)
    {
      id<MTLFunction> const fn{ [lib newFunctionWithName:@(name)] };
      if(!fn)
      {
        fail(std::string{ "no Metal kernel " } + name);
      }
      NSError *error{ nil };
      id<MTLComputePipelineState> const p{ [device newComputePipelineStateWithFunction:fn error:&error] };
      if(!p)
      {
        fail(std::string{ "Metal pipeline " } + name + ": " + error.localizedDescription.UTF8String);
      }
      if(p.maxTotalThreadsPerThreadgroup < threads)
      {
        fail(std::string{ "Metal kernel " } + name + " can't run " + std::to_string(threads) + " threads per group");
      }
      return p;
    }

    // A buffer over a tensor's bytes in the mapped model file.
    id<MTLBuffer> weight(metal_backend &b, tensor const *t, dtype expected)
    {
      if(!t)
      {
        return b.dummy;
      }
      if(t->type != expected)
      {
        fail("the tensor " + t->name + " is " + dtype_name(t->type) + ", and the Metal kernels need "
             + dtype_name(expected));
      }
      auto const it{ b.weights.find(t->data) };
      if(it != b.weights.end())
      {
        return it->second;
      }
      size_t const len{ (t->nbytes + 16383) / 16384 * 16384 };
      id<MTLBuffer> const buf{ [b.device newBufferWithBytesNoCopy:const_cast<void *>(t->data)
                                                           length:len
                                                          options:MTLResourceStorageModeShared
                                                      deallocator:nil] };
      if(!buf)
      {
        fail("can't make a Metal buffer of " + t->name);
      }
      b.weights.emplace(t->data, buf);
      return buf;
    }

    id<MTLBuffer> scratch_buffer(metal_backend &b, size_t bytes);

    // A BF16 matrix [rows, in] as IEEE halves, with zero rows up to a
    // multiple of 32, made on first use. A BF16 value below 2^-17 in
    // magnitude has no exact half: it is rounded (by less than 2^-25).
    id<MTLBuffer> half_weight(metal_backend &b, model const &m, tensor const *t)
    {
      auto const it{ b.halves.find(t->data) };
      if(it != b.halves.end())
      {
        return it->second;
      }
      auto const rows{ t->dim(0) };
      auto const in{ t->dim(1) };
      auto const padded{ (rows + 31) / 32 * 32 };
      id<MTLBuffer> const buf{ scratch_buffer(b, static_cast<size_t>(padded * in) * sizeof(_Float16)) };
      auto const *const src{ static_cast<uint16_t const *>(t->data) };
      auto *const dst{ static_cast<_Float16 *>(buf.contents) };
      m.workers->run(rows, 64, [&](int64_t r0, int64_t r1) {
        for(int64_t i{ r0 * in }; i < r1 * in; ++i)
        {
          dst[i] = static_cast<_Float16>(bf16_to_f32(src[i]));
        }
      });
      b.halves.emplace(t->data, buf);
      return buf;
    }

    id<MTLBuffer> scratch_buffer(metal_backend &b, size_t bytes)
    {
      id<MTLBuffer> const buf{ [b.device newBufferWithLength:std::max<size_t>(bytes, 16)
                                                     options:MTLResourceStorageModeShared] };
      if(!buf)
      {
        fail("can't allocate a Metal buffer of " + std::to_string(bytes) + " bytes");
      }
      return buf;
    }
  }

  metal_backend *metal_open(model &m)
  {
    @autoreleasepool
    {
      auto const &c{ m.cfg };
      // The kernels fix these sizes.
      if(c.hidden != 2304 || c.head_dim != 128 || c.local_head_dim != 128 || c.rel_dim != 16 || c.conv_taps != 4
         || c.experts != 128 || c.top_k != 8 || c.expert_width != 1152 || (c.loop && c.gate_rank != 64)
         || c.heads != c.local_heads || c.kv_heads != c.local_kv_heads)
      {
        return nullptr;
      }
      // The forward's bookkeeping holds at most 6 sources and 2 message
      // sources per kernel, in stream_slots slots: follow the plan and count
      // (as metal_forward does; specs/models/Stream.lean).
      {
        size_t blocks{}, previous{}, prelude{}, live{ 1 };
        for(auto const &visit : m.plan)
        {
          bool const looped{ c.loop && visit.layer == c.loop_start };
          if(looped && visit.pass == 0)
          {
            prelude = blocks;
          }
          else if(looped)
          {
            if(blocks < prelude + 1)
            {
              return nullptr;
            }
            live -= previous;
            previous = blocks - prelude;
            blocks = prelude;
          }
          if(visit.layer % c.residual_block == 0)
          {
            ++blocks;
            ++live;
          }
          if(blocks + 1 > 6 || previous > 2 || live > stream_slots)
          {
            return nullptr;
          }
        }
      }
      id<MTLDevice> const device{ MTLCreateSystemDefaultDevice() };
      if(!device)
      {
        return nullptr;
      }
      auto b{ std::make_unique<metal_backend>() };
      b->device = device;
      b->queue = [device newCommandQueue];
      id<MTLLibrary> const lib{ compile(device, 1, 1) };
      id<MTLLibrary> const lib4{ compile(device, 4, 1) };
      id<MTLLibrary> const lib8{ compile(device, 1, 8) };
      id<MTLLibrary> const lib32{ compile(device, 1, 32) };
      b->embed = pipeline(device, lib, "embed", 160);
      b->mix_norm = pipeline(device, lib, "mix_norm", 160);
      b->steer = pipeline(device, lib, "steer", 160);
      b->mix_pair = pipeline(device, lib, "mix_pair", 160);
      b->controller = pipeline(device, lib, "controller", 32);
      b->linear1 = pipeline(device, lib, "linear", 32);
      b->linear4 = pipeline(device, lib4, "linear", 32);
      b->multi1 = pipeline(device, lib, "linear_multi", 32);
      b->multi4 = pipeline(device, lib4, "linear_multi", 32);
      b->tap_store = pipeline(device, lib, "tap_store", 64);
      b->linear_mm = pipeline(device, lib, "linear_mm", 32);
      b->conv_fixed = pipeline(device, lib, "conv_fixed", 32);
      b->conv_dyn = pipeline(device, lib, "conv_dyn", 32);
      b->kv_store = pipeline(device, lib, "kv_store", 32);
      b->q_prep = pipeline(device, lib, "q_prep", 32);
      b->att1 = pipeline(device, lib, "attention", 32);
      b->att8 = pipeline(device, lib8, "attention", 256);
      b->att32 = pipeline(device, lib32, "attention", 1024);
      b->att_split = pipeline(device, lib8, "att_split", 256);
      b->att_merge = pipeline(device, lib, "att_merge", 32);
      b->att_rows = pipeline(device, lib8, "att_rows", 256);
      b->att_rows_merge = pipeline(device, lib, "att_rows_merge", 32);
      b->rel_bias = pipeline(device, lib, "rel_bias", 32);
      b->att_scores = pipeline(device, lib, "att_scores", 32);
      b->att_softmax = pipeline(device, lib, "att_softmax", 128);
      b->att_pv = pipeline(device, lib, "att_pv", 32);
      b->route = pipeline(device, lib, "route", 160);
      b->gu_nv = pipeline(device, lib, "gate_up_nvfp4", 32);
      b->gu_mx = pipeline(device, lib, "gate_up_mxfp8", 32);
      b->act_quant = pipeline(device, lib, "act_quant", 96);
      b->dn_nv = pipeline(device, lib, "down_nvfp4", 32);
      b->dn_mx = pipeline(device, lib, "down_mxfp8", 32);
      b->route_count = pipeline(device, lib, "route_count", 256);
      b->route_place = pipeline(device, lib, "route_place", 256);
      b->conv_fixed_par = pipeline(device, lib, "conv_fixed_par", 32);
      b->conv_history = pipeline(device, lib, "conv_history", 32);
      b->gate_up_grouped = pipeline(device, lib, "gate_up_grouped", 128);
      b->down_grouped = pipeline(device, lib, "down_grouped", 128);
      b->down_combine = pipeline(device, lib, "down_combine", 32);
      b->gate_up_grouped_mx = pipeline(device, lib, "gate_up_grouped_mx", 128);
      b->down_grouped_mx = pipeline(device, lib, "down_grouped_mx", 128);
      b->dummy = scratch_buffer(*b, 16384);
      b->draft_fold = pipeline(device, lib, "draft_fold", 256);
      b->draft_mix = pipeline(device, lib, "draft_mix", 256);
      b->draft_norm = pipeline(device, lib, "draft_norm", 256);
      b->draft_block = pipeline(device, lib, "draft_block", 256);
      b->draft_head = pipeline(device, lib, "draft_head", 128);
      b->draft_attention = pipeline(device, lib, "draft_attention", 128);
      b->draft_elementwise = pipeline(device, lib, "draft_elementwise", 32);
      b->draft_mk_input = pipeline(device, lib, "draft_mk_input", 32);
      b->draft_mk_gates = pipeline(device, lib, "draft_mk_gates", 32);
      b->draft_mk_pick = pipeline(device, lib, "draft_mk_pick", 256);
      b->draft_mk_choose = pipeline(device, lib, "draft_mk_choose", 32);
      b->e4m3 = scratch_buffer(*b, 256 * sizeof(float));
      auto *const table{ static_cast<float *>(b->e4m3.contents) };
      for(int i{}; i < 256; ++i)
      {
        table[i] = e4m3_to_f32(static_cast<uint8_t>(i));
      }
      // Buffers for every tensor the kernels read, made now so that a bad
      // dtype fails here.
      for(auto const &w : m.layers)
      {
        auto const &a{ w.attn };
        for(auto const t : { a.wq, a.wk, a.wv, a.wo, a.wr, a.gate, a.sink, a.rel_proj, a.q_scale, a.r_scale, w.router,
                             w.mlp_norm, w.attn_norm[0], w.attn_norm[1], w.attn_norm[2], w.attn_conv.weight,
                             w.mlp_conv.weight, a.k_conv.weight, a.k_conv.static_w, a.k_conv.weight_proj,
                             a.v_conv.weight, a.v_conv.static_w, a.v_conv.weight_proj })
        {
          weight(*b, t, dtype::bf16);
        }
        for(auto const t : { w.attn_query, w.mlp_query, w.router_bias, w.gate_up.amax, w.down.amax })
        {
          weight(*b, t, dtype::f32);
        }
        for(auto const &g : w.messages)
        {
          weight(*b, g.down, dtype::bf16);
          weight(*b, g.gain, dtype::bf16);
          weight(*b, g.forget, dtype::bf16);
        }
        weight(*b, w.gate_up.weight, dtype::u32);
        weight(*b, w.gate_up.scales, dtype::u8);
        weight(*b, w.down.weight, dtype::u32);
        weight(*b, w.down.scales, dtype::u8);
        id<MTLBuffer> mq{ b->dummy };
        if(!w.message_queries.empty())
        {
          mq = scratch_buffer(*b, w.message_queries.size() * sizeof(float));
          std::memcpy(mq.contents, w.message_queries.data(), w.message_queries.size() * sizeof(float));
        }
        b->message_queries.push_back(mq);
        auto const extent{ static_cast<size_t>(a.rel_extent) };
        auto const rd{ static_cast<size_t>(c.rel_dim) };
        id<MTLBuffer> const rel{ scratch_buffer(*b, extent * rd * sizeof(float)) };
        auto *const out{ static_cast<float *>(rel.contents) };
        for(size_t d{}; d < extent; ++d)
        {
          for(size_t i{}; i < rd; ++i)
          {
            out[d * rd + i] = a.rel_proj->get(static_cast<int64_t>(i * extent + d));
          }
        }
        b->rel.push_back(rel);
      }
      weight(*b, m.embed, dtype::bf16);
      weight(*b, m.unembed, dtype::bf16);
      weight(*b, m.embed_norm, dtype::bf16);
      weight(*b, m.out_norm, dtype::bf16);
      weight(*b, m.out_query, dtype::f32);
      return b.release();
    }
  }

  void metal_close(metal_backend *b)
  {
    delete b;
  }

  metal_session *metal_new_session(session &s)
  {
    @autoreleasepool
    {
      auto &m{ *s.model };
      auto &b{ *m.gpu };
      auto const &c{ m.cfg };
      auto g{ std::make_unique<metal_session>() };
      g->backend = &b;
      g->tmax = static_cast<uint32_t>(max_chunk);
      size_t const f{ sizeof(float) };
      for(auto &vc : s.caches)
      {
        id<MTLBuffer> const kb{ scratch_buffer(b, vc.kv_elements() * 2) };
        id<MTLBuffer> const vb{ scratch_buffer(b, vc.kv_elements() * 2) };
        vc.k = static_cast<uint16_t *>(kb.contents);
        vc.v = static_cast<uint16_t *>(vb.contents);
        g->k.push_back(kb);
        g->v.push_back(vb);
        std::array<id<MTLBuffer>, 4> hist;
        std::array<id<MTLBuffer>, 4> kept;
        for(size_t i{}; i < 4; ++i)
        {
          hist[i] = scratch_buffer(b, static_cast<size_t>(c.conv_taps - 1) * vc.conv_width[i] * f);
          vc.conv[i] = static_cast<float *>(hist[i].contents);
          kept[i] = scratch_buffer(b, static_cast<size_t>(max_rows) * vc.conv_width[i] * f);
          vc.kept[i] = static_cast<float *>(kept[i].contents);
        }
        g->conv.push_back(hist);
        g->kept.push_back(kept);
      }
      return g.release();
    }
  }

  // The model's working buffers for a forward of sessions of up to `context` tokens: made
  // the first time, and again when a larger context needs larger ones.
  metal_scratch &scratch_for(model &m, int64_t const context)
  {
    auto &b{ *m.gpu };
    if(b.scratch && b.scratch->context >= context)
    {
      return *b.scratch;
    }
    @autoreleasepool
    {
      auto const &c{ m.cfg };
      b.scratch.reset();
      auto g{ std::make_unique<metal_scratch>() };
      g->tmax = static_cast<uint32_t>(max_chunk);
      g->context = context;
      size_t const t{ g->tmax };
      size_t const h{ static_cast<size_t>(c.hidden) };
      size_t const f{ sizeof(float) };
      size_t const qw{ static_cast<size_t>(c.heads) * c.head_dim };
      size_t const kw{ static_cast<size_t>(c.kv_heads) * c.head_dim };
      g->ids = scratch_buffer(b, t * sizeof(int32_t));
      g->stream = scratch_buffer(b, (stream_slots + 6) * t * h * f);
      for(size_t z{}; z < 3; ++z)
      {
        g->pair[z] = scratch_buffer(b, t * 2 * h * f);
        g->cmp[z] = scratch_buffer(b, t * 64 * f);
      }
      g->rlogits = scratch_buffer(b, t * c.experts * f);
      // The batched attention: queries by group (with a tile of slack),
      // biases, and scores [8 groups, rows, slots] for as many of the
      // chunk's tokens as fit in half a gigabyte (at least a tile's).
      size_t const per{ static_cast<size_t>(c.heads / c.kv_heads) };
      g->qg = scratch_buffer(b, (c.kv_heads * t * per + 32) * c.head_dim * f);
      g->bias = scratch_buffer(b, t * c.heads * std::max(c.rel_extent, c.window) * f);
      g->inv = scratch_buffer(b, t * c.heads * f);
      size_t const slots{ static_cast<size_t>((context + 31) / 32 * 32) };
      size_t const full{ c.kv_heads * ((t * per + 31) / 32 * 32) * slots * f };
      g->scores_bytes = std::min(full, std::max<size_t>(512u << 20, c.kv_heads * 32 * slots * f));
      g->scores = scratch_buffer(b, g->scores_bytes);
      // att_split's records: a head a chunk, 33 float4s.
      // att_rows' chunks: up to 16 tokens, 64 chunks each.
      g->part = scratch_buffer(b, static_cast<size_t>(16) * split_most * c.heads * 33 * 4 * f);
      for(auto &n : g->normed)
      {
        n = scratch_buffer(b, t * h * f);
      }
      g->q = scratch_buffer(b, t * qw * f);
      g->r = scratch_buffer(b, t * c.heads * c.rel_dim * f);
      g->gate = scratch_buffer(b, t * qw * f);
      g->sink = scratch_buffer(b, t * c.heads * f);
      g->kraw = scratch_buffer(b, t * kw * f);
      g->vraw = scratch_buffer(b, t * kw * f);
      g->dynk = scratch_buffer(b, t * c.kv_heads * c.conv_taps * f);
      g->dynv = scratch_buffer(b, t * c.kv_heads * c.conv_taps * f);
      g->kc = scratch_buffer(b, t * kw * f);
      g->vc = scratch_buffer(b, t * kw * f);
      g->attended = scratch_buffer(b, t * qw * f);
      g->out = scratch_buffer(b, t * h * f);
      g->ffn_in = scratch_buffer(b, t * h * f);
      g->xq = scratch_buffer(b, t * h * f);
      g->xmax = scratch_buffer(b, t * f);
      g->chosen = scratch_buffer(b, t * c.top_k * sizeof(uint32_t));
      g->cw = scratch_buffer(b, t * c.top_k * f);
      g->act = scratch_buffer(b, t * c.top_k * c.expert_width * f);
      g->amax = scratch_buffer(b, t * c.top_k * f);
      g->ffn = scratch_buffer(b, t * h * f);
      g->order = scratch_buffer(b, t * c.top_k * sizeof(uint32_t));
      g->max_tiles = static_cast<uint32_t>((t * c.top_k + 31) / 32 + c.experts);
      g->tiles = scratch_buffer(b, g->max_tiles * 4 * sizeof(uint32_t));
      g->ntiles = scratch_buffer(b, 4 * sizeof(uint32_t));
      g->counts = scratch_buffer(b, static_cast<size_t>(c.experts) * sizeof(uint32_t));
      g->route_out = scratch_buffer(b, t * c.top_k * h * f);
      // Up to max_rows tokens' outputs (all_logits).
      g->hidden = scratch_buffer(b, std::max<size_t>(t, max_rows) * h * f);
      // Up to max_rows tokens' logits (all_logits), or a batch's (a row a session).
      g->logits = scratch_buffer(b, static_cast<size_t>(std::max(max_rows, max_batch)) * (c.unpadded_vocab + 4) * f);
      b.scratch = std::move(g);
      return *b.scratch;
    }
  }

  void metal_free_session(metal_session *g)
  {
    delete g;
  }

  // The draft model's buffers.
  struct metal_drafter
  {
    std::vector<id<MTLBuffer>> ring_k, ring_v;
    id<MTLBuffer> ring_pos, mix, kc, vc, hs, x, q, kb, vb, att, o, gate, up, dh, base, f, state, in, proj, z, fz,
      part, tokens;
    uint32_t mix_rows{};
  };

  void metal_free_drafter(metal_drafter *g)
  {
    delete g;
  }

  namespace
  {
    struct fold_params
    {
      uint32_t h, rank;
    };
    struct dmix_params
    {
      uint32_t h, p0, tap_slots, ntaps;
      float alpha[4];
      float eps;
    };
    struct dnorm_params
    {
      uint32_t h, src_row;
      float eps;
    };
    struct dblock_params
    {
      uint32_t h, anchor;
      float eps;
    };
    struct dhead_params
    {
      uint32_t hd, stride, p0;
      float eps, log2theta;
      uint32_t norm, rope, slots, to_ring;
    };
    struct datt_params
    {
      uint32_t heads, kv_heads, hd, slots;
      int32_t lo, hi;
      uint32_t rows;
      float scale;
    };
    struct dew_params
    {
      uint32_t n, mode;
    };
    struct dmk_params
    {
      uint32_t rank, h, step, vocab, chunk;
    };
  }

  void metal_prepare_drafter(drafter &d, session const &s)
  {
    @autoreleasepool
    {
      auto &m{ *d.m };
      auto &b{ *s.gpu->backend };
      auto const &c{ m.cfg };
      uint32_t const h{ static_cast<uint32_t>(c.hidden) };
      uint32_t const rows{ static_cast<uint32_t>(d.block) };
      uint32_t const kvw{ static_cast<uint32_t>(d.kv_heads * d.head_dim) };
      uint32_t const qw{ static_cast<uint32_t>(d.heads * d.head_dim) };
      uint32_t const width{ static_cast<uint32_t>(d.lw[0].gate->dim(0)) };
      uint32_t const vocab{ static_cast<uint32_t>(c.unpadded_vocab) };
      size_t const f{ sizeof(float) };
      std::lock_guard<std::mutex> const one{ m.running };
      auto g{ std::make_unique<metal_drafter>() };
      size_t const ring{ static_cast<size_t>(kvw) * d.slots * f };
      for(int32_t l{}; l < d.layers; ++l)
      {
        g->ring_k.push_back(scratch_buffer(b, ring));
        g->ring_v.push_back(scratch_buffer(b, ring));
      }
      g->ring_pos = scratch_buffer(b, static_cast<size_t>(d.slots) * sizeof(int32_t));
      g->hs = scratch_buffer(b, rows * h * f);
      g->x = scratch_buffer(b, rows * h * f);
      g->q = scratch_buffer(b, rows * qw * f);
      g->kb = scratch_buffer(b, rows * kvw * f);
      g->vb = scratch_buffer(b, rows * kvw * f);
      g->att = scratch_buffer(b, rows * qw * f);
      g->o = scratch_buffer(b, rows * h * f);
      g->gate = scratch_buffer(b, rows * width * f);
      g->up = scratch_buffer(b, rows * width * f);
      g->dh = scratch_buffer(b, rows * h * f);
      g->base = scratch_buffer(b, static_cast<size_t>(rows) * vocab * f);
      g->f = scratch_buffer(b, h * f);
      g->state = scratch_buffer(b, static_cast<size_t>(d.rank) * f);
      g->in = scratch_buffer(b, static_cast<size_t>(d.rnn->dim(1)) * f);
      g->proj = scratch_buffer(b, static_cast<size_t>(d.rnn->dim(0)) * f);
      g->z = scratch_buffer(b, static_cast<size_t>(d.rank) * f);
      g->fz = scratch_buffer(b, static_cast<size_t>(m.unembed->dim(0)) * f);
      g->part = scratch_buffer(b, 1024 * 2 * f);
      g->tokens = scratch_buffer(b, 16 * sizeof(uint32_t));
      if(!b.fold)
      {
        // fold[v, t] = unembed[v] . hidden_out[:, t]: a step of the Markov head
        // reads it rather than the output head.
        b.fold = scratch_buffer(b, static_cast<size_t>(m.unembed->dim(0)) * d.rank * sizeof(uint16_t));
        b.fold_b = scratch_buffer(b, static_cast<size_t>(m.unembed->dim(0)) * f);
        id<MTLCommandBuffer> const cmd{ [b.queue commandBuffer] };
        id<MTLComputeCommandEncoder> const e{ [cmd computeCommandEncoder] };
        fold_params const fp{ h, static_cast<uint32_t>(d.rank) };
        [e setComputePipelineState:b.draft_fold];
        [e setBytes:&fp length:sizeof(fp) atIndex:0];
        [e setBuffer:weight(b, m.unembed, dtype::bf16) offset:0 atIndex:1];
        [e setBuffer:weight(b, d.hidden_out, dtype::bf16) offset:0 atIndex:2];
        [e setBuffer:weight(b, d.hidden_bias, dtype::bf16) offset:0 atIndex:3];
        [e setBuffer:b.fold offset:0 atIndex:4];
        [e setBuffer:b.fold_b offset:0 atIndex:5];
        [e dispatchThreadgroups:MTLSizeMake(static_cast<NSUInteger>(m.unembed->dim(0)), 1, 1)
          threadsPerThreadgroup:MTLSizeMake(static_cast<NSUInteger>(d.rank), 1, 1)];
        [e endEncoding];
        [cmd commit];
        [cmd waitUntilCompleted];
      }
      d.gpu = g.release();
    }
  }

  namespace
  {
    // The draft model's context rows for positions [from, from + n) (their taps
    // are in the session's ring) into each layer's ring of keys and values, on
    // `e`; the drafter's CPU side (ring_pos, fed) is the caller's.
    void encode_context(id<MTLComputeCommandEncoder> e, metal_backend &b, drafter &d, session const &s, uint32_t const from,
                        uint32_t const n)
    {
      if(n == 0)
      {
        return;
      }
      auto &m{ *d.m };
      auto &g{ *d.gpu };
      uint32_t const h{ static_cast<uint32_t>(m.cfg.hidden) };
      uint32_t const kvw{ static_cast<uint32_t>(d.kv_heads * d.head_dim) };
      uint32_t const ntaps{ static_cast<uint32_t>(d.visits.size() + 1) };
      size_t const f{ sizeof(float) };
      if(g.mix_rows < n)
      {
        g.mix_rows = std::max<uint32_t>(n, 64);
        g.mix = scratch_buffer(b, g.mix_rows * h * f);
        g.kc = scratch_buffer(b, g.mix_rows * kvw * f);
        g.vc = scratch_buffer(b, g.mix_rows * kvw * f);
      }
      auto const bind{ [&](NSUInteger i, id<MTLBuffer> buf) { [e setBuffer:buf offset:0 atIndex:i]; } };
      auto const lin_t{ [&](tensor const *w, id<MTLBuffer> x, id<MTLBuffer> y) {
        lin_params const p{ static_cast<uint32_t>(w->dim(0)), static_cast<uint32_t>(w->dim(1)), n, 1, 0.0f };
        uint32_t const tb{ n > 1 ? 4u : 1u };
        [e setComputePipelineState:tb == 4 ? b.linear4 : b.linear1];
        [e setBytes:&p length:sizeof(p) atIndex:0];
        bind(1, weight(b, w, dtype::bf16));
        bind(2, x);
        bind(3, y);
        [e dispatchThreadgroups:MTLSizeMake(p.rows, (n + tb - 1) / tb, 1) threadsPerThreadgroup:MTLSizeMake(32, 1, 1)];
      } };
      auto const heads{ [&](id<MTLBuffer> x, tensor const *norm, bool rope, id<MTLBuffer> ring) {
        dhead_params const p{ static_cast<uint32_t>(d.head_dim), kvw, from, d.eps, std::log2(d.theta), norm ? 1u : 0u,
                              rope ? 1u : 0u, static_cast<uint32_t>(d.slots), 1u };
        [e setComputePipelineState:b.draft_head];
        [e setBytes:&p length:sizeof(p) atIndex:0];
        bind(1, x);
        bind(2, norm ? weight(b, norm, dtype::bf16) : b.dummy);
        bind(3, ring);
        [e dispatchThreadgroups:MTLSizeMake(static_cast<NSUInteger>(d.kv_heads), n, 1)
          threadsPerThreadgroup:MTLSizeMake(static_cast<NSUInteger>(d.head_dim), 1, 1)];
      } };
      for(int32_t l{}; l < d.layers; ++l)
      {
        auto const &w{ d.lw[static_cast<size_t>(l)] };
        dmix_params p{ h, from, static_cast<uint32_t>(tap_slots), ntaps, {}, d.eps };
        for(size_t t{}; t < d.alpha[static_cast<size_t>(l)].size(); ++t)
        {
          p.alpha[t] = d.alpha[static_cast<size_t>(l)][t];
        }
        [e setComputePipelineState:b.draft_mix];
        [e setBytes:&p length:sizeof(p) atIndex:0];
        bind(1, s.gpu->taps);
        bind(2, weight(b, w.mix_norm, dtype::bf16));
        bind(3, g.mix);
        [e dispatchThreadgroups:MTLSizeMake(n, 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
        lin_t(w.ctx_k, g.mix, g.kc);
        lin_t(w.ctx_v, g.mix, g.vc);
        heads(g.kc, w.ctx_k_norm, true, g.ring_k[static_cast<size_t>(l)]);
        heads(g.vc, nullptr, false, g.ring_v[static_cast<size_t>(l)]);
      }
    }
  }

  std::vector<int32_t> metal_draft(drafter &d, session const &s, int64_t const from, int32_t const anchor, int32_t const count)
  {
    @autoreleasepool
    {
      auto &m{ *d.m };
      auto &b{ *s.gpu->backend };
      auto const &c{ m.cfg };
      uint32_t const h{ static_cast<uint32_t>(c.hidden) };
      uint32_t const rows{ static_cast<uint32_t>(d.block) };
      uint32_t const kvw{ static_cast<uint32_t>(d.kv_heads * d.head_dim) };
      uint32_t const qw{ static_cast<uint32_t>(d.heads * d.head_dim) };
      uint32_t const width{ static_cast<uint32_t>(d.lw[0].gate->dim(0)) };
      uint32_t const vocab{ static_cast<uint32_t>(c.unpadded_vocab) };
      uint32_t const ntaps{ static_cast<uint32_t>(d.visits.size() + 1) };
      int64_t const total{ s.pos };
      uint32_t const n_new{ static_cast<uint32_t>(total - from) };
      std::lock_guard<std::mutex> const one{ m.running };

      id<MTLCommandBuffer> cmd{ [b.queue commandBuffer] };
      id<MTLComputeCommandEncoder> e{ [cmd computeCommandEncoder] };
      auto const bind{ [&](NSUInteger i, id<MTLBuffer> buf) { [e setBuffer:buf offset:0 atIndex:i]; } };
      auto const groups{ [&](NSUInteger x, NSUInteger y, NSUInteger threads) {
        [e dispatchThreadgroups:MTLSizeMake(x, y, 1) threadsPerThreadgroup:MTLSizeMake(threads, 1, 1)];
      } };
      auto const threads{ [&](NSUInteger n) {
        [e dispatchThreads:MTLSizeMake(n, 1, 1) threadsPerThreadgroup:MTLSizeMake(std::min<NSUInteger>(n, 256), 1, 1)];
      } };
      // y[t] = W x[t] for `n` rows of x; mode 1 rounds to BF16.
      auto const lin{ [&](id<MTLBuffer> w, uint32_t out_rows, uint32_t in, id<MTLBuffer> x, id<MTLBuffer> y, uint32_t n,
                          uint32_t mode) {
        lin_params const p{ out_rows, in, n, mode, 0.0f };
        uint32_t const tb{ n > 1 ? 4u : 1u };
        [e setComputePipelineState:tb == 4 ? b.linear4 : b.linear1];
        [e setBytes:&p length:sizeof(p) atIndex:0];
        bind(1, w);
        bind(2, x);
        bind(3, y);
        groups(out_rows, (n + tb - 1) / tb, 32);
      } };
      auto const lin_t{ [&](tensor const *w, id<MTLBuffer> x, id<MTLBuffer> y, uint32_t n, uint32_t mode) {
        lin(weight(b, w, dtype::bf16), static_cast<uint32_t>(w->dim(0)), static_cast<uint32_t>(w->dim(1)), x, y, n, mode);
      } };

      if(!d.gpu)
      {
        fail("draft: the drafter has no GPU buffers");
      }
      auto &g{ *d.gpu };
      // The slots' positions (the CPU keeps them; the GPU work before is done).
      auto *const pos{ static_cast<int32_t *>(g.ring_pos.contents) };
      for(size_t i{}; i < static_cast<size_t>(d.slots); ++i)
      {
        pos[i] = static_cast<int32_t>(d.ring_pos[i]);
      }
      auto *const tokens{ static_cast<uint32_t *>(g.tokens.contents) };
      tokens[0] = static_cast<uint32_t>(anchor);
      std::fill_n(static_cast<float *>(g.state.contents), d.rank, 0.0f);
      float const log2theta{ std::log2(d.theta) };

      auto const mix_rows{ [&](uint32_t p0, uint32_t n, std::vector<float> const &alpha, tensor const *norm, id<MTLBuffer> dst) {
        dmix_params p{ h, p0, static_cast<uint32_t>(tap_slots), ntaps, {}, d.eps };
        for(size_t t{}; t < alpha.size(); ++t)
        {
          p.alpha[t] = alpha[t];
        }
        [e setComputePipelineState:b.draft_mix];
        [e setBytes:&p length:sizeof(p) atIndex:0];
        bind(1, s.gpu->taps);
        bind(2, weight(b, norm, dtype::bf16));
        bind(3, dst);
        groups(n, 1, 256);
      } };
      auto const heads{ [&](id<MTLBuffer> x, uint32_t n_heads, uint32_t stride, uint32_t n, uint32_t p0, tensor const *norm,
                            bool rope, id<MTLBuffer> ring) {
        dhead_params const p{ static_cast<uint32_t>(d.head_dim), stride, p0, d.eps, log2theta, norm ? 1u : 0u, rope ? 1u : 0u,
                              static_cast<uint32_t>(d.slots), ring ? 1u : 0u };
        [e setComputePipelineState:b.draft_head];
        [e setBytes:&p length:sizeof(p) atIndex:0];
        bind(1, x);
        bind(2, norm ? weight(b, norm, dtype::bf16) : b.dummy);
        bind(3, ring ? ring : b.dummy);
        groups(n_heads, n, static_cast<NSUInteger>(d.head_dim));
      } };
      auto const norm_rows{ [&](id<MTLBuffer> src, uint32_t src_row, uint32_t n, tensor const *w, id<MTLBuffer> dst) {
        dnorm_params const p{ h, src_row, d.eps };
        [e setComputePipelineState:b.draft_norm];
        [e setBytes:&p length:sizeof(p) atIndex:0];
        bind(1, src);
        bind(2, weight(b, w, dtype::bf16));
        bind(3, dst);
        groups(n, 1, 256);
      } };
      auto const elementwise{ [&](id<MTLBuffer> a, id<MTLBuffer> bb, uint32_t n, uint32_t mode) {
        dew_params const p{ n, mode };
        [e setComputePipelineState:b.draft_elementwise];
        [e setBytes:&p length:sizeof(p) atIndex:0];
        bind(1, a);
        bind(2, bb);
        threads(n);
      } };

      // The context rows not in the rings yet (the forwards bring each in as
      // it is evaluated; these are those before the drafter was made).
      encode_context(e, b, d, s, static_cast<uint32_t>(from), n_new);
      // The block.
      {
        dblock_params const p{ h, static_cast<uint32_t>(anchor), c.norm_eps };
        [e setComputePipelineState:b.draft_block];
        [e setBytes:&p length:sizeof(p) atIndex:0];
        bind(1, weight(b, m.embed, dtype::bf16));
        bind(2, weight(b, m.embed_norm, dtype::bf16));
        bind(3, weight(b, d.mask_embed, dtype::bf16));
        bind(4, g.hs);
        groups(rows, 1, 256);
      }
      uint32_t const p0{ static_cast<uint32_t>(total) };
      for(int32_t l{}; l < d.layers; ++l)
      {
        auto const &w{ d.lw[static_cast<size_t>(l)] };
        norm_rows(g.hs, 0, rows, w.input_norm, g.x);
        lin_t(w.q, g.x, g.q, rows, 1);
        lin_t(w.k, g.x, g.kb, rows, 1);
        lin_t(w.v, g.x, g.vb, rows, 1);
        heads(g.q, static_cast<uint32_t>(d.heads), qw, rows, p0, w.q_norm, true, nil);
        heads(g.kb, static_cast<uint32_t>(d.kv_heads), kvw, rows, p0, w.k_norm, true, nil);
        {
          datt_params const p{ static_cast<uint32_t>(d.heads), static_cast<uint32_t>(d.kv_heads),
                               static_cast<uint32_t>(d.head_dim), static_cast<uint32_t>(d.slots),
                               static_cast<int32_t>(total - (d.window - 1)), static_cast<int32_t>(total), rows,
                               1.0f / std::sqrt(static_cast<float>(d.head_dim)) };
          [e setComputePipelineState:b.draft_attention];
          [e setBytes:&p length:sizeof(p) atIndex:0];
          bind(1, g.q);
          bind(2, g.kb);
          bind(3, g.vb);
          bind(4, g.ring_k[static_cast<size_t>(l)]);
          bind(5, g.ring_v[static_cast<size_t>(l)]);
          bind(6, g.ring_pos);
          bind(7, g.att);
          groups(static_cast<NSUInteger>(d.heads), rows, 128);
        }
        lin_t(w.o, g.att, g.o, rows, 1);
        elementwise(g.hs, g.o, rows * h, 1);
        norm_rows(g.hs, 0, rows, w.post_norm, g.x);
        lin_t(w.gate, g.x, g.gate, rows, 1);
        lin_t(w.up, g.x, g.up, rows, 1);
        elementwise(g.gate, g.up, rows * width, 0);
        lin_t(w.down, g.gate, g.o, rows, 1);
        elementwise(g.hs, g.o, rows * h, 1);
      }
      // The mask rows' hidden states, normed, and their base logits.
      uint32_t const n_out{ static_cast<uint32_t>(count) };
      norm_rows(g.hs, 1, n_out, d.final_norm, g.dh);
      lin(weight(b, m.unembed, dtype::bf16), vocab, h, g.dh, g.base, n_out, 1);
      // The Markov head: from the newest committed row, a step a token.
      mix_rows(static_cast<uint32_t>(total - 1), 1, d.alpha[static_cast<size_t>(d.layers)], d.markov_norm, g.f);
      uint32_t const chunk{ 1024 };
      uint32_t const nparts{ (vocab + chunk - 1) / chunk };
      for(uint32_t i{}; i < n_out; ++i)
      {
        dmk_params const p{ static_cast<uint32_t>(d.rank), h, i, vocab, chunk };
        [e setComputePipelineState:b.draft_mk_input];
        [e setBytes:&p length:sizeof(p) atIndex:0];
        bind(1, g.state);
        bind(2, weight(b, d.markov_embed, dtype::bf16));
        bind(3, g.dh);
        bind(4, g.f);
        bind(5, g.tokens);
        bind(6, g.in);
        threads(static_cast<NSUInteger>(d.rnn->dim(1)));
        lin_t(d.rnn, g.in, g.proj, 1, 0);
        [e setComputePipelineState:b.draft_mk_gates];
        [e setBytes:&p length:sizeof(p) atIndex:0];
        bind(1, g.proj);
        bind(2, weight(b, d.rnn_bias, dtype::bf16));
        bind(3, g.state);
        bind(4, g.z);
        threads(static_cast<NSUInteger>(d.rank));
        lin(b.fold, vocab, static_cast<uint32_t>(d.rank), g.z, g.fz, 1, 1);
        [e setComputePipelineState:b.draft_mk_pick];
        [e setBytes:&p length:sizeof(p) atIndex:0];
        bind(1, g.base);
        bind(2, g.fz);
        bind(3, b.fold_b);
        bind(4, g.part);
        groups(nparts, 1, 256);
        [e setComputePipelineState:b.draft_mk_choose];
        [e setBytes:&p length:sizeof(p) atIndex:0];
        bind(1, g.part);
        bind(2, g.tokens);
        [e setBytes:&nparts length:sizeof(nparts) atIndex:3];
        groups(1, 1, 32);
      }
      [e endEncoding];
      [cmd commit];
      [cmd waitUntilCompleted];
      if(cmd.error)
      {
        fail(std::string{ "Metal draft: " } + cmd.error.localizedDescription.UTF8String);
      }
      if(std::getenv("INK_GPU_TIMING"))
      {
        std::fprintf(stderr, "draft of %u tokens (%u new context rows): GPU %.2f ms\n", n_out, n_new,
                     (cmd.GPUEndTime - cmd.GPUStartTime) * 1e3);
      }
      return { tokens + 1, tokens + 1 + n_out };
    }
  }

  uint16_t *metal_tap_ring(session &s, size_t const n)
  {
    @autoreleasepool
    {
      auto &g{ *s.gpu };
      g.taps = scratch_buffer(*g.backend, n * sizeof(uint16_t));
      return static_cast<uint16_t *>(g.taps.contents);
    }
  }

  // A forward's rows by session: `n` rows from `row` on are `s`'s next tokens, the first at
  // position p0.
  struct segment
  {
    session *s;
    uint32_t row, n, p0;
  };

  // One forward of `tokens` rows, in segments of their sessions (one segment: a session's
  // chunk; several: a batch, each session's tokens at its own position, its own cache and
  // histories). Everything but the caches, the convolutions' histories and attention is
  // done for all the rows at once, in the first session's scratch buffers.
  void forward_rows(std::vector<segment> const &segs, int32_t const *ids, int32_t const tokens,
                    capture const *const force)
  {
    @autoreleasepool
    {
      session &s{ *segs.front().s };
      // The first session's own buffers (a single session's forward, captures, taps), and
      // the model's working buffers, for the largest of the sessions' contexts.
      auto &own{ *s.gpu };
      auto &b{ *own.backend };
      auto &m{ *s.model };
      int64_t largest{};
      for(auto const &seg : segs)
      {
        largest = std::max<int64_t>(largest, seg.s->context);
      }
      if(segs.size() > static_cast<size_t>(max_batch))
      {
        fail("a batch has at most " + std::to_string(max_batch) + " sessions");
      }
      auto &g{ scratch_for(m, largest) };
      bool const several{ segs.size() > 1 };
      for(auto const &seg : segs)
      {
        if(several
           && (seg.s->model != s.model || !seg.s->gpu || seg.s->gpu->tmax != own.tmax || seg.s->capturing
               || seg.s->record || seg.s->all_logits || seg.s->tap_ring || seg.s->draft_model || seg.n > 16))
        {
          fail("a batch's sessions are of one model, on the GPU, and don't capture, record, keep every "
               "row's logits, keep taps or draft; each evaluates at most 16 tokens");
        }
      }
      if(several && force)
      {
        fail("a batch can't be forced");
      }
      auto const &c{ m.cfg };
      uint32_t const h{ static_cast<uint32_t>(c.hidden) };
      uint32_t const tmax{ own.tmax };
      uint32_t const nt{ static_cast<uint32_t>(tokens) };
      uint32_t const p0{ static_cast<uint32_t>(s.pos) };
      uint32_t const taps{ static_cast<uint32_t>(c.conv_taps) };
      std::memcpy(g.ids.contents, ids, nt * sizeof(int32_t));

      id<MTLCommandBuffer> cmd{ [b.queue commandBuffer] };
      id<MTLComputeCommandEncoder> e{ [cmd computeCommandEncoder] };
      // INK_GPU_PROFILE=1: every dispatch runs in its own command buffer and
      // its GPU time is added to its kernel's total, printed per forward.
      static bool const profile{ std::getenv("INK_GPU_PROFILE") != nullptr };
      std::map<std::string, std::pair<double, int>> profiled;
      std::string label;
      auto const started{ std::chrono::steady_clock::now() };
      auto const finish{ [&] {
        [e endEncoding];
        [cmd commit];
        [cmd waitUntilCompleted];
        if(cmd.status != MTLCommandBufferStatusCompleted)
        {
          fail(std::string{ "the Metal forward failed: " }
               + (cmd.error ? cmd.error.localizedDescription.UTF8String : "unknown error"));
        }
      } };
      auto const dispatched{ [&] {
        if(!profile)
        {
          return;
        }
        finish();
        auto &entry{ profiled[label] };
        entry.first += cmd.GPUEndTime - cmd.GPUStartTime;
        entry.second += 1;
        cmd = [b.queue commandBuffer];
        e = [cmd computeCommandEncoder];
      } };
      auto const use{ [&](id<MTLComputePipelineState> state, std::string name) {
        [e setComputePipelineState:state];
        label = std::move(name);
      } };
      auto const bind{ [&](NSUInteger index, id<MTLBuffer> buf) { [e setBuffer:buf offset:0 atIndex:index]; } };
      // A buffer from its float `at` on (a segment's first row).
      auto const bind_at{ [&](NSUInteger index, id<MTLBuffer> buf, size_t at) {
        [e setBuffer:buf offset:at * sizeof(float) atIndex:index];
      } };
      // INK_SKIP=label,label (labels as INK_GPU_PROFILE prints them) leaves those
      // dispatches out: the results are wrong, the time is what's left without them.
      static std::string const skip_list{ std::getenv("INK_SKIP") ? "," + std::string{ std::getenv("INK_SKIP") } + ","
                                                                   : std::string{} };
      auto const skipped{ [&] { return !skip_list.empty() && skip_list.find("," + label + ",") != std::string::npos; } };
      auto const groups{ [&](NSUInteger x, NSUInteger y, NSUInteger z, NSUInteger threads) {
        if(skipped())
        {
          return;
        }
        [e dispatchThreadgroups:MTLSizeMake(x, y, z) threadsPerThreadgroup:MTLSizeMake(threads, 1, 1)];
        dispatched();
      } };
      // Threads a group for the kernels of a thread an element (none depends on
      // the group's size): 128 for a prompt's chunk (measured 4% faster), 32 else.
      NSUInteger const tg_threads{ nt > 16 ? 128u : 32u };
      auto const threads{ [&](NSUInteger x, NSUInteger y, NSUInteger z) {
        if(skipped())
        {
          return;
        }
        [e dispatchThreads:MTLSizeMake(x, y, z) threadsPerThreadgroup:MTLSizeMake(std::min<NSUInteger>(x, tg_threads), 1, 1)];
        dispatched();
      } };

      // Capturing or forcing: every stage runs in its own command buffer;
      // after it, sync copies its values out (capturing) and overwrites them
      // with the reference's (forcing).
      bool const staged{ s.capturing || force != nullptr };
      capture *const mine{ s.capturing ? &s.captured : nullptr };
      if(mine)
      {
        *mine = {};
        mine->tokens = tokens;
        mine->pos = s.pos;
        mine->visits.resize(m.plan.size());
      }
      if(force && (force->tokens != tokens || force->visits.size() != m.plan.size()))
      {
        fail("the forced capture is of another chunk");
      }
      auto const stage{ [&] {
        if(staged)
        {
          finish();
          cmd = [b.queue commandBuffer];
          e = [cmd computeCommandEncoder];
        }
        return staged;
      } };
      auto const sync{ [&](std::vector<float> *out, std::vector<float> const *in, id<MTLBuffer> buf, size_t offset, size_t n) {
        auto *const p{ static_cast<float *>(buf.contents) + offset };
        if(out)
        {
          out->assign(p, p + n);
        }
        if(in)
        {
          if(in->size() != n)
          {
            fail("a forced value has the wrong size");
          }
          std::memcpy(p, in->data(), n * sizeof(float));
        }
      } };

      // The current visit's capture and forced values, and a float field of
      // them in a buffer.
      visit_capture *vm{};
      visit_capture const *vf{};
      auto const field{ [&](std::vector<float> visit_capture::*f, id<MTLBuffer> buf, size_t offset, size_t n) {
        sync(vm ? &(vm->*f) : nullptr, vf ? &(vf->*f) : nullptr, buf, offset, n);
      } };

      // A visit's steering of one component, per segment and layer: each
      // session has its own directions and scales. `y` has the batch's rows,
      // segment after segment; the direction is this visit's row.
      auto const steer{ [&](bool const ffn, id<MTLBuffer> y, size_t const vi) {
        for(auto const &seg : segs)
        {
          auto &st{ seg.s->steer };
          if(st.layers.empty())
          {
            continue;
          }
          auto &gs{ *seg.s->gpu };
          if(gs.steer_version != st.version)
          {
            auto const make{ [&](std::vector<float> const &v) -> id<MTLBuffer> {
              if(v.empty())
              {
                return nil;
              }
              id<MTLBuffer> const buf{ scratch_buffer(b, v.size() * sizeof(float)) };
              std::memcpy(buf.contents, v.data(), v.size() * sizeof(float));
              return buf;
            } };
            gs.steer_attn.clear();
            gs.steer_ffn.clear();
            for(auto const &layer : st.layers)
            {
              gs.steer_attn.push_back(make(layer.attn));
              gs.steer_ffn.push_back(make(layer.ffn));
            }
            gs.steer_version = st.version;
          }
          for(size_t li{}; li < st.layers.size(); ++li)
          {
            auto const &layer{ st.layers[li] };
            auto const &scales{ ffn ? layer.ffn_scale : layer.attn_scale };
            if((ffn ? layer.ffn : layer.attn).empty() || vi >= scales.size() || scales[vi] == 0.0f)
            {
              continue;
            }
            id<MTLBuffer> const db{ ffn ? gs.steer_ffn[li] : gs.steer_attn[li] };
            if(!db)
            {
              continue;
            }
            steer_params const p{ h, scales[vi] };
            use(b.steer, "steer");
            [e setBytes:&p length:sizeof(p) atIndex:0];
            bind_at(1, y, static_cast<size_t>(seg.row) * h);
            bind_at(2, db, vi * static_cast<size_t>(h));
            groups(seg.n, 1, 1, 160);
          }
        }
      } };

      // Residual stream slots.
      int32_t cur_visit{ -1 };
      if(s.record)
      {
        s.events.clear();
      }
      auto const event{ [&](stream_event::kind k, uint32_t slot) {
        if(s.record)
        {
          s.events.push_back({ k, cur_visit, static_cast<int32_t>(slot) });
        }
      } };
      std::vector<uint32_t> free_slots;
      for(uint32_t i{ stream_slots }; i-- > 0;)
      {
        free_slots.push_back(i);
      }
      auto const take{ [&] {
        if(free_slots.empty())
        {
          fail("out of residual stream slots");
        }
        auto const slot{ free_slots.back() };
        free_slots.pop_back();
        event(stream_event::kind::take, slot);
        return slot;
      } };
      uint32_t partial{ take() };
      std::vector<uint32_t> blocks, previous;
      size_t prelude_blocks{};
      uint32_t prelude_partial{};
      // The partial sum of every token, in the stream buffer.
      auto const partial_offset{ [&] { return static_cast<size_t>(partial) * tmax * h; } };

      {
        embed_params const p{ h, partial, tmax, c.norm_eps };
        use(b.embed, "embed");
        [e setBytes:&p length:sizeof(p) atIndex:0];
        bind(1, g.ids);
        bind(2, weight(b, m.embed, dtype::bf16));
        bind(3, weight(b, m.embed_norm, dtype::bf16));
        bind(4, g.stream);
        groups(nt, 1, 1, 160);
        event(stream_event::kind::write, partial);
        if(stage())
        {
          sync(mine ? &mine->embed : nullptr, force ? &force->embed : nullptr, g.stream, partial_offset(),
               static_cast<size_t>(nt) * h);
        }
      }

      // INK_NO_BATCHED=1 keeps the per-token kernels for batches too.
      static bool const batched{ std::getenv("INK_NO_BATCHED") == nullptr };
      auto const linear{ [&](tensor const *w, id<MTLBuffer> x, id<MTLBuffer> y, uint32_t count, uint32_t mode, float cap) {
        lin_params const p{ static_cast<uint32_t>(w->dim(0)), static_cast<uint32_t>(w->dim(1)), count, mode, cap };
        auto const name{ "linear " + std::to_string(p.rows) + "x" + std::to_string(p.in) };
        // A batch: the matrix-product kernel for a big matrix, and for any from 384
        // tokens on (below that, measured slower for small matrices).
        if(count > 16 && (p.rows >= 512 || count >= 384) && w->type == dtype::bf16 && batched)
        {
          use(b.linear_mm, name + " (mm)");
          [e setBytes:&p length:sizeof(p) atIndex:0];
          bind(1, half_weight(b, m, w));
          bind(2, x);
          bind(3, y);
          groups((p.rows + 31) / 32, (count + 31) / 32, 1, 32);
          return;
        }
        // Tokens a simdgroup: 4 for several (8 or 16 rows in one tile, tried, were slower
        // than passes of 4). A token's sum is the same whatever this is (see `linear`).
        uint32_t const tb{ count > 1 ? 4u : 1u };
        use(tb == 4 ? b.linear4 : b.linear1, name);
        [e setBytes:&p length:sizeof(p) atIndex:0];
        bind(1, weight(b, w, dtype::bf16));
        bind(2, x);
        bind(3, y);
        groups(p.rows, (count + tb - 1) / tb, 1, 32);
      } };

      // Hidden states for a draft model (session::tap_visits): `count` rows of
      // `src` from row `src_row`, into the ring at positions p0 .. p0 + count.
      size_t const ntaps{ s.tap_visits.size() + 1 };
      auto const store_tap{ [&](id<MTLBuffer> src, uint32_t src_row, uint32_t count, uint32_t index) {
        tap_params const p{ h, p0, static_cast<uint32_t>(tap_slots), static_cast<uint32_t>(ntaps), index, src_row };
        use(b.tap_store, "tap_store");
        [e setBytes:&p length:sizeof(p) atIndex:0];
        bind(1, src);
        bind(2, own.taps);
        threads(h, count, 1);
      } };

      // Matrices of the same width, each with its input and output, in one
      // dispatch (linear_multi), each row as `linear` computes it; a batch of
      // more than 16 tokens takes them one at a time (the matrix-product kernel).
      auto const linear_many{ [&](std::vector<lin_part> const &parts, uint32_t count, uint32_t mode) {
        if((count > 16 && batched) || parts.size() > 6)
        {
          for(auto const &part : parts)
          {
            linear(part.w, part.x, part.y, count, mode, 0);
          }
          return;
        }
        multi_params p{};
        p.in = static_cast<uint32_t>(parts[0].w->dim(1));
        p.nt = count;
        p.mode = mode;
        p.count = static_cast<uint32_t>(parts.size());
        uint32_t end{};
        std::string name{ "linear" };
        for(size_t i{}; i < parts.size(); ++i)
        {
          end += static_cast<uint32_t>(parts[i].w->dim(0));
          p.ends[i] = end;
          name += (i == 0 ? " " : "+") + std::to_string(parts[i].w->dim(0));
        }
        uint32_t const tb{ count > 1 ? 4u : 1u };
        use(tb == 4 ? b.multi4 : b.multi1, name + "x" + std::to_string(p.in));
        [e setBytes:&p length:sizeof(p) atIndex:0];
        for(size_t i{}; i < 6; ++i)
        {
          auto const &part{ parts[i < parts.size() ? i : 0] };
          bind(1 + i, weight(b, part.w, dtype::bf16));
          bind(8 + i, part.y);
          bind(14 + i, part.x);
        }
        groups(end, (count + tb - 1) / tb, 1, 32);
      } };

      // Sublayer inputs: each the mix of the sources by `query` (row
      // query_row, or the last source as is when there is no query), through
      // the controller when the visit has messages, normalized by `norm` and
      // rounded, into dst (see mix_norm). Up to 3 inputs of the same sources
      // are computed together, each exactly as alone.
      struct vec_input
      {
        uint32_t query_row;
        uint32_t message_index;
        tensor const *norm;
        id<MTLBuffer> dst;
      };
      auto const vec{ [&](uint32_t t0, uint32_t count, std::vector<uint32_t> const &src, tensor const *query,
                          layer_weights const *messages, std::vector<vec_input> const &ins) {
        uint32_t const n{ static_cast<uint32_t>(ins.size()) };
        vec_params p{};
        p.t0 = t0;
        p.h = h;
        p.tmax = tmax;
        p.nsrc = static_cast<uint32_t>(src.size());
        for(size_t i{}; i < src.size(); ++i)
        {
          p.src[i] = src[i];
        }
        for(auto const slot : src)
        {
          event(stream_event::kind::read, slot);
        }
        if(messages)
        {
          for(auto const slot : previous)
          {
            event(stream_event::kind::read, slot);
          }
        }
        p.has_query = query ? 1 : 0;
        for(uint32_t z{}; z < n; ++z)
        {
          p.query_row[z] = ins[z].query_row;
          p.msg_row[z] = ins[z].message_index;
          p.tmp_in[z] = tmp_in_slot(z);
          p.tmp_msg[z] = tmp_msg_slot(z);
        }
        p.eps = c.norm_eps;
        if(messages)
        {
          p.nprev = static_cast<uint32_t>(previous.size());
          for(size_t i{}; i < previous.size() && i < 2; ++i)
          {
            p.prev[i] = previous[i];
          }
          use(b.mix_pair, "mix_pair");
          [e setBytes:&p length:sizeof(p) atIndex:0];
          bind(1, g.stream);
          bind(2, weight(b, query, dtype::f32));
          bind(3, b.message_queries[static_cast<size_t>(messages->index)]);
          for(uint32_t z{}; z < 3; ++z)
          {
            bind(4 + z, g.pair[z < n ? z : 0]);
          }
          groups(count, n, 1, 160);
          std::vector<lin_part> downs;
          for(uint32_t z{}; z < n; ++z)
          {
            auto const mi{ ins[z].message_index };
            if(stage())
            {
              sync(vm ? &vm->pairs[mi] : nullptr, vf ? &vf->pairs[mi] : nullptr, g.pair[z], 0,
                   static_cast<size_t>(count) * 2 * h);
            }
            downs.push_back({ messages->messages[mi].down, g.pair[z], g.cmp[z] });
          }
          linear_many(downs, count, 1);
          for(uint32_t z{}; z < n && stage(); ++z)
          {
            sync(vm ? &vm->compressed[ins[z].message_index] : nullptr, vf ? &vf->compressed[ins[z].message_index] : nullptr,
                 g.cmp[z], 0, static_cast<size_t>(count) * c.gate_rank);
          }
          ctl_params cp{ h, static_cast<uint32_t>(c.gate_rank), tmax, {}, {} };
          use(b.controller, "controller");
          for(uint32_t z{}; z < 3; ++z)
          {
            auto const zz{ z < n ? z : 0 };
            auto const &gate{ messages->messages[ins[zz].message_index] };
            cp.tmp_in[z] = tmp_in_slot(z);
            cp.tmp_msg[z] = tmp_msg_slot(z);
            uint32_t const at{ z == 0 ? 1u : 2u + 3u * z };
            bind(at, g.cmp[zz]);
            bind(at + 1, weight(b, gate.gain, dtype::bf16));
            bind(at + 2, weight(b, gate.forget, dtype::bf16));
          }
          [e setBytes:&cp length:sizeof(cp) atIndex:0];
          bind(4, g.stream);
          threads(h, count, n);
          // Then normalize what the controller left in tmp_in.
          p.from_tmp = 1;
        }
        use(b.mix_norm, "mix_norm");
        [e setBytes:&p length:sizeof(p) atIndex:0];
        bind(1, g.stream);
        bind(2, p.has_query && !p.from_tmp ? weight(b, query, dtype::f32) : b.dummy);
        for(uint32_t z{}; z < 3; ++z)
        {
          auto const zz{ z < n ? z : 0 };
          bind(z == 0 ? 7 : 7 + 2 * z, weight(b, ins[zz].norm, dtype::bf16));
          bind(z == 0 ? 8 : 8 + 2 * z, ins[zz].dst);
        }
        groups(count, n, 1, 160);
      } };

      // kept: where a draft's check keeps the inputs (all_logits), or nil.
      // Visit vi's convolution `which` (0 keys, 1 values, 2 attention, 3 feed-forward) of
      // each segment, with its session's history (and inputs kept for a draft's check).
      auto const conv_fixed{ [&](short_conv const &cv, id<MTLBuffer> in, size_t vi, size_t which, id<MTLBuffer> out,
                                 uint32_t mode, uint32_t dst) {
        size_t const ch{ static_cast<size_t>(cv.channels) };
        for(auto const &seg : segs)
        {
          auto &gs{ *seg.s->gpu };
          id<MTLBuffer> const hist{ gs.conv[vi][which] };
          id<MTLBuffer> const kept{ seg.s->all_logits ? gs.kept[vi][which] : nil };
          conv_params const p{ static_cast<uint32_t>(ch), seg.n, mode, dst, tmax, h, 1,
                               1.0f / std::sqrt(static_cast<float>(taps + 1)), kept ? 1u : 0u };
          // A prompt's chunk: a thread a (channel, token), then the history.
          bool const par{ seg.n > 16 && batched };
          use(par ? b.conv_fixed_par : b.conv_fixed, "conv_fixed");
          [e setBytes:&p length:sizeof(p) atIndex:0];
          bind(1, weight(b, cv.weight, dtype::bf16));
          bind_at(2, in, seg.row * ch);
          bind(3, hist);
          if(out == b.dummy)
          {
            bind(4, out);
          }
          else
          {
            bind_at(4, out, seg.row * ch);
          }
          bind_at(5, g.stream, static_cast<size_t>(seg.row) * h);
          bind(6, kept ? kept : b.dummy);
          threads(p.ch, par ? seg.n : 1, 1);
          if(par)
          {
            use(b.conv_history, "conv_history");
            [e setBytes:&p length:sizeof(p) atIndex:0];
            bind_at(2, in, seg.row * ch);
            bind(3, hist);
            threads(p.ch, 1, 1);
          }
        }
        if(mode >= 2)
        {
          event(stream_event::kind::read, dst);
        }
        if(mode >= 1)
        {
          event(stream_event::kind::write, dst);
        }
      } };

      // Keys or values: projection, short convolution (fixed or projected).
      auto const kv_conv{ [&](short_conv const &cv, tensor const *proj, id<MTLBuffer> x, id<MTLBuffer> raw,
                              id<MTLBuffer> dyn, size_t vi, size_t which, id<MTLBuffer> out,
                              std::vector<float> visit_capture::*f_proj, std::vector<float> visit_capture::*f_taps,
                              std::vector<float> visit_capture::*f_conv) {
        size_t const width{ static_cast<size_t>(nt) * cv.channels };
        if(proj)
        {
          linear(proj, x, raw, nt, 1, 0);
        }
        if(stage())
        {
          field(f_proj, raw, 0, width);
        }
        if(!cv.weight_proj)
        {
          conv_fixed(cv, raw, vi, which, out, 0, 0);
        }
        else
        {
          linear(cv.weight_proj, x, dyn, nt, 1, 0);
          if(stage())
          {
            field(f_taps, dyn, 0, static_cast<size_t>(nt) * cv.heads * taps);
          }
          size_t const ch{ static_cast<size_t>(cv.channels) };
          for(auto const &seg : segs)
          {
            auto &gs{ *seg.s->gpu };
            id<MTLBuffer> const kept{ seg.s->all_logits ? gs.kept[vi][which] : nil };
            conv_params const p{ static_cast<uint32_t>(ch), seg.n, 0, 0, tmax, h, static_cast<uint32_t>(cv.heads),
                                 1.0f / std::sqrt(static_cast<float>(2 * taps + 1)), kept ? 1u : 0u };
            use(b.conv_dyn, "conv_dyn");
            [e setBytes:&p length:sizeof(p) atIndex:0];
            bind(1, weight(b, cv.static_w, dtype::bf16));
            bind_at(2, dyn, static_cast<size_t>(seg.row) * cv.heads * 4);
            bind_at(3, raw, seg.row * ch);
            bind(4, gs.conv[vi][which]);
            bind_at(5, out, seg.row * ch);
            bind(6, kept ? kept : b.dummy);
            threads(p.ch, 1, 1);
          }
        }
        if(stage())
        {
          field(f_conv, out, 0, width);
        }
      } };

      bool const quant{ m.quantize_expert_inputs };
      size_t const fl{ sizeof(float) };
      size_t const qw{ static_cast<size_t>(c.heads) * c.head_dim };
      for(size_t vi{}; vi < m.plan.size(); ++vi)
      {
        cur_visit = static_cast<int32_t>(vi);
        vm = mine ? &mine->visits[vi] : nullptr;
        vf = force ? &force->visits[vi] : nullptr;
        auto const &visit{ m.plan[vi] };
        auto const &lw{ m.layers[static_cast<size_t>(visit.layer)] };
        auto const &a{ lw.attn };
        auto const &vc{ s.caches[vi] };
        bool const looped{ c.loop && visit.layer == c.loop_start };
        if(looped && visit.pass == 0)
        {
          prelude_blocks = blocks.size();
          prelude_partial = partial;
        }
        else if(looped)
        {
          // The previous pass's blocks and partial become the messages'
          // sources; the stream restarts from the prelude.
          for(auto const slot : previous)
          {
            free_slots.push_back(slot);
            event(stream_event::kind::release, slot);
          }
          previous.assign(blocks.begin() + static_cast<ptrdiff_t>(prelude_blocks) + 1, blocks.end());
          previous.push_back(partial);
          blocks.resize(prelude_blocks);
          partial = prelude_partial;
          event(stream_event::kind::restart, partial);
        }
        if(s.tap_ring)
        {
          // The partial sum entering this visit, for a draft model.
          auto const at{ std::find(s.tap_visits.begin(), s.tap_visits.end(), static_cast<int32_t>(vi)) };
          if(at != s.tap_visits.end())
          {
            store_tap(g.stream, partial * tmax, nt, static_cast<uint32_t>(at - s.tap_visits.begin()));
          }
        }
        layer_weights const *const messages{ visit.pass > 0 ? &lw : nullptr };

        // Attention inputs.
        std::vector<uint32_t> src{ blocks };
        src.push_back(partial);
        tensor const *const query{ blocks.empty() ? nullptr : lw.attn_query };
        bool const multi_query{ query && query->shape.size() == 2 };
        bool const same_norm{ lw.attn_norm[0] == lw.attn_norm[1] && lw.attn_norm[1] == lw.attn_norm[2] };
        bool const single{ !messages && !multi_query && same_norm };
        id<MTLBuffer> in[3];
        {
          std::vector<vec_input> ins;
          for(uint32_t i{}; i < (single ? 1u : 3u); ++i)
          {
            ins.push_back({ multi_query ? i : 0, i, lw.attn_norm[i], g.normed[i] });
          }
          vec(0, nt, src, query, messages, ins);
          for(uint32_t i{}; i < 3; ++i)
          {
            in[i] = g.normed[single ? 0 : i];
          }
        }
        if(stage())
        {
          for(size_t i{}; i < 3; ++i)
          {
            sync(vm ? &vm->inputs[i] : nullptr, (vf && (i == 0 || !single)) ? &vf->inputs[i] : nullptr, in[i], 0,
                 static_cast<size_t>(nt) * h);
          }
        }

        // Projections in one dispatch (keys and values from their own inputs).
        bool const kv_too{ a.wk->dim(1) == a.wq->dim(1) && a.wv->dim(1) == a.wq->dim(1) };
        {
          std::vector<lin_part> parts{
            { a.wq, in[0], g.q }, { a.wr, in[0], g.r }, { a.gate, in[0], g.gate }, { a.sink, in[0], g.sink } };
          if(kv_too)
          {
            parts.push_back({ a.wk, in[1], g.kraw });
            parts.push_back({ a.wv, in[2], g.vraw });
          }
          linear_many(parts, nt, 1);
        }
        if(stage())
        {
          field(&visit_capture::q_proj, g.q, 0, nt * qw);
          field(&visit_capture::r_proj, g.r, 0, static_cast<size_t>(nt) * c.heads * c.rel_dim);
        }
        kv_conv(a.k_conv, kv_too ? nullptr : a.wk, in[1], g.kraw, g.dynk, vi, 0, g.kc, &visit_capture::k_proj,
                &visit_capture::k_taps, &visit_capture::k_conv);
        kv_conv(a.v_conv, kv_too ? nullptr : a.wv, in[2], g.vraw, g.dynv, vi, 1, g.vc, &visit_capture::v_proj,
                &visit_capture::v_taps, &visit_capture::v_conv);
        // A row's keys or values (kv_store's simdgroups: 32 float4s a kv head), queries and
        // relative features, and attention's per-head values (32 float4s a head).
        size_t const kv_row{ static_cast<size_t>(a.kv_heads) * 128 };
        size_t const q_row{ static_cast<size_t>(a.heads) * 128 };
        size_t const r_row{ static_cast<size_t>(a.heads) * 16 };
        size_t const per_group{ static_cast<size_t>(a.heads / a.kv_heads) };
        for(auto const &seg : segs)
        {
          auto &gs{ *seg.s->gpu };
          auto const &svc{ seg.s->caches[vi] };
          {
            kvs_params const p{ seg.p0, static_cast<uint32_t>(svc.slots), static_cast<uint32_t>(a.kv_heads), c.qk_clip,
                                c.norm_eps };
            use(b.kv_store, "kv_store");
            [e setBytes:&p length:sizeof(p) atIndex:0];
            bind_at(1, g.kc, seg.row * kv_row);
            bind_at(2, g.vc, seg.row * kv_row);
            bind(3, gs.k[vi]);
            bind(4, gs.v[vi]);
            groups(p.kvh, seg.n, 2, 32);
          }
          {
            qp_params const p{ seg.p0, static_cast<uint32_t>(a.heads), static_cast<uint32_t>(a.kv_heads), tmax,
                               a.window == 0 ? 1u : 0u, c.qk_clip, c.rel_clip, c.log_floor, c.log_alpha };
            use(b.q_prep, "q_prep");
            [e setBytes:&p length:sizeof(p) atIndex:0];
            bind_at(1, g.q, seg.row * q_row);
            bind_at(2, g.r, seg.row * r_row);
            bind(3, weight(b, a.q_scale, dtype::bf16));
            bind(4, weight(b, a.r_scale, dtype::bf16));
            bind_at(5, g.qg, seg.row * per_group * 128);
            groups(p.heads, seg.n, 1, 32);
          }
        }
        if(stage())
        {
          size_t const kw{ static_cast<size_t>(a.kv_heads) * a.head_dim };
          field(&visit_capture::q, g.q, 0, nt * qw);
          field(&visit_capture::r, g.r, 0, static_cast<size_t>(nt) * c.heads * c.rel_dim);
          field(&visit_capture::sink, g.sink, 0, static_cast<size_t>(nt) * c.heads);
          field(&visit_capture::gate, g.gate, 0, nt * qw);
          sync(vm ? &vm->conv[0] : nullptr, vf ? &vf->conv[0] : nullptr, own.conv[vi][0], 0, (taps - 1) * kw);
          sync(vm ? &vm->conv[1] : nullptr, vf ? &vf->conv[1] : nullptr, own.conv[vi][1], 0, (taps - 1) * kw);
          if(vm)
          {
            vm->k.resize(nt * kw);
            vm->v.resize(nt * kw);
          }
          for(uint32_t t{}; t < nt; ++t)
          {
            auto const row{ static_cast<size_t>(vc.slot(static_cast<int32_t>(p0 + t))) * kw };
            if(vm)
            {
              std::memcpy(vm->k.data() + t * kw, vc.k + row, kw * 2);
              std::memcpy(vm->v.data() + t * kw, vc.v + row, kw * 2);
            }
            if(vf)
            {
              std::memcpy(vc.k + row, vf->k.data() + t * kw, kw * 2);
              std::memcpy(vc.v + row, vf->v.data() + t * kw, kw * 2);
            }
          }
        }
        if(!several && nt > 16 && batched)
        {
          // A batch: attention as matrix products (see att_scores).
          char const *const kind{ a.window == 0 ? " (global)" : " (local)" };
          rb_params const rb{ static_cast<uint32_t>(a.heads), static_cast<uint32_t>(a.rel_extent) };
          use(b.rel_bias, "rel_bias");
          [e setBytes:&rb length:sizeof(rb) atIndex:0];
          bind(1, g.r);
          bind(2, b.rel[static_cast<size_t>(visit.layer)]);
          bind(3, g.bias);
          threads(rb.extent, rb.heads, nt);
          uint32_t const per{ static_cast<uint32_t>(a.heads / a.kv_heads) };
          uint32_t const covered{ a.window > 0 ? static_cast<uint32_t>(vc.slots) : p0 + nt };
          ab_params p{};
          p.p0 = p0;
          p.nt = nt;
          p.heads = static_cast<uint32_t>(a.heads);
          p.kvh = static_cast<uint32_t>(a.kv_heads);
          p.slots = static_cast<uint32_t>(vc.slots);
          p.window = static_cast<uint32_t>(a.window);
          p.extent = static_cast<uint32_t>(a.rel_extent);
          p.nkp = (covered + 31) / 32 * 32;
          p.tmax = tmax;
          p.scale = 1.0f / std::sqrt(static_cast<float>(a.head_dim));
          // As many tokens at a time as the scores scratch holds.
          size_t const max_rows{ g.scores_bytes / (static_cast<size_t>(p.kvh) * p.nkp * fl) / 32 * 32 };
          uint32_t const step{ std::max<uint32_t>(1, std::min<uint32_t>(nt, static_cast<uint32_t>(max_rows / per))) };
          for(uint32_t t0{}; t0 < nt; t0 += step)
          {
            p.t0 = t0;
            p.tn = std::min(step, nt - t0);
            p.rows = (p.tn * per + 31) / 32 * 32;
            use(b.att_scores, std::string{ "att_scores" } + kind);
            [e setBytes:&p length:sizeof(p) atIndex:0];
            bind(1, g.qg);
            bind(2, own.k[vi]);
            bind(3, g.bias);
            bind(4, g.scores);
            groups(p.nkp / 32, p.rows / 32, p.kvh, 32);
            use(b.att_softmax, std::string{ "att_softmax" } + kind);
            [e setBytes:&p length:sizeof(p) atIndex:0];
            bind(1, g.scores);
            bind(2, g.sink);
            bind(3, g.inv);
            groups(p.heads, p.tn, 1, 128);
            use(b.att_pv, std::string{ "att_pv" } + kind);
            [e setBytes:&p length:sizeof(p) atIndex:0];
            bind(1, g.scores);
            bind(2, own.v[vi]);
            bind(3, g.inv);
            bind(4, g.gate);
            bind(5, g.attended);
            groups(a.head_dim / 32, p.rows / 32, p.kvh, 32);
          }
        }
        else
        {
          for(auto const &seg : segs)
          {
            auto &gs{ *seg.s->gpu };
            auto const &svc{ seg.s->caches[vi] };
            uint32_t const at{ seg.p0 };
            uint32_t const n{ seg.n };
            size_t const row{ seg.row };
            if(n <= 16 && a.heads % a.kv_heads == 0 && a.heads / a.kv_heads <= 4 && a.head_dim == 128)
            {
              // A few tokens (one decoded, or a draft's check): att_rows, a token's keys in
              // chunks that depend on its own position only, then att_rows_merge. (The
              // chunks' scratch is the segment's alone: its merge runs before the next
              // segment's att_rows.)
              uint32_t const last{ at + n - 1 };
              uint32_t const first_last{ a.window > 0 && last + 1 > static_cast<uint32_t>(a.window) ? last + 1 - static_cast<uint32_t>(a.window) : 0 };
              uint32_t const keys_last{ last + 1 - first_last };
              uint32_t const c64{ (keys_last + 63) / 64 };
              uint32_t const chunk_last{ std::max(256u, (c64 + 63) / 64 * 64) };
              uint32_t const most{ (keys_last + chunk_last - 1) / chunk_last };
              rows_params const p{ at, static_cast<uint32_t>(a.heads), static_cast<uint32_t>(a.kv_heads),
                                   static_cast<uint32_t>(svc.slots), static_cast<uint32_t>(a.window),
                                   static_cast<uint32_t>(a.rel_extent), split_most,
                                   1.0f / std::sqrt(static_cast<float>(a.head_dim)) };
              std::string const kind{ a.window == 0 ? "global" : "local" };
              use(b.att_rows, "attention (" + kind + ", rows)");
              [e setBytes:&p length:sizeof(p) atIndex:0];
              bind_at(1, g.q, row * q_row);
              bind_at(2, g.r, row * r_row);
              bind(3, b.rel[static_cast<size_t>(visit.layer)]);
              bind(4, gs.k[vi]);
              bind(5, gs.v[vi]);
              bind(6, g.part);
              groups(p.kvh, most, n, 32 * 8);
              use(b.att_rows_merge, "attention (" + kind + ", merge)");
              [e setBytes:&p length:sizeof(p) atIndex:0];
              bind(1, g.part);
              bind_at(2, g.sink, row * a.heads);
              bind_at(3, g.gate, row * q_row);
              bind_at(4, g.attended, row * q_row);
              groups(p.heads, n, 1, 32);
            }
            else if(m.split_attention && n == 1 && a.window == 0 && at + 1 >= split_from
                    && a.heads % a.kv_heads == 0 && a.heads / a.kv_heads <= 4 && a.head_dim == 128)
            {
              // One token over a long context: the keys split in chunks (att_split),
              // then the chunks merged (att_merge).
              uint32_t const keys{ at + 1 };
              uint32_t const splits{ std::min(split_most, keys / split_least) };
              uint32_t const chunk{ (keys + splits - 1) / splits };
              split_params const p{ at, static_cast<uint32_t>(a.heads), static_cast<uint32_t>(a.kv_heads),
                                    static_cast<uint32_t>(svc.slots), static_cast<uint32_t>(a.rel_extent), chunk, splits,
                                    1.0f / std::sqrt(static_cast<float>(a.head_dim)) };
              use(b.att_split, "attention (global, split)");
              [e setBytes:&p length:sizeof(p) atIndex:0];
              bind_at(1, g.q, row * q_row);
              bind_at(2, g.r, row * r_row);
              bind(3, b.rel[static_cast<size_t>(visit.layer)]);
              bind(4, gs.k[vi]);
              bind(5, gs.v[vi]);
              bind(6, g.part);
              groups(p.kvh, splits, 1, 32 * 8);
              use(b.att_merge, "attention (global, merge)");
              [e setBytes:&p length:sizeof(p) atIndex:0];
              bind(1, g.part);
              bind_at(2, g.sink, row * a.heads);
              bind_at(3, g.gate, row * q_row);
              bind_at(4, g.attended, row * q_row);
              groups(p.heads, 1, 1, 32);
            }
            else
            {
              att_params const p{ at, static_cast<uint32_t>(a.heads), static_cast<uint32_t>(a.kv_heads),
                                  static_cast<uint32_t>(svc.slots), static_cast<uint32_t>(a.window),
                                  static_cast<uint32_t>(a.rel_extent), 1.0f / std::sqrt(static_cast<float>(a.head_dim)) };
              // Lanes per head, by how many keys the chunk's last token sees.
              uint32_t const keys{ a.window > 0 ? std::min(at + n, static_cast<uint32_t>(a.window)) : at + n };
              uint32_t const nsg{ keys <= 64 ? 1u : keys <= 2048 ? 8u : 32u };
              use(nsg == 1 ? b.att1 : nsg == 8 ? b.att8 : b.att32, a.window == 0 ? "attention (global)" : "attention (local)");
              [e setBytes:&p length:sizeof(p) atIndex:0];
              bind_at(1, g.q, row * q_row);
              bind_at(2, g.r, row * r_row);
              bind_at(3, g.sink, row * a.heads);
              bind_at(4, g.gate, row * q_row);
              bind(5, b.rel[static_cast<size_t>(visit.layer)]);
              bind(6, gs.k[vi]);
              bind(7, gs.v[vi]);
              bind_at(8, g.attended, row * q_row);
              groups(p.heads, n, 1, 32 * nsg);
            }
          }
        }
        if(stage())
        {
          field(&visit_capture::attended, g.attended, 0, nt * qw);
        }
        linear(a.wo, g.attended, g.out, nt, 1, 0);
        if(stage())
        {
          field(&visit_capture::attn_proj, g.out, 0, static_cast<size_t>(nt) * h);
        }
        steer(false, g.out, vi);
        if(visit.layer % c.residual_block == 0)
        {
          event(stream_event::kind::push, partial);
          blocks.push_back(partial);
          partial = take();
          conv_fixed(lw.attn_conv, g.out, vi, 2, b.dummy, 1, partial);
        }
        else
        {
          conv_fixed(lw.attn_conv, g.out, vi, 2, b.dummy, 2, partial);
        }
        if(stage())
        {
          field(&visit_capture::after_attention, g.stream, partial_offset(), static_cast<size_t>(nt) * h);
          sync(vm ? &vm->conv[2] : nullptr, vf ? &vf->conv[2] : nullptr, own.conv[vi][2], 0, static_cast<size_t>(taps - 1) * h);
        }

        // Feed-forward: input, routing, experts.
        src = blocks;
        src.push_back(partial);
        vec(0, nt, src, lw.mlp_query, messages, { { 0, 3, lw.mlp_norm, g.ffn_in } });
        if(stage())
        {
          field(&visit_capture::ffn_input, g.ffn_in, 0, static_cast<size_t>(nt) * h);
        }
        auto const &gu{ lw.gate_up };
        auto const &dn{ lw.down };
        {
          route_params const p{ h, static_cast<uint32_t>(c.experts), static_cast<uint32_t>(c.top_k),
                                quant ? (gu.nvfp4 ? 1u : 2u) : 0u, lw.router_bias ? 1u : 0u, c.route_scale };
          linear(lw.router, g.ffn_in, g.rlogits, nt, 0, 0);
          use(b.route, "route");
          [e setBytes:&p length:sizeof(p) atIndex:0];
          bind(1, g.ffn_in);
          bind(2, g.rlogits);
          bind(3, weight(b, lw.router_bias, dtype::f32));
          bind(4, g.xq);
          bind(5, g.xmax);
          bind(6, g.chosen);
          bind(7, g.cw);
          groups(nt, 1, 1, 160);
        }
        uint32_t const routes{ nt * static_cast<uint32_t>(c.top_k) };

        if(stage())
        {
          field(&visit_capture::router, g.rlogits, 0, static_cast<size_t>(nt) * c.experts);
          field(&visit_capture::expert_weights, g.cw, 0, routes);
          field(&visit_capture::expert_input, g.xq, 0, static_cast<size_t>(nt) * h);
          auto *const chosen{ static_cast<uint32_t *>(g.chosen.contents) };
          if(vm)
          {
            vm->experts.assign(chosen, chosen + routes);
            auto const *const xmax{ static_cast<float const *>(g.xmax.contents) };
            // Only NVFP4 inputs have a per-token maximum.
            vm->expert_input_max.assign(nt, 0.0f);
            if(quant && gu.nvfp4)
            {
              vm->expert_input_max.assign(xmax, xmax + nt);
            }
          }
          if(vf)
          {
            std::copy(vf->experts.begin(), vf->experts.end(), chosen);
            std::memcpy(g.xmax.contents, vf->expert_input_max.data(), nt * fl);
          }
        }
        // A prompt's chunk: the routes by expert, each expert's weights read once
        // for all its routes (matrix products; the sums' order is not one
        // token's, as the batch's other kernels' isn't).
        bool const grouped{ nt > 16 && batched && quant && !std::getenv("INK_NO_GROUPED") };
        if(grouped)
        {
          {
            grp_params const p{ routes, static_cast<uint32_t>(c.experts) };
            use(b.route_count, "route_count");
            [e setBytes:&p length:sizeof(p) atIndex:0];
            bind(1, g.chosen);
            bind(5, g.counts);
            groups(p.experts, 1, 1, 256);
            use(b.route_place, "route_place");
            [e setBytes:&p length:sizeof(p) atIndex:0];
            bind(1, g.chosen);
            bind(2, g.order);
            bind(3, g.tiles);
            bind(4, g.ntiles);
            bind(5, g.counts);
            groups(p.experts, 1, 1, 256);
          }
          {
            ggu_params const p{ static_cast<uint32_t>(c.top_k), static_cast<uint32_t>(gu.rows), static_cast<uint32_t>(gu.cols),
                                c.gate_cap, c.up_cap, gu.nvfp4 ? m.f32(gu.denominator)[0] : 1.0f };
            use(gu.nvfp4 ? b.gate_up_grouped : b.gate_up_grouped_mx, gu.nvfp4 ? "gate_up grouped" : "gate_up grouped mxfp8");
            [e setBytes:&p length:sizeof(p) atIndex:0];
            bind(1, weight(b, gu.weight, dtype::u32));
            bind(2, weight(b, gu.scales, dtype::u8));
            if(gu.nvfp4)
            {
              bind(3, weight(b, gu.amax, dtype::f32));
              bind(5, g.xmax);
            }
            bind(4, g.xq);
            bind(6, g.order);
            bind(7, g.cw);
            bind(8, b.e4m3);
            bind(9, g.act);
            bind(10, g.tiles);
            bind(11, g.ntiles);
            groups(p.rows / 64, std::min<uint32_t>(g.max_tiles, routes / 32 + static_cast<uint32_t>(c.experts)), 1, 128);
          }
        }
        else
        {
          gu_params const p{ static_cast<uint32_t>(c.top_k), static_cast<uint32_t>(gu.rows),
                             static_cast<uint32_t>(gu.cols), quant ? 1u : 0u, c.gate_cap, c.up_cap,
                             gu.nvfp4 ? m.f32(gu.denominator)[0] : 1.0f };
          // One route at a time, also for a batch: running the routes by
          // expert, so that an expert's rows are decoded once for several
          // tokens, measured slower (3.7 against 3.2 ms for 64 tokens). For a
          // draft's check (8 tokens, about 30 experts for 64 routes) too, in
          // three versions (an 8-row forward 74 -> 88, 95, 102 ms): the routes
          // of one expert read its weights at about the same time, from the
          // cache, so grouping saves little memory traffic and costs parallelism.
          use(gu.nvfp4 ? b.gu_nv : b.gu_mx, gu.nvfp4 ? "gate_up nvfp4" : "gate_up mxfp8");
          [e setBytes:&p length:sizeof(p) atIndex:0];
          bind(1, weight(b, gu.weight, dtype::u32));
          bind(2, weight(b, gu.scales, dtype::u8));
          if(gu.nvfp4)
          {
            bind(3, weight(b, gu.amax, dtype::f32));
            bind(5, g.xmax);
          }
          bind(4, g.xq);
          bind(6, g.chosen);
          bind(7, g.cw);
          bind(8, b.e4m3);
          bind(9, g.act);
          groups(p.rows / (gu.nvfp4 ? 4 : 4), routes, 1, 32); // GU_ROWS
        }
        if(stage())
        {
          field(&visit_capture::activations_raw, g.act, 0, static_cast<size_t>(routes) * c.expert_width);
        }
        if(quant)
        {
          aq_params const p{ static_cast<uint32_t>(dn.cols), dn.nvfp4 ? 1u : 2u };
          use(b.act_quant, "act_quant");
          [e setBytes:&p length:sizeof(p) atIndex:0];
          bind(1, g.act);
          bind(2, g.amax);
          groups(routes, 1, 1, 96);
        }
        if(stage())
        {
          field(&visit_capture::activations, g.act, 0, static_cast<size_t>(routes) * c.expert_width);
          if(vm)
          {
            auto const *const amax{ static_cast<float const *>(g.amax.contents) };
            vm->activation_max.assign(routes, 0.0f);
            if(quant && dn.nvfp4)
            {
              vm->activation_max.assign(amax, amax + routes);
            }
          }
          if(vf)
          {
            std::memcpy(g.amax.contents, vf->activation_max.data(), routes * fl);
          }
        }
        if(grouped)
        {
          {
            gdn_params const p{ static_cast<uint32_t>(dn.rows), static_cast<uint32_t>(dn.cols),
                                dn.nvfp4 ? m.f32(dn.denominator)[0] : 1.0f };
            use(dn.nvfp4 ? b.down_grouped : b.down_grouped_mx, dn.nvfp4 ? "down grouped" : "down grouped mxfp8");
            [e setBytes:&p length:sizeof(p) atIndex:0];
            bind(1, weight(b, dn.weight, dtype::u32));
            bind(2, weight(b, dn.scales, dtype::u8));
            if(dn.nvfp4)
            {
              bind(3, weight(b, dn.amax, dtype::f32));
              bind(5, g.amax);
            }
            bind(4, g.act);
            bind(6, g.order);
            bind(8, b.e4m3);
            bind(9, g.route_out);
            bind(10, g.tiles);
            bind(11, g.ntiles);
            groups(p.rows / 64, std::min<uint32_t>(g.max_tiles, routes / 32 + static_cast<uint32_t>(c.experts)), 1, 128);
          }
          {
            gcomb_params const p{ static_cast<uint32_t>(c.top_k), static_cast<uint32_t>(dn.rows) };
            use(b.down_combine, "down combine");
            [e setBytes:&p length:sizeof(p) atIndex:0];
            bind(1, g.route_out);
            bind(2, g.ffn);
            threads(static_cast<NSUInteger>(dn.rows), nt, 1);
          }
        }
        else
        {
          dn_params const p{ static_cast<uint32_t>(c.top_k), static_cast<uint32_t>(dn.rows),
                             static_cast<uint32_t>(dn.cols), quant ? 1u : 0u,
                             dn.nvfp4 ? m.f32(dn.denominator)[0] : 1.0f };
          use(dn.nvfp4 ? b.dn_nv : b.dn_mx, dn.nvfp4 ? "down nvfp4" : "down mxfp8");
          [e setBytes:&p length:sizeof(p) atIndex:0];
          bind(1, weight(b, dn.weight, dtype::u32));
          bind(2, weight(b, dn.scales, dtype::u8));
          if(dn.nvfp4)
          {
            bind(3, weight(b, dn.amax, dtype::f32));
            bind(5, g.amax);
          }
          bind(4, g.act);
          bind(6, g.chosen);
          bind(8, b.e4m3);
          bind(9, g.ffn);
          groups(p.rows / 4, nt, 1, 32); // DN_ROWS, and 4 for MXFP8
        }
        if(stage())
        {
          field(&visit_capture::ffn, g.ffn, 0, static_cast<size_t>(nt) * h);
        }
        steer(true, g.ffn, vi);
        conv_fixed(lw.mlp_conv, g.ffn, vi, 3, b.dummy, 3, partial);
        if(stage())
        {
          field(&visit_capture::partial, g.stream, partial_offset(), static_cast<size_t>(nt) * h);
          sync(vm ? &vm->conv[3] : nullptr, vf ? &vf->conv[3] : nullptr, own.conv[vi][3], 0, static_cast<size_t>(taps - 1) * h);
        }
      }

      // Output of the last token: mix, norm, unembed, softcap.
      cur_visit = static_cast<int32_t>(m.plan.size());
      vm = nullptr;
      vf = nullptr;
      std::vector<uint32_t> src{ blocks };
      src.push_back(partial);
      // Every token's (all_logits), or the last one's; with taps, every token is
      // normalized (for a draft model) and the logits' rows are the last `outs`.
      uint32_t const outs{ s.all_logits || several ? nt : 1u };
      uint32_t const normed{ s.tap_ring ? nt : outs };
      {
        vec(nt - normed, normed, src, m.out_query, nullptr, { { 0, 0, m.out_norm, g.hidden } });
        if(s.tap_ring)
        {
          store_tap(g.hidden, 0, nt, static_cast<uint32_t>(ntaps - 1));
        }
        lin_params const p{ static_cast<uint32_t>(c.unpadded_vocab), h, outs, 2, c.logit_cap };
        uint32_t const tb{ outs > 1 ? 4u : 1u };
        use(tb == 4 ? b.linear4 : b.linear1, "unembed");
        [e setBytes:&p length:sizeof(p) atIndex:0];
        bind(1, weight(b, m.unembed, dtype::bf16));
        [e setBuffer:g.hidden offset:static_cast<NSUInteger>(normed - outs) * h * sizeof(float) atIndex:2];
        bind(3, g.logits);
        groups(p.rows, (outs + tb - 1) / tb, 1, 32);
      }
      // The session's draft model: these positions' context rows into its rings
      // now, so that a draft never has rows to catch up on.
      if(auto *const dm{ s.draft_model }; dm && dm->gpu && !dm->cpu)
      {
        encode_context(e, b, *dm, s, p0, nt);
        for(uint32_t t{}; t < nt; ++t)
        {
          dm->ring_pos[static_cast<size_t>((p0 + t) % static_cast<uint32_t>(dm->slots))] = p0 + t;
        }
        dm->fed = p0 + nt;
      }
      auto const encoded{ std::chrono::steady_clock::now() };
      finish();
      if(profile)
      {
        std::vector<std::pair<std::string, std::pair<double, int>>> rows(profiled.begin(), profiled.end());
        std::sort(rows.begin(), rows.end(), [](auto const &x, auto const &y) { return x.second.first > y.second.first; });
        double total{};
        for(auto const &r : rows)
        {
          total += r.second.first;
        }
        std::fprintf(stderr, "GPU time per kernel, %d tokens at position %d: %.1f ms\n", tokens, s.pos, total * 1e3);
        for(auto const &r : rows)
        {
          std::fprintf(stderr, "  %-24s %8.2f ms  %4d dispatches  %6.1f us each\n", r.first.c_str(), r.second.first * 1e3,
                       r.second.second, r.second.first * 1e6 / r.second.second);
        }
      }
      else if(std::getenv("INK_GPU_TIMING"))
      {
        auto const done{ std::chrono::steady_clock::now() };
        std::fprintf(stderr, "forward of %d tokens: encode %.2f ms, GPU %.2f ms, total %.2f ms\n", tokens,
                     std::chrono::duration<double, std::milli>(encoded - started).count(),
                     (cmd.GPUEndTime - cmd.GPUStartTime) * 1e3,
                     std::chrono::duration<double, std::milli>(done - started).count());
      }

      auto const *const logits{ static_cast<float const *>(g.logits.contents) };
      size_t const v{ static_cast<size_t>(c.unpadded_vocab) };
      if(several)
      {
        // Each session's last row.
        for(auto const &seg : segs)
        {
          size_t const last{ seg.row + seg.n - 1 };
          seg.s->logits.assign(logits + last * v, logits + (last + 1) * v);
          seg.s->tokens.insert(seg.s->tokens.end(), ids + seg.row, ids + seg.row + seg.n);
          seg.s->pos += seg.n;
        }
        return;
      }
      if(s.all_logits)
      {
        s.row_logits.insert(s.row_logits.end(), logits, logits + static_cast<size_t>(nt) * v);
      }
      s.logits.assign(logits + static_cast<size_t>(outs - 1) * v, logits + static_cast<size_t>(outs) * v);
      if(mine)
      {
        // The last token's row.
        auto const *const hidden{ static_cast<float const *>(g.hidden.contents) + static_cast<size_t>(normed - 1) * h };
        mine->hidden.assign(hidden, hidden + h);
        mine->logits = s.logits;
      }
      s.tokens.insert(s.tokens.end(), ids, ids + tokens);
      s.pos += tokens;
    }
  }

  void metal_forward(session &s, int32_t const *ids, int32_t const tokens, capture const *const force)
  {
    forward_rows({ segment{ &s, 0, static_cast<uint32_t>(tokens), static_cast<uint32_t>(s.pos) } }, ids, tokens, force);
  }

  void metal_forward_batch(std::vector<session *> const &sessions, int32_t const *ids)
  {
    std::vector<segment> segs;
    for(size_t i{}; i < sessions.size(); ++i)
    {
      segs.push_back({ sessions[i], static_cast<uint32_t>(i), 1, static_cast<uint32_t>(sessions[i]->pos) });
    }
    forward_rows(segs, ids, static_cast<int32_t>(sessions.size()), nullptr);
  }
}
