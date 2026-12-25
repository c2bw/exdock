defmodule Exdock.Server.State.EffectRunner.Commands do
  @moduledoc false

  alias Exdock.Runtime.Coordinator
  alias Exdock.Server.State

  def run(%State{}, {:schedule_automation, %State.PeriodicJob{} = job}),
    do: Exdock.Server.AutomationScheduler.replace(job)

  def run(%State{}, {:server_command, command, opts}) when is_list(opts),
    do: Coordinator.command(nil, command, opts)

  def run(%State{}, {:watch_docker, node, enabled?, retrieve_resources?}),
    do: Exdock.Server.Connection.TCPServer.watch_docker(node, enabled?, retrieve_resources?)

  def run(%State{}, {:collect_stats, node, enabled?, interval}),
    do: Exdock.Server.Connection.TCPServer.collect_stats(node, enabled?, interval)

  def run(%State{}, {:store_metrics, points}), do: Exdock.Metrics.Store.write(points)
end
