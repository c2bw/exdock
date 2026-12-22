defmodule ExdockWeb.Commons.ContainerManager.Configuration do
  @moduledoc "Configuration tab: container settings, environment, and raw inspect output."

  use ExdockWeb, :html

  alias ExdockWeb.Commons.ContainerManager.Configuration.{Environment, RawInspect, Table}

  attr :id, :string, required: true
  attr :core, :any, required: true
  attr :clock_now, :any, required: true
  attr :env_revealed?, :boolean, required: true
  attr :raw_revealed?, :boolean, required: true
  attr :target, :any, required: true

  def render(assigns) do
    ~H"""
    <div class="space-y-6">
      <Table.render id={@id <> "-table"} core={@core} clock_now={@clock_now} />
      <Environment.render
        id={@id <> "-env"}
        env={@core.configuration.env || []}
        revealed?={@env_revealed?}
        target={@target}
      />
      <RawInspect.render
        id={@id <> "raw_inspect_details"}
        compressed_inspect={@core.json_compressed_inspect}
        revealed?={@raw_revealed?}
        target={@target}
      />
    </div>
    """
  end
end
