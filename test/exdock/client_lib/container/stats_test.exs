defmodule Exdock.ClientLib.Container.StatsTest do
  use ExUnit.Case, async: true

  alias Exdock.ClientLib.Container.Stats
  alias Exdock.Domain.Container.Resources.Record
  alias Exdock.TestSupport.DockerStats

  @now ~U[2026-12-25 12:00:00Z]

  test "drops what the server does not read, without changing the result" do
    sample = DockerStats.sample(@now)
    large = sample |> Map.put("storage_stats", %{}) |> put_in(["memory_stats", "stats", "pgfault"], 1)

    assert {:ok, compact} = Stats.compact(large)
    refute Map.has_key?(compact, "storage_stats")
    assert compact["memory_stats"] == sample["memory_stats"]
    assert compact["pids_stats"] == sample["pids_stats"]
    assert Record.new(compact) == Record.new(sample)
  end

  test "accepts a container on the network of the host" do
    assert {:ok, %{"networks" => nil}} = Stats.compact(DockerStats.sample(@now, %{"networks" => nil}))
  end

  test "skips a container that stopped" do
    assert :error = Stats.compact(DockerStats.sample(@now, %{"memory_stats" => %{}}))
    assert :error = Stats.compact(DockerStats.sample(@now, %{"precpu_stats" => %{"cpu_usage" => %{}, "system_cpu_usage" => nil}}))
  end
end
