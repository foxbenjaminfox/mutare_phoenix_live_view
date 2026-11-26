import Config

config :live_view_integration, LiveViewIntegration.Endpoint,
  server: false,
  pubsub_server: LiveViewIntegration.PubSub,
  secret_key_base: String.duplicate("integration", 6),
  live_view: [signing_salt: "live-view-integration"]
