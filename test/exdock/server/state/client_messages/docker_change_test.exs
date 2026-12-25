defmodule Exdock.Server.State.ClientMessages.DockerChangeTest do
  use Exdock.Server.State.ClientMessagesCase, async: false

  alias Exdock.Database
  alias Exdock.Domain.{Container, TagInfo}
  alias Exdock.Protocol.Messages.{DockerChange, JobResult}
  alias Exdock.Runtime.Command
  alias Exdock.Server.Jobs.{Job, Result}
  alias Exdock.Server.State
  alias Exdock.Server.State.{LiveUpdates, Storage}
  alias Exdock.Server.State.Storage.Persistence.ContainerSettings

  test "a live agent needs one full refresh" do
    state = commit_client_message(put_status(:starting), %DockerChange{node: "node", status: :live})
    assert LiveUpdates.status(state, "node") == :live
    assert_refresh([])
  end

  test "a lost stream is shown and a burst asks for a full refresh" do
    state = commit_client_message(put_status(:live), %DockerChange{node: "node", status: :down})
    assert LiveUpdates.status(state, "node") == :down
    refute_received {:captured_info, _refresh}

    commit_client_message(put_status(:live), %DockerChange{node: "node", status: :resync})
    assert_refresh([])
  end

  test "late messages are ignored after live updates were turned off" do
    for status <- [:off, :unsupported], message <- [%{status: :live}, %{status: :change, removed_containers: ["container-id"]}] do
      state = put_status(status)
      assert ^state = commit_client_message(state, struct!(DockerChange, Map.put(message, :node, "node")))
    end

    refute_received {:captured_info, _refresh}
  end

  test "a change replaces only what it names and is saved" do
    state = refreshed([container("web", "web-1"), container("db", "db-1")])
    [db] = find(state, "db")

    stopped = %{container("web", "web-1") | is_running: false}
    state = commit_client_message(state, change(containers: [stopped]))

    assert [web] = find(state, "web")
    refute Container.running?(web)
    assert [^db] = find(state, "db")
    assert {:ok, %{is_running: false}} = Database.Container.load("node", "web")
  end

  test "containers and images disappear when they are removed" do
    state = refreshed([container("web", "web-1"), container("db", "db-1")])
    state = commit_client_message(state, change(removed_containers: ["web-1"]))
    assert names(state) == ["db"]
    assert {:ok, nil} = Database.Container.load("node", "web")

    # Still used by the other container, so the image has to stay with it.
    state = commit_client_message(state, change(removed_images: ["sha256:image-id"]))
    assert names(state) == ["db"]

    state = commit_client_message(state, change(removed_containers: ["db-1"], removed_images: ["sha256:image-id"]))
    assert names(state) == []
    assert Storage.Images.list_node(state.cluster.storage, "node") == []
  end

  test "a renamed container does not stay under its old name" do
    state = refreshed([container("web", "web-1")])
    state = commit_client_message(state, change(containers: [container("web-old", "web-1"), container("web", "web-2")]))
    assert names(state) == ["web", "web-old"]
    assert [%{id: "web-2"}] = find(state, "web")
  end

  test "settings survive when a container is removed first and created again later" do
    state = refreshed([container("web", "web-1")])
    {:ok, _settings} = ContainerSettings.insert(%{Container.Settings.default() | priority: 4}, "node", "web")
    removed = commit_client_message(state, change(removed_containers: ["web-1"]))

    # As a change, or in the full refresh that follows a burst
    for message <- [change(containers: [container("web", "web-2")]), refresh([container("web", "web-2")])] do
      assert [%{id: "web-2"} = web] = removed |> commit_client_message(message) |> find("web")
      assert Container.priority(web) == 4
      assert %{priority: 4} = ContainerSettings.load("node", "web")
    end
  end

  test "a pulled image updates containers that did not change" do
    now = DateTime.utc_now()
    tag = TagInfo.new("example/app:latest", "linux/amd64", "sha256:new", now, now)
    state = refreshed([container("web", "web-1")])
    state = %{state | tags: %Storage.TagsInfo{tags: %{{tag.tag, tag.platform} => tag}}}
    pulled = %{client_image() | id: "sha256:new-id", digest: "sha256:new", repo_digests: ["example/app@sha256:new"]}

    state = commit_client_message(state, change(images: [pulled, %{client_image() | tags: []}]))
    assert [web] = find(state, "web")
    assert web.core.image_data.present_on_node
    assert web.core.image_data.image.tags == []
    assert Container.image_status(web) == :outdated
  end

  test "container actions only refresh the node when its agent is not live" do
    action = %JobResult{
      job: %Job{id: "stop", name: :container_stop},
      result: %Result{id: "stop", node: "node", data: "web", error: nil}
    }

    commit_client_message(put_status(:live), action)
    assert_received {:captured, {:job_result, %Result{id: "stop"}}}
    refute_received {:captured_info, _refresh}

    commit_client_message(put_status(:down), action)
    assert_refresh(delay: 50)
  end

  defp assert_refresh(opts) do
    assert_received {:captured_info, {:delayed_command, nil, %Command.Cluster{action: :refresh_node, node: "node"}, ^opts}}
  end

  defp put_status(status), do: LiveUpdates.put_status(base_state(), "node", status)

  defp refreshed(containers), do: %State{} = commit_client_message(put_status(:live), refresh(containers))

  defp refresh(containers) do
    %JobResult{
      job: %Job{id: "refresh", name: :node_refresh},
      result: %Result{node: "node", data: {%{ok: containers, errored: []}, image_result_set()}, error: nil}
    }
  end

  defp change(fields), do: struct!(DockerChange, [node: "node", status: :change] ++ fields)
  defp container(name, id), do: %{container_result(id) | name: name}
  defp find(state, name), do: state.cluster.storage |> Storage.Containers.list_node("node") |> Enum.filter(&(&1.name == name))
  defp names(state), do: state.cluster.storage |> Storage.Containers.list_node("node") |> Enum.map(& &1.name) |> Enum.sort()
end
