defmodule CapcutMcp.MCP.Server do
  @moduledoc """
  GenServer that handles JSON-RPC messages forwarded from `CapcutMcp.MCP.StdinReader`.

  Decoding, dispatching, and stdout replies live here; stdin reading lives in a
  separate supervised `Task` so each concern has its own failure domain.
  """
  use GenServer
  require Logger
  alias CapcutMcp.MCP.{Dispatcher, Protocol}

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl true
  def init(_opts) do
    configure_stdio()
    Logger.info("CapCut MCP Server started — waiting for messages on stdin")
    {:ok, %{}}
  end

  @doc """
  Pins the stdio device to UTF-8.

  Under `-noshell` (both `mix run` and a release) the BEAM picks the stdio
  encoding from the locale. MCP clients often start the server with a minimal
  environment and no `LANG`, so stdio ends up as `latin1`. On a `latin1` device
  `IO.puts/2` turns every codepoint above 255 into the literal text `\\x{2022}`,
  which is not a valid JSON escape, and the client drops the whole response
  ("Bad escaped character in JSON"). Every response containing "•", "→", "—"
  or an accented project name was affected.

  Setting the encoding explicitly makes the transport behave the same with or
  without a UTF-8 locale. `IO.puts/2` and `IO.read/2` stay correct in both
  cases — unlike `IO.binwrite/2`/`IO.binread/2`, which only work on a `latin1`
  device and garble output (or fail to read non-ASCII input) on a UTF-8 one.
  """
  @spec configure_stdio(atom() | pid()) :: :ok
  def configure_stdio(device \\ :standard_io) do
    case :io.setopts(device, encoding: :unicode) do
      :ok ->
        :ok

      {:error, reason} ->
        Logger.warning("Could not switch stdio to UTF-8: #{inspect(reason)}")
        :ok
    end
  end

  @impl true
  def handle_info({:line, line}, state) do
    with {:ok, msg} <- Protocol.decode_message(line),
         :ok <- set_request_metadata(msg),
         response when not is_nil(response) <- Dispatcher.dispatch(msg) do
      IO.puts(:stdio, response)
    else
      {:error, :invalid_jsonrpc} ->
        IO.puts(:stdio, Protocol.encode_error(nil, -32_600, "Invalid Request"))

      {:error, _} ->
        IO.puts(:stdio, Protocol.encode_error(nil, -32_700, "Parse error"))

      nil ->
        :ok
    end

    Logger.reset_metadata()
    {:noreply, state}
  end

  def handle_info(:eof, state) do
    # The client closed stdin: that is its signal to shut the server down.
    # Stop the whole VM. `{:stop, :normal, state}` only ended this process:
    # the supervisor restarted it together with the reader, the reader hit
    # EOF again, and after a few rounds the app died while `mix run --no-halt`
    # kept the VM alive — a leftover process after every session. In a
    # release the same loop ends in a crash dump. System.stop/1 runs all
    # shutdown callbacks and exits with status 0.
    Logger.info("stdin closed — shutting down")
    System.stop(0)
    {:noreply, state}
  end

  def handle_info({:stdin_error, reason}, state) do
    Logger.error("stdin error: #{inspect(reason)}")
    {:stop, reason, state}
  end

  # Tag every log emitted downstream with the MCP request id + method so we can
  # `grep mcp_request_id=42` across the whole pipeline, including tool code.
  defp set_request_metadata(%{} = msg) do
    Logger.metadata(
      mcp_request_id: Map.get(msg, "id"),
      mcp_method: Map.get(msg, "method")
    )

    :ok
  end
end
