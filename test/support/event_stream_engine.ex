defmodule Exdock.TestSupport.EventStreamEngine do
  @moduledoc "A Docker Engine whose event stream and inspections are played by the test."

  def install(test), do: :persistent_term.put(__MODULE__, test)
  def uninstall, do: :persistent_term.erase(__MODULE__)

  def connect, do: :connection

  def stream_events(:connection, consumer) do
    monitor = Process.monitor(consumer)
    send(test(), {:stream, self()})
    stream(consumer, monitor)
  end

  def inventory_changes(:connection, ids, index, _retrieve_resources) do
    send(test(), {:inspect, self(), ids, index})

    receive do
      result -> result
    end
  end

  defp stream(consumer, monitor) do
    receive do
      :open ->
        send(consumer, {:docker_stream, self(), :open})
        stream(consumer, monitor)

      {:close, reason} ->
        {:error, reason}

      {:DOWN, ^monitor, :process, _pid, _reason} ->
        {:error, :consumer_down}
    end
  end

  defp test, do: :persistent_term.get(__MODULE__)
end
