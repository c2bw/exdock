defmodule Exdock.Server.Connection.Native.Handler do
  @moduledoc "Native transport adapter retaining Exdock validation, job tracking and mappings."
  use NodeWire.Handler
  alias Exdock.Server.Connection.{Handshake, Protocol, RuntimeBundleProvider}
  alias Exdock.Server.Connection.Native.{MessageEffects, State}
  alias Exdock.Protocol.{AgentMetadata, Message}

  def init(config),
    do:
      {:ok,
       %{
         domain: State.new(config.token),
         bundle: nil
       }}

  def authenticate(%{"node" => node, "agent_version" => version, "auth_token" => token}, _, s) do
    with :ok <- Exdock.NodeId.validate(node),
         :ok <- Handshake.validate_client(version, s.domain.auth_key, token) do
      {:ok, node, %{s | domain: State.identify(s.domain, node)}}
    else
      _ -> {:error, :authentication_failed, s}
    end
  end

  def authenticate(_, _, s), do: {:error, :authentication_failed, s}

  def handle_negotiated(_, s) do
    case RuntimeBundleProvider.build() do
      {:ok, bundle} -> {:noreply, %{s | bundle: bundle}, [{:send, {:runtime_bundle, bundle}}]}
      _ -> {:stop, :bundle_failed, s}
    end
  end

  def validate_message(
        :ready,
        %{"bundle_version" => v, "digest" => d, "metadata" => metadata},
        _,
        s
      ) do
    with true <- Handshake.ready?(s.bundle["version"], s.bundle["digest"], v, d),
         {:ok, metadata} <- AgentMetadata.sanitize(metadata) do
      {:ok, metadata}
    else
      _ -> {:error, :invalid_ready}
    end
  end

  def validate_message(name, payload, _, _)
      when name in [:progress, :result, :resource_sample, :docker_change, :container_stats],
      do: Protocol.validate_payload(name, payload)

  # Set before the phase, so that the lifecycle observer gets it with the ready event.
  def handle_message({:ready, metadata}, _, s),
    do: {:noreply, s, [{:put_metadata, metadata}, {:phase, :ready}]}

  def handle_message({_name, message}, _, s),
    do: {:noreply, %{s | domain: MessageEffects.apply_message(s.domain, message)}}

  def validate_outgoing(:command, p, _, _),
    do: if(Message.valid_command?(p), do: {:ok, p}, else: {:error, :invalid_command})

  def validate_outgoing(:docker_events, p, _, _),
    do: if(Message.valid_docker_events?(p), do: {:ok, p}, else: {:error, :invalid_docker_events})

  def validate_outgoing(:collect_stats, p, _, _),
    do: if(Message.valid_collect_stats?(p), do: {:ok, p}, else: {:error, :invalid_collect_stats})

  def validate_outgoing(:runtime_bundle, p, _, _), do: {:ok, p}

  def handle_sent({:track_job, job}, _, s),
    do: {:noreply, %{s | domain: State.track_dispatched_job(s.domain, job)}}

  def handle_info({:remote_job_timeout, id, token}, _, s) do
    case State.expire_dispatched_job(s.domain, id, token) do
      {:ok, domain, message} ->
        {:noreply, %{s | domain: MessageEffects.forward(domain, message)}}

      _ ->
        {:noreply, s}
    end
  end
end
