defmodule LiveViewIntegration.Endpoint do
  use Phoenix.Endpoint, otp_app: :live_view_integration

  socket("/live", Phoenix.LiveView.Socket)
end

defmodule LiveViewIntegration.SendUpdateTest do
  use ExUnit.Case

  import Mutare.Test
  import Phoenix.ConnTest, only: [build_conn: 0]
  import Phoenix.LiveViewTest

  @endpoint LiveViewIntegration.Endpoint

  @source ~S'''
  defmodule CounterComponent do
    use Phoenix.LiveComponent

    def mount(socket), do: {:ok, assign(socket, :count, 0)}

    def render(assigns) do
      ~H"""
      <span id="counter">{@count}</span>
      """
    end
  end

  defmodule CounterLive do
    use Phoenix.LiveView

    def mount(_params, _session, socket), do: {:ok, assign(socket, :refreshed, false)}

    def render(assigns) do
      ~H"""
      <button id="refresh" phx-click="refresh">Refresh</button>
      <p :if={@refreshed} id="status">Refreshed</p>
      <.live_component module={CounterComponent} id="counter" />
      """
    end

    def handle_event("refresh", _params, socket) do
      send_update(CounterComponent, id: "counter", count: 1)
      {:noreply, assign(socket, :refreshed, true)}
    end
  end
  '''

  setup do
    start_supervised!({Phoenix.PubSub, name: LiveViewIntegration.PubSub})
    start_supervised!(@endpoint)
    :ok
  end

  test "asserting the child changed kills the dropped send_update mutant" do
    mutators =
      [:builtins] ++
        Mutare.Plug.all() ++ Mutare.Phoenix.all() ++ Mutare.Phoenix.LiveView.all()

    {[_component, live_view], sites} =
      compile_metamutant(@source, mutators, extensions: [Mutare.Phoenix])

    mutant =
      site_by(sites, "removal of send_update", fn site ->
        site.mutator == :lv_send_update and site.variant == ["remove"]
      end)

    with_active_mutant(Mutare.Selector.baseline(), fn ->
      live_view |> refresh_and_check_parent() |> assert_child_updated()
    end)

    with_active_mutant(mutant.id, fn ->
      view = refresh_and_check_parent(live_view)

      assert_raise ExUnit.AssertionError, ~r/expected the child counter to show 1/, fn ->
        assert_child_updated(view)
      end
    end)
  end

  defp refresh_and_check_parent(live_view) do
    {:ok, view, _html} = live_isolated(build_conn(), live_view)
    assert has_element?(view, "#counter", "0")

    view |> element("#refresh") |> render_click()
    assert has_element?(view, "#status", "Refreshed")

    view
  end

  defp assert_child_updated(view) do
    # The DOM query synchronizes with the LiveView channel after the click.
    assert has_element?(view, "#counter", "1"), "expected the child counter to show 1"
  end
end
