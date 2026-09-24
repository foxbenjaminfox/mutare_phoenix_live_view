defmodule Mutare.Phoenix.LiveView.Hook do
  @moduledoc """
  `:lv_hook` — removes a `Phoenix.LiveView` lifecycle-hook management call, collapsing it to
  the socket it would have returned:

      attach_hook(socket, :log, :handle_event, &log/3)  ->  socket
      detach_hook(socket, :log, :handle_event)          ->  socket
      socket |> attach_hook(:log, :handle_event, &log/3)  ->  socket

  Both directions of the hook lifecycle are one family with two variant labels: `attach`
  ("no test depends on this hook running" — the hook never fires) and `detach` ("no test
  depends on this hook *stopping*" — the hook keeps running). Suppress one kind with
  `# mutare:ignore[lv_hook:attach]` / `[lv_hook:detach]`, or the whole family with
  `# mutare:ignore[lv_hook]`.

  This family mutates attachment and detachment calls. Mutare's built-in `:convention`
  family swaps the `:cont`/`:halt` return tags *inside* a hook function (and in `on_mount/4`)
  wherever those atoms appear. Enabling both families tests these behaviours independently.

  Only calls to `attach_hook/4` and `detach_hook/3` are mutated, so a name-matched call
  of any other arity (reachable only by an explicit qualifier) is left alone, keeping every
  metamutant compiling. A piped stage collapses to the socket piped into it, with everything
  upstream kept.

  The hook *name* and *stage* arguments are structural identifiers, not computed values —
  perturbing `:handle_event` raises inside `attach_hook` (an uninformative crash-kill), and a
  renamed hook still runs (a near-unkillable equivalent). This family therefore routes both
  positions `:raw` (`Mutare.CallRouting`), so no core family — `AtomLiteral`, `StringLiteral`,
  `ConventionAtom`, … — mutates them or anything inside them.

  Matches direct (`Phoenix.LiveView.attach_hook(...)`), aliased, and bare-imported
  (`use`-injected) calls.
  """
  @behaviour Mutare.Mutator
  @behaviour Mutare.CallRouting

  alias Mutare.Calls
  alias Mutare.Mutator.Mutation

  @impl Mutare.Mutator
  @spec name() :: :lv_hook
  def name, do: :lv_hook

  # A pipe stage is offered as the direct call it is sugar for (the socket at argument 0), so
  # nothing here depends on how the call was written.
  @impl Mutare.Mutator
  @spec mutate(Macro.t()) :: :skip | [Mutation.t()]
  def mutate(node) do
    case Calls.resolved_call_to(node, Phoenix.LiveView, [:attach_hook, :detach_hook]) do
      {:ok, fun, args, _rebuild} -> removed_call(fun, args)
      :error -> :skip
    end
  end

  # Variant vocabulary for `# mutare:ignore[lv_hook:<label>]`: which end of the hook lifecycle
  # was removed. Tagged at production in `removed_call/3`.
  @impl Mutare.Mutator
  @spec variants() :: [String.t()]
  def variants, do: ~w(attach detach)

  # The hook name (index 1) and stage (index 2) are structural identifiers — a label
  # the code detaches by and a stage atom `attach_hook` validates — not values the program
  # computes with. Route them `:raw` so no core family (`AtomLiteral` on `:handle_event`,
  # `StringLiteral` on a string name) ever mints the crash-kill / near-equivalent mutants there.
  # The socket (index 0) and the hook function (index 3) stay ordinary expressions; the routed
  # call is still offered whole to `mutate/1`, which is how this family removes it.
  @impl Mutare.CallRouting
  @spec call_routes() :: [Mutare.CallRouting.route()]
  def call_routes do
    [
      {Phoenix.LiveView, :attach_hook, 4, [:expression, :raw, :raw, :expression]},
      {Phoenix.LiveView, :detach_hook, 3, [:expression, :raw, :raw]}
    ]
  end

  # `attach_hook/4` (`(socket, name, stage, fun)`) and `detach_hook/3` (`(socket, name, stage)`)
  # are the only real arities. Pinning them keeps a wrong-arity qualified call (the only way a
  # non-matching arity reaches here) from being mutated, and keeps every metamutant compiling.
  # No catch-all heads: `mutate/1` filters to exactly these two names. The arity guard
  # guarantees the socket argument the removal collapses to.
  @spec removed_call(atom(), [Macro.t()]) :: :skip | [Mutation.t()]
  defp removed_call(fun, [socket | _rest] = args) do
    if valid_arity?(fun, length(args)),
      do: [Mutation.tagged(socket, label(fun))],
      else: :skip
  end

  defp removed_call(_fun, []), do: :skip

  @spec valid_arity?(atom(), non_neg_integer()) :: boolean()
  defp valid_arity?(:attach_hook, arity), do: arity == 4
  defp valid_arity?(:detach_hook, arity), do: arity == 3

  @spec label(atom()) :: String.t()
  defp label(:attach_hook), do: "attach"
  defp label(:detach_hook), do: "detach"
end
