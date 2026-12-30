defmodule Exdock.ClientLib.Stack.FilesTest do
  use ExUnit.Case, async: true

  alias Exdock.ClientLib.Stack.Files
  alias Exdock.Protocol.StackSpec

  @moduletag :tmp_dir

  setup %{tmp_dir: root} do
    :ok = Files.prepare(root, in_container?: false)
    %{root: root, stack: Path.join(root, "web")}
  end

  test "writes files and keeps modes", %{root: root, stack: stack} do
    deploy(root, [{"compose.yaml", "a"}, {"conf/run.sh", "b", executable: true}])

    assert File.read!(Path.join(stack, "compose.yaml")) == "a"
    assert mode(Path.join(stack, "compose.yaml")) == 0o644
    assert mode(Path.join(stack, "conf/run.sh")) == 0o755
  end

  test "deletes only files that came from Git", %{root: root, stack: stack} do
    deploy(root, [{"compose.yaml", "a"}, {"conf/old.yml", "old"}, {"data/seed.txt", "seed"}])
    File.write!(Path.join(stack, "data/app.db"), "precious")

    deploy(root, [{"compose.yaml", "b"}])

    assert File.read!(Path.join(stack, "compose.yaml")) == "b"
    refute File.exists?(Path.join(stack, "conf"))
    refute File.exists?(Path.join(stack, "data/seed.txt"))
    assert File.read!(Path.join(stack, "data/app.db")) == "precious"

    assert :ok = Files.remove(root, "web")
    refute File.exists?(Path.join(stack, "compose.yaml"))
    assert File.read!(Path.join(stack, "data/app.db")) == "precious"
  end

  test "removing a stack without data removes its folder", %{root: root, stack: stack} do
    deploy(root, [{"compose.yaml", "a"}])
    assert :ok = Files.remove(root, "web")
    refute File.exists?(stack)
  end

  test "rollback restores changed, deleted, and new files", %{root: root, stack: stack} do
    deploy(root, [{"compose.yaml", "a"}, {"conf/app.yml", "one"}])
    {:ok, sync} = Files.sync(root, "web", files([{"compose.yaml", "b"}, {"new/file", "x"}]))
    assert File.exists?(Path.join(stack, "new/file"))

    :ok = Files.rollback(root, "web", sync)

    assert File.read!(Path.join(stack, "compose.yaml")) == "a"
    assert File.read!(Path.join(stack, "conf/app.yml")) == "one"
    refute File.exists?(Path.join(stack, "new"))

    # The restored files are still owned by Git.
    assert :ok = Files.remove(root, "web")
    refute File.exists?(stack)
  end

  test "rollback restores modes and links", %{root: root, stack: stack} do
    deploy(root, [{"run.sh", "a", executable: true}, {"old", "a"}])
    File.rm!(Path.join(stack, "old"))
    File.ln_s!("run.sh", Path.join(stack, "old"))

    {:ok, sync} = Files.sync(root, "web", files([{"run.sh", "b"}]))
    assert mode(Path.join(stack, "run.sh")) == 0o644
    :ok = Files.rollback(root, "web", sync)

    assert File.read!(Path.join(stack, "run.sh")) == "a"
    assert mode(Path.join(stack, "run.sh")) == 0o755
    assert File.read_link!(Path.join(stack, "old")) == "run.sh"
  end

  test "a sync that fails halfway restores the files it already changed", %{root: root, stack: stack} do
    deploy(root, [{"compose.yaml", "a"}, {"conf/app.yml", "one"}])
    File.mkdir_p!(Path.join(stack, "data"))
    File.write!(Path.join(stack, "data/keep"), "x")

    assert {:error, _message} = Files.sync(root, "web", files([{"compose.yaml", "b"}, {"data", "file"}]))

    assert File.read!(Path.join(stack, "compose.yaml")) == "a"
    assert File.read!(Path.join(stack, "conf/app.yml")) == "one"
    assert File.ls!(Path.join(root, ".exdock")) == ["web.json"]
  end

  test "previous files are kept outside the stack only until the deployment is decided", %{root: root, stack: stack} do
    deploy(root, [{"compose.yaml", "a"}])
    # Left behind by an agent that stopped in the middle of a deployment.
    undo = Path.join(root, ".exdock/web.undo")
    File.mkdir_p!(undo)
    File.write!(Path.join(undo, "1"), "stale")

    {:ok, sync} = Files.sync(root, "web", files([{"compose.yaml", "b"}]))
    assert [backup] = File.ls!(undo)
    assert File.read!(Path.join(undo, backup)) == "a"
    assert File.ls!(stack) == ["compose.yaml"]

    :ok = Files.commit(root, "web", sync)
    assert File.ls!(Path.join(root, ".exdock")) == ["web.json"]
    assert File.read!(Path.join(stack, "compose.yaml")) == "b"
  end

  test "rolling back a first sync leaves nothing behind", %{root: root, stack: stack} do
    {:ok, sync} = Files.sync(root, "web", files([{"compose.yaml", "a"}]))
    :ok = Files.rollback(root, "web", sync)
    refute File.exists?(stack)
    assert File.ls!(Path.join(root, ".exdock")) == []
  end

  test "refuses to follow links out of the stack folder", %{root: root, stack: stack, tmp_dir: tmp} do
    outside = Path.join(tmp, "outside")
    File.mkdir_p!(outside)
    File.mkdir_p!(stack)
    File.ln_s!(outside, Path.join(stack, "conf"))

    assert {:error, message} = Files.sync(root, "web", files([{"compose.yaml", "a"}, {"conf/app.yml", "x"}]))
    assert message =~ "conf is not a folder"
    assert File.ls!(outside) == []
    refute File.exists?(Path.join(stack, "compose.yaml"))
  end

  test "replaces the empty folder Docker creates for a missing file", %{root: root, stack: stack} do
    File.mkdir_p!(Path.join(stack, "app.conf"))
    deploy(root, [{"app.conf", "real"}])
    assert File.read!(Path.join(stack, "app.conf")) == "real"
  end

  test "does not replace a folder that has content", %{root: root, stack: stack} do
    File.mkdir_p!(Path.join(stack, "app.conf"))
    File.write!(Path.join(stack, "app.conf/keep"), "x")
    assert {:error, message} = Files.sync(root, "web", files([{"app.conf", "real"}]))
    assert message =~ "already exists"
    assert File.exists?(Path.join(stack, "app.conf/keep"))
  end

  test "requires the folder to be mounted inside a container", %{root: root} do
    assert {:error, message} = Files.prepare(root, in_container?: true, mounts: ["/"])
    assert message =~ "not mounted"
    assert :ok = Files.prepare(root, in_container?: true, mounts: [root])
    assert {:error, _} = Files.prepare("relative", in_container?: false)
  end

  defp deploy(root, entries) do
    {:ok, sync} = Files.sync(root, "web", files(entries))
    :ok = Files.commit(root, "web", sync)
  end

  defp files(entries) do
    Enum.map(entries, fn
      {path, content} -> StackSpec.file(path, content)
      {path, content, opts} -> StackSpec.file(path, content, opts)
    end)
  end

  defp mode(path), do: rem(File.stat!(path).mode, 0o1000)
end
