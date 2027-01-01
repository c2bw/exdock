defmodule ExdockWeb.HomepageLive.Overview do
  @moduledoc """
  Cluster state at a glance: a ring of container states, the most important
  finding with its action, and a map with one cell per container.
  """

  use ExdockWeb, :html

  alias ExdockWeb.Commons.ContainerCells
  alias ExdockWeb.Commons.NodeSummary.Indicators
  alias ExdockWeb.PageLive.Utils.URLParam

  attr :info, :map, required: true
  attr :nodes_count, :integer, required: true
  attr :missing, :any, default: {[], []}, doc: "`{offline, waiting}`: known nodes without a connected agent"
  attr :fleet, :list, required: true, doc: "`{nodename, [%{name: name, state: state}]}` rows"
  attr :indicators, :map, default: %{}, doc: "freshness and lifecycle icons by node name"

  def render(assigns) do
    {offline, waiting} = assigns.missing
    counts = assigns.fleet |> Enum.flat_map(&elem(&1, 1)) |> Enum.frequencies_by(& &1.state)
    total = counts |> Map.values() |> Enum.sum()

    assigns =
      assign(assigns,
        counts: counts,
        total: total,
        running: total - count(counts, :stopped),
        arcs: arcs(counts, total),
        verdict: verdict(offline, waiting, counts, total),
        offline?: offline != [],
        known_nodes: assigns.nodes_count + length(offline) + length(waiting),
        stacks: assigns.info.containers,
        images: assigns.info.images
      )

    ~H"""
    <section id="cluster-overview" class="cluster-overview" data-tone={@verdict.tone} aria-label="Cluster overview">
      <div class="cluster-overview-body">
        <div id="overview-containers" class="cluster-ring">
          <svg viewBox="0 0 120 120" aria-hidden="true">
            <circle class="cluster-ring-track" cx="60" cy="60" r="52" />
            <circle
              :for={arc <- @arcs}
              class="cluster-ring-arc"
              data-state={arc.state}
              cx="60"
              cy="60"
              r="52"
              pathLength="100"
              stroke-dasharray={"#{arc.length} 100"}
              stroke-dashoffset={-arc.offset}
            />
          </svg>
          <p class="cluster-ring-label">
            <span class="text-4xl font-semibold leading-none tabular-nums text-high-visibility">{@running}</span>
            <span class="mt-1 text-xs text-low-visibility">of {@total} running</span>
          </p>
        </div>

        <div id="overview-verdict" class="min-w-0">
          <h1 class="text-balance text-2xl font-semibold tracking-tight text-high-visibility">{@verdict.title}</h1>
          <p class="mt-1.5 max-w-prose text-sm text-low-visibility">{@verdict.detail}</p>
          <button
            :if={count(@counts, :unknown) > 0}
            id="check-updates-button"
            type="button"
            phx-click="registry_fetch"
            class="btn-primary mt-4 inline-flex items-center gap-2 px-3 py-2 text-xs phx-click-loading:opacity-60"
          >
            <.icon name="hero-arrow-path" class="size-4" /> Check for updates
          </button>
        </div>

        <div :if={@total > 0} id="fleet-map" class="min-w-0 space-y-3">
          <.link
            :for={{nodename, containers} <- @fleet}
            :if={containers != []}
            navigate={~p"/containers/#{URLParam.encode(nodename)}"}
            class="fleet-node"
            aria-label={node_label(nodename, containers, @indicators[nodename])}
          >
            <span class="flex items-center gap-1.5">
              <span class="min-w-0 truncate font-mono text-xs text-low-visibility">{nodename}</span>
              <Indicators.render :if={@indicators[nodename]} model={@indicators[nodename]} compact?={true} />
            </span>
            <ContainerCells.cells cells={containers} size={if(@total > 80, do: :small, else: :large)} />
          </.link>
          <ContainerCells.legend cells={Enum.flat_map(@fleet, &elem(&1, 1))} />
        </div>
      </div>

      <dl class="cluster-stats">
        <.stat
          id="overview-problems"
          label="Need attention"
          value={count(@counts, :problem)}
          icon="hero-exclamation-triangle"
          tone={count(@counts, :problem) > 0 && "problem"}
        />
        <.stat
          id="overview-updates"
          label="Updates available"
          value={count(@counts, :outdated)}
          icon="hero-arrow-down-on-square"
          tone={count(@counts, :outdated) > 0 && "outdated"}
        />
        <.stat
          id="overview-stacks"
          label="Stacks running"
          value={@stacks.running.stacks_count}
          total={@stacks.combined.stacks_count}
          icon="hero-square-3-stack-3d"
        />
        <.stat
          id="overview-images"
          label="Images in use"
          value={@images.in_use.images_count}
          total={@images.combined.images_count}
          icon="hero-square-2-stack"
        />
        <.stat
          id="overview-nodes"
          label="Nodes connected"
          value={@nodes_count}
          total={if(@known_nodes > @nodes_count, do: @known_nodes)}
          icon="hero-server-stack"
          tone={@offline? && "problem"}
        />
      </dl>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :value, :integer, required: true
  attr :total, :integer, default: nil
  attr :icon, :string, required: true
  attr :tone, :any, default: nil

  defp stat(assigns) do
    ~H"""
    <div id={@id} class="cluster-stat" data-state={@tone}>
      <.icon name={@icon} class="cluster-stat-icon size-5 shrink-0" />
      <div class="min-w-0">
        <dt class="truncate text-xs text-low-visibility">{@label}</dt>
        <dd class="text-lg font-semibold leading-6 tabular-nums text-high-visibility">
          {@value}<span :if={@total} class="text-xs font-medium text-low-visibility"> / {@total}</span>
        </dd>
      </div>
    </div>
    """
  end

  # The numbers only cover connected nodes, so a missing node comes first.
  defp verdict([_ | _] = offline, _waiting, _counts, _total) do
    %{
      tone: "problem",
      title: "#{nodes(offline)} #{if(length(offline) == 1, do: "is", else: "are")} offline",
      detail: "The numbers here do not include the containers of #{Enum.join(offline, ", ")}."
    }
  end

  defp verdict([], waiting, counts, total) do
    case {waiting, verdict(counts, total)} do
      {[_ | _], %{tone: tone}} when tone in ["updated", "unknown"] ->
        %{
          tone: "unknown",
          title: "Waiting for #{nodes(waiting)}",
          detail: "The agent of #{Enum.join(waiting, ", ")} should connect again in a moment."
        }

      {_waiting, verdict} ->
        verdict
    end
  end

  defp verdict(_counts, 0) do
    %{tone: "unknown", title: "No containers yet", detail: "Containers appear here once a node reports them."}
  end

  defp verdict(counts, total) do
    problems = count(counts, :problem)
    outdated = count(counts, :outdated)
    unknown = count(counts, :unknown)

    cond do
      problems > 0 ->
        %{
          tone: "problem",
          title: "#{containers(problems)} #{if(problems == 1, do: "needs", else: "need")} attention",
          detail: "Restarting, or running an image whose update check failed."
        }

      outdated > 0 ->
        %{
          tone: "outdated",
          title: "#{outdated} #{if(outdated == 1, do: "update", else: "updates")} available",
          detail: "Newer images are published for running containers. Open a node to review them."
        }

      unknown > 0 ->
        %{
          tone: "unknown",
          title: "#{containers(unknown)} not checked yet",
          detail: "Compare the running images with their registries to find updates. This does not change any container."
        }

      count(counts, :stopped) == total ->
        %{tone: "unknown", title: "Nothing is running", detail: "Every container in the cluster is stopped."}

      true ->
        %{tone: "updated", title: "Everything is up to date", detail: "All running containers use the latest image."}
    end
  end

  # The link's label replaces its content for screen readers, so it names the icons too.
  defp node_label(nodename, containers, indicators) do
    details = if indicators, do: Indicators.describe(indicators), else: []
    Enum.join(["#{nodename}: #{containers(length(containers))}" | details], ", ")
  end

  defp nodes([_node]), do: "1 node"
  defp nodes(nodes), do: "#{length(nodes)} nodes"

  defp containers(1), do: "1 container"
  defp containers(count), do: "#{count} containers"

  defp arcs(_counts, 0), do: []

  defp arcs(counts, total) do
    {arcs, _offset} =
      ContainerCells.states()
      |> Enum.filter(&(count(counts, &1) > 0))
      |> Enum.map_reduce(0.0, fn state, offset ->
        count = count(counts, state)
        share = count * 100 / total
        # A hairline gap separates neighbouring arcs.
        length = if count == total, do: 100, else: max(share - 1, 0.5)
        {%{state: state, count: count, length: length, offset: offset}, offset + share}
      end)

    arcs
  end

  defp count(counts, state), do: Map.get(counts, state, 0)
end
