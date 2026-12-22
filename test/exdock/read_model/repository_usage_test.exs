defmodule Exdock.ReadModel.RepositoryUsageTest do
  use ExUnit.Case, async: true

  alias Exdock.ReadModel.{Container, Release, Repository, RepositoryUsage}

  @url "https://github.com/grafana/loki"

  test "the highest stable version is the latest, not the most recent patch" do
    usage = usage([], ["v3.6.24", "v4.0.0-rc.7", "v3.7.11", "v3.6.23"])

    assert usage.latest.version == "v3.7.11"
    assert usage.status == :unknown
    assert Enum.map(usage.releases, & &1.release.version) == ["v3.6.24", "v4.0.0-rc.7", "v3.7.11", "v3.6.23"]
    assert Enum.map(usage.releases, & &1.prerelease?) == [false, true, false, false]
  end

  test "a full version is compared with the releases" do
    usage = usage([{"loki", "grafana/loki:3.6.23", :updated}], ["v3.6.24", "v4.0.0-rc.7", "v3.7.11", "v3.6.23"])

    assert usage.status == :behind
    assert usage.newer_count == 2
    assert for(row <- usage.releases, row.newer?, do: row.release.version) == ["v3.6.24", "v3.7.11"]
    assert [%{release: %{version: "v3.6.23"}, running: [%{name: "loki"}]}] = Enum.filter(usage.releases, &(&1.running != []))

    assert usage([{"loki", "grafana/loki:3.7.11", :outdated}], ["v3.7.11"]).status == :current
  end

  test "a moving tag relies on the registry check unless the latest version left its range" do
    releases = ["v3.7.11", "v3.6.24"]

    assert usage([{"loki", "grafana/loki", :updated}], releases).status == :current
    assert %{status: :behind, newer_count: 0} = usage([{"loki", "grafana/loki:latest", :outdated}], releases)
    assert usage([{"loki", "grafana/loki:latest", :unknown}], releases).status == :unknown
    assert usage([{"loki", "grafana/loki:3.7", :updated}], releases).status == :current
    assert %{status: :behind, newer_count: 1} = usage([{"loki", "grafana/loki:3.6", :updated}], releases)
  end

  test "differently numbered images are not compared" do
    assert usage([{"loki", "example/loki:20260101", :updated}], ["v3.7.11"]).status == :unknown
  end

  test "releases without version numbers are matched by name" do
    releases = ["RELEASE.C", "RELEASE.B", "RELEASE.A"]

    assert usage([{"s3", "host:5000/minio:RELEASE.C", :unknown}], releases).status == :current
    assert %{status: :behind, newer_count: 2} = usage([{"s3", "minio:RELEASE.A@sha256:abc", :unknown}], releases)
  end

  test "one outdated container marks the repository, and images are listed once" do
    containers = [{"a", "grafana/loki:3.7.11", :updated}, {"b", "grafana/loki:3.6.24", :updated}]
    usage = usage(containers, ["v3.7.11", "v3.6.24"], ["grafana/loki:3.7.11", "grafana/loki:3.6.24"])

    assert usage.status == :behind
    assert Enum.map(usage.containers, & &1.status) == [:current, :behind]
    assert usage.images == ["grafana/loki"]
  end

  test "a repository without releases says so" do
    assert %{status: :no_releases, latest: nil} = usage([{"loki", "grafana/loki:3.7.11", :updated}], [])
  end

  defp usage(containers, versions, images \\ []) do
    repository = %Repository{url: @url, label: "github.com/grafana/loki", releases: releases(versions)}
    containers = Enum.map(containers, &container/1)
    images = Enum.map(images, &%{name: &1, metadata: %{repository_url: @url}})

    [usage] = RepositoryUsage.build_all([repository], %{"node" => containers}, %{"node" => images})
    usage
  end

  defp releases(versions) do
    for {version, days} <- Enum.with_index(versions) do
      %Release{version: version, repository: @url, time_released: DateTime.add(~U[2026-12-01 00:00:00Z], -days, :day)}
    end
  end

  defp container({name, image_tag, image_status}) do
    core = %{image_tag: image_tag, image_status: image_status, repository_url: @url, is_deleted: false}
    %Container{node: "node", name: name, id: name, core: core, extended: nil}
  end
end
