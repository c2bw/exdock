defmodule Exdock.GitOps.Runtime do
  @moduledoc "The parts of the running server that the GitOps engine relies on."

  alias Exdock.GitOps.{Decision, Managed}
  alias Exdock.Runtime.{Command, Coordinator}

  @callback dispatch(Ecto.UUID.t(), Command.public_t()) :: :ok | {:error, term()}
  @callback containers(String.t()) :: [Decision.observed_container()]
  @callback sync(Exdock.GitOps.Source.t()) :: {:ok, Exdock.GitOps.Source.t()} | {:error, String.t()}

  @behaviour __MODULE__

  @impl true
  defdelegate dispatch(operation_id, command), to: Exdock.Runtime

  @impl true
  defdelegate sync(source), to: Exdock.GitOps.Sync, as: :run

  @doc "Compose containers in the newest snapshot of a node."
  @impl true
  def containers(node) do
    %{containers: containers} = Coordinator.query({:page, [:containers]})
    for container <- Map.get(containers, node, []), {_project, _service} <- [Managed.identity(container)], do: observe(container)
  end

  defp observe(%{core: core} = container) do
    {project, service} = Managed.identity(container)

    %{
      id: container.id,
      name: container.name,
      project: project,
      service: service,
      running?: core.is_running or core.state[:restarting] == true,
      exit_code: core.state[:exit_code],
      restart: get_in(core.configuration, [:restartpolicy, "Name"])
    }
  end
end
