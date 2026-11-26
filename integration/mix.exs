defmodule LiveViewIntegration.MixProject do
  use Mix.Project

  def project do
    [
      app: :live_view_integration,
      version: "0.0.0",
      elixir: "~> 1.18",
      deps: [
        {:mutare_phoenix_live_view, path: ".."},
        {:phoenix, "== 1.8.16"},
        {:phoenix_live_view, "== 1.2.13"},
        {:jason, "~> 1.4"},
        {:lazy_html, "~> 0.1.0", only: :test}
      ]
    ]
  end
end
