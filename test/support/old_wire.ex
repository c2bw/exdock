defmodule Exdock.TestSupport.OldWire do
  @moduledoc "The protocol as agents up to 0.3.2 offer it, without large stacks."
  use NodeWire.Protocol,
    id: "exdock.agent",
    version: 1,
    codec: :erlang_term,
    capabilities: ["events.v1", "jobs.v1", "metrics.v1", "stats.v1"]

  message(:runtime_bundle, id: 1)
  message(:ready, id: 2)
  message(:command, id: 3)
  message(:progress, id: 4)
  message(:result, id: 5)
  message(:resource_sample, id: 6)
  message(:docker_events, id: 7)
  message(:docker_change, id: 8)
  message(:collect_stats, id: 9)
  message(:container_stats, id: 10)
end
