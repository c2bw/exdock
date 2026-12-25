defmodule Exdock.ClientLib.Stack.StackJobsTest do
  use ExUnit.Case, async: true

  alias Exdock.ClientLib.Jobs.{Context, Stack}
  alias Exdock.DockerCliFake, as: Cli
  alias Exdock.Protocol.StackSpec

  @moduletag :tmp_dir
  @moduletag :capture_log

  setup %{tmp_dir: root} do
    %{context: %{Context.new(nil) | docker_cli: Cli, stacks_dir: root}, compose: Path.join(root, "web/compose.yaml")}
  end

  test "deploys every service through Compose", %{context: context, compose: compose} do
    assert {:ok, %{"project" => "web", "services" => ["app", "db"]}} = Stack.stack_deploy("1", spec("a"), context)
    assert File.read!(compose) == "a"
    up = Enum.find(Cli.commands(), &("up" in &1))
    assert Enum.take(up, -2) == ["app", "db"]
    refute "--no-deps" in up
    refute Enum.any?(Cli.commands(), &("pull" in &1))
  end

  test "leaves services the user stopped alone", %{context: context} do
    assert {:ok, _} = Stack.stack_deploy("1", spec("a", held: ["db"]), context)
    up = Enum.find(Cli.commands(), &("up" in &1))
    assert "--no-deps" in up
    assert List.last(up) == "app"
    refute "db" in up
  end

  test "pulls and recreates only the requested services", %{context: context} do
    assert {:ok, _} = Stack.stack_deploy("1", spec("a", held: ["db"], pull: ["app", "db"], recreate: ["app"]), context)
    assert [pull, up, recreate] = Enum.take(Cli.commands(), -4) |> Enum.reject(&(hd(&1) == "ps"))
    assert ["pull", "--ignore-buildable", "app"] == Enum.take(pull, -3)
    refute "--force-recreate" in up
    assert ["--force-recreate", "app"] == Enum.take(recreate, -2)
  end

  test "a failed pull leaves the containers alone", %{context: context} do
    Cli.answer(:pull, {:error, "manifest unknown"})
    assert {:error, "manifest unknown", _} = Stack.stack_deploy("1", spec("a", pull: ["app"]), context)
    refute Enum.any?(Cli.commands(), &("up" in &1))
  end

  test "hides secret values in everything it reports", %{context: context} do
    Cli.answer(:up, {:error, "bad password hunter22"})

    assert {:error, "bad password [hidden]", %{"output" => "bad password [hidden]"}} =
             Stack.stack_deploy("1", spec("a", redact: ["hunter22"]), context)
  end

  test "does not start anything when every service is stopped", %{context: context} do
    assert {:ok, _} = Stack.stack_deploy("1", spec("a", held: ["app", "db"]), context)
    refute Enum.any?(Cli.commands(), &("up" in &1))
  end

  test "an invalid Compose file leaves the previous files in place", %{context: context, compose: compose} do
    assert {:ok, _} = Stack.stack_deploy("1", spec("good"), context)
    Cli.answer(:validate, {:error, "services.app: bad"})
    assert {:error, "services.app: bad", %{"project" => "web"}} = Stack.stack_deploy("2", spec("bad"), context)
    assert File.read!(compose) == "good"
  end

  test "reports containers after a failed start", %{context: context} do
    Cli.answer(:up, {:error, "port is already allocated"})
    assert {:error, "port is already allocated", %{"containers" => []}} = Stack.stack_deploy("1", spec("a"), context)
  end

  test "refuses to touch Exdock itself", %{context: context, compose: compose} do
    Cli.answer(:config, {:ok, ~s({"services":{"server":{"labels":{"exdock.protected":"true"}}}})})
    assert {:error, message, _} = Stack.stack_deploy("1", spec("a"), context)
    assert message =~ "Exdock itself"
    refute File.exists?(compose)

    Cli.answer(:ps, {:ok, "abc"})
    Cli.answer(:inspect, {:ok, ~s([{"Id":"abc","Name":"/x","Config":{"Labels":{"exdock.protected":"true"}}}])})
    assert {:error, _, _} = Stack.stack_remove("2", "web", context)
    refute Enum.any?(Cli.commands(), &("down" in &1))
  end

  test "leaves containers alone that someone else created", %{context: context, compose: compose} do
    Cli.answer(:ps, {:ok, "abc"})
    Cli.answer(:inspect, {:ok, ~s([{"Id":"abc","Name":"/web-app-1","Config":{"Labels":{}}}])})

    message = StackSpec.foreign_containers()
    assert {:error, ^message, %{"containers" => [%{"id" => "abc"}]}} = Stack.stack_deploy("1", spec("a"), context)
    refute File.exists?(compose)
    refute Enum.any?(Cli.commands(), &("up" in &1))

    assert {:ok, _} = Stack.stack_deploy("2", spec("a", adopt: true), context)
    # From now on the stack is known to be Exdock's.
    assert {:ok, _} = Stack.stack_deploy("3", spec("b"), context)
  end

  test "a preview changes no files and reports storage that would differ", %{context: context, compose: compose} do
    Cli.answer(:ps, {:ok, "abc"})

    Cli.answer(
      :inspect,
      {:ok,
       ~s([{"Id":"abc","Name":"/web-db-1","Config":{"Labels":{"com.docker.compose.service":"db"}},) <>
         ~s("Mounts":[{"Type":"volume","Name":"old_data","Destination":"/data"}]}])}
    )

    Cli.answer(
      :config,
      {:ok,
       ~s({"services":{"db":{"volumes":[{"type":"volume","source":"data","target":"/data"}]}},"volumes":{"data":{"name":"web_data"}}})}
    )

    Cli.answer(:dry_run, {:ok, "Container web-db-1 Recreate"})
    assert {:ok, preview} = Stack.stack_preview("1", spec("a"), context)
    assert preview["output"] =~ "Recreate"
    assert preview["storage"] == [%{"service" => "db", "target" => "/data", "from" => "old_data", "to" => "web_data"}]
    refute File.exists?(compose)
  end

  test "a preview does not claim to start services the user stopped", %{context: context, compose: compose} do
    Cli.answer(:dry_run, {:ok, "Container web-app-1 Starting"})
    held = spec("a", held: ["app", "db"])

    assert {:ok, %{"output" => output, "services" => ["app", "db"], "storage" => []}} =
             Stack.stack_preview("1", held, context)

    refute Enum.any?(Cli.commands(), &("up" in &1))
    refute File.exists?(compose)
    assert {:ok, %{"output" => ^output}} = Stack.stack_deploy("2", held, context)

    assert {:ok, _} = Stack.stack_preview("3", spec("a", held: ["db"]), context)
    dry_run = Enum.find(Cli.commands(), &("--dry-run" in &1))
    assert "--no-deps" in dry_run
    assert "app" in dry_run
    refute "db" in dry_run
  end

  test "removal never asks Compose to delete volumes", %{context: context, compose: compose} do
    assert {:ok, _} = Stack.stack_deploy("1", spec("a"), context)
    assert {:ok, %{"containers" => []}} = Stack.stack_remove("2", "web", context)
    down = Enum.find(Cli.commands(), &("down" in &1))
    refute "-v" in down
    refute "--volumes" in down
    refute File.exists?(compose)
  end

  defp spec(content, opts \\ []), do: StackSpec.new("web", [StackSpec.file("compose.yaml", content)], opts)
end
