defmodule ExdockWeb.HomepageLive.OfflineNodeCard do
  @moduledoc "Dashboard card of a known node whose agent is not connected."

  use ExdockWeb, :html

  alias Exdock.Datetime

  # Agents reconnect within seconds after an update of the agent or the server.
  @patience_seconds 60

  @doc "Separates nodes that are offline from those that may be back in a moment. Returns `{offline, waiting}`."
  @spec split(map(), DateTime.t()) :: {[String.t()], [String.t()]}
  def split(offline, now) do
    offline |> Map.keys() |> Enum.sort() |> Enum.split_with(&(not waiting?(offline[&1], now)))
  end

  attr :id, :string, required: true
  attr :nodename, :string, required: true
  attr :entry, :map, required: true
  attr :clock_now, :any, required: true

  def render(assigns) do
    assigns = assign(assigns, waiting?: waiting?(assigns.entry, assigns.clock_now))

    ~H"""
    <li>
      <article
        id={@id}
        class="offline-node-card flex h-full flex-col gap-3 p-4"
        data-offline-node={@nodename}
        data-state={if(@waiting?, do: "waiting", else: "offline")}
      >
        <header class="flex flex-wrap items-center gap-x-3 gap-y-2">
          <.icon name="hero-server-stack" class="size-5 shrink-0 text-low-visibility" />
          <h2 class="min-w-0 truncate font-mono text-base font-bold text-high-visibility">{@nodename}</h2>
          <span class="offline-node-state">{if(@waiting?, do: "Waiting for the agent", else: "Offline")}</span>
          <div :if={!@waiting?} class="ms-auto shrink-0">
            <.confirm_delete
              id={@id <> "-forget"}
              event="node_forget"
              label="Forget"
              question="It comes back if its agent connects."
              description={"Forget #{@nodename}"}
              phx-value-node={@nodename}
            />
          </div>
        </header>
        <p class="text-sm text-low-visibility">
          Last seen {Datetime.elapsed_since(@entry.last_seen, @clock_now)} ago.
          <span :if={!@waiting?}>Check that the host is running and that its agent can reach this server.</span>
        </p>
      </article>
    </li>
    """
  end

  defp waiting?(%{since: since}, now), do: DateTime.diff(now, since) < @patience_seconds
end
