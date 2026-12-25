defmodule Mutare.Phoenix.LiveView.Navigation do
  @moduledoc """
  `:lv_nav` — swaps a LiveView's socket-navigation call between its two patch/navigate forms:

      push_navigate(socket, to: p)  <->  push_patch(socket, to: p)

  `push_navigate` dismounts the current LiveView and mounts a new one (state discarded);
  `push_patch` keeps the process and only re-invokes `handle_params/3`. `Phoenix.LiveViewTest`
  separates them (`assert_patch` vs `assert_redirect`), so a test that asserts *how* navigation
  happened kills the mutant.

  One caveat on the `push_navigate → push_patch` direction: `push_patch` is only valid to the
  *same* LiveView, so patching to a route backed by a *different* LiveView raises at runtime —
  an uninformative kill (any test exercising the line fails). The swap tests navigation
  behaviour in the common same-LiveView case, and the `push_patch → push_navigate` direction
  is always valid.

  Matches direct (`Phoenix.LiveView.push_navigate(...)`), aliased, and bare-imported
  (`use`-injected) calls. Silence a site with `# mutare:ignore[lv_nav]`.
  """
  @behaviour Mutare.Mutator

  alias Mutare.Calls

  # The `rebuild` closure `Calls.resolved_call_to/3` hands back: re-emits the call in its
  # written form with a new function name and argument list.
  @typep rebuild :: (atom(), [Macro.t()] -> Macro.t())

  @impl Mutare.Mutator
  @spec name() :: :lv_nav
  def name, do: :lv_nav

  # A pipe stage is offered as the direct call it is sugar for (`s |> push_navigate(to: p)`
  # arrives as `push_navigate(s, to: p)`), so the arity guard reads the argument list as is.
  @impl Mutare.Mutator
  @spec mutate(Macro.t()) :: :skip | [Macro.t()]
  def mutate(node) do
    case Calls.resolved_call_to(node, Phoenix.LiveView) do
      {:ok, fun, args, rebuild} -> nav_swaps(fun, args, rebuild)
      :error -> :skip
    end
  end

  # The sibling navigation for each recognised call, args reused verbatim:
  #
  #   * `push_navigate` — to `push_patch` (the remount↔patch seam, the headline);
  #   * `push_patch` — back to `push_navigate`.
  #
  # `redirect` is *not* a source for `:lv_nav`: its `to:`/`external:` kind is a different
  # axis from the remount↔patch navigation seam, and this package leaves it unmutated.
  @spec nav_swaps(atom(), [Macro.t()], rebuild()) :: :skip | [Macro.t()]
  defp nav_swaps(:push_navigate, args, rebuild),
    do: swap_when_arity_2(args, fn -> rebuild.(:push_patch, args) end)

  defp nav_swaps(:push_patch, args, rebuild),
    do: swap_when_arity_2(args, fn -> rebuild.(:push_navigate, args) end)

  defp nav_swaps(_fun, _args, _rebuild), do: :skip

  # `push_navigate/2` and `push_patch/2` share exactly one arity (2). Guarding on it both
  # documents that assumption and keeps every metamutant compiling should either function ever
  # gain an arity the other lacks (the asymmetry `:lv_stream`'s arity gate already guards).
  @spec swap_when_arity_2([Macro.t()], (-> Macro.t())) :: :skip | [Macro.t()]
  defp swap_when_arity_2(args, build) do
    if length(args) == 2, do: [build.()], else: :skip
  end
end
