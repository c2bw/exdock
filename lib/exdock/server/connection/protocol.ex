defmodule Exdock.Server.Connection.Protocol do
  @moduledoc """
  Validates decoded agent payloads and turns them into wire DTOs.

  NodeWire owns framing and decoding. Translation to server job and state
  messages happens after this step, so no server struct crosses the transport.
  """

  alias Exdock.Protocol.Snapshot.{Container, Image}
  alias Exdock.Protocol.Message
  alias Exdock.Protocol.Messages.{ContainerStats, DockerChange}
  alias Exdock.NodeId
  alias Exdock.Server.Connection.WireMessage

  @spec validate_payload(:progress | :result | :resource_sample | :docker_change | :container_stats, term()) ::
          {:ok, WireMessage.t()} | {:error, term()}
  def validate_payload(:progress, payload) do
    if Message.valid_progress?(payload), do: progress_message(payload), else: {:error, :invalid_progress}
  end

  def validate_payload(:result, payload) do
    if Message.valid_result?(payload), do: result_message(payload), else: {:error, :invalid_result}
  end

  def validate_payload(:resource_sample, payload) do
    if Message.valid_resource_sample?(payload), do: resource_message(payload), else: {:error, :invalid_sample}
  end

  def validate_payload(:docker_change, payload) do
    if Message.valid_docker_change?(payload), do: change_message(payload), else: {:error, :invalid_docker_change}
  end

  def validate_payload(:container_stats, payload) do
    if Message.valid_container_stats?(payload), do: stats_message(payload), else: {:error, :invalid_container_stats}
  end

  defp progress_message(%{"id" => id, "kind" => kind, "node" => node, "data" => data}) do
    with {:ok, node} <- NodeId.normalize(node) do
      {:ok, WireMessage.progress(id, kind, node, data)}
    end
  end

  defp result_message(%{"id" => id, "kind" => kind, "node" => node, "data" => data, "error" => error}) do
    with {:ok, node} <- NodeId.normalize(node),
         {:ok, decoded_data} <- decode_result_data(kind, data) do
      {:ok, WireMessage.result(id, kind, node, decoded_data, error)}
    end
  end

  defp decode_result_data("node_refresh", %{"containers" => containers, "images" => images}) do
    with {:ok, containers} <- decode_result_set(containers, &Container.from_wire/1),
         {:ok, images} <- decode_result_set(images, &Image.from_wire/1) do
      {:ok, {containers, images}}
    else
      _invalid -> {:error, :invalid_node_refresh_result}
    end
  end

  defp decode_result_data("node_refresh", _data), do: {:error, :invalid_node_refresh_result}
  defp decode_result_data(_kind, data), do: {:ok, data}

  defp decode_result_set(%{"ok" => values, "errored" => errors}, decoder)
       when is_list(values) and is_list(errors) do
    with {:ok, values} <- decode_values(values, decoder),
         {:ok, errors} <- decode_values(errors, &decode_error(&1, decoder)) do
      {:ok, %{ok: values, errored: errors}}
    end
  end

  defp decode_result_set(_payload, _decoder), do: {:error, :invalid_result_set}

  defp decode_values(values, decoder) do
    Exdock.Result.traverse(values, decoder)
  end

  defp decode_error({error, value}, decoder) when is_map(value),
    do: decoder.(value) |> map_decoded_error(error)

  defp decode_error(error, _decoder), do: {:ok, error}

  defp resource_message(%{"node" => node, "container_id" => id, "sample" => sample}) do
    with {:ok, node} <- NodeId.normalize(node) do
      {:ok, WireMessage.resource_sample(node, id, sample)}
    end
  end

  defp stats_message(%{"node" => node, "samples" => samples}) do
    with {:ok, node} <- NodeId.normalize(node) do
      samples = Enum.map(samples, &%{id: &1["id"], name: &1["name"], sample: &1["sample"]})
      {:ok, WireMessage.container_stats(node, %ContainerStats{node: node, samples: samples})}
    end
  end

  @change_statuses %{"live" => :live, "down" => :down, "resync" => :resync}

  defp change_message(%{"node" => node, "status" => "change", "changes" => changes}) do
    with {:ok, node} <- NodeId.normalize(node),
         {:ok, containers} <- decode_values(changes["containers"], &Container.from_wire/1),
         {:ok, images} <- decode_values(changes["images"], &Image.from_wire/1) do
      change = %DockerChange{
        node: node,
        status: :change,
        containers: containers,
        images: images,
        removed_containers: changes["removed_containers"],
        removed_images: changes["removed_images"]
      }

      {:ok, WireMessage.docker_change(node, change)}
    end
  end

  defp change_message(%{"node" => node, "status" => status}) do
    with {:ok, node} <- NodeId.normalize(node) do
      {:ok, WireMessage.docker_change(node, %DockerChange{node: node, status: Map.fetch!(@change_statuses, status)})}
    end
  end

  defp map_decoded_error({:ok, value}, error), do: {:ok, {error, value}}
  defp map_decoded_error({:error, _reason} = result, _error), do: result
end
