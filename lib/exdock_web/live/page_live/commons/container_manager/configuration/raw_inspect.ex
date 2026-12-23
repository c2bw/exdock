defmodule ExdockWeb.Commons.ContainerManager.Configuration.RawInspect do
  @moduledoc "Raw `docker inspect` output. It includes the environment, so it is only sent on request."

  use ExdockWeb, :html

  attr :id, :string, required: true
  attr :compressed_inspect, :any, required: true
  attr :revealed?, :boolean, required: true
  attr :target, :any, required: true

  def render(assigns) do
    ~H"""
    <section id={@id} aria-labelledby={@id <> "-title"}>
      <div class="flex min-h-7 items-center justify-between gap-3">
        <h3 id={@id <> "-title"} class="modal-section-title">Raw JSON</h3>
        <button
          id={@id <> "-toggle"}
          type="button"
          class="quiet-button"
          aria-pressed={to_string(@revealed?)}
          phx-click="toggle_raw"
          phx-target={@target}
        >
          <.icon name="hero-code-bracket" class="size-3.5" /> {if(@revealed?, do: "Hide", else: "Show")}
        </button>
      </div>
      <p :if={not @revealed?} class="text-xs text-low-visibility">
        The full inspect output, including environment values.
      </p>
      <pre
        :if={@revealed?}
        id={@id <> "-output"}
        class="modal-card mt-2 max-h-[32rem] overflow-auto whitespace-pre-wrap break-all p-4 font-mono text-xs leading-5 text-mid-visibility"
        phx-no-format
      >{:zlib.gunzip(@compressed_inspect)}</pre>
    </section>
    """
  end
end
