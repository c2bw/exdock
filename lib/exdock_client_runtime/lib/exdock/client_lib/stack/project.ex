defmodule Exdock.ClientLib.Stack.Project do
  @moduledoc """
  Reads a resolved Compose configuration without changing anything.

  Compose does not notice edits inside a mounted file. `override/3` labels each
  service with a digest of the Git files it mounts, which lets Compose itself
  decide that the container must be recreated.
  """

  @files_label "exdock.files"
  @protected_label "exdock.protected"

  @spec services(map()) :: [String.t()]
  def services(config), do: config |> Map.get("services", %{}) |> Map.keys() |> Enum.sort()

  @doc "Builds a Compose override that labels services with their mounted files."
  @spec override(map(), String.t(), %{String.t() => String.t()}) :: map()
  def override(config, directory, files) do
    services =
      for {name, service} <- Map.get(config, "services", %{}),
          digest = mounted_digest(config, service, directory, files),
          into: %{} do
        {name, %{"labels" => %{@files_label => digest}}}
      end

    %{"services" => services}
  end

  @doc "Returns whether the stack contains Exdock itself."
  @spec protected?(map()) :: boolean()
  def protected?(config) do
    config
    |> Map.get("services", %{})
    |> Enum.any?(fn {_name, service} -> protected_labels?(service["labels"]) end)
  end

  @spec protected_labels?(map() | nil) :: boolean()
  def protected_labels?(%{@protected_label => value}), do: to_string(value) == "true"
  def protected_labels?(_labels), do: false

  @doc "Storage used by each service, in a form comparable with running containers."
  @spec mounts(map()) :: %{String.t() => %{String.t() => String.t()}}
  def mounts(config) do
    volumes = Map.get(config, "volumes", %{})

    Map.new(Map.get(config, "services", %{}), fn {name, service} ->
      mounts =
        for %{"type" => type, "target" => target} = mount when type in ["bind", "volume"] <- service["volumes"] || [],
            source = mount["source"],
            into: %{} do
          {target, if(type == "volume", do: volume_name(volumes, source), else: source)}
        end

      {name, mounts}
    end)
  end

  defp volume_name(volumes, source) do
    case volumes do
      %{^source => %{"name" => name}} -> name
      _undeclared -> source
    end
  end

  defp mounted_digest(config, service, directory, files) do
    sources =
      bind_sources(service) ++ referenced_files(config, service, "configs") ++ referenced_files(config, service, "secrets")

    relative = sources |> Enum.map(&relative(&1, directory)) |> Enum.reject(&is_nil/1)

    case files |> Enum.filter(fn {path, _digest} -> Enum.any?(relative, &inside?(path, &1)) end) |> Enum.sort() do
      [] -> nil
      mounted -> :sha256 |> :crypto.hash(:erlang.term_to_binary(mounted, [:deterministic])) |> Base.encode16(case: :lower)
    end
  end

  defp bind_sources(service) do
    for %{"type" => "bind", "source" => source} <- service["volumes"] || [], do: source
  end

  defp referenced_files(config, service, kind) do
    definitions = Map.get(config, kind, %{})

    for %{"source" => source} <- service[kind] || [],
        file = get_in(definitions, [source, "file"]),
        do: file
  end

  defp relative(directory, directory), do: ""

  defp relative(source, directory) do
    prefix = directory <> "/"
    if String.starts_with?(source, prefix), do: String.replace_prefix(source, prefix, "")
  end

  defp inside?(_path, ""), do: true
  defp inside?(path, source), do: path == source or String.starts_with?(path, source <> "/")
end
