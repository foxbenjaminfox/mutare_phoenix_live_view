# A minimal stand-in for the slice of `Phoenix.LiveView` the tests touch, loaded only in the
# test environment. `mutare_phoenix_live_view` depends on neither `phoenix_live_view` nor
# `phoenix` (it matches on module *names*), so this tiny module lets the test suite:
#
#   * resolve a **bare imported** call (`import Phoenix.LiveView; push_navigate(s, to: p)`) —
#     the form `use Phoenix.LiveView` produces — which `Mutare.Transform.Imports` resolves by
#     reflecting on the imported module's exported arities, so the functions must exist with
#     the right arity (`push_navigate/2`, `stream_insert/3` *and* `/4`, `stream_delete/3`, …);
#   * surface a `use`-injected `@behaviour Phoenix.LiveView` (for the `:lv_reply` gate) — the
#     `__using__` injects it the way the real `Phoenix.LiveView` does, so `Mutare.Transform.Uses`
#     can harvest it in-process;
#   * compile a generated metamutant without "undefined function" warnings.
#
# The callbacks are `@optional_callbacks` so a module that `use`s this (or declares the
# behaviour directly) needs implement none of them — the suite only cares about the stamped
# behaviour set, not a live LiveView.
defmodule Phoenix.LiveView do
  @moduledoc false

  @callback mount(params :: map(), session :: map(), socket :: term()) :: term()
  @callback handle_event(event :: binary(), params :: map(), socket :: term()) :: term()
  @callback handle_call(msg :: term(), from :: term(), socket :: term()) :: term()
  @callback handle_params(params :: map(), uri :: binary(), socket :: term()) :: term()

  @optional_callbacks mount: 3, handle_event: 3, handle_call: 3, handle_params: 3

  # The real macro's shape: the `Phoenix.Component` half arrives through a nested `use` whose
  # argument is computed, which Mutare's in-process expansion cannot follow. So a module using
  # this stand-in compiles with both imports, while Mutare on its own sees `Phoenix.LiveView`'s
  # alone — exactly a consumer's position without the `:extensions` entry.
  defmacro __using__(opts) do
    quote bind_quoted: [opts: opts] do
      import Phoenix.LiveView
      @behaviour Phoenix.LiveView

      use Phoenix.Component, Keyword.take(opts, [:global_prefixes])
    end
  end

  # Socket-navigation surface (`:lv_nav`). All `(socket, opts)` — arity 2.
  def push_navigate(socket, _opts), do: socket
  def push_patch(socket, _opts), do: socket
  def redirect(socket, _opts), do: socket

  # Client-event surface (`:lv_event`). The real API is `push_event(socket, event, payload,
  # opts \\ [])` — arity 3 *and* 4 (the trailing opts carry e.g. `dispatch: :before`).
  def push_event(socket, _event, _payload), do: socket
  def push_event(socket, _event, _payload, _opts), do: socket

  # Stream surface (`:lv_stream`). `stream` and `stream_insert` have the optional `opts` arg
  # (arity 3 *and* 4); `stream_delete` is arity 3 only — the asymmetry `:lv_stream`'s arity
  # gate guards.
  def stream(socket, _name, _items), do: socket
  def stream(socket, _name, _items, _opts), do: socket
  def stream_insert(socket, _name, _item), do: socket
  def stream_insert(socket, _name, _item, _opts), do: socket
  def stream_delete(socket, _name, _item), do: socket

  # Component-update surface (`:lv_send_update`). `send_update/2,3` (`(module, assigns)` /
  # `(pid, module, assigns)`) and `send_update_after/3,4` (the same two plus the delay) — every
  # arity exported so a bare-imported call resolves against the real one. Both return `:ok`
  # (`send_update_after` really returns a reference, but the suite only needs the arities).
  def send_update(_module, _assigns), do: :ok
  def send_update(_pid, _module, _assigns), do: :ok
  def send_update_after(_module, _assigns, _time), do: :ok
  def send_update_after(_pid, _module, _assigns, _time), do: :ok

  # The `on_mount` declaration, routed `:skip` by the `:extensions` entry.
  defmacro on_mount(_mod_or_mod_arg), do: nil

  # Lifecycle-hook surface (`:lv_hook`). `attach_hook/4` and `detach_hook/3` — the real (only)
  # arities, both socket-in socket-out.
  def attach_hook(socket, _name, _stage, _fun), do: socket
  def detach_hook(socket, _name, _stage), do: socket
end

# A matching stand-in for `Phoenix.LiveComponent`, the second behaviour `:lv_reply` gates on.
# A component's `handle_event/3` returns the same `{:reply, payload, socket}` shape a LiveView's
# does, so the reply-drop reshape applies to components too. `use`-injects the behaviour the way
# the real macro does, and imports `Phoenix.LiveView` (components share its socket helpers) so a
# bare-imported `push_event` / `stream_insert` resolves inside one.
defmodule Phoenix.LiveComponent do
  @moduledoc false

  @callback update(assigns :: map(), socket :: term()) :: term()
  @callback handle_event(event :: binary(), params :: map(), socket :: term()) :: term()

  @optional_callbacks update: 2, handle_event: 3

  defmacro __using__(opts \\ []) do
    quote do
      import Phoenix.LiveView
      @behaviour Phoenix.LiveComponent

      use Phoenix.Component, Keyword.take(unquote(opts), [:global_prefixes])
    end
  end
end

# The compile-time DSL `Mutare.Phoenix.LiveView.call_routes/0` routes `:skip` (the `live`/
# `live_session` route DSL and the `attr`/`slot`/`embed_templates` declarative assigns), at the
# real arities and expanding to nothing. A bare `slot :item do … end` resolves to
# `Phoenix.Component` only through an import the module can see, and import resolution reflects
# on what the module exports — so the macros must exist. (`on_mount`'s target is the
# `Phoenix.LiveView` stand-in above.)
defmodule Phoenix.LiveView.Router do
  @moduledoc false

  defmacro live(_path, _live_view, _action \\ nil, _opts \\ []), do: nil
  defmacro live_session(_name, _opts \\ [], _block), do: nil
end

defmodule Phoenix.Component do
  @moduledoc false

  # Returns a *list* of quoted forms, as the real macro does — a second shape Mutare's
  # in-process expansion recovers no import from.
  defmacro __using__(_opts \\ []) do
    [nil, quote(do: import(Phoenix.Component))]
  end

  defmacro attr(_name, _type, _opts \\ []), do: nil
  defmacro slot(_name, _opts \\ []), do: nil
  defmacro slot(_name, _opts, _block), do: nil
  defmacro embed_templates(_pattern, _opts \\ []), do: nil
end
