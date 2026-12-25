defmodule Exdock.Server.State.ClientMessages.ContainerStats do
  @moduledoc """
  Applies one round of periodic container statistics.

  The numbers on the pages are kept in memory only. The history is written by
  `Exdock.Metrics.Store`, so that a slow disk never holds up the state owner.
  """

  alias Exdock.Domain
  alias Exdock.Domain.Container.Resources.Record
  alias Exdock.Metrics.Sample
  alias Exdock.Protocol.Messages
  alias Exdock.Server.State
  alias Exdock.Server.State.Effects
  alias Exdock.Server.State.MetricsCollection
  alias Exdock.Server.State.Storage.Containers

  @spec reduce(State.t(), Messages.ContainerStats.t(), DateTime.t()) :: {State.t(), [Effects.effect()]}
  def reduce(%State{} = state, %Messages.ContainerStats{node: node, samples: samples}, %DateTime{} = occurred_at) do
    # An agent may send one more round before it learns that this was turned off.
    if MetricsCollection.enabled?(state), do: apply_samples(state, node, samples, occurred_at), else: {state, []}
  end

  defp apply_samples(state, node, samples, occurred_at) do
    samples = for sample <- samples, %Record{} = record <- [Record.new(sample.sample)], do: {sample, record}
    points = Enum.map(samples, fn {sample, record} -> Sample.point(node, sample, record, occurred_at) end)
    records = Map.new(samples, fn {sample, record} -> {sample.id, record} end)

    if points == [], do: {state, []}, else: {put_records(state, node, records), [{:store_metrics, points}, broadcast()]}
  end

  defp put_records(%State{cluster: %{storage: storage} = cluster} = state, node, records) do
    containers =
      storage
      |> Containers.list_node(node)
      |> Enum.map(fn container ->
        case Map.fetch(records, container.id) do
          {:ok, record} -> Domain.Container.set_resources(container, record)
          :error -> container
        end
      end)

    storage = Containers.set_node(storage, node, containers)
    State.bump_revision(%{state | cluster: %{cluster | storage: storage}})
  end

  defp broadcast, do: {:broadcast, :containers, delayed: true, delay_ms: 750}
end
