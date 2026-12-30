defmodule Exdock.ModulePreloaderTest do
  # The test VM already knows most atoms, so this is checked in a fresh VM that
  # loads modules on first use, like the release.
  use ExUnit.Case, async: true

  alias Exdock.AgentRuntime.Wire
  alias Exdock.Domain.Repository.Markdown
  alias Exdock.ModulePreloader
  alias Exdock.Protocol.{Command, Message}
  alias Exdock.Protocol.Snapshot.{Container, Image}

  setup do
    paths = Enum.flat_map(:code.get_path(), &[~c"-pa", &1])
    {:ok, peer, _node} = :peer.start_link(%{connection: :standard_io, args: [~c"-mode", ~c"interactive" | paths]})
    %{peer: peer}
  end

  test "a fresh server decodes the messages of agents after preloading", %{peer: peer} do
    assert :ok = :peer.call(peer, ModulePreloader, :preload!, [])
    assert Enum.reject(agent_messages(), &decodes?(peer, &1)) == []
  end

  # The Markdown library is not preloaded, but only accepts names of atoms that exist.
  test "a fresh server renders release notes", %{peer: peer} do
    markdown = """
    # Title

    > [!WARNING]
    > Read **this** *first*, ~~not~~ `that`.

    1. [link](https://example.com)
    2) ![image](https://example.com/a.png)

    - item

    | a | b | c |
    | :-- | :-: | --: |
    | 1 | 2 | 3 |

    ```elixir
    :ok
    ```

    ---

    <b>html</b>
    """

    assert :peer.call(peer, Markdown, :render, [markdown], 20_000) == Markdown.render(markdown)
  end

  defp agent_messages do
    container = %Container{name: "app", id: "id", is_running: true, inspect: %{State: %{Status: "running"}}, resources: nil}
    image = struct!(Image, id: "id", tags: [])
    refresh = {%{ok: [container], errored: [{{:exit, :noproc}, container}]}, %{ok: [image], errored: [{:unknown, "id"}]}}
    errors = [nil, "text", {:command_worker_exit, "killed"}, :command_owner_unavailable, {:exit, {:noproc, [:unknown]}}]

    [Message.result("job", "node_refresh", "node", Wire.encode_result("node_refresh", refresh), nil)] ++
      for(kind <- Command.kinds(), do: Message.progress("job", kind, "node", "running")) ++
      for(error <- errors, do: Message.result("job", "container_start", "node", "id", Wire.encode_error(error))) ++
      [
        Message.docker_change("node", "live"),
        Message.container_stats("node", [%{"id" => "id", "name" => "app", "sample" => %{"pids_stats" => %{"current" => 1}}}])
      ]
  end

  defp decodes?(peer, message) do
    :peer.call(peer, :erlang, :binary_to_term, [:erlang.term_to_binary(message), [:safe]]) == message
  catch
    :error, _reason -> false
  end
end
