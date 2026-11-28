#pragma once

// UGens defined from the REPL, run by the server in this process. A name is registered with the
// server once, as a plugin's load() would (through the World's interface table), with a
// constructor that calls the newest definition's: evaluating a definition again changes what new
// synths run, and the synths already running keep the code they started with (it stays in
// memory). Each definition is a struct deriving from SCUnit, SuperCollider's C++ plugin class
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
  /* What every definition's struct derives from: SCUnit, and the destructor of the definition a
   * unit was made with, which `destroy_any` (the name's destructor, given to the server once)
   * calls. In the same place whatever the definition's fields. */
  struct unit_base : SCUnit
  {
    UnitDtorFunc bomsom_destroy{};
  };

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

  inline void destroy_any(Unit *u)
  {
    auto *const b{ static_cast<unit_base *>(static_cast<SCUnit *>(u)) };
    if(b->bomsom_destroy)
    {
      b->bomsom_destroy(u);
    }
  }

  /* Blocks whose jank code threw: its outputs were zeroed for them. The server's audio thread
   * must not see an exception. */
  inline std::atomic<int64_t> failures{};

  inline int64_t failure_count() { return failures.load(); }

  /* The jank function in `init_var` called as `unit` is made (a synth starting): the unit is in
   * `current`. What it throws is counted, and the unit goes on with what it has. */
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
    bool threw{};
  };

  /* T made on a dummy unit and a block computed, twice: the first time compiles jank's
   * functions, the second measures (see trial). Whether it threw isn't counted among the
   * failures. */
  template <typename T>
  trial warm_up(World *world, T *&current, int &count)
  {
    auto const failed{ failures.load() };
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
      auto *const u{ new(reinterpret_cast<T *>(raw)) T() };
      auto const started{ GC_get_total_bytes() };
      u->next(block);
      auto const after{ GC_get_total_bytes() };
      u->~T();
      t.start_bytes = static_cast<int64_t>(started - before);
      t.block_bytes = static_cast<int64_t>(after - started);
    }
    t.threw = failures.load() > failed;
    failures.store(failed);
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
   * calls), and the name registered with the server if it isn't yet, with `max_bytes` for each
   * of its units (or T's size if it's larger). The server lays a SynthDef's memory out with that
   * size when the SynthDef loads, so a name's is given once: a later definition must fit in it.
   * An empty string when it worked, else why not. */
  template <typename T>
  jank::runtime::object_ref install(World *world,
                                    char const *name,
                                    std::atomic<UnitCtorFunc> &current,
                                    UnitCtorFunc dispatch,
                                    size_t const max_bytes)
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
    return to_jank("");
  }
}
