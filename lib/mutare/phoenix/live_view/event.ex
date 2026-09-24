defmodule Mutare.Phoenix.LiveView.Event do
  @moduledoc """
  `:lv_event` — removes `Phoenix.LiveView.push_event/3,4`, which sends a
  server-initiated event to the client's `handleEvent` JS hook
  (`push_event(socket, "highlight", %{id: 1})`, optionally with trailing options such as
  `dispatch: :before`):

      push_event(socket, event, payload)         ->  socket
      push_event(socket, event, payload, opts)   ->  socket
      socket |> push_event(event, payload)       ->  socket

  A piped stage is removed with everything upstream of it kept: the report diffs
  `socket |> push_event(...)` against `socket`.

  A survivor means no test asserts the event reaches the client.
  `Phoenix.LiveViewTest.assert_push_event/3` is the assertion that kills it.
  """
  @behaviour Mutare.Mutator

  alias Mutare.Calls

  @impl Mutare.Mutator
  @spec name() :: :lv_event
  def name, do: :lv_event

  # A pipe stage is offered as the direct call it is sugar for (the socket at argument 0), so
  # nothing here depends on how the call was written.
  @impl Mutare.Mutator
  @spec mutate(Macro.t()) :: :skip | [Macro.t()]
  def mutate(node) do
    case Calls.resolved_call_to(node, Phoenix.LiveView, :push_event) do
      {:ok, _fun, args, _rebuild} -> removed_call(args)
      :error -> :skip
    end
  end

  # `push_event/3,4` are the real arities (the `/4` adds trailing options such as
  # `dispatch: :before`), so removal fires only for those. The guard pins that down — a
  # name-matched call of any other arity (only possible by qualifier, since the bare-import
  # path resolves against a real arity) is left alone — so removal always has a first
  # argument to collapse to and never strands a zero-arg call.
  @spec removed_call([Macro.t()]) :: :skip | [Macro.t()]
  defp removed_call([socket | _rest] = args) when length(args) in [3, 4], do: [socket]
  defp removed_call(_args), do: :skip
end
