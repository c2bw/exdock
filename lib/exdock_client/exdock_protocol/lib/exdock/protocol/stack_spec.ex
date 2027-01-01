defmodule Exdock.Protocol.StackSpec do
  @moduledoc """
  Wire contract for one Compose stack sent from the server to an agent.

  The server and the agent both validate this shape. Project names and file
  paths become directories on a Docker host, so neither side relies on the
  other having rejected an unsafe value.
  """

  @project_pattern ~r/\A[a-z0-9][a-z0-9_-]*\z/
  @max_project_length 63
  @max_path_length 1024
  @compose_files ["compose.yaml", "compose.yml", "docker-compose.yml", "docker-compose.yaml"]
  @override_files [
    "compose.override.yaml",
    "compose.override.yml",
    "docker-compose.override.yml",
    "docker-compose.override.yaml"
  ]
  # `Exdock.Wire.Limits` derives the largest message of a connection from this.
  @max_bytes 64 * 1024 * 1024
  # What agents without the capability `stacks.large.v1` accept.
  @basic_max_bytes 12 * 1024 * 1024

  @type file :: %{required(String.t()) => String.t() | boolean()}
  @type t :: %{required(String.t()) => String.t() | boolean() | [file()] | [String.t()]}

  @spec compose_files() :: [String.t()]
  def compose_files, do: @compose_files

  @spec override_files() :: [String.t()]
  def override_files, do: @override_files

  @doc """
  Failure an agent reports when a stack's containers belong to someone else.

  Only the agent can check this at the moment of the deployment. What the server
  knows about a node is always a little old.
  """
  @spec foreign_containers() :: String.t()
  def foreign_containers, do: "Containers of this stack exist that Exdock did not deploy"

  @spec max_bytes() :: pos_integer()
  def max_bytes, do: @max_bytes

  @doc "Returns whether only agents that offer `stacks.large.v1` accept this stack."
  @spec large?(t()) :: boolean()
  def large?(%{"files" => files}), do: total_bytes(files) > @basic_max_bytes

  @doc "Builds the wire representation of one file."
  @spec file(String.t(), binary(), keyword()) :: file()
  def file(path, content, opts \\ []) when is_binary(path) and is_binary(content) do
    %{
      "path" => path,
      "content" => content,
      "executable" => Keyword.get(opts, :executable, false)
    }
  end

  @doc """
  Builds the wire representation of a stack.

    * `:held` lists services that stay as they are because a user stopped them
    * `:pull` lists services whose image tag is checked for a newer build
    * `:recreate` lists services to replace even when nothing changed
    * `:adopt` allows replacing containers that Exdock never deployed
    * `:redact` lists secret values the agent must never report back
  """
  @spec new(String.t(), [file()], keyword()) :: t()
  def new(project, files, opts \\ []) when is_binary(project) and is_list(files) do
    %{
      "project" => project,
      "files" => files,
      "held" => Keyword.get(opts, :held, []),
      "pull" => Keyword.get(opts, :pull, []),
      "recreate" => Keyword.get(opts, :recreate, []),
      "adopt" => Keyword.get(opts, :adopt, false),
      "redact" => Keyword.get(opts, :redact, [])
    }
  end

  @spec valid?(term()) :: boolean()
  def valid?(%{"project" => project, "files" => [_ | _] = files} = spec) do
    valid_project?(project) and Enum.all?(["held", "pull", "recreate"], &services?(spec[&1])) and
      is_boolean(spec["adopt"]) and strings?(spec["redact"]) and Enum.all?(files, &valid_file?/1) and unique_paths?(files) and
      total_bytes(files) <= @max_bytes
  end

  def valid?(_spec), do: false

  @spec valid_project?(term()) :: boolean()
  def valid_project?(project) when is_binary(project),
    do: byte_size(project) <= @max_project_length and Regex.match?(@project_pattern, project)

  def valid_project?(_project), do: false

  @doc "Returns whether a path stays inside the stack folder on every host."
  @spec safe_path?(term()) :: boolean()
  def safe_path?(path) when is_binary(path) and path != "" and byte_size(path) <= @max_path_length do
    String.valid?(path) and not String.contains?(path, ["\0", "\\", "\n", "\r"]) and
      path |> String.split("/") |> Enum.all?(&(&1 not in ["", ".", ".."]))
  end

  def safe_path?(_path), do: false

  @spec total_bytes([file()]) :: non_neg_integer()
  def total_bytes(files), do: Enum.reduce(files, 0, &(byte_size(&1["content"]) + &2))

  defp valid_file?(%{"path" => path, "content" => content, "executable" => executable})
       when is_binary(content) and is_boolean(executable),
       do: safe_path?(path)

  defp valid_file?(_file), do: false

  # Service names end up as command arguments, so none may look like an option.
  defp services?(names), do: strings?(names) and Enum.all?(names, &Regex.match?(~r/\A[A-Za-z0-9_][A-Za-z0-9._-]*\z/, &1))
  defp strings?(values), do: is_list(values) and Enum.all?(values, &is_binary/1)

  defp unique_paths?(files) do
    paths = Enum.map(files, & &1["path"])
    length(Enum.uniq(paths)) == length(paths)
  end
end
