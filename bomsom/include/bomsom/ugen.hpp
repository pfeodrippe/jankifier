#pragma once

// UGens defined from the REPL, run by the server in this process. A name is registered with the
// server once, as a plugin's load() would (through the World's interface table), with a
// constructor that calls the newest definition's: evaluating a definition again changes what new
// synths run, and the synths already running keep the code they started with (it stays in
// memory). Each definition is a struct deriving from SCUnit, SuperCollider's C++ plugin class
// (SC_PlugIn.hpp), compiled by jank's C++ JIT like any cpp/raw.

#include <bomsom/server.hpp>

#include <SC_PlugIn.hpp>

#include <atomic>
#include <cmath>
#include <cstring>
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
