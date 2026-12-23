defmodule Exdock.Server.Logging.Status.StackAction do
  @moduledoc false

  use Exdock.Server.Logging.Status.JobBehaviour

  alias Exdock.GitOps.Deployment
  alias Exdock.Server.Jobs.Payload.StackAction
  alias Exdock.Server.Logging.Status.{ImageAction, Lifecycle}

  @actions %{
    stack_deploy: %{label: "Deploy Stack", verb: "deploying", done: "deployed", error: "deploy stack"},
    stack_preview: %{label: "Preview Stack", verb: "previewing", done: "previewed", error: "preview stack"},
    stack_remove: %{label: "Remove Stack", verb: "removing", done: "removed", error: "remove stack"}
  }

  @impl true
  def data_init(%StackAction{project: project}), do: project

  @impl true
  def log(%StackAction{node: node, project: project}), do: {%{node: node, project: project, image_changes: []}, []}

  @impl true
  def add(status, %Lifecycle{job_name: name, locations: locations, data: %StackAction{project: project}}) do
    %{label: label, verb: verb} = Map.fetch!(@actions, name)
    ImageAction.add(status, label, locations, project, verb)
  end

  @impl true
  def update(status, %Lifecycle{}), do: status

  @impl true
  def result(status, %Lifecycle{job_name: name, node: node, data: data, error: nil}) do
    %{label: label, done: done} = Map.fetch!(@actions, name)
    ImageAction.result_success(status, label, done, project(data), node)
  end

  def result(status, %Lifecycle{job_name: name, node: node, data: data, error: error, occurred_at: occurred_at}) do
    %{label: label, error: action} = Map.fetch!(@actions, name)
    ImageAction.result_error(status, label, action, node, project(data), summary(error), occurred_at)
  end

  @impl true
  def completion_log_options(_status, %Lifecycle{data: %{"previous" => previous, "containers" => containers}})
      when is_list(previous) and is_list(containers),
      do: [lazy: true, change_message_data: {:image_changes, Deployment.image_changes(previous, containers)}]

  def completion_log_options(_status, _lifecycle), do: [lazy: true]

  defp project(%{"project" => project}), do: project
  defp project(_data), do: "stack"

  # Compose errors can span many lines. The stack page shows them in full.
  defp summary(error) when is_binary(error) do
    error |> String.split("\n", trim: true) |> List.last("failed") |> String.slice(0, 300)
  end

  defp summary(error), do: error
end
