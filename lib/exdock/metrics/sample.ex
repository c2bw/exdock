defmodule Exdock.Metrics.Sample do
  @moduledoc "Turns one Docker stats sample into a point of the metrics database."

  alias Exdock.Domain.Container.Resources.Record
  alias Exdock.Metrics
  alias Exdock.Protocol.Messages.ContainerStats

  @type point :: {String.t(), map(), keyword()}

  @max_clock_difference_seconds 300

  @spec point(String.t(), ContainerStats.sample(), Record.t(), DateTime.t()) :: point()
  def point(node, %{id: id, name: name, sample: sample}, %Record{} = record, %DateTime{} = received_at) do
    tags = %{"node" => node, "container" => name, "container_id" => id}
    {Metrics.measurement(), fields(sample, record), tags: tags, timestamp: time(record.time, received_at)}
  end

  # Docker's own time gives exact rates. The clock of a host can be wrong, though, and
  # the points would then be missing from the charts.
  defp time(time, received_at) do
    if abs(DateTime.diff(received_at, time)) <= @max_clock_difference_seconds, do: time, else: received_at
  end

  # A field without a value is left out: TempoDB takes the type from the first one.
  defp fields(sample, record) do
    cache = cache(sample["memory_stats"]["stats"], record.used_memory)

    %{
      "cpu_percent" => record.cpu_usage * 1.0,
      "cpu_time_ns" => sample["cpu_stats"]["cpu_usage"]["total_usage"],
      "cpu_throttled_ns" => sample["cpu_stats"]["throttling_data"]["throttled_time"],
      "cpu_count" => record.cpu_count,
      "memory_used_bytes" => record.used_memory - (cache || 0),
      "memory_cache_bytes" => cache,
      "memory_limit_bytes" => record.available_memory,
      "disk_read_bytes" => record.io.read,
      "disk_write_bytes" => record.io.write,
      "network_rx_bytes" => if(is_map(sample["networks"]), do: record.net.rx),
      "network_tx_bytes" => if(is_map(sample["networks"]), do: record.net.tx),
      "pids" => sample["pids_stats"]["current"]
    }
    |> Map.filter(fn {_name, value} -> is_number(value) end)
  end

  # The same as `docker stats`: cgroup v1 has the first name, v2 the second.
  defp cache(%{"total_inactive_file" => cache}, used) when is_integer(cache) and cache <= used, do: cache
  defp cache(%{"inactive_file" => cache}, used) when is_integer(cache) and cache <= used, do: cache
  defp cache(_stats, _used), do: nil
end
