defmodule Exdock.ClientLib.Container.LogLimitTest do
  use ExUnit.Case, async: true

  alias Exdock.ClientLib.Container.LogLimit

  test "keeps everything that fits" do
    assert LogLimit.newest(["one\n", "two\n"], 8) == ["one\n", "two\n"]
    assert LogLimit.newest([]) == []
  end

  test "drops the oldest entries first and says so" do
    assert [notice, "two\n", "three\n"] = LogLimit.newest(["one\n", "two\n", "three\n"], 10)
    assert notice =~ "Older lines are left out"
  end

  test "cuts the single entry of a TTY container at a line break" do
    assert [_notice, "two\nthree\n"] = LogLimit.newest(["one\ntwo\nthree\n"], 12)
  end

  test "keeps the default well below the message limit of the connection" do
    entries = List.duplicate(String.duplicate("x", 16_000) <> "\n", 5_000)
    assert entries |> LogLimit.newest() |> IO.iodata_length() < 5 * 1_024 * 1_024
  end
end
