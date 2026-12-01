defmodule CapcutMcp.MCP.ServerEncodingTest do
  # Not async: `capture_io/2` swaps the group leader of the test process.
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias CapcutMcp.MCP.Server

  # A request whose response is guaranteed to contain non-ASCII text without
  # touching the disk: the unknown tool name is echoed back in the error.
  @request ~s({"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"Grüße • test","arguments":{}}})

  describe "configure_stdio/1" do
    test "switches a latin1 device to unicode" do
      capture_io([encoding: :latin1], fn ->
        assert :ok = Server.configure_stdio()
        assert Keyword.fetch!(:io.getopts(:standard_io), :encoding) == :unicode
      end)
    end
  end

  describe "responses on a latin1 stdio device" do
    # Regression: MCP clients often start the server without a UTF-8 locale,
    # which leaves stdio in latin1 mode. Without `configure_stdio/1` the
    # response below cannot be written correctly (a real terminal device emits
    # `\x{2022}`, which is invalid JSON; the test device raises).
    test "are valid UTF-8 JSON once stdio is configured" do
      output =
        capture_io([encoding: :latin1], fn ->
          Server.configure_stdio()
          assert {:noreply, %{}} = Server.handle_info({:line, @request}, %{})
        end)

      assert String.valid?(output)
      assert {:ok, %{"id" => 7, "error" => %{"message" => message}}} = Jason.decode(output)
      assert message =~ "Grüße • test"
    end
  end
end
