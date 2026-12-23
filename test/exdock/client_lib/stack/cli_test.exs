defmodule Exdock.ClientLib.Stack.CliTest do
  # Replaces PATH for the whole VM so a stand-in `docker` is found.
  use ExUnit.Case, async: false

  alias Exdock.ClientLib.Stack.Cli

  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    path = System.get_env("PATH")
    System.put_env("PATH", dir <> ":" <> path)
    System.put_env("EXDOCK_TEST_SECRET", "agent-secret")

    on_exit(fn ->
      System.put_env("PATH", path)
      System.delete_env("EXDOCK_TEST_SECRET")
    end)

    :ok
  end

  test "returns complete output without a trailing newline", %{tmp_dir: dir} do
    docker(dir, "printf 'one\\ntwo'")
    assert {:ok, "one\ntwo"} = Cli.run([])
  end

  test "separates stderr only on request", %{tmp_dir: dir} do
    docker(dir, "echo warning >&2; echo data")
    assert {:ok, "data"} = Cli.run([], stdout_only: true)
    assert {:ok, merged} = Cli.run([])
    assert merged =~ "warning"
  end

  test "keeps the agent's environment away from Compose", %{tmp_dir: dir} do
    docker(dir, "env")
    assert {:ok, output} = Cli.run([])
    refute output =~ "agent-secret"
    assert output =~ "PATH="
  end

  test "reports failures with their output and streams lines", %{tmp_dir: dir} do
    docker(dir, "echo broken; exit 3")
    test = self()
    assert {:error, "broken"} = Cli.run([], on_output: &send(test, {:lines, &1}))
    assert_received {:lines, ["broken"]}

    docker(dir, "exit 3")
    assert {:error, "docker exited with status 3"} = Cli.run([])
  end

  test "stops a command that takes too long", %{tmp_dir: dir} do
    docker(dir, "exec sleep 30")
    assert {:error, message} = Cli.run([], timeout: 50)
    assert message =~ "too long"
  end

  defp docker(dir, script) do
    path = Path.join(dir, "docker")
    File.write!(path, "#!/bin/sh\n" <> script <> "\n")
    File.chmod!(path, 0o755)
  end
end
