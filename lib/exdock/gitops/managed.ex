defmodule Exdock.GitOps.Managed do
  @moduledoc """
  Tells the rest of the server which Compose projects belong to Git.

  Lookups happen for every container of every automation run, while the set only
  changes when Git does. `:persistent_term` fits that use.
  """

  @project_label "com.docker.compose.project"
  @service_label "com.docker.compose.service"

  @type stacks :: %{{String.t(), String.t()} => boolean()}

  @spec put(stacks()) :: :ok
  def put(stacks) when is_map(stacks) do
    if get() != stacks, do: :persistent_term.put(__MODULE__, stacks)
    :ok
  end

  @doc "Returns whether Git defines this project, deployed or not."
  @spec known?(String.t(), String.t() | nil) :: boolean()
  def known?(node, project), do: Map.has_key?(get(), {node, project})

  @spec any?() :: boolean()
  def any?, do: get() != %{}

  @doc "Returns whether Exdock deployed this project from Git. Always false while GitOps is off."
  @spec deployed?(String.t(), String.t()) :: boolean()
  def deployed?(node, project), do: Map.get(get(), {node, project}, false)

  @doc "Returns whether Exdock deployed this container's stack from Git."
  @spec container?(map()) :: boolean()
  def container?(%{node: node} = container) do
    case identity(container) do
      {project, _service} -> deployed?(node, project)
      nil -> false
    end
  end

  @doc "Compose project and service of a container, or `nil` outside Compose."
  @spec identity(map()) :: {String.t(), String.t()} | nil
  def identity(%{core: %{configuration: %{labels: %{@project_label => project, @service_label => service}}}}),
    do: {project, service}

  def identity(_container), do: nil

  defp get, do: :persistent_term.get(__MODULE__, %{})
end
