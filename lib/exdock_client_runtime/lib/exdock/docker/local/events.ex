defmodule Exdock.Docker.Local.Events do
  @moduledoc """
  Follows the event stream of the local Docker Engine.

  Docker keeps this request open and writes one JSON object per line. The calling
  process reads it until the stream ends, so it runs in a process of its own.
  """

  # Everything that changes what Exdock shows of a container. `exec_*` events are
  # left out on purpose: every health check causes three of them.
  @container_actions ~w(create start restart stop die oom pause unpause rename destroy update health_status)
  @image_actions ~w(pull tag untag delete import load)

  @type event :: {:container, String.t()} | :image

  @doc """
  Sends `{:docker_stream, pid, :open}` and then `{:docker_stream, pid, event}` to
  the consumer. Returns when the stream ends or the consumer is gone.
  """
  @spec stream(Tesla.Client.t(), pid()) :: {:error, term()}
  def stream(conn, consumer) when is_pid(consumer) do
    monitor = Process.monitor(consumer)

    case open(conn) do
      {:ok, %Tesla.Env{status: 200, body: ref}} ->
        send(consumer, {:docker_stream, self(), :open})
        read(ref, monitor, consumer, "")

      {:ok, %Tesla.Env{status: status}} ->
        {:error, {:http_status, status}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # The timeout middleware would run the request in a process that ends with the
  # response headers, and an idle stream must not time out.
  defp open(conn) do
    middleware = conn |> Tesla.Client.middleware() |> Enum.reject(&match?({Tesla.Middleware.Timeout, _}, &1))
    filters = JSON.encode!(%{type: ["container", "image"], event: @container_actions ++ @image_actions})

    middleware
    |> Tesla.client(Tesla.Client.adapter(conn))
    |> Tesla.get("/events?" <> URI.encode_query(filters: filters),
      opts: [adapter: [async: true, recv_timeout: :infinity, pool: false]]
    )
  end

  defp read(ref, monitor, consumer, buffer) do
    receive do
      {:hackney_response, ^ref, chunk} when is_binary(chunk) ->
        {events, buffer} = decode(buffer <> chunk)
        Enum.each(events, &send(consumer, {:docker_stream, self(), &1}))
        read(ref, monitor, consumer, buffer)

      {:hackney_response, ^ref, :done} ->
        {:error, :closed}

      {:hackney_response, ^ref, {:error, reason}} ->
        {:error, reason}

      {:DOWN, ^monitor, :process, _pid, _reason} ->
        {:error, :consumer_down}
    end
  end

  @doc "Decodes the complete lines of a buffer and returns the unfinished rest."
  @spec decode(binary()) :: {[event()], binary()}
  def decode(buffer) when is_binary(buffer) do
    {lines, [rest]} = buffer |> :binary.split("\n", [:global]) |> Enum.split(-1)
    {Enum.flat_map(lines, &event/1), rest}
  end

  defp event(line) do
    case JSON.decode(line) do
      {:ok, %{"Type" => "container", "Action" => action, "Actor" => %{"ID" => id}}} when is_binary(id) and id != "" ->
        if name(action) in @container_actions, do: [{:container, id}], else: []

      {:ok, %{"Type" => "image", "Action" => action}} ->
        if name(action) in @image_actions, do: [:image], else: []

      _other ->
        []
    end
  end

  # Health events carry their result, as in "health_status: healthy".
  defp name(action) when is_binary(action), do: action |> String.split(":", parts: 2) |> hd()
  defp name(_action), do: nil
end
