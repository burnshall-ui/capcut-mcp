defmodule CapcutMcp.Tools.AddTextAnimationTest do
  use ExUnit.Case

  alias CapcutMcp.CapCut.{ProjectStore, TextAnimations}
  alias CapcutMcp.Tools.{AddTextAnimation, ListTextAnimations}

  @moduletag :tmp_dir
  @project "ANIM-TEST"

  setup %{tmp_dir: tmp} do
    path = Path.join(tmp, "anim_project")
    File.mkdir_p!(path)

    seg = fn id, duration ->
      %{
        "id" => id,
        "material_id" => "mat-#{id}",
        "target_timerange" => %{"start" => 0, "duration" => duration},
        "extra_material_refs" => []
      }
    end

    draft = %{
      "id" => @project,
      "name" => "Animations",
      "tracks" => [
        %{"id" => "tt", "type" => "text", "segments" => [seg.("txt", 3_000_000)]},
        %{"id" => "tv", "type" => "video", "segments" => [seg.("vid", 3_000_000)]}
      ],
      "materials" => %{"material_animations" => []}
    }

    File.write!(Path.join(path, "draft_content.json"), Jason.encode!(draft))

    File.write!(
      Path.join(tmp, "root_meta_info.json"),
      Jason.encode!(%{
        "all_draft_store" => [
          %{"draft_id" => @project, "draft_name" => "Animations", "draft_fold_path" => path}
        ]
      })
    )

    start_supervised!({ProjectStore, [root_path: tmp]})
    :ok
  end

  defp animate(clip, name, extra \\ %{}) do
    AddTextAnimation.execute(
      Map.merge(%{"project_id" => @project, "clip_id" => clip, "animation" => name}, extra)
    )
  end

  defp state do
    {:ok, draft} = ProjectStore.get_project(@project)
    text = draft["tracks"] |> Enum.flat_map(& &1["segments"]) |> Enum.find(&(&1["id"] == "txt"))
    {draft["materials"], text}
  end

  test "fade_in creates one sticker_animation material in material_animations" do
    assert {:ok, msg} = animate("txt", "fade_in")
    assert msg =~ "Intro animation fade_in"

    {materials, text} = state()
    assert [material] = materials["material_animations"]
    refute Map.has_key?(materials, "animations")

    assert material["type"] == "sticker_animation"
    assert text["extra_material_refs"] == [material["id"]]

    {:ok, fade_in} = TextAnimations.fetch("fade_in")

    assert [
             %{
               "id" => effect_id,
               "resource_id" => resource_id,
               "type" => "in",
               "material_type" => "sticker",
               "start" => 0,
               "duration" => 500_000
             }
           ] = material["animations"]

    assert effect_id == fade_in.effect_id
    assert resource_id == fade_in.resource_id
  end

  test "intro and outro share one material; the outro ends with the clip" do
    assert {:ok, _} = animate("txt", "fade_in")
    assert {:ok, _} = animate("txt", "fade_out")

    {materials, text} = state()
    assert [material] = materials["material_animations"]
    assert length(text["extra_material_refs"]) == 1

    out = Enum.find(material["animations"], &(&1["type"] == "out"))
    assert out["duration"] == 1_600_000
    assert out["start"] == 3_000_000 - 1_600_000
  end

  test "setting another intro replaces the first one" do
    assert {:ok, _} = animate("txt", "fade_in")
    assert {:ok, _} = animate("txt", "slide_up")

    {%{"material_animations" => [material]}, _} = state()
    {:ok, slide_up} = TextAnimations.fetch("slide_up")
    assert [%{"type" => "in", "id" => id}] = material["animations"]
    assert id == slide_up.effect_id
  end

  test "the duration is capped at the clip length" do
    assert {:ok, _} = animate("txt", "typewriter", %{"duration_ms" => 10_000})

    {%{"material_animations" => [material]}, _} = state()
    assert [%{"duration" => 3_000_000, "start" => 0}] = material["animations"]
  end

  test "errors are reported, not raised" do
    assert {:error, msg} = animate("vid", "fade_in")
    assert msg =~ "only work on text clips"

    assert {:error, msg} = animate("txt", "explode")
    assert msg =~ "Unknown animation"
    assert msg =~ "fade_in"

    assert {:error, msg} = animate("txt", "fade_in", %{"duration_ms" => 0})
    assert msg =~ "duration_ms"

    assert {:error, msg} = AddTextAnimation.execute(%{"project_id" => @project})
    assert msg =~ "Missing required arguments"
  end

  test "list_text_animations names intros and outros with their default length" do
    assert {:ok, text} = ListTextAnimations.execute(%{})
    assert text =~ "Intro animations:"
    assert text =~ "fade_in (default 500ms)"
    assert text =~ "Outro animations:"
    assert text =~ "fade_out (default 1600ms)"
  end
end
