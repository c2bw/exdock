defmodule Exdock.GitOps.Overview do
  @moduledoc "Everything the Stacks page shows, without file contents or credentials."

  alias Exdock.GitOps.{Decision, Source, Stack, Store}

  defstruct enabled?: true, sources: [], stacks: []

  @type t :: %__MODULE__{enabled?: boolean(), sources: [map()], stacks: [map()]}

  @spec build(keyword()) :: t()
  def build(live \\ []) do
    checking = Keyword.get(live, :checking, [])
    operations = Keyword.get(live, :operations, %{})
    previews = Keyword.get(live, :previews, %{})
    containers = Keyword.get(live, :containers, fn _stack -> [] end)
    holds = Enum.group_by(Store.holds(), &{&1.node, &1.project})
    now = DateTime.utc_now()
    enabled? = Store.enabled?()

    decide =
      Keyword.get_lazy(live, :decide, fn ->
        fn stack -> Decision.evaluate(stack, services(holds[{stack.node, stack.project}]), nil, now) end
      end)

    %__MODULE__{
      enabled?: enabled?,
      sources: Enum.map(Store.sources(), &source(&1, &1.id in checking)),
      stacks:
        Enum.map(Store.stacks(), fn stack ->
          stack
          |> stack(operations[stack.id], decide.(stack))
          |> Map.merge(%{
            enabled?: enabled?,
            held: holds[{stack.node, stack.project}] |> List.wrap() |> Enum.map(&Map.take(&1, [:service, :container])),
            preview: preview(previews[stack.id], stack.tree),
            existing: containers.(stack)
          })
        end)
    }
  end

  defp preview({tree, result}, tree), do: result
  defp preview(_outdated, _tree), do: nil

  defp source(%Source{} = source, checking?) do
    source
    |> Map.take([:id, :url, :branch, :username, :commit, :commit_title, :problems, :last_error, :checked_at])
    |> Map.merge(%{name: Source.name(source), checking?: checking?, private?: is_binary(source.token)})
  end

  defp stack(%Stack{} = stack, operation, decision) do
    stack
    |> Map.take([
      :id,
      :source_id,
      :node,
      :project,
      :path,
      :commit,
      :deployed_commit,
      :deployed_at,
      :services,
      :last_error,
      :last_output,
      :retry_at,
      :paused
    ])
    |> Map.merge(%{
      source_name: Source.name(stack.source),
      source_url: stack.source.url,
      status: status(operation, decision),
      operation: operation && operation.reason,
      progress: if(operation, do: operation.progress, else: []),
      deployed?: Stack.deployed?(stack),
      current?: Stack.current?(stack),
      drift: decision.drift
    })
  end

  defp status(nil, decision), do: decision.status
  defp status(%{reason: :preview}, decision), do: decision.status
  defp status(%{reason: :remove}, _decision), do: :removing
  defp status(_operation, _decision), do: :deploying

  defp services(nil), do: []
  defp services(holds), do: Enum.map(holds, & &1.service)
end
