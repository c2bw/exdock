defmodule Exdock.AgentRuntime.Wire do
  @moduledoc """
  Converts Docker refresh snapshots into protocol-owned map shapes.

  The server reconstructs its internal client snapshot structures only after
  validating the authenticated protocol-v4 result.
  """

  alias Exdock.Protocol.Snapshot.{Container, Image}
  alias Exdock.Protocol.Value

  @docker_error_module :"Elixir.Exdock.Docker.Error"

  @spec encode_result(String.t(), term()) :: term()
  def encode_result("node_refresh", {containers, images}) do
    %{
      "containers" => encode_result_set(containers, &encode_container/1),
      "images" => encode_result_set(images, &encode_image/1)
    }
  end

  # Worker failures can have no snapshot data; keep the result decodable so
  # the server receives the terminal error instead of losing the dispatcher.
  def encode_result("node_refresh", nil),
    do: encode_result("node_refresh", {%{ok: [], errored: []}, %{ok: [], errored: []}})

  def encode_result("container_resources", sample), do: Value.encode(sample)
  def encode_result(_kind, data), do: data

  @doc """
  Encodes a failure as text.

  The server refuses a message with an atom that it does not know, and closes the
  connection. Errors of an agent can contain any atom, so none of them is sent.
  """
  @spec encode_error(term()) :: String.t() | nil
  def encode_error(error) when is_nil(error) or is_binary(error), do: error

  def encode_error(%{__struct__: module, message: message})
      when module == @docker_error_module and is_binary(message),
      do: message

  def encode_error(error) when is_atom(error), do: Atom.to_string(error)
  def encode_error({label, message}) when is_atom(label) and is_binary(message), do: "#{label}: #{message}"
  def encode_error(error), do: inspect(error)

  defp encode_result_set(%{ok: values, errored: errors}, encoder)
       when is_list(values) and is_list(errors) do
    %{
      "ok" => Enum.map(values, encoder),
      "errored" => Enum.map(errors, &encode_error(&1, encoder))
    }
  end

  defp encode_container(%Container{} = container), do: Container.to_wire(container)

  defp encode_image(%Image{} = image), do: Image.to_wire(image)

  defp encode_error({error, %Container{} = container}, _encoder),
    do: {encode_error(error), encode_container(container)}

  defp encode_error({error, %Image{} = image}, _encoder),
    do: {encode_error(error), encode_image(image)}

  defp encode_error({error, id}, _encoder) when is_binary(id), do: {encode_error(error), id}
  defp encode_error(error, _encoder), do: encode_error(error)
end
