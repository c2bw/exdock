defmodule Exdock.ModulePreloader do
  @moduledoc """
  Loads the server's own modules when it starts.

  The release loads modules on first use, because its libraries take a lot of memory
  and the server only needs a part of them. Messages from agents are decoded in safe
  mode, however, which refuses atoms that the VM does not know yet. Loading these
  applications first makes them known, and the first visitor does not have to wait
  for the pages to load.
  """

  @applications [:node_wire, :exdock_protocol, :exdock]

  @doc "Loads every module of the server's own applications, or raises."
  @spec preload!() :: :ok
  def preload! do
    @applications
    |> Enum.flat_map(&modules!/1)
    |> Code.ensure_all_loaded!()
  end

  defp modules!(application) do
    case Application.load(application) do
      :ok -> :ok
      {:error, {:already_loaded, ^application}} -> :ok
    end

    Application.spec(application, :modules)
  end
end
