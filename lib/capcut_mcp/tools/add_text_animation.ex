defmodule CapcutMcp.Tools.AddTextAnimation do
  @moduledoc """
  MCP tool: give a text clip an intro or outro animation (fade, slide, blur,
  typewriter). Setting an intro on a clip that already has one replaces it;
  the same goes for outros.

  ## Schema

  Follows pyCapCut (github.com/GuanYixuan/pyCapCut, `animation.py`,
  `text_segment.py`, `script_file.py`):

    * A text clip has at most one animation material in
      `materials.material_animations`, of `"type" => "sticker_animation"`
      (CapCut uses that type for text too), referenced from the segment's
      `extra_material_refs`. Intro and outro live together in its
      `"animations"` list.
    * Each animation entry's `"id"` is the catalog effect id, `"type"` is
      `"in"` or `"out"`, `"start"`/`"duration"` are µs relative to the clip.
      An intro starts at 0, an outro ends with the clip; the duration is
      capped at the clip length.

  Not yet verified against a CapCut install — the structure mirrors what
  pyCapCut writes.
  """
  @behaviour CapcutMcp.Tool

  alias CapcutMcp.CapCut.TextAnimations
  alias CapcutMcp.Tools.{SegmentMutation, TimelineHelper, ToolArgs}

  @bucket "material_animations"
  @required ["project_id", "clip_id", "animation"]

  @impl true
  def definition do
    names = TextAnimations.all() |> Enum.map(& &1.name)

    %{
      "name" => "add_text_animation",
      "description" =>
        "Gives a text clip an intro or outro animation (fade, slide, blur, typewriter). " <>
          "A clip can have one intro and one outro; setting another replaces it. " <>
          "See list_text_animations for names and default durations.",
      "inputSchema" => %{
        "type" => "object",
        "properties" => %{
          "project_id" => %{"type" => "string", "description" => "The draft_id of the project"},
          "clip_id" => %{
            "type" => "string",
            "description" => "The text segment ID (from get_timeline)"
          },
          "animation" => %{
            "type" => "string",
            "enum" => names,
            "description" => "Animation name, e.g. fade_in or fade_out"
          },
          "duration_ms" => %{
            "type" => "integer",
            "description" =>
              "Animation length in ms (default: the animation's own length, capped at the clip length)"
          }
        },
        "required" => @required
      }
    }
  end

  @impl true
  def execute(%{"project_id" => id, "clip_id" => clip_id, "animation" => name} = args) do
    with {:ok, entry} <- TextAnimations.fetch(name),
         {:ok, duration_us} <- resolve_duration(Map.get(args, "duration_ms"), entry) do
      SegmentMutation.run_draft(id, &apply_animation(&1, clip_id, entry, duration_us),
        success: "#{direction_label(entry.type)} animation #{entry.name} set on #{clip_id}."
      )
    end
  end

  def execute(args), do: {:error, ToolArgs.missing_required_message(args, @required)}

  defp resolve_duration(nil, entry), do: {:ok, entry.default_duration_us}
  defp resolve_duration(ms, _entry) when is_integer(ms) and ms > 0, do: {:ok, ms * 1000}

  defp resolve_duration(ms, _entry),
    do: {:error, "duration_ms must be a positive integer, got #{inspect(ms)}"}

  defp apply_animation(draft, clip_id, entry, duration_us) do
    with {:ok, {t_idx, _s_idx, segment}} <- TimelineHelper.find_segment(draft, clip_id),
         :ok <- ensure_text_track(get_in(draft, ["tracks", Access.at(t_idx), "type"])) do
      animation =
        build_animation(entry, duration_us, get_in(segment, ["target_timerange", "duration"]))

      attach_animation(draft, clip_id, List.wrap(segment["extra_material_refs"]), animation)
    end
  end

  # Reuse the clip's existing animation material, or create one and reference it.
  defp attach_animation(draft, clip_id, refs, animation) do
    materials = List.wrap(get_in(draft, ["materials", @bucket]))

    case Enum.find_index(materials, &(&1["id"] in refs)) do
      nil ->
        material = %{
          "id" => TimelineHelper.generate_uuid(),
          "type" => "sticker_animation",
          "multi_language_current" => "none",
          "animations" => [animation]
        }

        draft
        |> TimelineHelper.add_material(@bucket, material)
        |> TimelineHelper.update_segment(
          clip_id,
          &Map.put(&1, "extra_material_refs", refs ++ [material["id"]])
        )

      idx ->
        updated = List.update_at(materials, idx, &put_animation(&1, animation))
        {:ok, put_in(draft, ["materials", @bucket], updated)}
    end
  end

  defp ensure_text_track("text"), do: :ok

  defp ensure_text_track(type),
    do: {:error, "Text animations only work on text clips (this is a #{type || "unknown"} clip)."}

  defp build_animation(entry, duration_us, clip_duration) do
    duration =
      if is_integer(clip_duration) and clip_duration > 0,
        do: min(duration_us, clip_duration),
        else: duration_us

    start =
      case entry.type do
        :in -> 0
        :out when is_integer(clip_duration) -> max(clip_duration - duration, 0)
        :out -> 0
      end

    %{
      "anim_adjust_params" => nil,
      "platform" => "all",
      "panel" => "",
      "material_type" => "sticker",
      "name" => entry.display_name,
      "id" => entry.effect_id,
      "type" => Atom.to_string(entry.type),
      "resource_id" => entry.resource_id,
      "start" => start,
      "duration" => duration
    }
  end

  # One intro and one outro per clip: replace an animation of the same type.
  defp put_animation(material, animation) do
    kept =
      material["animations"]
      |> List.wrap()
      |> Enum.reject(&(&1["type"] == animation["type"]))

    Map.put(material, "animations", kept ++ [animation])
  end

  defp direction_label(:in), do: "Intro"
  defp direction_label(:out), do: "Outro"
end
