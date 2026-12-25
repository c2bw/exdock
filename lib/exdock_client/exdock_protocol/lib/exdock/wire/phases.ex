defmodule Exdock.Wire.Phases do
  def server,
    do: [
      initial: :initializing,
      ready: :ready,
      states: %{
        initializing: %{incoming: [:ready], outgoing: [:runtime_bundle], next: [:ready]},
        ready: %{
          incoming: [:progress, :result, :resource_sample, :docker_change, :container_stats],
          outgoing: [:command, :docker_events, :collect_stats],
          next: []
        }
      }
    ]

  def client,
    do: [
      initial: :initializing,
      ready: :ready,
      states: %{
        initializing: %{incoming: [:runtime_bundle], outgoing: [:ready], next: [:ready]},
        ready: %{
          incoming: [:command, :docker_events, :collect_stats],
          outgoing: [:progress, :result, :resource_sample, :docker_change, :container_stats],
          next: []
        }
      }
    ]
end
