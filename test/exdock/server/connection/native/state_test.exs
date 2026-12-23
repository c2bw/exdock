defmodule Exdock.Server.Connection.Native.StateTest do
  use ExUnit.Case, async: true

  alias Exdock.Protocol.Messages.JobResult
  alias Exdock.Protocol.Command
  alias Exdock.Server.Connection.Native.State
  alias Exdock.Server.Connection.WireMessage
  alias Exdock.Server.Jobs.{Job, Result}

  test "accepts a result only for a job dispatched on the authenticated connection" do
    job = %Job{id: "job-id", name: :container_start, parameters: ["container-id"], data: %{source: :test}}

    state =
      handler_state("node-a")
      |> State.track_dispatched_job(job)

    result = wire_result("job-id", :container_start, "node-a")

    assert {:ok, accepted_state, ^job} =
             State.correlate_wire_result(state, result)

    assert accepted_state.remote_jobs.entries == %{}
    assert {:error, :unknown_job} = State.correlate_wire_result(accepted_state, result)
  end

  test "refresh generations follow dispatch order and survive reverse result order" do
    first = %Job{id: "first-refresh", name: :node_refresh}
    second = %Job{id: "second-refresh", name: :node_refresh}
    state = handler_state("node-a") |> State.track_dispatched_job(first) |> State.track_dispatched_job(second)
    assert {:ok, state, newer} = State.correlate_wire_result(state, wire_result(second.id, :node_refresh, "node-a"))
    assert {:ok, state, older} = State.correlate_wire_result(state, wire_result(first.id, :node_refresh, "node-a"))
    assert is_integer(older.refresh_generation)
    assert older.refresh_generation < newer.refresh_generation
    assert state.remote_jobs.entries == %{}
  end

  test "expires a dispatched job into a terminal timeout result" do
    state =
      handler_state("node-a")
      |> State.track_dispatched_job(%Job{id: "job-id", name: :container_start})

    token = state.remote_jobs.entries["job-id"].token

    assert {:ok, expired_state,
            %JobResult{
              job: %Job{id: "job-id", name: :container_start},
              result: %Result{
                id: "job-id",
                node: "node-a",
                data: nil,
                error: :client_job_timeout
              }
            }} = State.expire_dispatched_job(state, "job-id", token)

    assert expired_state.remote_jobs.entries == %{}
  end

  test "the server deadline exceeds the agent request budget and renews active or queued work" do
    alias Exdock.Protocol.ExecutionBudget
    assert ExecutionBudget.result_timeout() > ExecutionBudget.request_timeout()
    job = %Job{id: "job", name: :image_pull}
    state = handler_state("node-a") |> State.track_dispatched_job(job)
    assert Process.read_timer(state.remote_jobs.entries["job"].timer) > ExecutionBudget.request_timeout()
    old_token = state.remote_jobs.entries["job"].token

    for status <- ["queued", "running"] do
      assert {:ok, renewed} =
               State.renew_dispatched_job(state, WireMessage.progress("job", "image_pull", "node-a", status))

      assert {:error, :unknown_job} = State.expire_dispatched_job(renewed, "job", old_token)
      assert {:ok, accepted, ^job} = State.correlate_wire_result(renewed, wire_result("job", :image_pull, "node-a"))
      assert accepted.remote_jobs.entries == %{}
    end
  end

  test "activity cannot renew unknown, forged or mismatched jobs" do
    state = handler_state("node-a") |> State.track_dispatched_job(%Job{id: "job", name: :container_start})

    for {id, kind, node, reason} <- [
          {"other", "container_start", "node-a", :unknown_job},
          {"job", "image_delete", "node-a", :job_mismatch},
          {"job", "container_start", "node-b", :node_mismatch}
        ] do
      assert {:error, ^reason} = State.renew_dispatched_job(state, WireMessage.progress(id, kind, node, "running"))
    end

    Process.cancel_timer(state.remote_jobs.entries["job"].timer)
  end

  test "activity renewal preserves refresh generation" do
    state = handler_state("node-a") |> State.track_dispatched_job(%Job{id: "refresh", name: :node_refresh})
    generation = state.remote_jobs.entries["refresh"].job.refresh_generation

    assert {:ok, renewed} =
             State.renew_dispatched_job(state, WireMessage.progress("refresh", "node_refresh", "node-a", "running"))

    assert renewed.remote_jobs.entries["refresh"].job.refresh_generation == generation
    Process.cancel_timer(renewed.remote_jobs.entries["refresh"].timer)
  end

  test "ignores stale timeout messages after a job id is retracked" do
    job = %Job{id: "job-id", name: :container_start}

    original_state =
      handler_state("node-a")
      |> State.track_dispatched_job(job)

    stale_token = original_state.remote_jobs.entries["job-id"].token
    current_state = State.track_dispatched_job(original_state, job)

    assert {:error, :unknown_job} =
             State.expire_dispatched_job(current_state, "job-id", stale_token)

    assert Map.has_key?(current_state.remote_jobs.entries, "job-id")
    Process.cancel_timer(current_state.remote_jobs.entries["job-id"].timer)
  end

  test "rejects forged job kinds without consuming the dispatched job" do
    state =
      handler_state("node-a")
      |> State.track_dispatched_job(%Job{id: "job-id", name: :container_start})

    forged_result = wire_result("job-id", :image_delete, "node-a")

    assert {:error, :job_mismatch} = State.correlate_wire_result(state, forged_result)

    assert {:ok, _state, %Job{}} =
             State.correlate_wire_result(state, wire_result("job-id", :container_start, "node-a"))
  end

  test "rejects results from unknown jobs or a different node" do
    state =
      handler_state("node-a")
      |> State.track_dispatched_job(%Job{id: "job-id", name: :container_start})

    assert {:error, :unknown_job} =
             State.correlate_wire_result(
               state,
               wire_result("unknown-job", :container_start, "node-a")
             )

    assert {:error, :node_mismatch} =
             State.correlate_wire_result(
               state,
               wire_result("job-id", :container_start, "node-b")
             )
  end

  defp wire_result(id, name, node) do
    {:ok, kind} = Command.external(name)
    WireMessage.result(id, kind, node, "result", nil)
  end

  defp handler_state(client_name), do: State.new("token") |> State.identify(client_name)
end
