#pragma once

// UGens defined from the REPL, run by the server in this process. A name is registered with the
// server once, as a plugin's load() would (through the World's interface table), with a
// constructor that calls the newest definition's: evaluating a definition again changes what new
// synths run, and the units already running whose state has the same layout (the same fields,
// whatever their defaults) run the new one from their next block, their state kept (live). The
// others keep the code they started with (it stays in memory). Each definition is a struct deriving from SCUnit, SuperCollider's C++ plugin class
// (SC_PlugIn.hpp), compiled by jank's C++ JIT like any cpp/raw. What its constructor and its next
// do are jank functions called through their vars (call_init, call_jank), which work on the unit
// through a typed pointer: jank's interop compiles to native code, which allocates nothing when it
// keeps to native values.

#include <bomsom/server.hpp>

#include <SC_PlugIn.hpp>

#include <atomic>
#include <cmath>
#include <cstring>
#include <memory>
#include <mutex>
#include <algorithm>
#include <map>
#include <SC_RGen.h>
#include <cstdlib>
#include <set>
#include <vector>
#include <string>
#include <type_traits>

/* The interface table the plugin interface's macros call through (Print, RTAlloc, ...): the
 * server's, set when a UGen is first defined. A plugin keeps its own `static InterfaceTable *ft`
 * the same way. */
inline InterfaceTable *ft{};

namespace bomsom::ugen
{
  struct live;
  struct live_entry;

  /* What every definition's struct derives from: SCUnit, the destructor of the definition a unit
   * was made with, which `destroy_any` (the name's destructor, given to the server once) calls,
   * and the definition it runs now. In the same place whatever the definition's fields. */
  struct unit_base : SCUnit
  {
    UnitDtorFunc bomsom_destroy{};
    live_entry const *bomsom_entry{};
    /* The name's generation (live::generation) when it last looked for a newer definition. */
    uint64_t bomsom_seen{};
  };

  using block_func = void (*)(Unit *, int);
  using end_func = void (*)(Unit *);

  /* A definition, for the units of its name whose state has its layout: its block and its end
   * (:free, or nullptr). */
  struct live_entry
  {
    uint64_t layout{};
    block_func block{};
    end_func end{};
    live *owner{};
  };

  inline constexpr int live_layouts{ 16 };

  /* A name's newest definition of each layout (as many as live_layouts, the oldest layout's
   * dropped for another), and a count of the definitions published, which a unit compares with
   * the one it saw. Only the REPL's thread publishes; the audio thread reads. */
  struct live
  {
    std::atomic<live_entry const *> slots[live_layouts]{};
    std::atomic<int> oldest{};
    std::atomic<uint64_t> generation{};

    void publish(live_entry const *entry)
    {
      bool placed{};
      for(auto &slot : slots)
      {
        auto const *const e{ slot.load() };
        if(e && e->layout == entry->layout)
        {
          slot.store(entry);
          placed = true;
          break;
        }
      }
      for(auto &slot : slots)
      {
        if(placed)
        {
          break;
        }
        if(!slot.load())
        {
          slot.store(entry);
          placed = true;
        }
      }
      if(!placed)
      {
        slots[oldest.fetch_add(1) % live_layouts].store(entry);
      }
      generation.fetch_add(1, std::memory_order_release);
    }

    live_entry const *newest(uint64_t const layout) const
    {
      for(auto const &slot : slots)
      {
        auto const *const e{ slot.load() };
        if(e && e->layout == layout)
        {
          return e;
        }
      }
      return nullptr;
    }
  };

  /* The unit made with `entry`'s definition (its constructor calls this first). */
  inline void begin(unit_base *u, live_entry const *entry)
  {
    u->bomsom_entry = entry;
    u->bomsom_seen = entry->owner->generation.load(std::memory_order_acquire);
  }

  /* The unit running its layout's newest definition, when one was published since it looked. */
  inline void refresh(unit_base *u)
  {
    live const *const table{ u->bomsom_entry->owner };
    auto const g{ table->generation.load(std::memory_order_acquire) };
    if(g == u->bomsom_seen)
    {
      return;
    }
    u->bomsom_seen = g;
    if(auto const *const e{ table->newest(u->bomsom_entry->layout) })
    {
      u->bomsom_entry = e;
    }
  }

