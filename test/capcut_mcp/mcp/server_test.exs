defmodule CapcutMcp.MCP.ServerTest do
  # Not async: `capture_io/1` swaps the group leader of the test process.
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias CapcutMcp.MCP.Server

  defp respond(line) do
    capture_io(fn -> Server.handle_info({:line, line}, %{}) end) |> Jason.decode!()
  end

  test "unparsable JSON gets -32700 Parse error" do
    assert %{"id" => nil, "error" => %{"code" => -32_700}} = respond("{not json")
  end

  test "JSON that is not a JSON-RPC 2.0 message gets -32600 Invalid Request" do
    assert %{"id" => nil, "error" => %{"code" => -32_600, "message" => "Invalid Request"}} =
             respond(~s({"id":1,"method":"ping"}))
  end

  test "notifications get no response at all" do
    assert capture_io(fn ->
             Server.handle_info(
               {:line, ~s({"jsonrpc":"2.0","method":"notifications/initialized"})},
               %{}
             )
           end) == ""
  end
end
