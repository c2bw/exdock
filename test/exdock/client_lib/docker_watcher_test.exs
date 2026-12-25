defmodule Exdock.ClientLib.DockerWatcherTest do
  use ExUnit.Case, async: false

  alias Exdock.AgentRuntime.Wire
  alias Exdock.ClientLib.DockerWatcher
  alias Exdock.ClientLib.Jobs.Context
  alias Exdock.TestSupport.EventStreamEngine

  @moduletag :capture_log
  @empty %{containers: [], images: [], removed_containers: [], removed_images: []}

  defmodule Dispatcher do
    use GenServer
    def start_link(activity), do: GenServer.start_link(__MODULE__, activity)
    def init(activity), do: {:ok, activity}
    def handle_call(:inventory_activity, _from, activity), do: {:reply, activity, activity}
    def handle_call({:put, activity}, _from, _activity), do: {:reply, :ok, activity}
  end

  setup do
    EventStreamEngine.install(self())
    start_supervised!({Task.Supervisor, name: Exdock.Client.Connection.TaskSupervisor})
    dispatcher = start_supervised!({Dispatcher, %{busy?: false, refreshes: 0}})

    watcher =
      start_supervised!(%{
        id: DockerWatcher,
        start:
          {DockerWatcher, :start_link,
           [
             {"node-a", self(), Wire, Context.new(EventStreamEngine)},
             [
               dispatcher: dispatcher,
               timing: %{quiet: 20, max_wait: 100, busy_retry: 10, min_backoff: 10, max_backoff: 40}
             ]
           ]}
      })

    on_exit(fn ->
      Application.delete_env(:exdock_client, DockerWatcher)
      EventStreamEngine.uninstall()
    end)

    %{watcher: watcher, dispatcher: dispatcher}
  end

  test "does nothing until the server asks" do
    refute_receive {:stream, _reader}, 50
  end

  test "reports live after the first listing and sends nothing else for it", %{watcher: watcher} do
    go_live(watcher)
    refute_receive {:"$gen_cast", _message}, 50
  end

  test "collects a burst of events into one inspection", %{watcher: watcher} do
    reader = go_live(watcher)
    for id <- ["a", "b", "a"], do: emit(watcher, reader, {:container, id})
    emit(watcher, reader, :image)

    assert_receive {:inspect, worker, ids, :first}, 1_000
    assert Enum.sort(ids) == ["a", "b"]
    send(worker, {:ok, %{@empty | removed_containers: ["a"]}, :second})

    assert_change(%{"removed_containers" => ["a"], "containers" => [], "images" => []})
    refute_receive {:inspect, _worker, _ids, _index}, 60
  end

  test "constant events do not postpone an inspection forever", %{watcher: watcher} do
    reader = go_live(watcher)
    {:ok, timer} = :timer.send_interval(5, watcher, {:docker_stream, reader, {:container, "a"}})
    assert_receive {:inspect, _worker, ["a"], :first}, 1_000
    :timer.cancel(timer)
  end

  test "events during an inspection start another one with the new index", %{watcher: watcher} do
    reader = go_live(watcher)
    emit(watcher, reader, {:container, "a"})
    assert_receive {:inspect, worker, ["a"], :first}, 1_000
    emit(watcher, reader, {:container, "b"})
    send(worker, {:ok, @empty, :second})

    assert_receive {:inspect, _worker, ["b"], :second}, 1_000
    refute_received {:"$gen_cast", _nothing_changed}
  end

  test "waits for a running refresh and repeats an inspection that overlapped one", context do
    %{watcher: watcher, dispatcher: dispatcher} = context
    reader = go_live(watcher)
    GenServer.call(dispatcher, {:put, %{busy?: true, refreshes: 1}})
    emit(watcher, reader, {:container, "a"})
    refute_receive {:inspect, _worker, _ids, _index}, 60

    GenServer.call(dispatcher, {:put, %{busy?: false, refreshes: 1}})
    assert_receive {:inspect, worker, ["a"], :first}, 1_000
    GenServer.call(dispatcher, {:put, %{busy?: false, refreshes: 2}})
    send(worker, {:ok, %{@empty | removed_containers: ["stale"]}, :second})

    assert_receive {:inspect, worker, ["a"], :first}, 1_000
    send(worker, {:ok, %{@empty | removed_containers: ["a"]}, :second})
    assert_change(%{"removed_containers" => ["a"]})
  end

  test "a failed inspection is repeated", %{watcher: watcher} do
    reader = go_live(watcher)
    emit(watcher, reader, {:container, "a"})
    assert_receive {:inspect, worker, ["a"], :first}, 1_000
    send(worker, {:error, :timeout})
    assert_receive {:inspect, _worker, ["a"], :first}, 1_000
  end

  test "asks for a refresh when too much changed", %{watcher: watcher} do
    reader = go_live(watcher)
    emit(watcher, reader, :image)
    assert_receive {:inspect, worker, [], :first}, 1_000
    send(worker, {:ok, :resync, :second})
    assert_status("resync")
  end

  test "a closed stream is reported once and opened again", %{watcher: watcher} do
    reader = go_live(watcher)
    send(reader, {:close, :closed})
    assert_status("down")

    assert_receive {:stream, second}, 1_000
    send(second, {:close, :econnrefused})
    assert_receive {:stream, third}, 1_000
    refute_received {:"$gen_cast", _second_down}

    open(third)
    assert_status("live")
  end

  test "turning it off ends the stream", %{watcher: watcher} do
    reader = go_live(watcher)
    monitor = Process.monitor(reader)
    configure(watcher, false)
    assert_receive {:DOWN, ^monitor, :process, ^reader, _reason}, 1_000
    refute_receive {:stream, _reader}, 60
    refute_received {:"$gen_cast", _message}

    go_live(watcher)
  end

  test "a restarted watcher continues", %{watcher: watcher} do
    go_live(watcher)
    Process.exit(watcher, :kill)
    assert_receive {:stream, reader}, 1_000
    open(reader)
    assert_status("live")
  end

  defp go_live(watcher) do
    configure(watcher, true)
    assert_receive {:stream, reader}, 1_000
    open(reader)
    assert_status("live")
    reader
  end

  defp open(reader) do
    send(reader, :open)
    assert_receive {:inspect, worker, [], nil}, 1_000
    send(worker, {:ok, nil, :first})
  end

  defp configure(watcher, enabled?),
    do: DockerWatcher.configure(%{"enabled" => enabled?, "retrieve_resources" => false}, watcher)

  defp emit(watcher, reader, event), do: send(watcher, {:docker_stream, reader, event})

  defp assert_status(status) do
    assert_receive {:"$gen_cast", {:client_message, {:docker_change, message}}}, 1_000
    assert message == %{"node" => "node-a", "status" => status, "changes" => nil}
  end

  defp assert_change(expected) do
    assert_receive {:"$gen_cast", {:client_message, {:docker_change, %{"status" => "change", "changes" => changes}}}}, 1_000
    assert Map.take(changes, Map.keys(expected)) == expected
  end
end
