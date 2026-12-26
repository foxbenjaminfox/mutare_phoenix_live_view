defmodule LiveViewIntegration.Web do
  # The shape `mix phx.new` generates: the `use` of Phoenix's own module sits one macro away
  # from the module that writes `use LiveViewIntegration.Web, :html`.
  def html do
    quote do
      use Phoenix.Component
    end
  end

  def live_view do
    quote do
      use Phoenix.LiveView
    end
  end

  def router do
    quote do
      use Phoenix.Router, helpers: false
      import Phoenix.LiveView.Router
    end
  end

  defmacro __using__(which) when is_atom(which), do: apply(__MODULE__, which, [])
end

defmodule LiveViewIntegration.ExtensionTest do
  @moduledoc """
  `Mutare.Phoenix.LiveView` as an `:extensions` entry, against the real `phoenix_live_view`.

  The root suite's stand-ins cannot show this: whether a bare `attr`/`slot`/`~H` resolves to
  `Phoenix.Component` depends on what the real `__using__` macros inject and on how much of
  that Mutare recovers.
  """
  use ExUnit.Case

  import Mutare.Test

  @mutators [:builtins] ++ Mutare.Phoenix.LiveView.all()

  @uses [
    "use Phoenix.Component",
    "use Phoenix.LiveView",
    "use Phoenix.LiveComponent",
    "use LiveViewIntegration.Web, :html",
    "use LiveViewIntegration.Web, :live_view"
  ]

  # A function component with every declaration form the extension routes: a `slot` with a
  # `do` block, an `attr` inside it, and a top-level `attr`. The only runtime code is the `~H`.
  defp component(use_line) do
    """
    defmodule Card do
      #{use_line}

      slot :item do
        attr :size, :integer, values: [1, 2]
      end

      attr :columns, :integer, default: 3

      def card(assigns), do: ~H"<div data-columns={@columns}>{render_slot(@item)}</div>"
    end
    """
  end

  defp families(source, extensions) do
    source |> diffs(@mutators, extensions: extensions) |> Enum.map(&elem(&1, 0)) |> Enum.uniq()
  end

  describe "declarative assigns are compile-time code, left unmutated" do
    for use_line <- @uses do
      test "under `#{use_line}`" do
        source = component(unquote(use_line))

        # Only the function body is mutated: the `~H` as `card/1`'s return value.
        assert families(source, [Mutare.Phoenix.LiveView]) == [:return_value]
        assert_metamutant_compiles(source, @mutators, extensions: [Mutare.Phoenix.LiveView])
      end
    end

    # The control that makes the tests above mean something. If this one fails, Mutare has
    # learned to recover `import Phoenix.Component` from the real macros on its own, and
    # `Mutare.Phoenix.LiveView.expand_use/3` can be reconsidered.
    test "without the extension the declarations are mutated" do
      families = families(component("use Phoenix.Component"), [])

      assert :integer in families
      assert :atom in families
    end
  end

  describe "router declarations are compile-time code, left unmutated" do
    @router_heads [
      {"use Phoenix.Router and import Phoenix.LiveView.Router",
       "use Phoenix.Router\n  import Phoenix.LiveView.Router"},
      {"use LiveViewIntegration.Web, :router", "use LiveViewIntegration.Web, :router"}
    ]

    # `scope` is `Phoenix.Router`'s, which this extension does not route: Mutare descends
    # into its block, so the `live` and the `live_session` inside it are each reached on
    # their own. Only the `live_session` has a `do` block of its own.
    defp router(head) do
      """
      defmodule Router do
        #{head}

        scope "/", Shop do
          live "/cart", CartLive, :index

          live_session :authed, on_mount: [{Shop.Auth, :ensure}] do
            live "/orders/:id", OrderLive, :show
          end
        end
      end
      """
    end

    defp originals(source, extensions) do
      source |> diffs(@mutators, extensions: extensions) |> Enum.map(&elem(&1, 1))
    end

    for {label, head} <- @router_heads do
      test "under `#{label}`" do
        assert diffs(router(unquote(head)), @mutators, extensions: [Mutare.Phoenix.LiveView]) ==
                 []
      end

      # The control: each of the two routes is what keeps Mutare out of its declaration.
      test "under `#{label}`, without the extension the declarations are mutated" do
        originals = originals(router(unquote(head)), [])

        # `live`'s arguments, inside the `scope` block.
        assert ~S|"/cart"| in originals
        # `live_session`'s arguments, and the `live` inside its block.
        assert ":authed" in originals
        assert ~S|"/orders/:id"| in originals
      end
    end
  end

  describe "a LiveView that renders with ~H" do
    @live_view ~S'''
    defmodule CounterLive do
      use Phoenix.LiveView

      def mount(_params, _session, socket), do: {:ok, assign(socket, :count, 1)}

      def render(assigns), do: ~H"<p>{@count}</p>"

      def handle_event("bump", _params, socket) do
        {:noreply, socket |> update(:count, &(&1 + 1)) |> push_patch(to: "/counter")}
      end
    end
    '''

    for extensions <- [[Mutare.Phoenix.LiveView], [Mutare.Phoenix, Mutare.Phoenix.LiveView]] do
      test "compiles as one metamutant with extensions #{inspect(extensions)}" do
        extensions = unquote(extensions)

        assert_metamutant_compiles(@live_view, @mutators, extensions: extensions)

        # The `~H` itself is opaque, but `render/1`'s return is still mutated around it.
        assert {~S|~H"<p>{@count}</p>"|, "nil"} in diffs_for(
                 @live_view,
                 @mutators,
                 :return_value,
                 extensions: extensions
               )

        assert [{_patch, _navigate}] =
                 diffs_for(@live_view, @mutators, :lv_nav, extensions: extensions)
      end
    end
  end
end
