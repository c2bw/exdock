defmodule Exdock.Server.State.ClientMessages.ContainerStatsTest do
  use Exdock.Server.State.ClientMessagesCase, async: false

  alias Exdock.Domain.UserSettings
  alias Exdock.Protocol.Messages
  alias Exdock.Protocol.Messages.JobResult
  alias Exdock.Server.Jobs.{Job, Result}
  alias Exdock.Server.State.ClientMessages.ContainerStats
  alias Exdock.Server.State.MetricsCollection
  alias Exdock.Server.State.Storage
  alias Exdock.TestSupport.DockerStats

  @now ~U[2026-12-25 12:00:00.000000Z]

  test "updates the containers on the pages and stores one point for each" do
    state = state(true)
    message = stats([{"web-1", "web", DockerStats.sample(@now)}, {"new-1", "new", DockerStats.sample(@now)}])

    assert {updated, [{:store_metrics, points}, {:broadcast, :containers, _opts}]} = ContainerStats.reduce(state, message, @now)
    assert updated.revision > (state.revision || 0)
    assert find(updated, "web").extended.resources.rates.cpu_usage == 40.0
    assert find(updated, "db") == find(state, "db")

    # A container that Exdock does not list yet has a history from the start.
    assert Enum.map(points, fn {"container", _fields, opts} -> opts[:tags]["container"] end) == ["web", "new"]
  end

  test "one unreadable sample does not cost the others" do
    message = stats([{"web-1", "web", DockerStats.sample(@now, %{"read" => "?"})}, {"db-1", "db", DockerStats.sample(@now)}])

    ExUnit.CaptureLog.capture_log(fn ->
      assert {_state, [{:store_metrics, [_db]}, _broadcast]} = ContainerStats.reduce(state(true), message, @now)
    end)
  end

  test "a late round is ignored after the setting was turned off" do
    state = state(false)
    assert {^state, []} = ContainerStats.reduce(state, stats([{"web-1", "web", DockerStats.sample(@now)}]), @now)
  end

  test "the last numbers disappear when the setting is turned off" do
    on = state(true)
    {measured, _effects} = ContainerStats.reduce(on, stats([{"web-1", "web", DockerStats.sample(@now)}]), @now)
    settings = %{UserSettings.default() | container_metrics: false}
    off = %{measured | settings: %Storage.Settings{user: %{settings.user => settings}}}

    assert {cleared, effects} = MetricsCollection.settings_changed(off, measured)
    assert find(cleared, "web").extended.resources.rates.cpu_usage == nil
    assert {:broadcast, :containers, nil} in effects
  end

  defp state(enabled?) do
    containers = for name <- ["web", "db"], do: %{container_result(name <> "-1") | name: name}

    refresh = %JobResult{
      job: %Job{id: "refresh", name: :node_refresh},
      result: %Result{node: "node", data: {%{ok: containers, errored: []}, image_result_set()}, error: nil}
    }

    settings = %{UserSettings.default() | container_metrics: enabled?}
    %{commit_client_message(base_state(), refresh) | settings: %Storage.Settings{user: %{settings.user => settings}}}
  end

  defp stats(samples) do
    samples = Enum.map(samples, fn {id, name, sample} -> %{id: id, name: name, sample: sample} end)
    %Messages.ContainerStats{node: "node", samples: samples}
  end

  defp find(state, name), do: Storage.Containers.get_container(state.cluster.storage, "node", name, :name)
end
