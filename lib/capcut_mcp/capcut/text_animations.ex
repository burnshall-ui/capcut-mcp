defmodule CapcutMcp.CapCut.TextAnimations do
  @moduledoc """
  A small curated catalog of CapCut's built-in text intro/outro animations.

  The effect/resource IDs are fixed IDs of CapCut's online effect catalog,
  not files of the local install, so there is nothing to discover on disk.
  They come from pyCapCut (github.com/GuanYixuan/pyCapCut,
  `pycapcut/metadata/text_intro.py` and `text_outro.py`), which ships the
  full catalog (~200 entries). `display_name` is the catalog name pyCapCut
  writes into the draft. More animations can be added by copying their
  `(name, effect_id, resource_id, duration)` from those files.
  """

  @type direction :: :in | :out

  @type entry :: %{
          name: String.t(),
          display_name: String.t(),
          effect_id: String.t(),
          resource_id: String.t(),
          type: direction(),
          default_duration_us: pos_integer()
        }

  # name => {display_name, effect_id, resource_id, default duration in ms}
  @intros %{
    "fade_in" => {"渐显", "6724916044072227332", "6724916044072227332", 500},
    "typewriter" => {"打字机", "7210980292243231233", "7210980292243231233", 2000},
    "slide_up" => {"向上滑动", "6763470111253729803", "6763470111253729803", 500},
    "slide_left" => {"向左滑动", "7403255792146584081", "7403255792146584081", 500},
    "blur_in" => {"模糊", "6923135604519604737", "6923135604519604737", 500}
  }

  @outros %{
    "fade_out" => {"渐隐", "6724919382104871427", "6724919382104871427", 1600},
    "slide_down" => {"向下滑动", "7403256664498901520", "7403256664498901520", 500},
    "slide_right" => {"向右滑动", "6724920744431587853", "6724920744431587853", 500},
    "blur_out" => {"模糊", "6923134492760609282", "6923134492760609282", 500}
  }

  @doc "All curated entries, intros first, each group sorted by name."
  @spec all() :: [entry()]
  def all do
    build_all(@intros, :in) ++ build_all(@outros, :out)
  end

  @doc """
  Looks up a curated animation by name. Returns `{:ok, entry}` or
  `{:error, message}` listing the valid names.
  """
  @spec fetch(term()) :: {:ok, entry()} | {:error, String.t()}
  def fetch(name) when is_binary(name) do
    cond do
      Map.has_key?(@intros, name) -> {:ok, build(name, @intros[name], :in)}
      Map.has_key?(@outros, name) -> {:ok, build(name, @outros[name], :out)}
      true -> {:error, not_found_message(name)}
    end
  end

  def fetch(name), do: {:error, not_found_message(name)}

  defp build_all(catalog, type) do
    catalog |> Enum.sort() |> Enum.map(fn {name, data} -> build(name, data, type) end)
  end

  defp build(name, {display_name, effect_id, resource_id, duration_ms}, type) do
    %{
      name: name,
      display_name: display_name,
      effect_id: effect_id,
      resource_id: resource_id,
      type: type,
      default_duration_us: duration_ms * 1000
    }
  end

  defp not_found_message(name) do
    names = Enum.map_join(all(), ", ", & &1.name)
    "Unknown animation: #{inspect(name)}. Available: #{names}"
  end
end
