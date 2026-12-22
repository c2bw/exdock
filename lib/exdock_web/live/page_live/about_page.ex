defmodule ExdockWeb.PageLive.AboutPage do
  @moduledoc "About modal content: what Exdock does, how to use it, and the icon legend."

  use ExdockWeb, :html

  attr :id, :string, required: true

  def render(assigns) do
    assigns = assign(assigns, steps: steps(), legend: legend())

    ~H"""
    <div id={@id} class="space-y-6">
      <section aria-labelledby="about-use-title">
        <h3 id="about-use-title" class="modal-section-title">How to use it</h3>
        <ul class="mt-2 grid gap-2 sm:grid-cols-2">
          <li :for={step <- @steps} class="modal-card flex gap-3 p-3">
            <.icon name={step.icon} class="mt-0.5 size-5 shrink-0 text-eye" />
            <div>
              <p class="text-sm font-semibold text-high-visibility">{step.title}</p>
              <p class="mt-0.5 text-xs leading-5 text-low-visibility">{step.text}</p>
            </div>
          </li>
        </ul>
      </section>

      <section id="about-legend" aria-labelledby="about-legend-title">
        <h3 id="about-legend-title" class="modal-section-title">What the icons mean</h3>
        <div class="mt-2 grid gap-2 sm:grid-cols-2">
          <div :for={{topic, icons} <- @legend} class="modal-card p-3">
            <h4 class="text-xs font-semibold text-low-visibility">{topic}</h4>
            <ul class="mt-2 space-y-1.5">
              <li :for={{icon, color, text} <- icons} class="flex items-center gap-2.5 text-xs text-mid-visibility">
                <.icon name={icon} class={["size-5 shrink-0", color]} /> {text}
              </li>
            </ul>
          </div>
        </div>
      </section>

      <p class="flex gap-2.5 text-xs leading-5 text-low-visibility">
        <.icon name="hero-exclamation-triangle" class="mt-0.5 size-4 shrink-0 text-warning" />
        Exdock is stable but still in early development. For critical infrastructure, use the Docker CLI or a more advanced tool.
      </p>
    </div>
    """
  end

  defp steps do
    [
      %{
        icon: "hero-server-stack",
        title: "Refresh nodes",
        text: "Nodes send their data when they connect. Refresh to see changes made outside Exdock."
      },
      %{
        icon: "hero-arrow-path",
        title: "Fetch the registry",
        text: "Compares your images with their registries and marks each container updated, outdated, or unknown."
      },
      %{
        icon: "hero-bars-arrow-up",
        title: "Set priorities",
        text: "Priorities order containers within each status and group them for mass updates."
      },
      %{
        icon: "hero-link",
        title: "Override repositories",
        text: "Repository links are inferred from the image tag. Correct them in Settings when they are wrong."
      },
      %{
        icon: "hero-calendar",
        title: "Automate",
        text: "Schedule registry checks and container updates on the Automation page."
      }
    ]
  end

  defp legend do
    [
      {"Containers",
       [
         {"hero-cog", "text-success", "Running"},
         {"hero-cog", "text-warning", "Started recently"},
         {"hero-cog", "text-eye-secondary", "Restarting"},
         {"hero-cog", "text-high-visibility", "Not running"},
         {"hero-globe-alt", "text-mid-visibility", "Has published ports"}
       ]},
      {"Age of the data",
       [
         {"hero-clock", "text-success", "Recently fetched"},
         {"hero-clock", "text-warning", "Stale"},
         {"hero-clock", "text-amber-600", "Old"}
       ]},
      {"Latest image",
       [
         {"hero-check-circle", "text-success-icon", "Present on the node"},
         {"hero-no-symbol", "text-error", "Not present on the node"}
       ]},
      {"Jobs",
       [
         {"hero-command-line", "text-low-visibility", "In progress"},
         {"hero-calendar", "text-low-visibility", "Automated"}
       ]}
    ]
  end
end
