defmodule Exdock.GitOps.Stack do
  @moduledoc """
  A Compose stack found in Git, together with what Exdock last deployed.

  `tree` identifies the files Git asks for and `deployed_tree` the files that
  run on the node. The two are Git tree ids, so equal ids mean equal files.
  """

  use Ecto.Schema

  alias Exdock.GitOps.{FileList, Source}

  @type t :: %__MODULE__{}

  schema "git_stacks" do
    belongs_to :source, Source
    field :node, :string
    field :project, :string
    field :path, :string
    field :tree, :string
    field :commit, :string
    field :files, FileList, redact: true, load_in_query: false
    field :deployed_tree, :string
    field :deployed_commit, :string
    field :deployed_at, :utc_datetime
    field :services, {:array, :string}, default: []
    field :containers, {:array, :map}, default: []
    field :last_error, :string
    field :last_output, :string
    field :attempts, :integer, default: 0
    field :retry_at, :utc_datetime
    field :paused, :boolean, default: false
    field :adopted, :boolean, default: false
    field :gone, :boolean, default: false
    field :removal_approved, :boolean, default: true

    timestamps(type: :utc_datetime)
  end

  @spec deployed?(t()) :: boolean()
  def deployed?(%__MODULE__{deployed_tree: tree}), do: is_binary(tree)

  @spec current?(t()) :: boolean()
  def current?(%__MODULE__{tree: tree, deployed_tree: deployed}), do: tree == deployed
end
