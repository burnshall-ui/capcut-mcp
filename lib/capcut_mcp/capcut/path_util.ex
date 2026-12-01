defmodule CapcutMcp.CapCut.PathUtil do
  @moduledoc """
  Path and filename conventions matching what CapCut itself writes into
  `root_meta_info.json`.

  * **Windows:** forward slashes for `draft_fold_path` / `draft_root_path`,
    and a forward-slash folder plus a single backslash before
    `draft_content.json` for `draft_json_file`. `Path.join/2` on Windows can
    mix separators — those hybrid paths confuse CapCut's startup validator —
    so anything we write must go through these helpers.
  * **macOS:** plain forward slashes everywhere, and new drafts are stored as
    `draft_info.json`.

  The platform defaults to the host (`host_platform/0`) but can be passed
  explicitly so both conventions are testable on any machine. Linux has no
  CapCut; it follows the Windows conventions so CI behaves like the main
  platform.
  """

  @typedoc "Whose on-disk conventions to follow."
  @type platform :: :windows | :macos

  @doc "The platform convention for the machine this server runs on."
  @spec host_platform() :: platform()
  def host_platform do
    case :os.type() do
      {:unix, :darwin} -> :macos
      _ -> :windows
    end
  end

  @doc """
  The draft file name CapCut uses for a newly created project.

      iex> CapcutMcp.CapCut.PathUtil.draft_filename(:windows)
      "draft_content.json"

      iex> CapcutMcp.CapCut.PathUtil.draft_filename(:macos)
      "draft_info.json"
  """
  @spec draft_filename(platform()) :: String.t()
  def draft_filename(platform \\ host_platform())
  def draft_filename(:windows), do: "draft_content.json"
  def draft_filename(:macos), do: "draft_info.json"

  @doc """
  Converts every backslash in `path` to a forward slash.

  Idempotent for paths that already use forward slashes.

      iex> CapcutMcp.CapCut.PathUtil.to_forward("C:\\\\Users\\\\u\\\\Projects")
      "C:/Users/u/Projects"

      iex> CapcutMcp.CapCut.PathUtil.to_forward("C:/already/forward")
      "C:/already/forward"
  """
  @spec to_forward(String.t()) :: String.t()
  def to_forward(path) when is_binary(path), do: String.replace(path, "\\", "/")

  @doc """
  Builds the `draft_json_file` manifest value the way CapCut writes it.

      iex> CapcutMcp.CapCut.PathUtil.draft_json_file("C:/Users/u/Projects/MyClip", :windows)
      "C:/Users/u/Projects/MyClip\\\\draft_content.json"

      iex> CapcutMcp.CapCut.PathUtil.draft_json_file("/Users/u/Movies/MyClip", :macos)
      "/Users/u/Movies/MyClip/draft_info.json"
  """
  @spec draft_json_file(String.t(), platform()) :: String.t()
  def draft_json_file(fold_path, platform \\ host_platform())

  def draft_json_file(fold_path, :windows) when is_binary(fold_path) do
    to_forward(fold_path) <> "\\" <> draft_filename(:windows)
  end

  def draft_json_file(fold_path, :macos) when is_binary(fold_path) do
    to_forward(fold_path) <> "/" <> draft_filename(:macos)
  end

  @doc "Builds the `draft_cover` path — forward-slash, under the project folder."
  @spec draft_cover(String.t()) :: String.t()
  def draft_cover(fold_path) when is_binary(fold_path) do
    to_forward(fold_path) <> "/draft_cover.jpg"
  end
end
