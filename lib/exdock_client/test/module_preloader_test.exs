defmodule ExdockClient.ModulePreloaderTest do
  # The test VM already knows most atoms, so decoding is checked in a fresh VM
  # that loads modules on first use, like the release.
  use ExUnit.Case, async: true

  alias Exdock.Protocol.{Command, Message, RuntimeBundle, StackSpec}
  alias ExdockClient.ModulePreloader

  setup do
    paths = Enum.flat_map(:code.get_path(), &[~c"-pa", &1])
    {:ok, peer, _node} = :peer.start_link(%{connection: :standard_io, args: [~c"-mode", ~c"interactive" | paths]})
    %{peer: peer}
  end

  test "a fresh agent decodes every message of the server after preloading", %{peer: peer} do
    messages = server_messages()

    # Proves that the VM is fresh: without preloading, safe decoding refuses the bundle.
    refute decodes?(peer, messages["runtime_bundle"])

    assert :ok = :peer.call(peer, ModulePreloader, :preload!, [])
    assert Enum.reject(messages, fn {_name, message} -> decodes?(peer, message) end) == []
  end

  test "the Docker API client stays unloaded until it is used", %{peer: peer} do
    assert :ok = :peer.call(peer, ModulePreloader, :preload!, [])
    refute :peer.call(peer, :code, :is_loaded, [DockerEngineAPI.Api.Container])
  end

  defp server_messages do
    modules = Enum.map(RuntimeBundle.required_modules(), &{&1, "beam", ~c"runtime.beam"})
    commands = Map.new(command_args(), fn {kind, args} -> {kind, Message.command("job", kind, args)} end)
    assert commands |> Map.keys() |> Enum.sort() == Enum.sort(Command.kinds())

    Map.merge(commands, %{
      "runtime_bundle" => RuntimeBundle.build("1", modules),
      "docker_events" => Message.docker_events(true),
      "collect_stats" => Message.collect_stats(true, 10)
    })
  end

  defp command_args do
    stack = StackSpec.new("web", [StackSpec.file("compose.yml", "services: {}")])

    %{
      "node_refresh" => [%{"retrieve_resources" => true}],
      "container_recreate" => ["id", false],
      "container_start" => ["id"],
      "container_stop" => ["id"],
      "container_restart" => ["id"],
      "container_logs" => ["id", [tail: 100]],
      "container_resources" => ["id"],
      "image_delete" => ["id"],
      "image_pull" => ["nginx:latest"],
      "stack_deploy" => [stack],
      "stack_preview" => [stack],
      "stack_remove" => ["web"]
    }
  end

  defp decodes?(peer, message) do
    :peer.call(peer, :erlang, :binary_to_term, [:erlang.term_to_binary(message), [:safe]]) == message
  catch
    :error, :badarg -> false
    :error, {:exception, :badarg, _stack} -> false
  end
end
