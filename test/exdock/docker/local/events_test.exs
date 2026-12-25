defmodule Exdock.Docker.Local.EventsTest do
  use ExUnit.Case, async: true

  alias Exdock.Docker.Local.Events

  test "decodes lines that arrive split over several chunks" do
    stream = line("container", "start", "abc") <> line("image", "pull", "nginx:latest")
    {first, second} = String.split_at(stream, 30)

    assert {[], rest} = Events.decode(first)
    assert {[{:container, "abc"}, :image], ""} = Events.decode(rest <> second)
  end

  test "keeps health results and ignores what does not change a container" do
    stream =
      line("container", "exec_create: /bin/check", "a") <>
        line("container", "exec_die", "a") <>
        line("container", "health_status: healthy", "b") <>
        line("container", "destroy", "c") <>
        line("network", "connect", "d") <> "not json\n{}\n"

    assert {[{:container, "b"}, {:container, "c"}], ""} = Events.decode(stream)
  end

  defp line(type, action, id), do: JSON.encode!(%{Type: type, Action: action, Actor: %{ID: id}}) <> "\n"
end
