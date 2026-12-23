defmodule Exdock.GitOps.Hold do
  @moduledoc """
  Remembers that a user stopped a container.

  Holds are kept by container name because names survive recreation while ids
  do not. The service is stored as well since Compose works with services.
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  schema "git_stack_holds" do
    field :node, :string
    field :project, :string
    field :service, :string
    field :container, :string

    timestamps(type: :utc_datetime, updated_at: false)
  end
end
