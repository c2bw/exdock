defmodule Exdock.ClientLib.Container.Stats do
  @moduledoc """
  Samples the running containers once, for the periodic statistics.

  Docker measures the CPU for about a second before it answers, so the containers
  are read side by side. A container that stops meanwhile is left out.
  """

  alias Exdock.ClientLib.Container.{Resources, SnapshotMapper}
  alias Exdock.ClientLib.Utils
  alias Exdock.Docker
  alias Exdock.Docker.Error
  alias Exdock.Protocol.Value

  # Fewer than the 50 connections of the HTTP pool, which commands need as well.
  @concurrency 24

  @spec sample_all(Docker.Engine.connection()) :: {:ok, [map()]} | {:error, Error.t()}
  def sample_all(conn) do
    case Docker.Local.Container.list(conn, false) do
      {:ok, summaries} ->
        samples =
          summaries
          |> Enum.map(&SnapshotMapper.from_summary/1)
          |> Enum.filter(& &1.is_running)
          |> Task.async_stream(&sample(conn, &1), max_concurrency: @concurrency, ordered: false, timeout: :infinity)
          |> Enum.flat_map(fn {:ok, samples} -> samples end)

        {:ok, samples}

      {:error, error} ->
        {:error, Utils.docker_error(:container_list, error)}
    end
  end

  defp sample(conn, %{id: id, name: name}) do
    with {:ok, response} <- Resources.get_resources(conn, id),
         {:ok, sample} <- compact(Value.encode(response)) do
      [%{"id" => id, "name" => name, "sample" => sample}]
    else
      _stopped_or_unreadable -> []
    end
  end

  @doc "Keeps what the server reads. The whole response is several times as large."
  @spec compact(term()) :: {:ok, map()} | :error
  def compact(
        %{
          "cpu_stats" => %{"system_cpu_usage" => system} = cpu,
          "precpu_stats" => %{"system_cpu_usage" => previous_system} = previous_cpu,
          "memory_stats" => %{"usage" => usage} = memory
        } = response
      )
      when is_integer(system) and is_integer(previous_system) and is_integer(usage) do
    {:ok,
     %{
       "read" => response["read"],
       "cpu_stats" => compact_cpu(cpu),
       "precpu_stats" => compact_cpu(previous_cpu),
       "memory_stats" => %{
         "usage" => usage,
         "limit" => memory["limit"],
         "stats" => take(memory["stats"], ["inactive_file", "total_inactive_file"])
       },
       "blkio_stats" => take(response["blkio_stats"], ["io_service_bytes_recursive"]),
       "networks" => compact_networks(response["networks"]),
       "pids_stats" => take(response["pids_stats"], ["current"])
     }}
  end

  # Docker answers without these numbers when the container is not running.
  def compact(_response), do: :error

  defp compact_cpu(cpu) do
    %{
      "cpu_usage" => take(cpu["cpu_usage"], ["total_usage"]),
      "system_cpu_usage" => cpu["system_cpu_usage"],
      "online_cpus" => cpu["online_cpus"],
      "throttling_data" => take(cpu["throttling_data"], ["throttled_time"])
    }
  end

  # Containers on the network of the host have no network of their own.
  defp compact_networks(networks) when is_map(networks),
    do: Map.new(networks, fn {name, network} -> {name, take(network, ["rx_bytes", "tx_bytes"])} end)

  defp compact_networks(_networks), do: nil

  defp take(map, keys) when is_map(map), do: Map.take(map, keys)
  defp take(_missing, _keys), do: %{}
end
