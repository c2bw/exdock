defmodule Exdock.ClientLib.StatsCollectorTest do
  use ExUnit.Case, async: false

  alias Exdock.ClientLib.Jobs.Context
  alias Exdock.ClientLib.StatsCollector

  @moduletag :capture_log

  defmodule Engine do
    def connect, do: :connection

    def container_stats(:connection) do
      send(:persistent_term.get(__MODULE__), {:round, self()})

      receive do
        result -> result
      end
    end
  end

  setup do
    :persistent_term.put(Engine, self())
    start_supervised!({Task.Supervisor, name: Exdock.Client.Connection.TaskSupervisor})
    collector = start_supervised!({StatsCollector, {"node-a", self(), Context.new(Engine)}})

    on_exit(fn ->
      Application.delete_env(:exdock_client, StatsCollector)
      :persistent_term.erase(Engine)
    end)

    %{collector: collector}
  end

  test "does nothing until the server asks", %{collector: collector} do
    tick(collector)
    refute_receive {:round, _worker}, 50
  end

  test "sends one round at once and one for each interval", %{collector: collector} do
    configure(collector, true)
    answer([sample("a")])
    assert_stats([sample("a")])
    tick(collector)
    answer([sample("b")])
    assert_stats([sample("b")])
  end

  test "a slow round is not joined by a second one", %{collector: collector} do
    configure(collector, true)
    assert_receive {:round, worker}
    tick(collector)
    refute_receive {:round, _worker}, 50
    send(worker, {:ok, [sample("a")]})
    assert_stats([sample("a")])
  end

  test "goes on after an error and sends nothing without containers", %{collector: collector} do
    configure(collector, true)
    assert_receive {:round, worker}
    send(worker, {:error, :closed})
    tick(collector)
    answer([])
    refute_receive {:"$gen_cast", _message}, 50
  end

  test "stops when it is turned off", %{collector: collector} do
    configure(collector, true)
    assert_receive {:round, worker}
    monitor = Process.monitor(worker)
    configure(collector, false)
    assert_receive {:DOWN, ^monitor, :process, _pid, _reason}
    assert %{timer: nil, round: nil} = :sys.get_state(collector)
  end

  test "remembers the setting of this connection after a crash", %{collector: collector} do
    configure(collector, true)
    assert_receive {:round, _worker}
    Process.exit(collector, :kill)
    assert_receive {:round, _worker}, 1_000
  end

  defp configure(collector, enabled?),
    do: StatsCollector.configure(%{"enabled" => enabled?, "interval_seconds" => 10}, collector)

  # Plays the timer, which otherwise takes ten seconds.
  defp tick(collector) do
    %{timer: timer} = :sys.get_state(collector)
    send(collector, {:timeout, timer || make_ref(), :tick})
    :sys.get_state(collector)
  end

  defp answer(samples) do
    assert_receive {:round, worker}
    send(worker, {:ok, samples})
  end

  defp assert_stats(samples) do
    assert_receive {:"$gen_cast", {:client_message, {:container_stats, %{"node" => "node-a", "samples" => ^samples}}}}
  end

  defp sample(name), do: %{"id" => name, "name" => name, "sample" => %{}}
end
