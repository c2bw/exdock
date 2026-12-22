defmodule ExdockWeb.Commons.ContainerManager.Configuration.Table do
  @moduledoc false

  use ExdockWeb, :html

  alias Exdock.Datetime

  attr :id, :string, required: true
  attr :core, :any, required: true
  attr :clock_now, :any, required: true

  def render(assigns) do
    ~H"""
    <dl id={@id} class="details-grid modal-card">
      <.detail label="Image">{@core.configuration.image_name_with_id}</.detail>
      <.detail label="Size">{@core.image_size_human}</.detail>
      <.detail label="Created">{Datetime.from_string(@core.configuration.created)}</.detail>
      <.detail :if={@core.is_running} label="Started">{Datetime.as_string(@core.state.started_at)}</.detail>
      <.detail :if={not @core.is_running} label="Stopped">{Datetime.as_string(@core.state.finished_at)}</.detail>
      <div :if={@core.is_running}>
        <dt>Uptime</dt>
        <dd id={@id <> "-uptime"}>{Datetime.elapsed_since(@core.state.started_at, @clock_now)}</dd>
      </div>
      <.detail label="Restart policy">{text(value(@core.configuration.restartpolicy, "Name", :Name))}</.detail>
      <.detail label="Command">{text(@core.configuration.cmd)}</.detail>
      <.detail label="Entrypoint">{text(@core.configuration.entrypoint)}</.detail>
      <.detail label="Host name">{text(@core.configuration.hostname)}</.detail>
      <.detail_list label="Ports" items={ports(@core.configuration.ports)} />
      <.detail_list label="Mounts" items={@core.configuration.binds || []} />
      <.detail_list label="Networks" items={Enum.map(@core.configuration.networks || %{}, &format_network/1)} />
    </dl>
    """
  end

  attr :label, :string, required: true
  slot :inner_block, required: true

  defp detail(assigns) do
    ~H"""
    <div>
      <dt>{@label}</dt>
      <dd>{render_slot(@inner_block)}</dd>
    </div>
    """
  end

  attr :label, :string, required: true
  attr :items, :list, required: true

  defp detail_list(assigns) do
    ~H"""
    <div>
      <dt>{@label}</dt>
      <dd :if={@items == []}>-</dd>
      <dd :if={@items != []}>
        <ul class="space-y-0.5">
          <li :for={item <- @items}>{item}</li>
        </ul>
      </dd>
    </div>
    """
  end

  defp text(value) when value in [nil, "", []], do: "-"
  defp text(value), do: value

  defp ports(ports) do
    for {container_port, host_ports} <- ports || [], host <- host_ports || [], do: format_port(host, container_port)
  end

  defp format_port(host, container_port) do
    host_ip = value(host, "HostIp", :HostIp)
    host_port = value(host, "HostPort", :HostPort)
    "#{host_ip}:#{host_port}→#{container_port}"
  end

  defp format_network({name, network}) do
    names =
      [value(network, "Aliases", :Aliases), value(network, "DNSNames", :DNSNames)]
      |> Enum.flat_map(&List.wrap/1)
      |> Enum.reject(&(&1 == ""))
      |> Enum.uniq()

    if names == [], do: name, else: "#{name} (#{Enum.join(names, ", ")})"
  end

  defp value(map, string_key, atom_key) do
    Map.get(map, string_key) || Map.get(map, atom_key)
  end
end
