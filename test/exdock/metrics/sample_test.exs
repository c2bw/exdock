defmodule Exdock.Metrics.SampleTest do
  use ExUnit.Case, async: true

  alias Exdock.Domain.Container.Resources.Record
  alias Exdock.Metrics
  alias Exdock.Metrics.Sample
  alias Exdock.TestSupport.DockerStats

  @now ~U[2026-12-25 12:00:00.000000Z]

  test "stores every field of the catalog" do
    {"container", fields, opts} = point(DockerStats.sample(@now))

    assert fields == %{
             "cpu_percent" => 40.0,
             "cpu_time_ns" => 3_000,
             "cpu_throttled_ns" => 7,
             "cpu_count" => 4,
             "memory_used_bytes" => 600,
             "memory_cache_bytes" => 400,
             "memory_limit_bytes" => 8_000,
             "pids" => 5,
             "disk_read_bytes" => 11,
             "disk_write_bytes" => 22,
             "network_rx_bytes" => 101,
             "network_tx_bytes" => 202
           }

    assert Enum.sort(Map.keys(fields)) == Metrics.fields() |> Enum.map(& &1.name) |> Enum.sort()
    assert opts == [tags: %{"node" => "node", "container" => "web", "container_id" => "id"}, timestamp: @now]
  end

  test "leaves out what Docker does not report" do
    sample = DockerStats.sample(@now, %{"networks" => nil, "pids_stats" => %{}, "memory_stats" => %{"usage" => 9, "limit" => 10}})
    {"container", fields, _opts} = point(sample)

    assert fields["memory_used_bytes"] == 9
    for name <- ~w(network_rx_bytes network_tx_bytes pids memory_cache_bytes), do: refute(Map.has_key?(fields, name))
  end

  test "does not trust the clock of a host that is far off" do
    {_, _, opts} = point(DockerStats.sample(DateTime.add(@now, -2, :second)))
    assert opts[:timestamp] == DateTime.add(@now, -2, :second)
    {_, _, opts} = point(DockerStats.sample(DateTime.add(@now, 2, :hour)))
    assert opts[:timestamp] == @now
  end

  defp point(sample), do: Sample.point("node", %{id: "id", name: "web", sample: sample}, Record.new(sample), @now)
end
