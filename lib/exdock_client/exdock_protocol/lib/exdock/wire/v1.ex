defmodule Exdock.Wire.V1 do
  @moduledoc "NodeWire protocol between the server and its agents."
  use NodeWire.Protocol, id: "exdock.agent", version: 1, codec: :erlang_term, capabilities: ["events.v1", "jobs.v1", "metrics.v1"]
  message(:runtime_bundle, id: 1)
  message(:ready, id: 2)
  message(:command, id: 3)
  message(:progress, id: 4)
  message(:result, id: 5)
  message(:resource_sample, id: 6)
  # Only used on connections that negotiated events.v1.
  message(:docker_events, id: 7)
  message(:docker_change, id: 8)
end
