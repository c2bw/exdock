defmodule Exdock.Protocol.Message do
  @moduledoc """
  Constructors and validators for protocol-v4 map payloads.

  Wire payloads intentionally contain no server-owned structs and no executable
  module/function references. Atom conversion is restricted to this static
  command table after validation.
  """

  alias Exdock.Protocol.Command

  @type command_kind :: String.t()

  @spec command_kinds() :: [command_kind()]
  def command_kinds, do: Command.kinds()

  @spec command(String.t(), atom() | String.t(), list()) :: map()
  def command(id, kind, args) when is_binary(id) and is_list(args) do
    case Command.external(kind) do
      {:ok, kind} ->
        if Command.valid_args?(kind, args) do
          %{"id" => id, "kind" => kind, "args" => args}
        else
          raise ArgumentError, "invalid arguments for agent command: #{inspect(kind)}"
        end

      :error ->
        raise ArgumentError, "unsupported agent command: #{inspect(kind)}"
    end
  end

  @spec valid_command?(term()) :: boolean()
  def valid_command?(payload), do: match?({:ok, _decoded}, Command.decode(payload))

  @spec result(String.t(), command_kind(), String.t(), term(), term()) :: map()
  def result(id, kind, node, data, error)
      when is_binary(id) and is_binary(kind) and is_binary(node) do
    true = Command.valid_kind?(kind)
    %{"id" => id, "kind" => kind, "node" => node, "data" => data, "error" => error}
  end

  @spec valid_result?(term()) :: boolean()
  def valid_result?(%{"id" => id, "kind" => kind, "node" => node, "data" => _data, "error" => _error}),
    do: is_binary(id) and id != "" and Command.valid_kind?(kind) and is_binary(node) and node != ""

  def valid_result?(_payload), do: false

  @spec progress(String.t(), command_kind(), String.t(), term()) :: map()
  def progress(id, kind, node, data)
      when is_binary(id) and is_binary(kind) and is_binary(node) do
    true = Command.valid_kind?(kind)
    %{"id" => id, "kind" => kind, "node" => node, "data" => data}
  end

  @spec valid_progress?(term()) :: boolean()
  def valid_progress?(%{"id" => id, "kind" => kind, "node" => node, "data" => _data}),
    do: is_binary(id) and id != "" and Command.valid_kind?(kind) and is_binary(node) and node != ""

  def valid_progress?(_payload), do: false

  @spec resource_sample(String.t(), String.t(), term()) :: map()
  def resource_sample(node, container_id, sample)
      when is_binary(node) and is_binary(container_id),
      do: %{"node" => node, "container_id" => container_id, "sample" => sample}

  @spec valid_resource_sample?(term()) :: boolean()
  def valid_resource_sample?(%{"node" => node, "container_id" => id, "sample" => _sample}),
    do: is_binary(node) and node != "" and is_binary(id) and id != ""

  def valid_resource_sample?(_payload), do: false

  @change_statuses ~w(live down resync change)

  @doc "Turns the live Docker updates of an agent on or off."
  @spec docker_events(boolean(), boolean()) :: map()
  def docker_events(enabled, retrieve_resources) when is_boolean(enabled) and is_boolean(retrieve_resources),
    do: %{"enabled" => enabled, "retrieve_resources" => retrieve_resources}

  @spec valid_docker_events?(term()) :: boolean()
  def valid_docker_events?(%{"enabled" => enabled, "retrieve_resources" => resources}),
    do: is_boolean(enabled) and is_boolean(resources)

  def valid_docker_events?(_payload), do: false

  @doc """
  Reports the state of the live Docker updates of an agent.

  - `live`: the event stream is open, the server needs one full refresh
  - `down`: the event stream is closed
  - `resync`: too much changed at once, the server needs a full refresh
  - `change`: the containers and images that changed
  """
  @spec docker_change(String.t(), String.t(), map() | nil) :: map()
  def docker_change(node, status, changes \\ nil) when is_binary(node) and status in @change_statuses,
    do: %{"node" => node, "status" => status, "changes" => changes}

  @spec valid_docker_change?(term()) :: boolean()
  def valid_docker_change?(%{"node" => node, "status" => "change", "changes" => changes}),
    do: is_binary(node) and node != "" and valid_changes?(changes)

  def valid_docker_change?(%{"node" => node, "status" => status, "changes" => nil}),
    do: is_binary(node) and node != "" and status in ["live", "down", "resync"]

  def valid_docker_change?(_payload), do: false

  defp valid_changes?(%{
         "containers" => containers,
         "images" => images,
         "removed_containers" => removed_containers,
         "removed_images" => removed_images
       }),
       do: is_list(containers) and is_list(images) and ids?(removed_containers) and ids?(removed_images)

  defp valid_changes?(_changes), do: false

  defp ids?(ids), do: is_list(ids) and Enum.all?(ids, &(is_binary(&1) and &1 != ""))
end