  /* A block of the unit: its definition's, the newest of its layout. */
  inline void run(unit_base *u, int n)
  {
    refresh(u);
    u->bomsom_entry->block(u, n);
  }

  template <typename T>
  void destroy(Unit *u)
  {
    static_cast<T *>(u)->~T();
  }

  template <typename T>
  void construct(Unit *u)
  {
    auto *const t{ new(static_cast<T *>(u)) T() };
    t->bomsom_destroy = std::is_trivially_destructible<T>::value ? nullptr : &destroy<T>;
  }

  /* A unit of a name ending: its definition's end (:free), then its struct's destructor. */
  inline void destroy_any(Unit *u)
  {
    auto *const b{ static_cast<unit_base *>(static_cast<SCUnit *>(u)) };
    if(b->bomsom_entry)
    {
      refresh(b);
      if(b->bomsom_entry->end)
      {
        b->bomsom_entry->end(u);
      }
    }
    if(b->bomsom_destroy)
    {
      b->bomsom_destroy(u);
    }
  }

  /* Whether this thread is trying a definition (warm_up, on the REPL's thread): the plugin API's
   * functions below then leave the server alone (its real-time allocator isn't for this thread),
   * so that what a trial does stays in memory of its own. */
  inline thread_local bool trying{};

  /* `bytes` of the server's real-time memory, zeroed (RTAlloc): nullptr when it has none left.
   * In a trial, the C library's. Given back with rt_free, in :free. */
  inline void *rt_alloc(Unit *u, int64_t bytes)
  {
    auto const n{ static_cast<size_t>(bytes) };
    void *const p{ trying ? std::calloc(1, n) : (*ft->fRTAlloc)(u->mWorld, n) };
    if(p && !trying)
    {
      std::memset(p, 0, n);
    }
    return p;
  }

  inline float *rt_alloc_floats(Unit *u, int64_t count)
  {
    return static_cast<float *>(rt_alloc(u, count * static_cast<int64_t>(sizeof(float))));
  }

  inline double *rt_alloc_doubles(Unit *u, int64_t count)
  {
    return static_cast<double *>(rt_alloc(u, count * static_cast<int64_t>(sizeof(double))));
  }

  /* Memory rt_alloc gave, given back (RTFree). */
  inline void rt_free(Unit *u, void *p)
  {
    if(!p)
    {
      return;
    }
    if(trying)
    {
      std::free(p);
      return;
    }
    (*ft->fRTFree)(u->mWorld, p);
  }

  /* The buffer `bufnum`, a server's or the synth's own (LocalBuf), found as the plugin API's
   * GET_BUF finds it (one past the last is the first server buffer). Its fields: data, channels,
   * frames, samples, samplerate. In a trial, a silent one of its own (1 channel, 1024 frames). */
  inline SndBuf *buffer(Unit *u, double fbufnum)
  {
    if(trying)
    {
      static thread_local float silence[1024]{};
      static thread_local SndBuf scratch{};
      scratch.data = silence;
      scratch.channels = 1;
      scratch.frames = 1024;
      scratch.samples = 1024;
      scratch.samplerate = u->mWorld->mSampleRate;
      return &scratch;
    }
    World *const world{ u->mWorld };
    auto const n{ static_cast<uint32>(std::max(0.0, fbufnum)) };
    if(n >= world->mNumSndBufs)
    {
      int const local{ static_cast<int>(n - world->mNumSndBufs) };
      Graph *const parent{ u->mParent };
      return parent && local <= parent->localBufNum ? parent->mLocalSndBufs + local : world->mSndBufs;
    }
    return world->mSndBufs + n;
  }

  /* What a UGen's done action does to its synth (2 frees it; DoneAction). Nothing in a trial. */
  inline void done(Unit *u, int64_t action)
  {
    if(!trying && u->mParent)
    {
      (*ft->fDoneAction)(static_cast<int>(action), u);
    }
  }

  /* The unit marked done, what Done.kr sees. */
  inline void set_done(Unit *u) { u->mDone = true; }

