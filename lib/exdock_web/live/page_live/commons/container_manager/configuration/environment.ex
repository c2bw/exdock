defmodule ExdockWeb.Commons.ContainerManager.Configuration.Environment do
  @moduledoc """
  Environment variables of a container.

  Values often hold credentials, so they are left out of the page until the
  operator asks for them.
  """

  use ExdockWeb, :html

  attr :id, :string, required: true
  attr :env, :list, required: true
  attr :revealed?, :boolean, required: true
  attr :target, :any, required: true

  def render(assigns) do
    assigns = assign(assigns, :variables, Enum.map(assigns.env, &split/1))

    ~H"""
    <section id={@id} aria-labelledby={@id <> "-title"}>
      <div class="mb-2 flex min-h-7 items-center justify-between gap-3">
        <h3 id={@id <> "-title"} class="modal-section-title">Environment</h3>
        <button
          :if={@variables != []}
          id={@id <> "-toggle"}
          type="button"
          class="quiet-button"
          aria-pressed={to_string(@revealed?)}
          phx-click="toggle_env"
          phx-target={@target}
        >
          <.icon name={if(@revealed?, do: "hero-eye-slash", else: "hero-eye")} class="size-3.5" />
          {if(@revealed?, do: "Hide values", else: "Show values")}
        </button>
      </div>

      <p :if={@variables == []} class="text-xs text-low-visibility">This container has no environment variables.</p>
      <dl :if={@variables != []} class="details-grid modal-card">
        <div :for={{name, value} <- @variables} class="sm:!grid-cols-[minmax(0,1fr)_minmax(0,2fr)]">
          <dt class="break-all font-mono">{name}</dt>
          <dd :if={@revealed?}>{value}</dd>
          <dd :if={not @revealed?} aria-label="Hidden value">••••••••</dd>
        </div>
      </dl>
    </section>
    """
  end

  defp split(variable) do
    case String.split(variable, "=", parts: 2) do
      [name, value] -> {name, value}
      [name] -> {name, ""}
    end
  end
end
