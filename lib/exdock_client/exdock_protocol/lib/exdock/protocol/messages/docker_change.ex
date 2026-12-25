defmodule Exdock.Protocol.Messages.DockerChange do
  @moduledoc "State of the live Docker updates of a node, or the containers and images that changed there."

  alias Exdock.Protocol.Snapshot

  @enforce_keys [:node, :status]
  defstruct [:node, :status, containers: [], images: [], removed_containers: [], removed_images: []]

  @type t :: %__MODULE__{
          node: String.t(),
          status: :live | :down | :resync | :change,
          containers: [Snapshot.Container.t()],
          images: [Snapshot.Image.t()],
          removed_containers: [String.t()],
          removed_images: [String.t()]
        }
end
