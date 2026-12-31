defmodule Exdock.Server.Notifier.MessageTest do
  use ExUnit.Case, async: true

  alias Exdock.Datetime
  alias Exdock.Server.Notifier.Message
  alias Exdock.Domain.{Repository, TagInfo}

  test "formats job errors and container transitions" do
    assert Message.job_error(:image_pull, "job-1", true, "node-a", :registry_unavailable) ==
             ~s(job_name=image_pull job_id=job-1 automated=true node=node-a error="registry_unavailable")

    assert Message.container_status("node-a", "api", :high, :running, :stopped) ==
             "node=node-a container=api priority=high changed from old=running new=stopped"
  end

  test "formats every supported job error shape" do
    for {error, expected} <- [
          {"plain text", "plain text"},
          {:timeout, "timeout"},
          {{:local_job_failed, :exit, :killed}, "{:local_job_failed, :exit, :killed}"},
          {%{reason: :timeout}, "%{reason: :timeout}"},
          {%RuntimeError{message: "it broke"}, "it broke"}
        ] do
      assert Message.job_error(:image_pull, "job-1", false, nil, error) ==
               ~s(job_name=image_pull job_id=job-1 automated=false node= error="#{expected}")
    end
  end

  test "summarizes failed registry requests without dumping their structs" do
    denied = Regc.Oci.Error.new(:manifest_fetch, :unauthorized, "registry authentication failed", status: 403)

    error =
      {:registry_fetch_failed,
       %{
         request_failures: [
           %{tag: "ghcr.io/example/app:latest", platform: "linux/amd64", reason: denied},
           %{tag: "example/api:latest", platform: "linux/arm64", reason: :timeout}
         ],
         worker_exits: [{:task_exit, :killed}]
       }}

    assert Message.job_error(:registry_fetch, "job-1", false, nil, error) ==
             "job_name=registry_fetch job_id=job-1 automated=false node= error=\"registry fetch failed: " <>
               "ghcr.io/example/app:latest (linux/amd64): registry authentication failed [unauthorized, status 403]; " <>
               "example/api:latest (linux/arm64): timeout; " <>
               "worker exit: {:task_exit, :killed}\""

    incomplete =
      {:registry_fetch_incomplete,
       %{request_failures: [%{tag: "example/local:1", platform: "linux/amd64", reason: :timeout}], worker_exits: []}}

    assert Message.job_error(:registry_fetch, "job-1", true, nil, incomplete) ==
             "job_name=registry_fetch job_id=job-1 automated=true node= error=\"registry fetch incomplete: " <>
               "example/local:1 (linux/amd64): timeout\""
  end

  test "formats repository releases in the configured timezone" do
    released_at = ~U[2026-01-02 03:04:05Z]

    release = %Repository.Release{
      name: "example",
      version: "1.2.3",
      release_url: "https://example.com/releases/1.2.3",
      time_released: released_at
    }

    assert Message.repository_release(release) ==
             ~s(name=example version=1.2.3 release_url=https://example.com/releases/1.2.3 time_released="#{Datetime.utc_to_timezone(released_at)}")
  end

  test "formats registry tags in the configured timezone" do
    published_at = ~U[2026-02-03 04:05:06Z]

    tag = %TagInfo{
      tag: "example/app:latest",
      platform: "linux/amd64",
      latest_date: published_at,
      latest_digest: "sha256:deadbeef"
    }

    assert Message.image_tag(tag) ==
             ~s(tag=example/app:latest platform=linux/amd64 date="#{Datetime.utc_to_timezone(published_at)}" digest=sha256:deadbeef)
  end
end
