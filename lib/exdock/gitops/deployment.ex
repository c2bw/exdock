defmodule Exdock.GitOps.Deployment do
  @moduledoc "One finished operation on a stack, including the image builds it replaced."

  use Ecto.Schema

  @type t :: %__MODULE__{}

  schema "git_deployments" do
    field :node, :string
    field :project, :string
    field :reason, :string
    field :commit, :string
    field :error, :string
    field :image_changes, {:array, :map}, default: []

    timestamps(type: :utc_datetime, updated_at: false)
  end

  @doc "Pairs the containers before and after a deployment by service."
  @spec image_changes([map()], [map()]) :: [map()]
  def image_changes(previous, current) do
    before = Map.new(previous, &{&1["service"], &1})

    for %{"service" => service, "image_id" => image_id} = container <- Enum.uniq_by(current, & &1["service"]),
        %{"image_id" => previous_id} = old when previous_id != image_id <- [before[service]] do
      %{
        "service" => service,
        "from_image" => old["image"],
        "from_id" => previous_id,
        "to_image" => container["image"],
        "to_id" => image_id
      }
    end
  end
end
