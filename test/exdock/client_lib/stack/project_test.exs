defmodule Exdock.ClientLib.Stack.ProjectTest do
  use ExUnit.Case, async: true

  alias Exdock.ClientLib.Stack.Project

  @config %{
    "services" => %{
      "app" => %{"volumes" => [%{"type" => "bind", "source" => "/s/web/conf", "target" => "/conf"}]},
      "db" => %{"volumes" => [%{"type" => "volume", "source" => "data", "target" => "/data"}]},
      "sec" => %{"secrets" => [%{"source" => "token"}]},
      "near" => %{"volumes" => [%{"type" => "bind", "source" => "/s/web/conf2", "target" => "/c"}]}
    },
    "secrets" => %{"token" => %{"file" => "/s/web/token.txt"}},
    "volumes" => %{"data" => %{"name" => "web_data"}}
  }

  test "labels only services that mount files from Git" do
    override = override(%{"compose.yaml" => "1", "conf/a.yml" => "2", "token.txt" => "3"})
    assert override |> Map.fetch!("services") |> Map.keys() |> Enum.sort() == ["app", "sec"]
  end

  test "changes the label only for services whose files changed" do
    before = override(%{"compose.yaml" => "1", "conf/a.yml" => "2", "token.txt" => "3"})
    later = override(%{"compose.yaml" => "9", "conf/a.yml" => "changed", "token.txt" => "3"})
    assert before["services"]["app"] != later["services"]["app"]
    assert before["services"]["sec"] == later["services"]["sec"]
  end

  test "resolves mounts to real volume names" do
    assert Project.mounts(@config)["db"] == %{"/data" => "web_data"}
    assert Project.mounts(@config)["app"] == %{"/conf" => "/s/web/conf"}
  end

  test "recognises Exdock's own services" do
    refute Project.protected?(@config)
    assert Project.protected?(%{"services" => %{"server" => %{"labels" => %{"exdock.protected" => "true"}}}})
  end

  defp override(files), do: Project.override(@config, "/s/web", files)
end
