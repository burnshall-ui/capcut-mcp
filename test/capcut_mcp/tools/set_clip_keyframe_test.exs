defmodule CapcutMcp.Tools.SetClipKeyframeTest do
  use ExUnit.Case

  alias CapcutMcp.CapCut.ProjectStore
  alias CapcutMcp.Tools.SetClipKeyframe

  @moduletag :tmp_dir
  @project "KF-TEST"

  setup %{tmp_dir: tmp} do
    path = Path.join(tmp, "kf_project")
    File.mkdir_p!(path)

    visual = fn id, duration ->
      %{
        "id" => id,
        "material_id" => "mat-#{id}",
        "target_timerange" => %{"start" => 0, "duration" => duration},
        "clip" => %{"alpha" => 1.0, "transform" => %{"x" => 0.0, "y" => 0.0}},
        "uniform_scale" => %{"on" => true, "value" => 1.0}
      }
    end

    draft = %{
      "id" => @project,
      "name" => "Keyframes",
      "tracks" => [
        %{"id" => "tv", "type" => "video", "segments" => [visual.("vid", 5_000_000)]},
        %{
          "id" => "ta",
          "type" => "audio",
          "segments" => [
            %{
              "id" => "aud",
              "material_id" => "mat-aud",
              "target_timerange" => %{"start" => 0, "duration" => 5_000_000}
            }
          ]
        },
        %{"id" => "tt", "type" => "text", "segments" => [visual.("txt", 3_000_000)]}
      ],
      "materials" => %{}
    }

    File.write!(Path.join(path, "draft_content.json"), Jason.encode!(draft))

    File.write!(
      Path.join(tmp, "root_meta_info.json"),
      Jason.encode!(%{
        "all_draft_store" => [
          %{"draft_id" => @project, "draft_name" => "Keyframes", "draft_fold_path" => path}
        ]
      })
    )

    start_supervised!({ProjectStore, [root_path: tmp]})
    :ok
  end

  defp keyframe(clip, property, ms, value) do
    SetClipKeyframe.execute(%{
      "project_id" => @project,
      "clip_id" => clip,
      "property" => property,
      "time_offset_ms" => ms,
      "value" => value
    })
  end

  defp segment(id) do
    {:ok, draft} = ProjectStore.get_project(@project)
    draft["tracks"] |> Enum.flat_map(& &1["segments"]) |> Enum.find(&(&1["id"] == id))
  end

  defp group(segment, type),
    do: Enum.find(segment["common_keyframes"], &(&1["property_type"] == type))

  test "two alpha keyframes form one sorted KFTypeAlpha group in pyCapCut's shape" do
    assert {:ok, _} = keyframe("vid", "alpha", 500, 1)
    assert {:ok, _} = keyframe("vid", "alpha", 0, 0.0)

    group = group(segment("vid"), "KFTypeAlpha")
    assert group["material_id"] == ""
    assert [first, second] = group["keyframe_list"]
    assert {first["time_offset"], first["values"]} == {0, [0.0]}
    assert {second["time_offset"], second["values"]} == {500_000, [1.0]}

    assert Map.take(first, ["curveType", "graphID", "left_control", "right_control"]) == %{
             "curveType" => "Line",
             "graphID" => "",
             "left_control" => %{"x" => 0.0, "y" => 0.0},
             "right_control" => %{"x" => 0.0, "y" => 0.0}
           }
  end

  test "a second keyframe at the same time replaces the first" do
    assert {:ok, _} = keyframe("vid", "rotation", 100, 10)
    assert {:ok, _} = keyframe("vid", "rotation", 100, 45)

    assert [%{"values" => [45.0]}] = group(segment("vid"), "KFTypeRotation")["keyframe_list"]
  end

  test "position works on text clips (they carry a clip object)" do
    assert {:ok, _} = keyframe("txt", "position_y", 0, -0.5)
    assert {:ok, _} = keyframe("txt", "position_y", 400, 0.0)

    assert length(group(segment("txt"), "KFTypePositionY")["keyframe_list"]) == 2
  end

  test "properties are limited to the clip types CapCut supports them on" do
    assert {:error, msg} = keyframe("txt", "alpha", 0, 0.5)
    assert msg =~ "only be keyframed on video clips"
    assert msg =~ "text clip"

    assert {:error, msg} = keyframe("aud", "position_x", 0, 0.5)
    assert msg =~ "video or text clips"

    assert {:ok, _} = keyframe("aud", "volume", 0, 0.2)
    assert group(segment("aud"), "KFTypeVolume")
  end

  test "uniform_scale is stored as KFTypeScaleX with uniform_scale on" do
    assert {:ok, _} = keyframe("vid", "uniform_scale", 0, 1.0)
    assert {:ok, _} = keyframe("vid", "uniform_scale", 1000, 2.0)

    seg = segment("vid")
    assert seg["uniform_scale"]["on"] == true
    assert length(group(seg, "KFTypeScaleX")["keyframe_list"]) == 2
    refute Enum.any?(seg["common_keyframes"], &(&1["property_type"] == "UNIFORM_SCALE"))
  end

  test "scale_x/scale_y switch uniform_scale off, after which uniform_scale is refused" do
    assert {:ok, _} = keyframe("vid", "scale_y", 0, 1.5)
    assert segment("vid")["uniform_scale"]["on"] == false

    assert {:error, msg} = keyframe("vid", "uniform_scale", 0, 1.0)
    assert msg =~ "scale_x and scale_y"
  end

  test "keyframe times are relative to the clip and must lie inside it" do
    assert {:ok, _} = keyframe("txt", "rotation", 3000, 0)
    assert {:error, msg} = keyframe("txt", "rotation", 3001, 0)
    assert msg =~ "relative to the clip start"
  end

  test "invalid input is reported, not raised" do
    assert {:error, msg} = keyframe("vid", "wobble", 0, 1)
    assert msg =~ "Unknown property"
    assert msg =~ "position_x"

    assert {:error, msg} = keyframe("vid", "alpha", -1, 1)
    assert msg =~ "time_offset_ms"

    assert {:error, msg} = keyframe("vid", "alpha", 0, "half")
    assert msg =~ "Expected number"

    assert {:error, msg} = keyframe("nope", "alpha", 0, 1)
    assert msg =~ "Segment not found"

    assert {:error, msg} = SetClipKeyframe.execute(%{"project_id" => @project})
    assert msg =~ "Missing required arguments"
  end
end
