defmodule ExdockClient.ModulePreloader do
  @moduledoc """
  Loads the agent's own modules when it starts.

  The release loads modules on first use, because the generated Docker API client
  and other libraries take a lot of memory that an agent mostly does not need.
  Messages from the server are decoded in safe mode, however, which refuses atoms
  that the VM does not know yet. Loading these applications first makes all atoms
  of the protocol known before the agent connects.
  """

  @applications [:node_wire, :exdock_protocol, :exdock_client_runtime, :exdock_client]

  @doc "Loads every module of the agent's own applications, or raises."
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
