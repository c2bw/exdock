defmodule ExdockWeb.HomepagePresentationTest do
  use ExUnit.Case, async: true

  alias ExdockWeb.HomepageLive.Presentation
  alias ExdockWeb.TestFixtures.Container, as: ContainerFixture

  test "keeps node rows sorted when the cluster projection changes" do
    presentation = Presentation.build(%{by_node_string: %{"node-b" => %{id: 2}}}, %{})

    updated =
      Presentation.with_cluster_info(
        presentation,
        %{by_node_string: %{"node-b" => %{id: 2}, "node-a" => %{id: 1}}}
      )

    assert updated.node_rows == [{"node-a", %{id: 1}}, {"node-b", %{id: 2}}]
    assert updated.resource_rows == presentation.resource_rows
  end

  test "maps every container to one state, most urgent first" do
    containers = [
      ContainerFixture.read_model(name: "current", image_status: :updated),
      ContainerFixture.read_model(name: "outdated", image_status: :outdated),
      ContainerFixture.read_model(name: "stopped", image_status: :empty_remote_digest, is_running: false),
      ContainerFixture.read_model(name: "broken", image_status: :empty_remote_digest)
    ]

    assert Presentation.build(%{by_node_string: %{}}, %{}, %{"node-a" => containers}).fleet == [
             {"node-a",
              [
                %{name: "broken", state: :problem},
                %{name: "outdated", state: :outdated},
                %{name: "current", state: :updated},
                %{name: "stopped", state: :stopped}
              ]}
           ]
  end

  test "container projection changes preserve cached node rows" do
    presentation = Presentation.build(%{by_node_string: %{"node-a" => %{id: 1}}}, %{})
    updated = Presentation.with_containers(presentation, %{"node-a" => %{}})

    assert updated.node_rows == presentation.node_rows
    assert Map.has_key?(updated.resource_rows, "node-a")
  end
end
