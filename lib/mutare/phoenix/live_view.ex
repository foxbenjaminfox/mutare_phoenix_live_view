defmodule Mutare.Phoenix.LiveView do
  @moduledoc """
  [Mutare](https://hex.pm/packages/mutare) mutators for the **Phoenix LiveView** surface:
  socket navigation, callback reply tuples, stream operations, pushed client events,
  child-component updates, and lifecycle-hook attachment.

  This package depends on `mutare_phoenix` (and through it `mutare_plug`), so the
  controller-level and conn-level families are on your code path too; compose the three
  presets for a full-stack app (see "Usage").

  ## Families

    * `Mutare.Phoenix.LiveView.Navigation` — `:lv_nav`: swap `push_navigate` ↔ `push_patch`.
    * `Mutare.Phoenix.LiveView.Reply` — `:lv_reply`: drop a callback's optional trailing tuple
      element (`{:reply, payload, socket}` → `{:noreply, socket}`, `{:ok, socket, opts}` →
      `{:ok, socket}`). Fires in `@behaviour Phoenix.LiveView` / `Phoenix.LiveComponent` modules.
    * `Mutare.Phoenix.LiveView.Stream` — `:lv_stream`: swap `stream_insert` ↔ `stream_delete`,
      swap `stream_insert/4`'s `at: 0` ↔ `at: -1`, drop a `limit:` option.
    * `Mutare.Phoenix.LiveView.Event` — `:lv_event`: remove `push_event/3,4`.
    * `Mutare.Phoenix.LiveView.SendUpdate` — `:lv_send_update`: remove `send_update/2,3` /
      `send_update_after/3,4` (component updates, analogous to `:lv_event`'s dropped client
      events), or drop `send_update_after`'s delay (an immediate `send_update`).
    * `Mutare.Phoenix.LiveView.Hook` — `:lv_hook`: remove `attach_hook/4` / `detach_hook/3`.

  Auth-hook `:cont`/`:halt` decisions (in `on_mount` and inside hook functions) are covered by
  Mutare's built-in `:convention` family (on by default), not by this package — `:lv_hook`
  removes the attachment call itself.

  ## Usage

  Splice `all/0` into `:mutators` in your `.mutare.exs` alongside the `:builtins` group token
  (which keeps Mutare's own families on, including `:convention`), and list this module under
  `:extensions`:

      # .mutare.exs — a LiveView app
      [
        mutators: [:builtins] ++ Mutare.Phoenix.LiveView.all(),
        extensions: [Mutare.Phoenix.LiveView]
      ]

  For a full-stack app, combine all four groups to include the conn-level and controller-level
  families, and list `Mutare.Phoenix` under `:extensions` too, for its `Phoenix.Router` routing:

      # .mutare.exs — a full-stack Phoenix + LiveView app
      [
        mutators:
          [:builtins] ++ Mutare.Plug.all() ++ Mutare.Phoenix.all() ++
            Mutare.Phoenix.LiveView.all(),
        extensions: [Mutare.Phoenix, Mutare.Phoenix.LiveView]
      ]

  `all/0` returns only the six LiveView families — it does not include the base
  `mutare_plug` / `mutare_phoenix` families, so compose `Mutare.Plug.all/0` and
  `Mutare.Phoenix.all/0` explicitly as shown above.

  To drop a family that is too noisy for your suite (e.g. `:lv_stream`, `:lv_event`, or
  `:lv_send_update` in an app that never asserts stream contents, pushed events, or component
  updates), leave it out of the list you splice in, or silence individual sites with
  `# mutare:ignore[lv_stream]` — the families that produce several kinds declare variant
  labels, so a qualified `# mutare:ignore[lv_stream:at]` suppresses just one kind (see each
  family's moduledoc for its labels).

  ## The `:extensions` entry

  This module is also a `Mutare.CallRouting` and `Mutare.UseExpansion` extension, independent
  of which families you enable. Listed under `:extensions`, it does two things.

  It routes the LiveView compile-time DSL `:skip` — the whole call is an inert leaf, so Mutare
  neither descends into its arguments or `do` block nor rewrites the call:

    * `Phoenix.LiveView.Router`'s `live` and `live_session`;
    * `Phoenix.LiveView.on_mount/1`;
    * `Phoenix.Component`'s `attr`, `slot`, and `embed_templates`;
    * `Phoenix.Component.sigil_H/2` (`~H`), whose arguments must stay compile-time literals.

  These declarations run once, when the module compiles, so a mutation inside one could never
  activate under Mutare's compile-once model: every mutant in a `slot :item do attr … end`
  block would be an unkillable survivor. LiveView *callback* bodies are ordinary runtime code
  and are still mutated, as is everything around a `~H` (a `render/1` `:return_value` mutant,
  for example).

  And it states what `use Phoenix.LiveView`, `use Phoenix.LiveComponent`, and
  `use Phoenix.Component` bring into a module — `import Phoenix.LiveView`,
  `import Phoenix.Component`, and the `@behaviour` — whether the `use` is written directly or
  reached through `use MyAppWeb, :live_view`. Mutare cannot read the `Phoenix.Component` import
  off those macros itself, and without it a bare `attr`, `slot`, or `~H` is not recognised as
  `Phoenix.Component`'s, so the routes above would never apply.

  The package matches module *names* (`Phoenix.LiveView`), so it depends on neither
  `phoenix_live_view` nor `phoenix` — resolution happens in your project, where they are
  present.
  """

  @behaviour Mutare.CallRouting
  @behaviour Mutare.UseExpansion

  alias Mutare.Phoenix.LiveView.{Event, Hook, Navigation, Reply, SendUpdate, Stream}

  # The LiveView compile-time DSL, routed `:skip` at any arity (`live/2..4`,
  # `live_session/2..3`, `attr/2..3`, `slot/1..3`, …).
  @dsl_skips [
    # Route declarations (`import Phoenix.LiveView.Router` in the consumer's router).
    {Phoenix.LiveView.Router, :live},
    {Phoenix.LiveView.Router, :live_session},
    # Lifecycle hook declaration at the top of a LiveView module.
    {Phoenix.LiveView, :on_mount},
    # Declarative assigns / template embedding.
    {Phoenix.Component, :attr},
    {Phoenix.Component, :slot},
    {Phoenix.Component, :embed_templates}
  ]

  # What `use Phoenix.LiveView` / `use Phoenix.LiveComponent` import. Only the two modules this
  # package's (and `mutare_phoenix`'s) routes and families key on are stated; the real macros
  # also swap `Kernel.def/2` for `Phoenix.Component.Declarative`'s, which Mutare has no use for.
  @live_view_directives [
    quote(do: import(Phoenix.LiveView)),
    quote(do: import(Phoenix.Component))
  ]

  @doc """
  This package's six LiveView mutator families — `Navigation`, `Reply`, `Stream`, `Event`,
  `SendUpdate`, `Hook`.

  It does **not** include the base `mutare_plug` / `mutare_phoenix` families; compose those
  explicitly with `Mutare.Plug.all/0` and `Mutare.Phoenix.all/0` when you want the full
  Plug + Phoenix + LiveView surface (see the moduledoc's "Usage").

      iex> Mutare.Phoenix.LiveView.all()
      [Mutare.Phoenix.LiveView.Navigation, Mutare.Phoenix.LiveView.Reply,
       Mutare.Phoenix.LiveView.Stream, Mutare.Phoenix.LiveView.Event,
       Mutare.Phoenix.LiveView.SendUpdate, Mutare.Phoenix.LiveView.Hook]
  """
  @spec all() :: [module(), ...]
  def all, do: [Navigation, Reply, Stream, Event, SendUpdate, Hook]

  # Defensive, not a mutation: the DSL above is compile-time code that runs once as mutant 0.
  #
  # `sigil_H/2` is here because `expand_use/3` below is what makes the `Phoenix.Component`
  # import visible: once a bare `~H` resolves, a mutant replacing it (`:return_value` on a
  # `render/1` tail) would carry an import witness `sigil_H(arg1, arg2)`, which Phoenix rejects
  # at compile time — sinking the whole metamutant. `Mutare.Phoenix` declares the identical
  # route (identical static declarations coalesce), so this module is safe listed alone.
  @impl Mutare.CallRouting
  @spec call_routes() :: [Mutare.CallRouting.route()]
  def call_routes do
    for({module, name} <- @dsl_skips, do: {module, name, :any, :skip}) ++
      [{Phoenix.Component, :sigil_H, 2, :skip}]
  end

  # The real `Phoenix.LiveView.__using__/1` and `Phoenix.LiveComponent.__using__/1` nest
  # `use Phoenix.Component, Keyword.take(opts, [:global_prefixes])`, and
  # `Phoenix.Component.__using__/1` returns a *list* of quoted forms; Mutare's in-process
  # expansion recovers the `Phoenix.Component` import from neither. So the injections are
  # stated here, which also covers a `use` reached through `use MyAppWeb, :live_view`.
  @impl Mutare.UseExpansion
  @spec expand_use(module(), [Macro.t()], Mutare.UseExpansion.context()) ::
          Mutare.UseExpansion.expansion()
  def expand_use(Phoenix.LiveView, _args, _context),
    do: Mutare.UseExpansion.expand(@live_view_directives, [Phoenix.LiveView])

  def expand_use(Phoenix.LiveComponent, _args, _context),
    do: Mutare.UseExpansion.expand(@live_view_directives, [Phoenix.LiveComponent])

  def expand_use(Phoenix.Component, _args, _context),
    do: Mutare.UseExpansion.expand([quote(do: import(Phoenix.Component))])

  def expand_use(_used, _args, _context), do: :decline
end
