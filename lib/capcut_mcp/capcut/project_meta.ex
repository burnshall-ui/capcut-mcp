defmodule CapcutMcp.CapCut.ProjectMeta do
  @moduledoc """
  Metadata for a single CapCut draft project as discovered in `root_meta_info.json`.

  Fields:
  - `:id` — unique project identifier (required)
  - `:name` — human-readable project name (required)
  - `:path` — absolute filesystem path to the draft directory (required)
  - `:modified_at` — last modification timestamp in microseconds (optional)
  - `:duration_ms` — total timeline duration in milliseconds (optional)
  - `:json_file` — basename of the manifest's `draft_json_file`, i.e. which
    draft file CapCut loads for this project (optional)
  """

  @type t :: %__MODULE__{
          id: String.t(),
          name: String.t(),
          path: String.t(),
          modified_at: integer() | nil,
          duration_ms: integer() | nil,
          json_file: String.t() | nil
        }

  @enforce_keys [:id, :name, :path]
  defstruct [:id, :name, :path, :modified_at, :duration_ms, :json_file]
end
