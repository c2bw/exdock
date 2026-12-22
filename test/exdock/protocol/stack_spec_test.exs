defmodule Exdock.Protocol.StackSpecTest do
  use ExUnit.Case, async: true

  alias Exdock.Protocol.{Command, StackSpec}
  alias Exdock.Protocol.Command.{StackDeploy, StackRemove}

  test "decodes stack commands" do
    spec = StackSpec.new("web", [StackSpec.file("compose.yaml", "x")])
    assert {:ok, %StackDeploy{spec: ^spec}} = Command.decode(command("stack_deploy", [spec]))
    assert {:ok, %StackRemove{project: "web"}} = Command.decode(command("stack_remove", ["web"]))
  end

  test "rejects paths that leave the stack folder" do
    for path <- ["../x", "/etc/passwd", "a/../../b", "a//b", "./a", "", "a\0b", "a\\b", "a/"] do
      refute StackSpec.safe_path?(path), "expected #{inspect(path)} to be rejected"
      refute StackSpec.valid?(StackSpec.new("web", [StackSpec.file(path, "x")]))
    end

    assert StackSpec.safe_path?("conf/.env")
  end

  test "rejects project names that are not a single folder" do
    for project <- ["..", ".exdock", "a/b", "Web", "", "-x", "web\n"] do
      refute StackSpec.valid_project?(project)
      assert {:error, _} = Command.decode(command("stack_remove", [project]))
    end
  end

  test "rejects duplicate, missing, and oversized files" do
    file = StackSpec.file("compose.yaml", "x")
    refute StackSpec.valid?(StackSpec.new("web", [file, file]))
    refute StackSpec.valid?(StackSpec.new("web", []))
    big = StackSpec.file("compose.yaml", :binary.copy("x", StackSpec.max_bytes() + 1))
    refute StackSpec.valid?(StackSpec.new("web", [big]))
  end

  defp command(kind, args), do: %{"id" => "1", "kind" => kind, "args" => args}
end
