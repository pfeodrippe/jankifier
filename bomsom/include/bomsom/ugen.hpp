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
#include <set>
#include <string>
#include <type_traits>

/* The interface table the plugin interface's macros call through (Print, RTAlloc, ...): the
 * server's, set when a UGen is first defined. A plugin keeps its own `static InterfaceTable *ft`
 * the same way. */
inline InterfaceTable *ft{};

namespace bomsom::ugen
{
  /* The memory of each unit, the same whatever the definition, since a name's size is given
   * once: the definition's object, and at the end its destructor (that of the definition it was
   * made with). */
  inline constexpr size_t unit_bytes{ 2048 };

  template <typename T>
  void destroy(Unit *u)
  {
    static_cast<T *>(u)->~T();
  }

  template <typename T>
  void construct(Unit *u)
  {
    new(static_cast<T *>(u)) T();
    UnitDtorFunc const d{ std::is_trivially_destructible<T>::value ? nullptr : &destroy<T> };
    std::memcpy(reinterpret_cast<char *>(u) + unit_bytes - sizeof d, &d, sizeof d);
  }

  inline void destroy_any(Unit *u)
  {
    UnitDtorFunc d;
    std::memcpy(&d, reinterpret_cast<char *>(u) + unit_bytes - sizeof d, sizeof d);
    if(d)
    {
      d(u);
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
    alignas(16) char memory[unit_bytes]{};
    float zeros[samples]{};
    float scratch[channels][samples]{};
    float *in_bufs[channels]{};
    float *out_bufs[channels]{};
    Wire wires[channels]{};
    Wire *in_wires[channels]{};
    Wire *out_wires[channels]{};

    explicit dummy(World *world)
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
      auto *const u{ reinterpret_cast<Unit *>(memory) };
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
    int const block{ world->mFullRate.mBufLength };
    trial t;
    for(int round{}; round < 2; ++round)
    {
      auto const before{ GC_get_total_bytes() };
      auto *const u{ new(reinterpret_cast<T *>(d->memory)) T() };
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

  inline std::set<std::string> &registered()
  {
    static std::set<std::string> names;
    return names;
  }

  /* The definition T made the one `current` points at (which `dispatch`, the name's constructor,
   * calls), and the name registered with the server if it isn't yet. An empty string when it
   * worked, else why not. */
  template <typename T>
  jank::runtime::object_ref
  install(World *world, char const *name, std::atomic<UnitCtorFunc> &current, UnitCtorFunc dispatch)
  {
    static_assert(sizeof(T) + sizeof(UnitDtorFunc) <= unit_bytes,
                  "a UGen's struct is limited to bomsom::ugen::unit_bytes (2048) bytes");
    if(!world)
    {
      return to_jank("the server isn't running: (b/start!)");
    }
    ft = world->ft;
    current.store(&construct<T>);
    if(registered().count(name))
    {
      return to_jank("");
    }
    /* Inputs and outputs not given the same memory: a definition may write an output before it
     * has read all of its inputs. */
    if(!(*ft->fDefineUnit)(name, unit_bytes, dispatch, &destroy_any, kUnitDef_CantAliasInputsToOutputs))
    {
      return to_jank(std::string{ "the server has a UGen named " } + name + " already");
    }
    registered().insert(name);
    return to_jank("");
  }
}
