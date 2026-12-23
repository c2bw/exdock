defmodule ExdockWeb.StacksLive.Presentation do
  @moduledoc "Words and colors for the state of a stack."

  alias Exdock.Datetime

  @type tone :: :good | :busy | :attention | :bad | :quiet

  # Exdock neither does nor knows anything new about these while GitOps is off.
  @on_hold [:synced, :pending, :retrying, :failed, :drifted, :removing]

  @spec status(map()) :: {String.t(), tone()}
  def status(%{enabled?: false, operation: nil, status: status}) when status in @on_hold, do: {"On hold", :quiet}
  def status(%{status: status}), do: status_label(status)

  defp status_label(:synced), do: {"Up to date", :good}
  defp status_label(:deploying), do: {"Deploying", :busy}
  defp status_label(:removing), do: {"Removing", :busy}
  defp status_label(:pending), do: {"Waiting to deploy", :busy}
  defp status_label(:drifted), do: {"Being repaired", :busy}
  defp status_label(:retrying), do: {"Will retry", :attention}
  defp status_label(:takeover), do: {"Needs approval", :attention}
  defp status_label(:confirm_removal), do: {"Needs approval", :attention}
  defp status_label(:failed), do: {"Failed", :bad}
  defp status_label(:paused), do: {"Paused", :quiet}
  defp status_label(:waiting_for_node), do: {"Node offline", :quiet}

  @doc "One sentence that tells what is going on and what happens next."
  @spec summary(map(), DateTime.t()) :: String.t()
  def summary(%{enabled?: false, operation: nil, status: status} = stack, _now)
      when status in [:waiting_for_node | @on_hold],
      do: hold_summary(status, stack)

  def summary(%{status: :takeover}, _now), do: "Its containers were not deployed by Exdock. Review the changes first."

  def summary(%{status: :confirm_removal}, _now),
    do: "Git no longer contains any stack for this node. Nothing is removed until you approve it."

  def summary(%{status: :deploying, progress: [_ | _] = progress}, _now), do: List.last(progress)
  def summary(%{status: :deploying}, _now), do: "Docker Compose is running on the node."
  def summary(%{status: :removing}, _now), do: "Deleted from Git. Its volumes are kept."
  def summary(%{status: :pending}, _now), do: "A new version is about to be deployed."
  def summary(%{status: :paused}, _now), do: "Exdock leaves this stack alone until you resume it."

  def summary(%{status: :waiting_for_node}, _now),
    do: "Exdock continues when the node connects and reports its containers."

  def summary(%{status: :retrying, retry_at: %DateTime{} = at} = stack, now),
    do: "#{problem(stack)} Next attempt #{upcoming(at, now)}."

  def summary(%{status: :failed} = stack, _now), do: "#{problem(stack)} Exdock waits for a new commit or for you."
  def summary(%{status: :drifted, drift: drift}, _now), do: "#{Enum.join(drift, ", ")}."
  def summary(%{last_error: error}, _now) when is_binary(error), do: "Last operation failed: #{last_line(error)}"

  def summary(%{held: [_ | _] = held}, _now),
    do: "Stopped by you: #{held |> Enum.map(& &1.service) |> Enum.uniq() |> Enum.join(", ")}"

  def summary(%{deployed_at: %DateTime{} = at}, now), do: "Deployed #{ago(at, now)}"
  def summary(_stack, _now), do: "Not deployed yet"

  @spec reason(String.t()) :: String.t()
  def reason("update"), do: "New version from Git"
  def reason("manual"), do: "Deployed by you"
  def reason("repair"), do: "Repaired after a change outside Exdock"
  def reason("start"), do: "Started by you"
  def reason("images"), do: "Image update"
  def reason("recreate"), do: "Recreated by you"
  def reason("takeover"), do: "Taken over"
  def reason("remove"), do: "Removed after deletion from Git"
  def reason(other), do: other

  @spec short(String.t() | nil) :: String.t()
  def short(nil), do: "none"
  def short(commit), do: String.slice(commit, 0, 8)

  @spec short_image(String.t()) :: String.t()
  defdelegate short_image(id), to: ExdockWeb.PageLive.Log.EntryViewModel

  @doc "Address of a commit on the Git host, when it can be derived."
  @spec commit_url(String.t(), String.t() | nil) :: String.t() | nil
  def commit_url("http" <> _ = url, commit) when is_binary(commit),
    do: "#{url |> String.trim_trailing("/") |> String.replace_suffix(".git", "")}/commit/#{commit}"

  def commit_url(_url, _commit), do: nil

  @spec ago(DateTime.t(), DateTime.t()) :: String.t()
  def ago(at, now) do
    if DateTime.diff(now, at) < 5, do: "just now", else: Datetime.duration_until(now, at) <> " ago"
  end

  defp hold_summary(:removing, _stack), do: "Deleted from Git. Its containers are removed when you turn GitOps on."
  defp hold_summary(_status, %{deployed?: true}), do: "Exdock leaves this stack alone while GitOps is off."
  defp hold_summary(_status, _stack), do: "Deployed when you turn GitOps on."

  defp upcoming(at, now) do
    if DateTime.after?(at, now), do: "in " <> Datetime.duration_until(at, now), else: "soon"
  end

  defp problem(%{last_error: error}) when is_binary(error), do: sentence(last_line(error))
  defp problem(%{drift: [_ | _] = drift}), do: sentence("#{Enum.join(drift, ", ")} again after a repair")
  defp problem(_stack), do: "It could not be deployed."

  defp sentence(text), do: String.trim_trailing(text, ".") <> "."
  defp last_line(text), do: text |> String.split("\n", trim: true) |> List.last("unknown error")
end
