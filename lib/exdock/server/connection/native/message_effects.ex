defmodule Exdock.Server.Connection.Native.MessageEffects do
  @moduledoc """
  Applies validated agent messages at the connection boundary.

  Results are matched with the job dispatched on this connection, progress
  renews its deadline, and accepted messages are forwarded to the state owner.
  """

  require Logger

  alias Exdock.Runtime.Coordinator
  alias Exdock.Server.Connection.{ClientMessageAdapter, WireMessage}
  alias Exdock.Server.Connection.Native.State

  @spec apply_message(State.t(), WireMessage.t()) :: State.t()
  def apply_message(%State{} = state, %WireMessage{type: :result} = message) do
    case State.correlate_wire_result(state, message) do
      {:ok, state, job} ->
        message |> ClientMessageAdapter.to_job_result(job) |> forward_or_reject(state)

      {:error, reason} ->
        Logger.warning("Rejected uncorrelated job result from [#{state.client_name}]: #{inspect(reason)}")
        state
    end
  end

  def apply_message(%State{} = state, %WireMessage{type: :progress} = message) do
    case State.renew_dispatched_job(state, message) do
      {:ok, state} -> message |> ClientMessageAdapter.to_internal() |> forward_or_reject(state)
      {:error, _reason} = error -> forward_or_reject(error, state)
    end
  end

  def apply_message(%State{} = state, %WireMessage{} = message),
    do: message |> ClientMessageAdapter.to_internal() |> forward_or_reject(state)

  @spec forward(State.t(), term()) :: State.t()
  def forward(%State{} = state, message) do
    Coordinator.client_message(state.client_name, message)
    state
  end

  defp forward_or_reject({:ok, message}, state), do: forward(state, message)

  defp forward_or_reject({:error, reason}, state) do
    Logger.warning("Rejected authenticated wire message from [#{state.client_name}]: #{inspect(reason)}")
    state
  end
end
