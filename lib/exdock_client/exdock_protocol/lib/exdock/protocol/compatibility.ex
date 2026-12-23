defmodule Exdock.Protocol.Compatibility do
  @moduledoc """
  Release compatibility values shared by server and agent.

  Agent release compatibility and runtime-bundle compatibility are versioned
  separately. The transport has its own version in `Exdock.Wire.V1`.
  """

  @agent_version "1.2.0"
  @agent_requirement "~> 1.2.0"
  @runtime_bundle_version "1"

  @spec agent_version() :: String.t()
  def agent_version, do: @agent_version

  @spec agent_requirement() :: String.t()
  def agent_requirement, do: @agent_requirement

  @spec runtime_bundle_version() :: String.t()
  def runtime_bundle_version, do: @runtime_bundle_version
end
