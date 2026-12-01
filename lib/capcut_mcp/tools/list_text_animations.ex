defmodule CapcutMcp.Tools.ListTextAnimations do
  @moduledoc "MCP tool: list the text animations available to `add_text_animation`."
  @behaviour CapcutMcp.Tool

  alias CapcutMcp.CapCut.TextAnimations

  @impl true
  def definition do
    %{
      "name" => "list_text_animations",
      "description" =>
        "Lists the text intro/outro animations available to add_text_animation, with default lengths.",
      "inputSchema" => %{"type" => "object", "properties" => %{}}
    }
  end

  @impl true
  def execute(_args) do
    entries = TextAnimations.all()

    {:ok,
     "Intro animations:\n" <>
       format(Enum.filter(entries, &(&1.type == :in))) <>
       "\nOutro animations:\n" <> format(Enum.filter(entries, &(&1.type == :out)))}
  end

  defp format(entries) do
    Enum.map_join(entries, "\n", fn e ->
      "  #{e.name} (default #{div(e.default_duration_us, 1000)}ms)"
    end)
  end
end
