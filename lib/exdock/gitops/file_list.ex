defmodule Exdock.GitOps.FileList do
  @moduledoc """
  Encrypted Ecto type for the files of a stack, exactly as they are in Git.
  """

  use Ecto.Type

  alias Exdock.Encrypted.Binary
  alias Exdock.Protocol.StackSpec

  @type t :: [StackSpec.file()]

  @impl true
  def type, do: :binary

  @impl true
  def cast(files) when is_list(files), do: {:ok, files}
  def cast(_files), do: :error

  @impl true
  def dump(files) when is_list(files), do: files |> :erlang.term_to_binary(compressed: 6) |> Binary.dump()
  def dump(_files), do: :error

  @impl true
  def load(value) do
    with {:ok, binary} when is_binary(binary) <- Binary.load(value) do
      {:ok, :erlang.binary_to_term(binary, [:safe])}
    else
      _invalid -> :error
    end
  end

  # Contents are compared through Git tree ids, not here.
  @impl true
  def embed_as(_format), do: :dump
end
