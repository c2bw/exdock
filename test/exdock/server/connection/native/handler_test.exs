defmodule Exdock.Server.Connection.Native.HandlerTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Exdock.Protocol.Message
  alias Exdock.Server.Connection.Native.Handler
  alias Exdock.Server.Connection.RuntimeBundleProvider
  alias Exdock.Server.Jobs.Job

  @hello %{"node" => "node-a", "agent_version" => "1.2.0", "auth_token" => "token"}
  @metadata %{"platform" => "linux/amd64", "agent_version" => "1.2.0", "elixir_version" => "1.20.2", "otp_release" => "29"}

  setup do
    {:ok, state} = Handler.init(%{token: "token"})
    %{state: state}
  end

  test "accepts a valid agent and refuses every other hello", %{state: state} do
    assert {:ok, "node-a", %{domain: %{client_name: "node-a"}}} = Handler.authenticate(@hello, nil, state)

    for change <- [%{"auth_token" => "wrong"}, %{"agent_version" => "0.0.1"}, %{"node" => "bad node!"}] do
      assert {:error, :authentication_failed, ^state} = Handler.authenticate(Map.merge(@hello, change), nil, state)
    end

    assert {:error, :authentication_failed, ^state} = Handler.authenticate(%{}, nil, state)
  end

  test "accepts readiness only for the offered bundle and with valid metadata", %{state: state} do
    assert {:noreply, state, [{:send, {:runtime_bundle, bundle}}]} = Handler.handle_negotiated(nil, state)
    ready = %{"bundle_version" => RuntimeBundleProvider.version(), "digest" => bundle["digest"], "metadata" => @metadata}

    assert {:ok, @metadata} = Handler.validate_message(:ready, ready, nil, state)

    for change <- [%{"digest" => "other"}, %{"bundle_version" => "2"}, %{"metadata" => %{}}] do
      assert {:error, :invalid_ready} = Handler.validate_message(:ready, Map.merge(ready, change), nil, state)
    end
  end

  test "keeps what the agent reported before it becomes ready", %{state: state} do
    assert {:noreply, ^state, [{:put_metadata, @metadata}, {:phase, :ready}]} =
             Handler.handle_message({:ready, @metadata}, nil, state)
  end

  test "sends only commands from the fixed list", %{state: state} do
    command = Message.command("job-id", :container_start, ["container-id"])
    assert {:ok, ^command} = Handler.validate_outgoing(:command, command, nil, state)

    arbitrary = %{"id" => "job-id", "kind" => "arbitrary_rpc", "args" => []}
    assert {:error, :invalid_command} = Handler.validate_outgoing(:command, arbitrary, nil, state)
  end

  test "rejects messages about unknown jobs and keeps the connection", %{state: state} do
    {:ok, "node-a", state} = Handler.authenticate(@hello, nil, state)

    for {type, payload} <- [
          result: Message.result("unknown", "container_start", "node-a", "container", nil),
          progress: Message.progress("unknown", "container_start", "node-a", "running")
        ] do
      {:ok, message} = Handler.validate_message(type, payload, nil, state)

      log = capture_log(fn -> assert {:noreply, ^state} = Handler.handle_message({type, message}, nil, state) end)
      assert log =~ "node-a"
      assert log =~ "unknown_job"
    end
  end

  test "finishes a job whose deadline passed once", %{state: state} do
    {:ok, "node-a", state} = Handler.authenticate(@hello, nil, state)
    {:noreply, state} = Handler.handle_sent({:track_job, %Job{id: "expired", name: :container_stop}}, nil, state)
    timeout = {:remote_job_timeout, "expired", state.domain.remote_jobs.entries["expired"].token}

    assert {:noreply, expired} = Handler.handle_info(timeout, nil, state)
    assert expired.domain.remote_jobs.entries == %{}
    assert {:noreply, ^expired} = Handler.handle_info(timeout, nil, expired)
  end
end
