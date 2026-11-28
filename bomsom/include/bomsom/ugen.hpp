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
#include <condition_variable>
#include <pthread.h>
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

  /* A definition, for the units of its name whose state has its layout: its block, its end
   * (:free, or nullptr) and its commands (/u_cmd), by the index their names have for the UGen's
   * name (nullptr for one it hasn't). */
  struct live_entry
  {
    uint64_t layout{};
    block_func block{};
    end_func end{};
    live *owner{};
    UnitCmdFunc const *commands{};
    int command_count{};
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

  /* (No thread_local here: jank's code, compiled apart from this header's, doesn't see the same
   * one. What a thread hands its jank code is in a global of that thread's: the audio thread's,
   * jank's thread's, a definition's.) */

  /* The command `index` of the unit's name, its definition's (the newest of its layout): what the
   * name's /u_cmd handler, registered with the server once, calls. Nothing when that definition
   * hasn't it. */
  inline void run_command(Unit *u, int const index, sc_msg_iter *args)
  {
    auto *const b{ static_cast<unit_base *>(static_cast<SCUnit *>(u)) };
    refresh(b);
    auto const *const e{ b->bomsom_entry };
    if(index < e->command_count && e->commands[index])
    {
      e->commands[index](u, args);
    }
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

  /* Whether `u` is a trial's (warm_up's, on the REPL's thread), which no synth has: the plugin
   * API's functions below then leave the server alone (its real-time allocator isn't for this
   * thread), so that what a trial does stays in memory of its own. */
  inline bool trying(Unit const *u) { return !u->mParent; }

  /* `bytes` of the server's real-time memory, zeroed (RTAlloc): nullptr when it has none left.
   * In a trial, the C library's. Given back with rt_free, in :free. */
  inline void *rt_alloc(Unit *u, int64_t bytes)
  {
    auto const n{ static_cast<size_t>(bytes) };
    void *const p{ trying(u) ? std::calloc(1, n) : (*ft->fRTAlloc)(u->mWorld, n) };
    if(p && !trying(u))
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
    if(trying(u))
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
    if(trying(u))
    {
      static float silence[1024]{};
      static SndBuf scratch{};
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
    if(!trying(u))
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
    if(!trying(u))
    {
      (*ft->fSendTrigger)(&u->mParent->mNode, static_cast<int>(id), static_cast<float>(value));
    }
  }

  /* The random generator a UGen of the synth uses (RGET: the synth's, which RandSeed sets); in a
   * trial one of its own. */
  inline RGen &rgen(Unit *u)
  {
    if(trying(u))
    {
      static RGen own{ [] {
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

  /* Starts, blocks, commands and stages whose jank code threw (a block's outputs zeroed for it).
   * The server's threads must not see an exception. */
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
    /* And by its end (:free), and its commands (each called once, with no arguments). */
    int64_t end_bytes{};
    int64_t command_bytes{};
    bool threw{};
  };

  /* T made on a dummy unit, a block computed and the unit ended, twice: the first time compiles
   * jank's functions, the second measures (see trial). Whether it threw isn't counted among the
   * failures. */
  template <typename T>
  trial warm_up(World *world, T *&current, int &count, live_entry const *entry)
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
      construct<T>(raw);
      auto const started{ GC_get_total_bytes() };
      static_cast<T *>(static_cast<SCUnit *>(raw))->next(block);
      auto const after{ GC_get_total_bytes() };
      static char const nothing[4]{};
      for(int i{}; i < entry->command_count; ++i)
      {
        if(entry->commands[i])
        {
          sc_msg_iter empty{ 0, nothing };
          entry->commands[i](raw, &empty);
        }
      }
      auto const commanded{ GC_get_total_bytes() };
      destroy_any(raw);
      auto const ended{ GC_get_total_bytes() };
      t.start_bytes = static_cast<int64_t>(started - before);
      t.block_bytes = static_cast<int64_t>(after - started);
      t.command_bytes = static_cast<int64_t>(commanded - after);
      t.end_bytes = static_cast<int64_t>(ended - commanded);
    }
    t.threw = failures.load() > failed;
    failures.store(failed);
    current = nullptr;
    count = 0;
    return t;
  }

  /* The /u_cmd commands `names` of the UGen `ugen` registered with the server, each with its
   * handler (the name's, which runs a unit's definition's), those it hasn't yet. */
  inline jank::runtime::object_ref
  define_commands(char const *ugen, char const *const *names, UnitCmdFunc const *handlers, int const total)
  {
    static std::set<std::string> defined;
    for(int i{}; i < total; ++i)
    {
      std::string const key{ std::string{ ugen } + "/" + names[i] };
      if(defined.count(key))
      {
        continue;
      }
      if(!(*ft->fDefineUnitCmd)(ugen, names[i], handlers[i]))
      {
        return to_jank(std::string{ "the server didn't take its command " } + names[i]);
      }
      defined.insert(key);
    }
    return to_jank("");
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
                                    live_entry const *entry,
                                    char const *const *command_names,
                                    UnitCmdFunc const *command_handlers,
                                    int const command_total)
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
      return define_commands(name, command_names, command_handlers, command_total);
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
    return define_commands(name, command_names, command_handlers, command_total);
  }

  /* A thread of jank's, which the collector knows (made with GC_pthread_create), where the jank
   * code meant for the server's non-real-time thread runs: that thread, scsynth's, hands it the
   * work and waits, as it waits for a disk. jank code doesn't run on scsynth's thread itself: it
   * would have to be registered with the collector, and jank's thread-local state ends badly
   * when such a thread unregisters. Only one job at a time, in the order they came. */
  struct jank_thread
  {
    std::mutex callers;
    std::mutex m;
    std::condition_variable cv;
    void (*job)(void *){};
    void *arg{};
    bool done{};
    bool started{};
  };

  inline jank_thread &worker()
  {
    static jank_thread w;
    return w;
  }

  inline void *worker_loop(void *)
  {
    auto &w{ worker() };
    for(;;)
    {
      std::unique_lock<std::mutex> lock{ w.m };
      w.cv.wait(lock, [&] { return w.job != nullptr; });
      auto *const f{ w.job };
      auto *const a{ w.arg };
      lock.unlock();
      f(a);
      lock.lock();
      w.job = nullptr;
      w.done = true;
      w.cv.notify_all();
    }
    return nullptr;
  }

  /* The thread started, once (on the REPL's thread, as a command is defined). */
  inline void start_worker()
  {
    auto &w{ worker() };
    std::lock_guard<std::mutex> lock{ w.m };
    if(w.started)
    {
      return;
    }
    pthread_t thread{};
    if(GC_pthread_create(&thread, nullptr, &worker_loop, nullptr) == 0)
    {
      GC_pthread_detach(thread);
      w.started = true;
    }
  }

  /* `f(arg)` run on jank's thread, waited for. */
  inline void on_jank_thread(void (*f)(void *), void *arg)
  {
    auto &w{ worker() };
    std::lock_guard<std::mutex> one{ w.callers };
    std::unique_lock<std::mutex> lock{ w.m };
    w.job = f;
    w.arg = arg;
    w.done = false;
    w.cv.notify_all();
    w.cv.wait(lock, [&] { return w.done; });
  }

  /* An argument of `it`'s message: what it is (0 none left, 1 an int, 2 a float, 3 a string, 4 a
   * double, 5 a 64-bit int, 6 a blob, skipped), and its value. */
  inline int arg_kind(sc_msg_iter *it)
  {
    if(!it || it->remain() <= 0)
    {
      return 0;
    }
    switch(it->nextTag('f'))
    {
      case 'i':
        return 1;
      case 'f':
        return 2;
      case 's':
      case 'S':
        return 3;
      case 'd':
        return 4;
      case 'h':
      case 't':
        return 5;
      case 'b':
        return 6;
      default:
        return 0;
    }
  }

  inline int64_t arg_int(sc_msg_iter *it) { return it->geti(); }

  inline double arg_float(sc_msg_iter *it) { return it->getf(); }

  inline double arg_double(sc_msg_iter *it) { return it->getd(); }

  inline int64_t arg_int64(sc_msg_iter *it) { return it->gett(); }

  inline jank::runtime::object_ref arg_string(sc_msg_iter *it)
  {
    char const *const s{ it->gets() };
    return to_jank(s ? s : "");
  }

  inline void arg_skip(sc_msg_iter *it) { it->skipb(); }

  /* What builds a message's arguments as jank data (bomsom.ugen/message-args), and what fills a
   * buffer with what a defbufgen's function returns (bomsom.ugen/fill-buffer!): found once. */
  inline jank::runtime::var_ref message_args_var{ _jank_null{} };
  inline jank::runtime::var_ref fill_buffer_var{ _jank_null{} };

  inline bool find_helpers()
  {
    message_args_var = jank::runtime::__rt_ctx->find_var("bomsom.ugen", "message-args");
    fill_buffer_var = jank::runtime::__rt_ctx->find_var("bomsom.ugen", "fill-buffer!");
    return message_args_var.is_some() && fill_buffer_var.is_some();
  }

  /* A /cmd's definition: the vars holding its stages' functions (:nrt, :rt and :done), real jank
   * functions, called with jank values. */
  struct command_entry
  {
    jank::runtime::var_ref nrt{ _jank_null{} };
    jank::runtime::var_ref rt{ _jank_null{} };
    jank::runtime::var_ref done{ _jank_null{} };
    bool has_rt{};
    bool has_done{};
  };

  /* A /cmd name the server has: its newest definition, and its name for the /done reply. */
  struct command_slot
  {
    std::string name;
    std::atomic<command_entry const *> current{};
  };

  /* One /cmd being done: its definition, its arguments (copied, with their types), and what :nrt
   * returned, in memory the collector scans, from :nrt to :done (both on jank's thread). */
  struct invocation
  {
    command_entry const *entry{};
    command_slot const *slot{};
    jank::runtime::object_ref *value{};
    int size{};
    char bytes[4]{};
  };

  /* What jank's thread hands the jank code it runs (one job at a time): a /cmd's or /b_gen's
   * arguments (message-args reads them), the buffer a /b_gen fills (fill-buffer!). */
  inline sc_msg_iter *nrt_args_now{};
  inline SndBuf *bufgen_buf_now{};

  inline sc_msg_iter *nrt_args() { return nrt_args_now; }

  inline SndBuf *bufgen_buf() { return bufgen_buf_now; }

  struct stage_job
  {
    invocation *inv{};
    bool ok{};
  };

  /* Stage 2, on the server's non-real-time thread: :nrt on jank's thread, with the arguments as
   * jank data. */
  inline bool command_nrt(World *, void *data)
  {
    stage_job j{ static_cast<invocation *>(data), false };
    on_jank_thread(
      [](void *p) {
        auto &j{ *static_cast<stage_job *>(p) };
        sc_msg_iter it{ j.inv->size, j.inv->bytes };
        nrt_args_now = &it;
        try
        {
          auto const args{ message_args_var->call() };
          auto const v{ j.inv->entry->nrt->call(args) };
          auto *const cell{ static_cast<jank::runtime::object_ref *>(
            GC_MALLOC_UNCOLLECTABLE(sizeof(jank::runtime::object_ref))) };
          new(cell) jank::runtime::object_ref{ v };
          j.inv->value = cell;
          j.ok = true;
        }
        catch(...)
        {
          failures.fetch_add(1);
        }
        nrt_args_now = nullptr;
      },
      &j);
    return j.ok;
  }

  /* Stage 3, on the audio thread: :rt with the value. Always on to stage 4, which lets the
   * value go. */
  inline bool command_rt(World *, void *data)
  {
    auto *const inv{ static_cast<invocation *>(data) };
    if(inv->entry->has_rt && inv->value)
    {
      try
      {
        inv->entry->rt->call(*inv->value);
      }
      catch(...)
      {
        failures.fetch_add(1);
      }
    }
    return true;
  }

  /* Stage 4, on the non-real-time thread: :done on jank's thread, then the value let go. The
   * server then replies [/done name] to whoever sent the /cmd. */
  inline bool command_done(World *, void *data)
  {
    stage_job j{ static_cast<invocation *>(data), true };
    on_jank_thread(
      [](void *p) {
        auto &j{ *static_cast<stage_job *>(p) };
        if(j.inv->entry->has_done && j.inv->value)
        {
          try
          {
            j.inv->entry->done->call(*j.inv->value);
          }
          catch(...)
          {
            failures.fetch_add(1);
          }
        }
        if(j.inv->value)
        {
          j.inv->value->~object_ref();
          GC_FREE(j.inv->value);
          j.inv->value = nullptr;
        }
      },
      &j);
    return true;
  }

  /* After the last stage, on the audio thread: the invocation's memory given back. */
  inline void command_cleanup(World *world, void *data) { (*ft->fRTFree)(world, data); }

  /* A /cmd for one of the names defined here, on the audio thread: its arguments copied with
   * their types (an sc_msg_iter reads them again on jank's thread) and its stages started. */
  inline void command_dispatch(World *world, void *user, sc_msg_iter *args, void *reply)
  {
    auto const *const slot{ static_cast<command_slot const *>(user) };
    auto const *const entry{ slot->current.load() };
    if(!entry)
    {
      return;
    }
    char const *const tags{ args->tags ? args->tags + args->count : nullptr };
    size_t const tag_length{ tags ? std::strlen(tags) : 0 };
    size_t const tag_bytes{ tags ? ((tag_length + 2 + 3) & ~static_cast<size_t>(3)) : 0 };
    size_t const data_bytes{ args->remain() };
    size_t const size{ tag_bytes + data_bytes };
    void *const space{ (*ft->fRTAlloc)(world, sizeof(invocation) + size) };
    if(!space)
    {
      return;
    }
    auto *const inv{ new(space) invocation{} };
    inv->entry = entry;
    inv->slot = slot;
    inv->size = static_cast<int>(size);
    std::memset(inv->bytes, 0, size + 4);
    if(tags)
    {
      inv->bytes[0] = ',';
      std::memcpy(inv->bytes + 1, tags, tag_length);
    }
    std::memcpy(inv->bytes + tag_bytes, args->rdpos, data_bytes);
    (*ft->fDoAsynchronousCommand)(world,
                                  reply,
                                  slot->name.c_str(),
                                  inv,
                                  &command_nrt,
                                  &command_rt,
                                  &command_done,
                                  &command_cleanup,
                                  0,
                                  nullptr);
  }

  /* The /cmd `name` defined, or defined again, as `entry`: registered with the server the first
   * time. An empty string when it worked, else why not. */
  inline jank::runtime::object_ref define_command(World *world, char const *name, command_entry const *entry)
  {
    if(!world)
    {
      return to_jank("the server isn't running: (b/start!)");
    }
    ft = world->ft;
    if(!find_helpers())
    {
      return to_jank("bomsom.ugen's message-args or fill-buffer! isn't there");
    }
    start_worker();
    static std::map<std::string, std::unique_ptr<command_slot>> slots;
    auto &slot{ slots[name] };
    if(!slot)
    {
      slot = std::make_unique<command_slot>();
      slot->name = name;
      slot->current.store(entry);
      if(!(*ft->fDefinePlugInCmd)(name, &command_dispatch, slot.get()))
      {
        slots.erase(name);
        return to_jank(std::string{ "the server didn't take the command " } + name);
      }
      return to_jank("");
    }
    slot->current.store(entry);
    return to_jank("");
  }

  /* A /b_gen's definition: the var holding its jank function. */
  struct bufgen_entry
  {
    jank::runtime::var_ref gen{ _jank_null{} };
  };

  struct bufgen_job
  {
    bufgen_entry const *entry{};
    SndBuf *buf{};
    sc_msg_iter *args{};
  };

  /* A /b_gen of a name defined here, on the non-real-time thread: on jank's thread,
   * fill-buffer! with its function, which gets the buffer and the arguments as jank data. */
  inline void run_bufgen(bufgen_entry const *entry, World *, SndBuf *buf, sc_msg_iter *args)
  {
    if(!entry)
    {
      return;
    }
    bufgen_job j{ entry, buf, args };
    on_jank_thread(
      [](void *p) {
        auto &j{ *static_cast<bufgen_job *>(p) };
        bufgen_buf_now = j.buf;
        nrt_args_now = j.args;
        try
        {
          fill_buffer_var->call(j.entry->gen);
        }
        catch(...)
        {
          failures.fetch_add(1);
        }
        nrt_args_now = nullptr;
        bufgen_buf_now = nullptr;
      },
      &j);
  }

  /* The /b_gen `name` defined, or defined again, as `entry` (the one `current` points at, which
   * `dispatch`, the name's, runs): registered with the server the first time. */
  inline jank::runtime::object_ref define_bufgen(World *world,
                                                 char const *name,
                                                 std::atomic<bufgen_entry const *> &current,
                                                 bufgen_entry const *entry,
                                                 BufGenFunc dispatch)
  {
    if(!world)
    {
      return to_jank("the server isn't running: (b/start!)");
    }
    ft = world->ft;
    if(!find_helpers())
    {
      return to_jank("bomsom.ugen's message-args or fill-buffer! isn't there");
    }
    start_worker();
    static std::set<std::string> defined;
    current.store(entry);
    if(!defined.count(name))
    {
      if(!(*ft->fDefineBufGen)(name, dispatch))
      {
        return to_jank(std::string{ "the server has a buffer generator named " } + name + " already");
      }
      defined.insert(name);
    }
    return to_jank("");
  }

  /* The buffer a /b_gen fills given `frames` frames of `channels` channels (fBufAlloc, only
   * there): its data zeroed. 0 when it worked. */
  inline int64_t buf_alloc(SndBuf *buf, int64_t channels, int64_t frames, double rate)
  {
    return (*ft->fBufAlloc)(buf, static_cast<int>(channels), static_cast<int>(frames), rate);
  }
}
