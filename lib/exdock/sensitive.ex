defmodule Exdock.Sensitive do
  @moduledoc """
  Keeps a value out of logs and crash reports while it travels between processes.

  Job parameters are part of several process states. Wrapping stack files means
  an inspected state or message never prints their content.
  """

  @derive {Inspect, only: []}
  @enforce_keys [:value]
  defstruct [:value]

  @type t :: %__MODULE__{value: term()}

  @spec wrap(term()) :: t()
  def wrap(value), do: %__MODULE__{value: value}

  @doc "Unwraps every sensitive entry of a parameter list."
  @spec unwrap_all([term()]) :: [term()]
  def unwrap_all(values) when is_list(values) do
    Enum.map(values, fn
      %__MODULE__{value: value} -> value
      value -> value
    end)
  end
end
