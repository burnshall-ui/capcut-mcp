import Config

# stdout carries the JSON-RPC protocol, so logs must never go there. They go
# to stderr instead, which MCP clients collect in their server log (Claude
# Desktop: mcp-server-capcut.log) — one line per tool call at :info.
config :logger, level: :info

config :logger, :default_handler, config: [type: :standard_error]

# Every line logged while handling a request carries its id (and, inside a
# tool call, the tool name), e.g. "request_id=42 tool=add_text result=ok".
config :logger, :default_formatter,
  metadata: [:request_id, :tool],
  format: "$time [$level] $metadata$message\n"

if config_env() == :test do
  config :capcut_mcp,
    start_mcp_server: false,
    start_project_store: false,
    validate_file_exists: false

  # Allow `ExUnit.CaptureLog` to observe `Logger.warning/1` and above.
  # Kept at `:warning` so routine `:info` chatter from the dispatcher stays
  # out of the test log output.
  config :logger, level: :warning
end