  /* A /tr message to the server's clients (those that sent /notify): the synth's node id, `id`
   * and `value`, as SendTrig sends. Nothing in a trial. */
  inline void send_trigger(Unit *u, int64_t id, double value)
  {
    if(!trying && u->mParent)
    {
      (*ft->fSendTrigger)(&u->mParent->mNode, static_cast<int>(id), static_cast<float>(value));
    }
  }

  /* The random generator a UGen of the synth uses (RGET: the synth's, which RandSeed sets); in a
   * trial one of its own. */
  inline RGen &rgen(Unit *u)
  {
    if(trying || !u->mParent)
    {
      static thread_local RGen own{ [] {
        RGen r;
        r.init(1);
        return r;
      }() };
      return own;
    }
    return *u->mParent->mRGen;
  }

  /* A random number in [0, 1) (rand) or [-1, 1) (rand2). */
  inline double rand(Unit *u) { return rgen(u).frand(); }

  inline double rand2(Unit *u) { return rgen(u).frand2(); }

  /* The unit's outputs zeroed for `n` samples (ClearUnitOutputs). */
  inline void clear_outputs(Unit *u, int64_t n)
  {
    for(uint32 i{}; i < u->mNumOutputs; ++i)
    {
      std::memset(u->mOutBuf[i], 0, sizeof(float) * static_cast<size_t>(n));
    }
  }

  /* Blocks whose jank code threw: its outputs were zeroed for them. The server's audio thread
   * must not see an exception. */
  inline std::atomic<int64_t> failures{};

  inline int64_t failure_count() { return failures.load(); }

  /* The jank function in `init_var` (or `free_var`) called as `unit` is made (a synth starting)
   * or destroyed (it ends): the unit is in `current`. What it throws is counted, and the unit goes
   * on with what it has. */
  template <typename T>
  void call_init(T *unit, jank::runtime::var_ref const init_var, T *&current)
  {
    current = unit;
    try
    {
      init_var->call();
    }
    catch(...)
    {
      failures.fetch_add(1);
    }
  }

  /* The jank function in `next_var` called for a block of `unit`: what it reads from the unit and
   * the block's size are in `current` and `count` (scsynth computes units one at a time, on one
   * thread). */
  template <typename T>
  void call_jank(T *unit, int n, jank::runtime::var_ref const next_var, T *&current, int &count)
  {
    current = unit;
    count = n;
    try
    {
      next_var->call();
    }
    catch(...)
    {
      failures.fetch_add(1);
      for(uint32 i{}; i < unit->mNumOutputs; ++i)
      {
        std::memset(unit->mOutBuf[i], 0, sizeof(float) * static_cast<size_t>(n));
      }
    }
  }

  /* A unit that isn't the server's, for running a definition on the REPL's thread before the
   * server does: its inputs read 0 (32 of them, a block of samples each), its outputs go to
   * scratch, its rate is the server's. jank compiles a function the first time it's called: done
   * here, it's not on the audio thread. */
  struct dummy
  {
    static constexpr int channels{ 32 };
    static constexpr int samples{ 1024 };
    World *world{};
    float zeros[samples]{};
    float scratch[channels][samples]{};
    float *in_bufs[channels]{};
    float *out_bufs[channels]{};
    Wire wires[channels]{};
    Wire *in_wires[channels]{};
    Wire *out_wires[channels]{};

    explicit dummy(World *w)
      : world{ w }
    {
      for(int i{}; i < channels; ++i)
      {
        in_bufs[i] = zeros;
        out_bufs[i] = scratch[i];
        wires[i].mCalcRate = calc_FullRate;
        wires[i].mBuffer = zeros;
        in_wires[i] = &wires[i];
        out_wires[i] = &wires[i];
      }
    }

    /* A unit's fields the server would set, in memory where a definition's struct is then made. */
    void prepare(Unit *u)
    {
      std::memset(u, 0, sizeof(Unit));
      u->mWorld = world;
      u->mNumInputs = channels;
      u->mNumOutputs = channels;
      u->mInBuf = in_bufs;
      u->mOutBuf = out_bufs;
      u->mInput = in_wires;
      u->mOutput = out_wires;
      u->mRate = &world->mFullRate;
      u->mBufLength = world->mFullRate.mBufLength;
      u->mCalcRate = calc_FullRate;
    }
  };

