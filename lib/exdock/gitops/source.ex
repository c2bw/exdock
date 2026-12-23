defmodule Exdock.GitOps.Source do
  @moduledoc """
  A Git repository Exdock reads stacks from.

  Credentials are optional and only need read access. The token is encrypted at
  rest and never leaves the server.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  @branch_pattern ~r/\A[A-Za-z0-9_][A-Za-z0-9_.\/-]*\z/

  schema "git_sources" do
    field :url, :string
    field :branch, :string, default: "main"
    field :username, :string
    field :token, Exdock.Encrypted.Binary, redact: true
    field :commit, :string
    field :commit_title, :string
    field :problems, {:array, :string}, default: []
    field :last_error, :string
    field :checked_at, :utc_datetime

    timestamps(type: :utc_datetime)
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(source, attrs) do
    source
    |> cast(attrs, [:url, :branch, :username, :token])
    |> update_change(:url, &String.trim/1)
    |> update_change(:branch, &String.trim/1)
    |> validate_required([:url, :branch])
    |> validate_length(:url, max: 2_000)
    |> validate_change(:url, &validate_url/2)
    |> validate_format(:branch, @branch_pattern, message: "is not a valid branch name")
    |> validate_format(:branch, ~r/\A(?!.*(\.\.|\/\/|\/\z|\.lock\z)).*\z/, message: "is not a valid branch name")
    |> validate_format(:username, ~r/\A[^:\s]*\z/, message: "cannot contain spaces or colons")
    |> validate_format(:token, ~r/\A\S*\z/, message: "cannot contain spaces")
    |> unique_constraint([:url, :branch], error_key: :url, message: "is already connected with this branch")
  end

  @doc "Short name derived from the address, such as `team/homelab`."
  @spec name(t()) :: String.t()
  def name(%__MODULE__{url: url}) do
    url |> URI.parse() |> Map.get(:path) |> Kernel.||("") |> String.trim("/") |> String.replace_suffix(".git", "")
  end

  defp validate_url(:url, url) do
    uri = URI.parse(url)

    cond do
      uri.scheme not in allowed_schemes() -> [url: "must start with https:// or http://"]
      uri.userinfo != nil -> [url: "must not contain credentials, use the token field instead"]
      uri.scheme != "file" and uri.host in [nil, ""] -> [url: "must include a host"]
      uri.path in [nil, "", "/"] -> [url: "must include the repository path"]
      String.match?(url, ~r/\s/) -> [url: "cannot contain spaces"]
      true -> []
    end
  end

  @doc false
  @spec allowed_schemes() :: [String.t()]
  def allowed_schemes, do: Application.get_env(:exdock, :gitops_url_schemes, ["https", "http"])
end
