defmodule Mutare.Phoenix.LiveViewTest.RoutesOnly do
  @moduledoc false
  # The front module's routes without its `use` expansion — the control for `expand_use/3`.
  @behaviour Mutare.CallRouting

  @impl Mutare.CallRouting
  defdelegate call_routes, to: Mutare.Phoenix.LiveView
end

defmodule Mutare.Phoenix.LiveViewTest do
  @moduledoc """
  The package's preset (`all/0`, the six LiveView families), its `:extensions` half (the
  compile-time DSL `:skip` routes and the `use` expansion), and a cross-family integration
  check: a realistic LiveView + auth-hook + controller surface mutated by every family — the
  six LiveView families, the three base families it is composed with, and the built-in
  `:convention` that covers the auth `:cont`/`:halt` swap — recording the expected names and
  compiling as one metamutant.
  """
  use ExUnit.Case, async: true

  import Mutare.Test

  alias Mutare.CallRouting.Registry
  alias Mutare.CallRouting.Spec
  alias Mutare.Phoenix.LiveView, as: LV
  alias Mutare.UseExpansion.Expansion

  doctest Mutare.Phoenix.LiveView

  describe "preset" do
    test "all/0 is the six LiveView families" do
      assert LV.all() ==
               [
                 Mutare.Phoenix.LiveView.Navigation,
                 Mutare.Phoenix.LiveView.Reply,
                 Mutare.Phoenix.LiveView.Stream,
                 Mutare.Phoenix.LiveView.Event,
                 Mutare.Phoenix.LiveView.SendUpdate,
                 Mutare.Phoenix.LiveView.Hook
               ]
    end

    test "every preset entry resolves as a Mutare.Mutator" do
      for module <- LV.all() do
        assert Mutare.Mutator.Dispatch.implemented_by?(module)
      end
    end

    test "all/0 resolves via Mutare.Mutators.resolve/1 to the six recorded family names" do
      assert Enum.map(Mutare.Mutators.resolve(LV.all()), & &1.name) ==
               [:lv_nav, :lv_reply, :lv_stream, :lv_event, :lv_send_update, :lv_hook]
    end

    test "composed with the base preset, it splices into a :mutators list and resolves in order" do
      # `:convention` is the built-in family this file leans on elsewhere (the auth
      # `:cont`/`:halt` swap), so it stands in for the `:builtins` group the moduledoc's
      # `.mutare.exs` examples splice these presets alongside. The base package's family list
      # is read off its own preset rather than repeated here — this test pins the *splicing*
      # (everything resolves, in order), not `mutare_phoenix`'s registry.
      specs =
        Mutare.Mutators.resolve(
          [:convention] ++ Mutare.Plug.all() ++ Mutare.Phoenix.all() ++ LV.all()
        )

      base_names =
        Enum.map(Mutare.Mutators.resolve(Mutare.Plug.all() ++ Mutare.Phoenix.all()), & &1.name)

      assert Enum.map(specs, & &1.name) ==
               [:convention] ++
                 base_names ++
                 [:lv_nav, :lv_reply, :lv_stream, :lv_event, :lv_send_update, :lv_hook]
    end
  end

  # The treatment a `module_key`/`name`/`arity` call matches in `registry`, or `nil` when
  # unregistered. `Registry.lookup/4` returns the matched `%Entry{}` carrying its `%Spec{}`;
  # `Spec.routing/2` expands its (static `:skip`) treatment over the arity.
  defp routing(registry, module_key, name, arity) do
    case Registry.lookup(registry, module_key, name, arity) do
      nil -> nil
      entry -> Spec.routing(entry.spec, arity)
    end
  end

  # The registry a run builds from `:extensions` alone — no mutator enabled.
  defp registry(extensions), do: Registry.build([], [], Mutare.Extension.validate!(extensions))

  describe "the :extensions entry — call_routes/0 (the compile-time DSL, :skip)" do
    test "the front module is an extension, and none of the families is" do
      assert Mutare.Extension.extension?(LV)
      refute Enum.any?(LV.all(), &Mutare.Extension.extension?/1)
    end

    test "routes the live route DSL and on_mount, whichever families are enabled" do
      registry = registry([LV])

      assert routing(registry, [:Phoenix, :LiveView, :Router], :live, 3) == :skip
      assert routing(registry, [:Phoenix, :LiveView, :Router], :live_session, 2) == :skip
      assert routing(registry, [:Phoenix, :LiveView], :on_mount, 1) == :skip

      # An unregistered name is unaffected — the mutated runtime calls stay reachable.
      assert routing(registry, [:Phoenix, :LiveView], :push_navigate, 2) == nil
      assert routing(registry, [:Phoenix, :LiveView, :Router], :unknown, 1) == nil
    end

    test "routes the declarative-assigns DSL and ~H" do
      registry = registry([LV])

      assert routing(registry, [:Phoenix, :Component], :attr, 3) == :skip
      assert routing(registry, [:Phoenix, :Component], :slot, 2) == :skip
      assert routing(registry, [:Phoenix, :Component], :embed_templates, 1) == :skip
      assert routing(registry, [:Phoenix, :Component], :sigil_H, 2) == :skip
    end

    test "every route skips a whole LiveView DSL call" do
      dsl_modules = [Phoenix.LiveView.Router, Phoenix.LiveView, Phoenix.Component]

      assert Enum.all?(LV.call_routes(), fn
               {module, name, arity, :skip} ->
                 module in dsl_modules and is_atom(name) and arity in [:any, 2]

               _other ->
                 false
             end)
    end

    test "coalesces with Mutare.Phoenix's identical ~H route, in either order" do
      for extensions <- [[Mutare.Phoenix, LV], [LV, Mutare.Phoenix]] do
        registry = registry(extensions)

        assert routing(registry, [:Phoenix, :Component], :sigil_H, 2) == :skip
        assert routing(registry, [:Phoenix, :Router], :scope, 2) == :skip
        assert routing(registry, [:Phoenix, :Component], :slot, 3) == :skip
      end
    end
  end

  describe "the :extensions entry — expand_use/3" do
    @context %{module: MyLive, opts: []}

    test "states the imports and behaviour of the three Phoenix uses" do
      for {used, behaviours} <- [
            {Phoenix.LiveView, [Phoenix.LiveView]},
            {Phoenix.LiveComponent, [Phoenix.LiveComponent]},
            {Phoenix.Component, []}
          ] do
        assert %Expansion{directives: directives, behaviours: ^behaviours} =
                 LV.expand_use(used, [], @context)

        imports = Enum.map(directives, &Macro.to_string/1)
        assert "import Phoenix.Component" in imports
        assert "import Phoenix.LiveView" in imports == (behaviours != [])
      end
    end

    test "declines every other use" do
      assert LV.expand_use(GenServer, [], @context) == :decline
      assert LV.expand_use(Phoenix.Controller, [], @context) == :decline
    end

    # A module whose only mutable code sits in declarations: a `slot` block, its `attr`, and
    # an `on_mount`. The stand-in `use Phoenix.LiveView` hides its `Phoenix.Component` import
    # from Mutare the way the real macro does, so the bare `slot` resolves to `Phoenix.Component`
    # only through the extension's stated import.
    @declarations """
    defmodule CardLive do
      use Phoenix.LiveView

      on_mount {DemoWeb.UserAuth, :default}

      slot :item do
        attr :size, :integer, values: [1, 2]
      end

      attr :columns, :integer, default: 3
      embed_templates "cards/*"
    end
    """

    test "with the extension, a slot block's declarations are not mutated" do
      assert diffs(@declarations, [:builtins] ++ LV.all(), extensions: [LV]) == []
      assert_metamutant_compiles(@declarations, [:builtins] ++ LV.all(), extensions: [LV])
    end

    test "control: the routes alone leave the slot block unresolved, and so mutated" do
      families =
        @declarations
        |> diffs([:builtins] ++ LV.all(), extensions: [__MODULE__.RoutesOnly])
        |> Enum.map(&elem(&1, 0))
        |> MapSet.new()

      assert MapSet.subset?(MapSet.new([:atom, :integer]), families)
    end

    test "the stated import and behaviour serve the families: bare calls and the :lv_reply gate" do
      for use_line <- ["use Phoenix.LiveView", "use Phoenix.LiveComponent"] do
        source = """
        defmodule PingLive do
          #{use_line}

          def handle_event("ping", _params, socket) do
            {:reply, %{pong: true}, push_patch(socket, to: "/pong")}
          end
        end
        """

        # Two whole imports are now in scope, so core qualifies the renamed sibling: a bare
        # `push_navigate` could be ambiguous between them for all it can tell.
        assert [
                 {"push_patch(socket, to: \"/pong\")",
                  "Elixir.Phoenix.LiveView.push_navigate(socket, to: \"/pong\")"}
               ] = diffs_for(source, LV.all(), :lv_nav, extensions: [LV])

        assert [{_reply, "{:noreply, push_patch(socket, to: \"/pong\")}"}] =
                 diffs_for(source, LV.all(), :lv_reply, extensions: [LV])
      end
    end
  end

  describe "integration across families" do
    @surface """
    defmodule DemoWeb.PageLive do
      @behaviour Phoenix.LiveView

      def mount(_params, _session, socket) do
        socket = Phoenix.LiveView.attach_hook(socket, :log, :handle_event, &log_hook/3)
        {:ok, socket, temporary_assigns: [items: []]}
      end

      def handle_event("nav", _params, socket) do
        {:noreply, Phoenix.LiveView.push_navigate(socket, to: "/next")}
      end

      def handle_event("ping", _params, socket) do
        {:reply, %{pong: true}, Phoenix.LiveView.push_event(socket, "pong", %{})}
      end

      def handle_event("add", %{"name" => name}, socket) do
        {:noreply, Phoenix.LiveView.stream_insert(socket, :songs, name)}
      end

      def handle_info({:refresh, id}, socket) do
        Phoenix.LiveView.send_update(DemoWeb.CartComponent, id: id, count: 0)
        {:noreply, socket}
      end

      defp log_hook(_event, _params, socket), do: {:cont, socket}
    end

    defmodule DemoWeb.UserAuth do
      def on_mount(:default, _params, session, socket) do
        if session["user_id"] do
          {:cont, socket}
        else
          {:halt, Phoenix.LiveView.redirect(socket, to: "/login")}
        end
      end
    end

    defmodule DemoWeb.PageController do
      def show(conn, _params) do
        conn
        |> Plug.Conn.put_status(:ok)
        |> Phoenix.Controller.redirect(to: "/welcome")
      end

      def block(conn, _params) do
        conn
        |> Plug.Conn.put_status(:unauthorized)
        |> Plug.Conn.halt()
      end
    end
    """

    test "every package family fires on the surface it owns" do
      names =
        @surface
        |> diffs(Mutare.Plug.all() ++ Mutare.Phoenix.all() ++ LV.all())
        |> Enum.map(&elem(&1, 0))
        |> MapSet.new()

      package_families =
        MapSet.new([
          :http_status,
          :lv_event,
          :lv_hook,
          :lv_nav,
          :lv_reply,
          :lv_send_update,
          :lv_stream,
          :plug_halt
        ])

      # All eight package families fire (`:http_status` and `:plug_halt` from `mutare_plug`,
      # the six `lv_*` from here). A subset check, so an engine that records extra structural
      # siblings on the multi-clause `handle_event` (as older Mutare did with `:clause_drop`)
      # does not break the assertion.
      assert MapSet.subset?(package_families, names)
    end

    test "the auth :cont/:halt swap comes from the built-in :convention (no package family)" do
      convention_pairs = diffs_for(@surface, [:convention], :convention)

      # The `on_mount` hook's decision, both directions — `:convention` matches the atom
      # literal itself, so the recorded diff is the bare atom (the rejection-path flip
      # `:halt` -> `:cont` is the marquee auth mutation; no package family is involved).
      assert {":halt", ":cont"} in convention_pairs
      assert {":cont", ":halt"} in convention_pairs
    end

    test "the whole surface compiles as one metamutant, built-ins included" do
      mutators = Mutare.Mutators.all() ++ Mutare.Plug.all() ++ Mutare.Phoenix.all() ++ LV.all()
      assert_metamutant_compiles(@surface, mutators)
    end
  end
end
