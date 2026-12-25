defmodule Exdock.Wire.Phases do
  def server,
    do: [
      initial: :initializing,
      ready: :ready,
      states: %{
        initializing: %{incoming: [:ready], outgoing: [:runtime_bundle], next: [:ready]},
        ready: %{
          incoming: [:progress, :result, :resource_sample, :docker_change],
          outgoing: [:command, :docker_events],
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
          incoming: [:command, :docker_events],
          outgoing: [:progress, :result, :resource_sample, :docker_change],
          next: []
        }
      }
    ]
end
