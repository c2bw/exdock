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

  test "lists containers needing a decision by urgency, then priority" do
    containers = [
      ContainerFixture.read_model(name: "current", image_status: :updated),
      ContainerFixture.read_model(name: "unchecked", image_status: :unknown),
      ContainerFixture.read_model(name: "low", image_status: :outdated, priority: 1),
      ContainerFixture.read_model(name: "high", image_status: :outdated, priority: 5),
      ContainerFixture.read_model(name: "stopped", image_status: :outdated, is_running: false),
      ContainerFixture.read_model(name: "broken", image_status: :empty_remote_digest)
    ]

    presentation = Presentation.build(%{by_node_string: %{}}, %{}, %{"node-a" => containers})

    assert Enum.map(presentation.attention, &{&1.name, &1.kind}) == [
             {"broken", :errored},
             {"high", :outdated},
             {"low", :outdated}
           ]
  end

  test "container projection changes preserve cached node rows" do
    presentation = Presentation.build(%{by_node_string: %{"node-a" => %{id: 1}}}, %{})
    updated = Presentation.with_containers(presentation, %{"node-a" => %{}})

    assert updated.node_rows == presentation.node_rows
    assert Map.has_key?(updated.resource_rows, "node-a")
  end
end
