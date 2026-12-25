# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

`mutare_phoenix_live_view` is a **plugin for the [Mutare](https://hex.pm/packages/mutare) mutation-testing engine**. It is not an application — it ships six `Mutare.Mutator` families that mutate the Phoenix LiveView surface (socket navigation, callback reply tuples, stream ops, pushed client events, child-component updates, lifecycle-hook attachment), plus one `:extensions` entry (the front module) that keeps Mutare out of LiveView's compile-time DSL. A mutant that *survives* the host project's test suite marks a missing assertion.

Read `README.md` first — it documents each family, the mutation it makes, and the test gap a survivor exposes. The thesis: a LiveView callback's whole observable contract is *which* socket-transforming call ran and *what* tuple it returned, so this package turns each under-asserted transformation into a located survivor.

## Commands

```sh
mix deps.get                       # fetch deps
mix compile
mix test                           # full suite (all async)
mix test test/mutare/phoenix/live_view/navigation_test.exs        # one file
mix test test/mutare/phoenix/live_view/navigation_test.exs:21     # one test by line
mix check                          # alias: `format --check-formatted` then `credo` then `dialyzer`
mix format                         # apply formatting
mix dialyzer                       # type analysis (first run builds the PLT in priv/plts/)
mix docs                           # ExDoc (dev only)
```

Run the real-LiveView suite (a separate Mix project with its own lockfile, pinned to exact `phoenix` / `phoenix_live_view` versions; CI runs it as its own job):

```sh
cd integration && mix deps.get && mix test
```

Run the demo target (dogfoods the package against a project with deliberate test gaps):

```sh
mix compile                        # MUST compile the root first — the demo's .mutare.exs
mix mutare examples/demo           # appends the compiled package ebins to its code path
```

## Dependencies & layout

- `{:mutare, "~> 0.6.0"}` (the engine) and `{:mutare_phoenix, "~> 0.4.0"}` (the base package, which pulls `mutare_plug` — the `Plug.Conn` families) come from Hex; `mix.exs` is the authority on the current requirements. All three repos are also checked out as siblings of this one; the Mutare engine source (e.g. `Mutare.Test`, `Mutare.Mutator`, `Mutare.Calls`) lives in `../mutare/lib` — but that checkout can be ahead of the locked release, so read `deps/mutare/lib` when you need the contract this package compiles against. To develop against unreleased core or base-package changes, switch the dep to `path: "../mutare"` / `path: "../mutare_phoenix"` locally and switch it back before committing.
- This package **builds on** `mutare_phoenix` the way `phoenix_live_view` builds on `phoenix`: depending on it puts the controller-level (`Mutare.Phoenix.all/0`) and, through `mutare_plug`, the conn-level (`Mutare.Plug.all/0`) families on the code path, but `Mutare.Phoenix.LiveView.all/0` returns **only the six LiveView families** — compose the other two presets explicitly for the full surface, and list both `Mutare.Phoenix` and `Mutare.Phoenix.LiveView` under `:extensions`.
- `lib/mutare/phoenix/live_view.ex` is the public entry: `all/0` (the preset) and the `:extensions` half (`call_routes/0`, `expand_use/3`). Each family is one module under `lib/mutare/phoenix/live_view/`.
- The package matches module **names** (`[:Phoenix, :LiveView]`), so it depends on neither `phoenix` nor `phoenix_live_view`; resolution happens in the consumer's project.
- `integration/` is a separate Mix project that depends on this one by path and on the real `phoenix_live_view`. It exists for what the root suite's stand-ins cannot show (see "Tests").

## The mutator contract

Each family is `@behaviour Mutare.Mutator`. Key callbacks and how they're used here:

- `name/0` — the family's recorded atom (`:lv_nav`, `:lv_reply`, `:lv_stream`, `:lv_event`, `:lv_send_update`, `:lv_hook`).
- `mutate/1` — where every call family does its work. **A pipe stage is offered as the direct call it is sugar for**: `s |> push_navigate(to: p)` arrives as `push_navigate(s, to: p)`, so the argument list a family reads is the real arity and the socket is always argument 0. There is no pipe mode and no `mutate/2` here.
- `Mutare.Mutator.Structural`'s `return_replacements/2` — `Reply` works through this instead of call resolution (its `mutate/1` returns `:skip`). It is gated on the enclosing module's `context.behaviours` (must implement `Phoenix.LiveView` or `Phoenix.LiveComponent`). The context carries no function name, so the match is by tuple shape, in any function of a gated module.
- `variants/0` + `Mutare.Mutator.Mutation.tagged/2` — the families that produce more than one *kind* tag each mutation at production (`Stream`: `swap`/`at`/`limit`; `SendUpdate`: `remove`/`immediate`; `Hook`: `attach`/`detach`), so a qualified `# mutare:ignore[lv_stream:at]` suppresses one kind. Labels are public API; the family's moduledoc documents its vocabulary.
- Two families pin argument positions against core's value families, by two different mechanisms. `SendUpdate` implements `argument_marks/1`, marking `send_update_after`'s delay with the shared `:timeout` label (core `IntegerLiteral`/`AtomLiteral` react — the `immediate` kind owns the timing question wholesale). `Hook` also implements `Mutare.CallRouting`, routing the hook name and stage `:raw` in `call_routes/0` so no core family mutates them; a mutator that implements `Mutare.CallRouting` has its routes registered by being listed under `:mutators`.

Engine helpers the families call:
- `Mutare.Calls.resolved_call_to(node, Phoenix.LiveView)` (optionally with a function name or list of names) → `{:ok, fun, args, rebuild} | :error`, resolving direct / aliased / bare-imported (`use`-injected) calls. `rebuild.(fun, args)` reconstructs the call in its written form; core may *qualify* a renamed bare call (`Elixir.Phoenix.LiveView.push_patch(...)`) when more than one whole import is in scope, which is the case in any module the extension's `use` expansion applies to.
- `Mutare.AST.literal/1`, `Mutare.AST.literal_value/1`, `Mutare.AST.key_atom/1` — Sourceror node builders and readers.

**To add a family:** implement the `Mutare.Mutator` behaviour in a new module under `lib/mutare/phoenix/live_view/`; add it to the literal list in `all/0` (`lib/mutare/phoenix/live_view.ex` — there is no `@families` attribute) **and** update that function's doctest, which asserts the exact list; add it to `groups_for_modules` in `mix.exs`; if it mutates a call this package doesn't already touch, export that function/arity from `test/support/live_view_stubs.ex` (import resolution reflects on real arities); and add a mirroring test file under `test/mutare/phoenix/live_view/`.

## The `:extensions` entry

`Mutare.Phoenix.LiveView` itself is the extension (`@behaviour Mutare.CallRouting` + `Mutare.UseExpansion`). It is deliberately *not* attached to a family: leaving `:lv_nav` (or any family) out of `:mutators` must not change how the DSL is treated.

- `call_routes/0` routes the LiveView compile-time DSL `:skip` — `live`/`live_session` (`Phoenix.LiveView.Router`), `on_mount`, and `Phoenix.Component`'s `attr`/`slot`/`embed_templates`/`sigil_H`. Those declarations run once as mutant 0 under Mutare's compile-once model, so a mutation inside one could never activate. Core never descends a module-body call that has no `do` block, so the routes earn their keep on the block forms (`slot … do`, `live_session … do`) and on `~H`. LiveView *callback* bodies are ordinary runtime code and are still mutated.
- `expand_use/3` states what `use Phoenix.LiveView` / `use Phoenix.LiveComponent` / `use Phoenix.Component` inject: `import Phoenix.LiveView`, `import Phoenix.Component`, and the `@behaviour`. Core cannot recover the `Phoenix.Component` import itself (the real macros nest `use Phoenix.Component` with a computed argument, and `Phoenix.Component.__using__/1` returns a list of quoted forms), and without it a bare `slot` never resolves to the routed module. An `expand_use/3` result *replaces* core's own expansion of that `use`, so it must state everything the package relies on, the behaviour included.
- The `sigil_H` route and `expand_use/3` go together: once a bare `~H` resolves, a mutant that replaces it (a `:return_value` on `render/1`) carries an import witness `sigil_H(arg1, arg2)` that Phoenix rejects at compile time, sinking the metamutant. `Mutare.Phoenix` declares the identical route; identical static declarations coalesce, differing ones raise.

## Design invariants (respect these when editing or adding a family)

- **Mutants must be valid alternatives, not crashes.** The whole point (see README "Why not the built-in atom mutators?") is that a swap produces a value a LiveView could legitimately return, so a survivor means a real missing assertion rather than an uninformative crash-kill. Removal families collapse a call to its *faithful happy-path return*: `:lv_event` and `:lv_hook` → the socket (argument 0, piped or not); `:lv_send_update` → `:ok` for `send_update`, a fresh `:erlang.make_ref()` for `send_update_after`.
- **Arity guards keep every metamutant compiling.** All mutants for a source are embedded in one shared build; one uncompilable mutant sinks it. So a swap fires only at the arity both functions share (`push_navigate`/`push_patch` → arity 2; `stream_insert`/`stream_delete` → arity 3, leaving `stream_insert/4` alone). `assert_metamutant_compiles/2` is the test that pins this.
- The `:erlang`-qualified stand-in (`:erlang.make_ref()`) is written that way deliberately — alias resolution never rewrites it, so it always names the real function.
- **Clean-meta rule.** To change a value *in place*, keep the original node's Sourceror metadata so it re-renders inline; build genuinely new nodes (e.g. a swapped keyword key or reply tag) with *fresh* meta, never carrying a stale token. Carrying stale line metadata makes Sourceror expand the call across lines.
- **Dedup with built-ins takes three forms — know which applies before adding a mutation.** (1) *Behaviour gate*: `:lv_reply`'s reshape can look like the built-in GenServer reply mutator, but the two never double-fire because `:lv_reply` is gated on the enclosing module's `Phoenix.LiveView` / `Phoenix.LiveComponent` behaviours (the GenServer one gates on its own); the `reply_test.exs` "not duplicated by the built-in" block pins this — preserve the gate if you touch `Reply`. (2) *Overlap covering*: `:lv_stream`'s `at: 0 ↔ at: -1` swap substitutes exactly the value node, so core's `Mutare.Transform.Overlap` recognises the rewrite as covering and prunes `IntegerLiteral`'s redundant leaves there — build any similar option-value swap as the original call with exactly ONE node replaced (fresh literal via `Mutare.AST.literal/1`, everything else reused verbatim), and pin the pruning with a test. (3) *Ownership abstention*: a mutation core already owns is not re-emitted at all — no `reset:`/`update_only:` drop in `:lv_stream`, because dropping a boolean-defaulting-false entry is core `BooleanLiteral`'s `true → false` flip in disguise.
- Sites are silenced in consumer code with `# mutare:ignore[<family>]` (e.g. `# mutare:ignore[lv_nav]`).

## Tests

- `import Mutare.Test` gives the harness. Use the right path for the assertion:
  - `node_mutations(snippet, Mutator)` — pure-AST node path; only *qualified* calls resolve, no transform pre-pass. Tightest unit of `mutate/1`. Write a pipe stage as the direct call it stands for.
  - `diffs_for(source, [Mutators], :family_name, opts \\ [])` — drives the **real** `Mutare.transform_string/2` (alias/import/`use` resolution + overlap suppression), isolating one family's `{original, mutated}` pairs. This is the main assertion style. `diffs/3` returns every family's. `opts` reaches the transform, so `extensions: [Mutare.Phoenix.LiveView]` exercises the extension.
  - `assert_metamutant_compiles(source, [Mutators], opts \\ [])` — the compile safety net; `source` must be a complete `defmodule`.
  - `compile_metamutant/3` + `site_by/3` + `with_active_mutant/2` — compile, pick one mutant, and run code under it (the integration suite's kill tests).
- `test/support/live_view_stubs.ex` defines minimal stand-in `Phoenix.LiveView` / `Phoenix.LiveComponent` / `Phoenix.Component` / `Phoenix.LiveView.Router` modules, loaded **only in `:test`** via `elixirc_paths(:test)`. They exist so the suite can (a) resolve bare-imported calls — `Mutare.Transform.Imports` reflects on real exported arities, so the stubs must export `push_navigate/2`, `stream_insert/3` **and** `/4`, the DSL macros, etc.; and (b) surface a `use`-injected `@behaviour` for the `:lv_reply` gate. If you add a mutated function/arity, add it to these stubs. The stubs' `__using__` macros copy the *shape* of the real ones (nested `use Phoenix.Component` with a computed argument; a list-returning `Phoenix.Component.__using__/1`), because that shape is what hides the `Phoenix.Component` import from core — keep it if you touch them.
- One test file per family, plus `live_view_test.exs` for `all/0` and the `:extensions` entry.
- **The stubs can only agree with what they were written to say.** Anything that depends on what the real `phoenix_live_view` exports or injects — a `use` expansion, a macro's accepted arguments, a kill through `Phoenix.LiveViewTest` — belongs in `integration/test/`, with a control that shows the behaviour is load-bearing (a route registered but never reached passes every registry assertion).

## Scope boundaries

- The auth-hook `:cont`/`:halt` decision (in `on_mount/4` and *inside* hook functions) is **not** here — Mutare's built-in `:convention` family covers it. `:lv_hook` owns a different axis: removing the `attach_hook/4`/`detach_hook/3` call itself.
- The socket-level `Phoenix.LiveView.redirect/2` `to:`/`external:` kind is **not** mutated by this package — it has no LiveView-specific contract beyond the open-redirect property the conn-level base families already model.
