defmodule Exdock.GitOps.Decision do
  @moduledoc """
  Decides what a stack needs, without doing it.

  The three rules that matter most are that a container the user stopped is
  never started, that containers Exdock did not create are never replaced
  without approval, and that nothing happens while the node's real state is
  unknown.
  """

  alias Exdock.GitOps.Stack

  @max_attempts 3
  @backoff_seconds [60, 300, 900]
  # A container that keeps running this long after a repair is considered healthy.
  @healthy_after_seconds 900
  @finished_restart_policies [nil, "", "no", "on-failure"]

  @type observed_container :: %{
          id: String.t(),
          name: String.t(),
          project: String.t(),
          service: String.t(),
          running?: boolean(),
          exit_code: integer() | nil,
          restart: String.t() | nil
        }
  @type status ::
          :waiting_for_node
          | :paused
          | :takeover
          | :confirm_removal
          | :removing
          | :pending
          | :retrying
          | :failed
          | :drifted
          | :synced
  @type action :: nil | :deploy | :repair | :remove
  @type t :: %{status: status(), action: action(), drift: [String.t()]}

  @doc """
  Evaluates one stack.

  `observed` holds the project's containers on the node, or `nil` when the node
  is offline or has not reported yet.
  """
  @spec evaluate(Stack.t(), [String.t()], [observed_container()] | nil, DateTime.t()) :: t()
  def evaluate(stack, held_services, observed, now)

  def evaluate(%Stack{paused: true}, _held, _observed, _now), do: result(:paused)

  def evaluate(%Stack{gone: true, removal_approved: false}, _held, _observed, _now), do: result(:confirm_removal)

  def evaluate(%Stack{}, _held, nil, _now), do: result(:waiting_for_node)

  def evaluate(%Stack{gone: true} = stack, _held, _observed, now), do: attempt(stack, :removing, :remove, [], now)

  def evaluate(%Stack{deployed_tree: nil, adopted: false}, _held, [_ | _], _now), do: result(:takeover)

  def evaluate(%Stack{} = stack, held, observed, now) do
    if Stack.current?(stack),
      do: evaluate_drift(stack, held, observed, now),
      else: attempt(stack, :pending, :deploy, [], now)
  end

  defp evaluate_drift(stack, held, observed, now) do
    case drift(stack, held, observed) do
      [] -> result(:synced)
      drift -> attempt(stack, :drifted, :repair, drift, now)
    end
  end

  @doc "Lists the differences between what was deployed and what exists now."
  @spec drift(Stack.t(), [String.t()], [observed_container()]) :: [String.t()]
  def drift(%Stack{containers: containers}, held, observed) do
    by_id = Map.new(observed, &{&1.id, &1})
    services = MapSet.new(observed, & &1.service)

    for %{"service" => service} = expected <- containers,
        service not in held,
        reason = difference(expected, by_id[expected["id"]], service in services),
        do: "#{service} #{reason}"
  end

  @doc "Changes that record a failed attempt."
  @spec failed_attempt(Stack.t(), DateTime.t()) :: keyword()
  def failed_attempt(%Stack{attempts: attempts}, now) do
    delay = Enum.at(@backoff_seconds, attempts, List.last(@backoff_seconds))
    [attempts: attempts + 1, retry_at: now |> DateTime.add(delay) |> DateTime.truncate(:second)]
  end

  @doc "Returns whether earlier repairs can be forgotten."
  @spec healthy_again?(Stack.t(), DateTime.t()) :: boolean()
  def healthy_again?(%Stack{attempts: 0}, _now), do: false
  def healthy_again?(%Stack{deployed_at: nil}, _now), do: false
  def healthy_again?(%Stack{deployed_at: at}, now), do: DateTime.diff(now, at) >= @healthy_after_seconds

  # One-shot services end on their own. Cleaning up their stopped container
  # must not make them run again.
  defp difference(expected, nil, false), do: if(finished?(expected), do: nil, else: "was removed")
  defp difference(expected, nil, true), do: if(finished?(expected), do: nil, else: "was replaced")
  defp difference(_expected, %{running?: true}, _present?), do: nil

  defp difference(expected, %{exit_code: 0}, _present?),
    do: if(expected["restart"] in @finished_restart_policies, do: nil, else: "is stopped")

  defp difference(_expected, _stopped, _present?), do: "is stopped"

  defp finished?(%{"state" => "exited", "exit_code" => 0, "restart" => restart}),
    do: restart in @finished_restart_policies

  defp finished?(_expected), do: false

  defp attempt(%Stack{attempts: attempts}, _status, _action, drift, _now) when attempts >= @max_attempts,
    do: %{result(:failed) | drift: drift}

  defp attempt(%Stack{retry_at: retry_at}, status, action, drift, now) do
    if retry_at && DateTime.after?(retry_at, now),
      do: %{result(:retrying) | drift: drift},
      else: %{status: status, action: action, drift: drift}
  end

  defp result(status), do: %{status: status, action: nil, drift: []}
end
