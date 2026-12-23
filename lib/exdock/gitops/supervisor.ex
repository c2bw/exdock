defmodule Exdock.GitOps.Supervisor do
  @moduledoc """
  Runs the GitOps engine and the tasks that read repositories.

  Both restart together, because the engine would otherwise wait for answers
  from tasks that no longer exist.
  """

  use Supervisor

  alias Exdock.GitOps.Engine

  def start_link(opts), do: Supervisor.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(_opts) do
    children = [
      {Task.Supervisor, name: Exdock.GitOps.TaskSupervisor},
      {Engine, name: Engine, tasks: Exdock.GitOps.TaskSupervisor}
    ]

    Supervisor.init(children, strategy: :one_for_all)
  end
end
