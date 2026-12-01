defmodule CapcutMcp.Tools.SetClipKeyframe do
  @moduledoc """
  MCP tool: add a keyframe — the value of one property at one point in time —
  to a clip. Two or more keyframes on the same property make CapCut animate
  between them (linear interpolation).

  Unlike `set_clip_transform` (one static value for the whole clip),
  keyframes live in the segment's own `common_keyframes` list: one group per
  property (`property_type`), each with a `keyframe_list` sorted by
  `time_offset` (µs, relative to the clip start). A second call for the same
  property and the same time replaces that keyframe instead of adding a
  duplicate.

  ## Schema

  Follows pyCapCut (github.com/GuanYixuan/pyCapCut, `keyframe.py` and
  `segment.py`), a draft generator for CapCut:

    * `uniform_scale` has no property type of its own: it is stored as
      `KFTypeScaleX` with the segment's `uniform_scale.on = true`, which
      makes CapCut scale Y along with X. `scale_x`/`scale_y` keyframes switch
      `uniform_scale` off, after which `uniform_scale` keyframes are refused.
    * `alpha`, `saturation`, `contrast` and `brightness` only apply to video
      clips, `volume` only to video and audio clips; position, rotation and
      scale apply to video and text clips.
  """
  @behaviour CapcutMcp.Tool

  alias CapcutMcp.Tools.{SegmentMutation, TimelineHelper, ToolArgs}

  @visual ~w(video text)

  # property => {CapCut property_type, track types the property applies to}
  @properties %{
    "position_x" => {"KFTypePositionX", @visual},
    "position_y" => {"KFTypePositionY", @visual},
    "rotation" => {"KFTypeRotation", @visual},
    "scale_x" => {"KFTypeScaleX", @visual},
    "scale_y" => {"KFTypeScaleY", @visual},
    "uniform_scale" => {"KFTypeScaleX", @visual},
    "alpha" => {"KFTypeAlpha", ["video"]},
    "saturation" => {"KFTypeSaturation", ["video"]},
    "contrast" => {"KFTypeContrast", ["video"]},
    "brightness" => {"KFTypeBrightness", ["video"]},
    "volume" => {"KFTypeVolume", ["video", "audio"]}
  }

  @property_names @properties |> Map.keys() |> Enum.sort()
  @required ["project_id", "clip_id", "property", "time_offset_ms", "value"]

  @impl true
  def definition do
    %{
      "name" => "set_clip_keyframe",
      "description" =>
        "Adds a keyframe (a property's value at one point in time) to a clip. Call it once " <>
          "per point to build an animation, e.g. alpha=0.0 at 0ms and alpha=1.0 at 500ms " <>
          "for a fade-in. Calling it again for the same property and time replaces that " <>
          "keyframe. Position/rotation/scale work on video and text clips; alpha, " <>
          "saturation, contrast and brightness on video clips; volume on video and audio clips.",
      "inputSchema" => %{
        "type" => "object",
        "properties" => %{
          "project_id" => %{"type" => "string", "description" => "The draft_id of the project"},
          "clip_id" => %{
            "type" => "string",
            "description" => "The segment ID (from get_timeline)"
          },
          "property" => %{
            "type" => "string",
            "enum" => @property_names,
            "description" => "The property to animate"
          },
          "time_offset_ms" => %{
            "type" => "integer",
            "description" =>
              "Time of the keyframe in ms, relative to the clip's own start (not the timeline)"
          },
          "value" => %{
            "type" => "number",
            "description" =>
              "Value at that time. position_x/position_y: half canvas widths/heights " <>
                "(0.0 = centre, x right and y up positive); scale_*/uniform_scale: 1.0 = 100%; " <>
                "rotation: degrees clockwise; alpha: 0.0-1.0; saturation/contrast/brightness: " <>
                "-1.0 to 1.0 (0.0 = unchanged); volume: 1.0 = original."
          }
        },
        "required" => @required
      }
    }
  end

  @impl true
  def execute(
        %{
          "project_id" => id,
          "clip_id" => clip_id,
          "property" => property,
          "time_offset_ms" => offset_ms,
          "value" => value
        } = _args
      ) do
    with {:ok, {kf_type, track_types}} <- fetch_property(property),
         {:ok, offset_us} <- validate_offset(offset_ms),
         {:ok, float_value} <- ToolArgs.to_float_safe(value) do
      spec = %{
        property: property,
        kf_type: kf_type,
        track_types: track_types,
        offset_us: offset_us,
        value: float_value
      }

      SegmentMutation.run_draft(id, &add_keyframe(&1, clip_id, spec),
        success:
          "Keyframe set: #{property} = #{float_value} at #{offset_ms}ms " <>
            "(relative to the clip start) on segment #{clip_id}."
      )
    end
  end

  def execute(args), do: {:error, ToolArgs.missing_required_message(args, @required)}

  defp fetch_property(property) do
    case Map.fetch(@properties, property) do
      {:ok, entry} ->
        {:ok, entry}

      :error ->
        {:error,
         "Unknown property #{inspect(property)}. Available: #{Enum.join(@property_names, ", ")}"}
    end
  end

  defp validate_offset(ms) when is_integer(ms) and ms >= 0, do: {:ok, ms * 1000}

  defp validate_offset(ms),
    do: {:error, "time_offset_ms must be a non-negative integer, got #{inspect(ms)}"}

  defp add_keyframe(draft, clip_id, spec) do
    with {:ok, {t_idx, _s_idx, segment}} <- TimelineHelper.find_segment(draft, clip_id),
         :ok <- check_track_type(spec, get_in(draft, ["tracks", Access.at(t_idx), "type"])),
         :ok <- check_offset(spec, segment),
         {:ok, updated} <- put_keyframe(segment, spec) do
      TimelineHelper.update_segment(draft, clip_id, fn _ -> updated end)
    end
  end

  defp check_track_type(%{track_types: types, property: property}, track_type) do
    if track_type in types do
      :ok
    else
      {:error,
       "Property #{property} can only be keyframed on #{Enum.join(types, " or ")} clips " <>
         "(this is a #{track_type || "unknown"} clip)."}
    end
  end

  defp check_offset(%{offset_us: offset_us}, segment) do
    case get_in(segment, ["target_timerange", "duration"]) do
      duration when is_integer(duration) and offset_us > duration ->
        {:error,
         "time_offset_ms #{div(offset_us, 1000)} lies after the end of the clip " <>
           "(#{div(duration, 1000)}ms long). Keyframe times are relative to the clip start."}

      _ ->
        :ok
    end
  end

  defp put_keyframe(segment, %{property: "uniform_scale"} = spec) do
    if get_in(segment, ["uniform_scale", "on"]) == false do
      {:error,
       "Cannot keyframe uniform_scale: this clip already has separate scale_x/scale_y " <>
         "keyframes. Use scale_x and scale_y instead."}
    else
      {:ok, segment |> set_uniform_scale(true) |> append_keyframe(spec)}
    end
  end

  defp put_keyframe(segment, %{property: property} = spec)
       when property in ["scale_x", "scale_y"] do
    {:ok, segment |> set_uniform_scale(false) |> append_keyframe(spec)}
  end

  defp put_keyframe(segment, spec), do: {:ok, append_keyframe(segment, spec)}

  defp set_uniform_scale(segment, on?) do
    current =
      case segment["uniform_scale"] do
        %{} = map -> map
        _ -> %{"value" => 1.0}
      end

    Map.put(segment, "uniform_scale", Map.put(current, "on", on?))
  end

  defp append_keyframe(segment, %{kf_type: kf_type, offset_us: offset_us, value: value}) do
    keyframe = %{
      "id" => TimelineHelper.generate_uuid(),
      "curveType" => "Line",
      "graphID" => "",
      "left_control" => %{"x" => 0.0, "y" => 0.0},
      "right_control" => %{"x" => 0.0, "y" => 0.0},
      "time_offset" => offset_us,
      "values" => [value]
    }

    groups = List.wrap(segment["common_keyframes"])

    updated_groups =
      case Enum.find_index(groups, &(&1["property_type"] == kf_type)) do
        nil ->
          groups ++
            [
              %{
                "id" => TimelineHelper.generate_uuid(),
                "keyframe_list" => [keyframe],
                "material_id" => "",
                "property_type" => kf_type
              }
            ]

        idx ->
          List.update_at(groups, idx, &insert_keyframe(&1, keyframe))
      end

    Map.put(segment, "common_keyframes", updated_groups)
  end

  # Same time offset → replace, otherwise insert and keep the list sorted.
  defp insert_keyframe(group, keyframe) do
    list =
      group["keyframe_list"]
      |> List.wrap()
      |> Enum.reject(&(&1["time_offset"] == keyframe["time_offset"]))
      |> Kernel.++([keyframe])
      |> Enum.sort_by(& &1["time_offset"])

    Map.put(group, "keyframe_list", list)
  end
end
