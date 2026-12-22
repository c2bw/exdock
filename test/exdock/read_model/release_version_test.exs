defmodule Exdock.ReadModel.ReleaseVersionTest do
  use ExUnit.Case, async: true

  alias Exdock.ReadModel.ReleaseVersion

  test "reads the version from release names and image tags" do
    for {text, project, numbers, prerelease?} <- [
          {"v3.13.5", nil, [3, 13, 5], false},
          {"17.11-alpine", nil, [17, 11], false},
          {"release-1.2", nil, [1, 2], false},
          {"loki-3.7.1", "loki", [3, 7, 1], false},
          {"Loki/v3.7.1", "loki", [3, 7, 1], false},
          {"v4.0.0-rc.7", nil, [4, 0, 0], true},
          {"2.0beta1", nil, [2, 0], true}
        ] do
      assert {:ok, %ReleaseVersion{numbers: ^numbers, prerelease?: ^prerelease?}} = ReleaseVersion.parse(text, project)
    end
  end

  test "rejects text that is not a version" do
    for text <- ["latest", "sts", "helm-loki-5.0.0", "RELEASE.2025-01-01T00-00-00Z", ""] do
      assert ReleaseVersion.parse(text, "loki") == :error
    end
  end

  test "compares numerically, pads missing numbers, and puts pre-releases first" do
    assert compare("1.10.0", "1.9.9") == :gt
    assert compare("1.10", "1.10.0") == :eq
    assert compare("2.0.0-rc.1", "2.0.0") == :lt
    assert compare("2.0.0-rc.1", "1.9.0") == :gt
  end

  defp compare(left, right) do
    {:ok, left} = ReleaseVersion.parse(left)
    {:ok, right} = ReleaseVersion.parse(right)
    ReleaseVersion.compare(left, right)
  end
end
