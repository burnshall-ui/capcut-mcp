defmodule CapcutMcp.CapCut.Reader do
  @moduledoc """
  Reads CapCut project metadata and draft content from the local filesystem.

  ## Telemetry

  Every successful `read_draft/1` call emits:

    * `[:capcut_mcp, :draft, :schema_version]`
      * **measurements**: `%{count: 1}`
      * **metadata**: `%{version: String.t() | nil, supported: boolean()}`

  `list_projects/1` additionally emits:

    * `[:capcut_mcp, :meta, :rejected]`
      * **measurements**: `%{count: 1}`
      * **metadata**: `%{reason: :path_outside_root, path: String.t()}`

  The schema event fires for both supported and unsupported versions so
  attached handlers can build an audit trail of which CapCut schema versions
  show up in the wild. Unsupported or missing versions are additionally logged
  at `:warning` level — the server continues to read the draft and return it
  to the caller.

  The `meta/rejected` event fires once per skipped `root_meta_info.json` entry
  whose `draft_fold_path` resolves outside the configured root. This guards
  against a corrupt or malicious meta file causing the server to read or
  write arbitrary paths on disk.
  """

  require Logger

  alias CapcutMcp.CapCut.ProjectMeta

  @supported_versions ~w(163.0.0 164.0.0)

  @doc "Reads all project metadata from root_meta_info.json"
  @spec list_projects(String.t()) ::
          {:ok, [ProjectMeta.t()]}
          | {:error, File.posix() | :invalid_root_meta | Jason.DecodeError.t()}
  def list_projects(root_path) do
    meta_file = Path.join(root_path, "root_meta_info.json")

    with {:ok, content} <- File.read(meta_file),
         {:ok, %{} = data} <- Jason.decode(content) do
      expanded_root = Path.expand(root_path)

      projects =
        case data["all_draft_store"] do
          entries when is_list(entries) ->
            Enum.flat_map(entries, &decode_entry(&1, expanded_root))

          _ ->
            []
        end

      {:ok, projects}
    else
      # Valid JSON but not an object: treat like a broken file, don't crash.
      {:ok, _} -> {:error, :invalid_root_meta}
      {:error, _} = error -> error
    end
  end

  defp decode_entry(
         %{"draft_id" => id, "draft_name" => name, "draft_fold_path" => path} = draft,
         expanded_root
       )
       when is_binary(id) and is_binary(name) and is_binary(path) do
    if path_under_root?(path, expanded_root) do
      [
        %ProjectMeta{
          id: id,
          name: name,
          path: path,
          modified_at: parse_ts(draft["tm_draft_modified"]),
          duration_ms: parse_duration(draft["tm_duration"]),
          json_file: draft_basename(draft["draft_json_file"])
        }
      ]
    else
      emit_rejected(path)
      []
    end
  end

  defp decode_entry(_incomplete, _expanded_root), do: []

  # Windows filesystems are case-insensitive, and Path.expand normalizes to `/`
  # but root_meta_info.json can store either separator. Normalize both sides
  # (case and separator) before comparing, so a config with `CAPCUT_PATH=C:\…`
  # doesn't silently reject draft entries written as `c:\…`.
  @doc false
  @spec path_under_root?(String.t(), String.t()) :: boolean()
  def path_under_root?(path, expanded_root) do
    expanded = path |> Path.expand() |> normalize_for_compare()
    root = normalize_for_compare(expanded_root)

    expanded == root or String.starts_with?(expanded, root <> "/")
  end

  defp normalize_for_compare(path) do
    normalized = String.replace(path, "\\", "/")
    if windows?(), do: String.downcase(normalized), else: normalized
  end

  defp windows?, do: match?({:win32, _}, :os.type())

  defp emit_rejected(path) do
    Logger.warning(
      "root_meta_info.json references draft_fold_path outside of CAPCUT_PATH — " <>
        "ignoring: #{inspect(path)}"
    )

    :telemetry.execute(
      [:capcut_mcp, :meta, :rejected],
      %{count: 1},
      %{reason: :path_outside_root, path: path}
    )
  end

  @draft_files ~w(draft_content.json draft_info.json)

  @doc """
  Returns which draft file a project folder actually uses, or `nil`.

  Windows CapCut stores the timeline in `draft_content.json`, macOS CapCut in
  `draft_info.json`, and some projects carry both. The manifest's
  `draft_json_file` says which one CapCut itself loads, so pass its basename
  as `preferred` (see `ProjectMeta.json_file`). It is only honoured when it
  names one of the two known files and that file exists; otherwise
  `draft_content.json` wins over `draft_info.json`.
  """
  @spec draft_file(String.t(), String.t() | nil) :: String.t() | nil
  def draft_file(draft_path, preferred \\ nil) do
    candidates =
      if preferred in @draft_files,
        do: [preferred | List.delete(@draft_files, preferred)],
        else: @draft_files

    Enum.find(candidates, &File.regular?(Path.join(draft_path, &1)))
  end

  @doc """
  Reads the draft JSON (`draft_content.json` or `draft_info.json`, see
  `draft_file/2`) for a given project folder path.

  On success the decoded draft map is returned and a
  `[:capcut_mcp, :draft, :schema_version]` telemetry event is emitted. If the
  draft's `new_version` field is missing or not in `supported_versions/0` a
  warning is logged; the call still succeeds so the caller can attempt best-effort
  reads against newer CapCut releases. Returns `{:error, :enoent}` when the
  folder has neither file.
  """
  @spec read_draft(String.t(), String.t() | nil) ::
          {:ok, map()} | {:error, File.posix() | :invalid_draft | Jason.DecodeError.t()}
  def read_draft(draft_path, preferred \\ nil) do
    with file when is_binary(file) <- draft_file(draft_path, preferred) || {:error, :enoent},
         {:ok, content} <- File.read(Path.join(draft_path, file)),
         {:ok, draft} when is_map(draft) <- Jason.decode(content) do
      emit_schema_version(draft)
      {:ok, draft}
    else
      {:ok, _not_an_object} -> {:error, :invalid_draft}
      {:error, _} = error -> error
    end
  end

  @doc """
  Returns the list of CapCut schema versions this server has been tested against.
  """
  @spec supported_versions() :: [String.t()]
  def supported_versions, do: @supported_versions

  defp emit_schema_version(draft) do
    version = draft["new_version"]
    supported = version in @supported_versions

    if not supported do
      Logger.warning(
        "CapCut schema version #{inspect(version)} untested " <>
          "(supported: #{Enum.join(@supported_versions, ", ")}). " <>
          "Proceeding anyway; file a report if something looks off."
      )
    end

    :telemetry.execute(
      [:capcut_mcp, :draft, :schema_version],
      %{count: 1},
      %{version: version, supported: supported}
    )
  end

  # `draft_json_file` holds a full path with either separator; only the file
  # name matters (and is later checked against the two known names).
  defp draft_basename(path) when is_binary(path) do
    path |> String.replace("\\", "/") |> Path.basename()
  end

  defp draft_basename(_), do: nil

  defp parse_duration(nil), do: 0
  defp parse_duration(duration) when is_number(duration), do: duration |> trunc() |> div(1000)
  defp parse_duration(_), do: 0

  defp parse_ts(ts) when is_integer(ts) and ts >= 0, do: ts
  defp parse_ts(_), do: nil
end
