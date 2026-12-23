defmodule Exdock.Server.Connection.ProtocolTest do
  use ExUnit.Case, async: true

  alias Exdock.Protocol.Message
  alias Exdock.Server.Connection.Protocol
  alias Exdock.Server.Connection.WireMessage
  alias Exdock.AgentRuntime.Wire

  test "converts authenticated result maps at the transport boundary" do
    payload = Message.result("job-id", "container_start", "node", "container-id", nil)

    assert {:ok,
            %WireMessage{
              type: :result,
              id: "job-id",
              kind: "container_start",
              node: "node",
              data: "container-id",
              error: nil
            }} = Protocol.validate_payload(:result, payload)
  end

  test "round trips protocol-owned node refresh snapshot maps" do
    container = %Exdock.Protocol.Snapshot.Container{
      name: "web",
      id: "container-id",
      is_running: true,
      stack_name: "app",
      image_tag: "example/web:latest",
      image_id: "sha256:image",
      inspect: %DockerEngineAPI.Model.ContainerInspectResponse{
        State: %DockerEngineAPI.Model.ContainerState{Status: "running", Running: true}
      }
    }

    image = %Exdock.Protocol.Snapshot.Image{
      id: "sha256:image",
      name: "example/web",
      tags: ["example/web:latest"],
      digest: "sha256:digest",
      size: 10,
      shared_size: 2,
      build_date: ~U[2026-07-22 10:00:00Z]
    }

    data = Wire.encode_result("node_refresh", {%{ok: [container], errored: []}, %{ok: [image], errored: []}})
    payload = Message.result("refresh-id", "node_refresh", "node", data, nil)

    assert {:ok,
            %WireMessage{
              type: :result,
              data:
                {%{
                   ok: [
                     %Exdock.Protocol.Snapshot.Container{
                       name: "web",
                       inspect: %{"State" => %{"Status" => "running", "Running" => true}}
                     }
                   ]
                 }, %{ok: [%Exdock.Protocol.Snapshot.Image{build_date: ~U[2026-07-22 10:00:00Z]}]}}
            }} = Protocol.validate_payload(:result, payload)
  end

  test "rejects malformed node refresh result maps" do
    payload = Message.result("refresh-id", "node_refresh", "node", %{"containers" => []}, nil)

    assert {:error, _reason} =
             Protocol.validate_payload(:result, payload)

    malformed_snapshot = %{
      "containers" => %{"ok" => [%{}], "errored" => []},
      "images" => %{"ok" => [], "errored" => []}
    }

    payload = Message.result("refresh-id", "node_refresh", "node", malformed_snapshot, nil)

    assert {:error, _reason} =
             Protocol.validate_payload(:result, payload)
  end

  test "converts authenticated progress and resource maps" do
    progress = Message.progress("job-id", "container_restart", "node", "starting")

    assert {:ok,
            %WireMessage{
              type: :progress,
              id: "job-id",
              kind: "container_restart",
              node: "node",
              data: "starting"
            }} =
             Protocol.validate_payload(:progress, progress)

    sample = Message.resource_sample("node", "container-id", %{read: 1})

    assert {:ok, %WireMessage{type: :resource_sample, node: "node", id: "container-id", data: %{read: 1}}} =
             Protocol.validate_payload(:resource_sample, sample)
  end

  test "rejects invalid authenticated node identifiers without raising" do
    progress = Message.progress("job-id", "container_restart", "bad node!", "starting")
    result = Message.result("job-id", "container_start", "local", "container-id", nil)
    sample = Message.resource_sample("", "container-id", %{read: 1})

    for {message_type, payload} <- [
          {:progress, progress},
          {:result, result},
          {:resource_sample, sample}
        ] do
      assert {:error, _reason} = Protocol.validate_payload(message_type, payload)
    end
  end
end
