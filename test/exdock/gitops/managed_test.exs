defmodule Exdock.GitOps.ManagedTest do
  # The set of managed stacks is global, so these tests cannot run concurrently.
  use ExUnit.Case, async: false

  alias Exdock.Domain
  alias Exdock.GitOps.{Engine, Managed}
  alias Exdock.Runtime.Command.Workflow
  alias Exdock.Server.Jobs.{Detail, Plan}
  alias Exdock.Server.Jobs.Client.Container, as: ContainerJobs
  alias Exdock.Server.State.{ClientMessagesFixtures, Jobs, Storage}

  setup do
    on_exit(fn -> Managed.put(%{}) end)
    base = ClientMessagesFixtures.state_with_container()
    [container] = Storage.Containers.list_node(base.cluster.storage, "node")
    user = Domain.UserSettings.default()

    containers = [outdated(container, "git-app", "git"), outdated(container, "other-app", "other")]
    storage = Storage.Containers.set_node(base.cluster.storage, "node", containers)

    state = %{
      base
      | cluster: %{base.cluster | storage: storage},
        settings: %Storage.Settings{user: %{user.user => user}}
    }

    %{state: state}
  end

  test "a stack only counts as managed once Exdock deployed it", %{state: state} do
    Managed.put(%{{"node", "git"} => false})
    assert Managed.known?("node", "git")
    assert %Detail{} = ContainerJobs.recreate(state, [{"node", "git-app"}], false)

    Managed.put(%{{"node", "git"} => true})
    assert ContainerJobs.recreate(state, [{"node", "git-app"}], false) == nil
    assert ContainerJobs.recreate(state, [{"node", "git-app"}], true) == nil
    assert %Detail{} = ContainerJobs.recreate(state, [{"node", "other-app"}], false)
  end

  test "scheduled updates hand managed containers to Compose and recreate the others", %{state: state} do
    Managed.put(%{{"node", "git"} => true})
    # Stands in for the engine, to see what the schedule sends to it.
    Process.register(self(), Engine)

    plan = Jobs.build(state, Workflow.new(:containers_update, []))

    assert_receive {:"$gen_cast", {:update_images, [{"node", "git", "app"}]}}
    {:individual, details} = Plan.submission(plan)
    assert [%Detail{name: :image_pull}, %Detail{name: :container_recreate} = recreate] = details
    assert [{%{parameters: ["other-app", false]}, _id}] = recreate.spec_list
  end

  defp outdated(container, name, project) do
    labels = %{"com.docker.compose.project" => project, "com.docker.compose.service" => "app"}

    core = %{
      container.core
      | configuration: %Domain.Container.Configuration{labels: labels},
        image_data: %{container.core.image_data | status: :outdated},
        settings: %{container.core.settings | auto_update: :enabled}
    }

    %{container | id: name, name: name, core: core}
  end
end
