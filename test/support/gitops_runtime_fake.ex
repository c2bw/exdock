defmodule Exdock.GitOpsRuntimeFake do
  @moduledoc """
  Stands in for the server below the GitOps engine.

  Commands are sent to the test, which plays the node by answering them.
  """

  @behaviour Exdock.GitOps.Runtime

  alias Exdock.{Events, Sensitive}
  alias Exdock.Server.Jobs

  def install(test), do: :persistent_term.put(__MODULE__, %{test: test, containers: %{}})

  def put_containers(node, containers) do
    state = :persistent_term.get(__MODULE__)
    :persistent_term.put(__MODULE__, put_in(state.containers[node], containers))
  end

  @impl true
  def dispatch(id, command) do
    send(:persistent_term.get(__MODULE__).test, {:command, id, command})
    :ok
  end

  @impl true
  def containers(node), do: Map.get(:persistent_term.get(__MODULE__).containers, node, [])

  @impl true
  defdelegate sync(source), to: Exdock.GitOps.Sync, as: :run

  @doc "Reports the node's containers like a finished refresh does."
  def report(engine, node, containers) do
    put_containers(node, containers)
    info = %Jobs.Info{name: :node_refresh, automated: false}
    send(engine, Jobs.Event.job_updated(info, Jobs.Update.new("refresh", node, %{}, true)))
    settle(engine)
  end

  def succeed(engine, id, node, data) do
    :ok = Events.operation_finished(id, :stack_deploy, Jobs.Result.new(id, node, data, nil))
    settle(engine)
  end

  def fail(engine, id, node, error) do
    :ok = Events.operation_finished(id, :stack_deploy, Jobs.Result.new(id, node, %{"project" => "x"}, error))
    settle(engine)
  end

  # The engine can send itself one follow-up message.
  def settle(engine) do
    _ = :sys.get_state(engine)
    _ = :sys.get_state(engine)
    :ok
  end

  def spec(%{spec: %Sensitive{value: spec}}), do: spec
end