  struct trial
  {
    /* Bytes allocated in jank's heap by a unit's start (its init, and one sample) and by a
     * block: the collector's count, so another thread allocating meanwhile counts too. */
    int64_t start_bytes{};
    int64_t block_bytes{};
    /* And by its end (:free). */
    int64_t end_bytes{};
    bool threw{};
  };

  /* T made on a dummy unit, a block computed and the unit ended, twice: the first time compiles
   * jank's functions, the second measures (see trial). Whether it threw isn't counted among the
   * failures. */
  template <typename T>
  trial warm_up(World *world, T *&current, int &count)
  {
    auto const failed{ failures.load() };
    trying = true;
    auto const d{ std::make_unique<dummy>(world) };
    /* As much memory as the struct, aligned as the server's. */
    std::vector<std::max_align_t> memory((sizeof(T) + sizeof(std::max_align_t) - 1) / sizeof(std::max_align_t));
    int const block{ world->mFullRate.mBufLength };
    trial t;
    for(int round{}; round < 2; ++round)
    {
      auto *const raw{ reinterpret_cast<Unit *>(memory.data()) };
      d->prepare(raw);
      auto const before{ GC_get_total_bytes() };
      construct<T>(raw);
      auto const started{ GC_get_total_bytes() };
      static_cast<T *>(static_cast<SCUnit *>(raw))->next(block);
      auto const after{ GC_get_total_bytes() };
      destroy_any(raw);
      auto const ended{ GC_get_total_bytes() };
      t.start_bytes = static_cast<int64_t>(started - before);
      t.block_bytes = static_cast<int64_t>(after - started);
      t.end_bytes = static_cast<int64_t>(ended - after);
    }
    t.threw = failures.load() > failed;
    failures.store(failed);
    trying = false;
    current = nullptr;
    count = 0;
    return t;
  }

  /* The names registered with the server, and the bytes it gives each of their units. */
  inline std::map<std::string, size_t> &registered()
  {
    static std::map<std::string, size_t> names;
    return names;
  }

  /* The definition T made the one `current` points at (which `dispatch`, the name's constructor,
   * calls) and published in the name's table (`entry`: the running units of its layout switch to
   * it), and the name registered with the server if it isn't yet, with `max_bytes` for each
   * of its units (or T's size if it's larger). The server lays a SynthDef's memory out with that
   * size when the SynthDef loads, so a name's is given once: a later definition must fit in it.
   * An empty string when it worked, else why not. */
  template <typename T>
  jank::runtime::object_ref install(World *world,
                                    char const *name,
                                    std::atomic<UnitCtorFunc> &current,
                                    UnitCtorFunc dispatch,
                                    size_t const max_bytes,
                                    live_entry const *entry)
  {
    if(!world)
    {
      return to_jank("the server isn't running: (b/start!)");
    }
    ft = world->ft;
    auto const found{ registered().find(name) };
    if(found != registered().end())
    {
      if(sizeof(T) > found->second)
      {
        return to_jank("its struct is " + std::to_string(sizeof(T)) + " bytes, and the server gives "
                       + std::to_string(found->second)
                       + " to each unit of this name (as many as its first definition asked for, "
                         ":max-bytes): a larger one needs another name, or the program started again");
      }
      entry->owner->publish(entry);
      current.store(&construct<T>);
      return to_jank("");
    }
    size_t const bytes{ std::max(max_bytes, sizeof(T)) };
    current.store(&construct<T>);
    /* Inputs and outputs not given the same memory: a definition may write an output before it
     * has read all of its inputs. */
    if(!(*ft->fDefineUnit)(name, bytes, dispatch, &destroy_any, kUnitDef_CantAliasInputsToOutputs))
    {
      return to_jank(std::string{ "the server has a UGen named " } + name + " already");
    }
    registered()[name] = bytes;
    entry->owner->publish(entry);
    return to_jank("");
  }
}
