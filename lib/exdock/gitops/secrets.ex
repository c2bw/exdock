defmodule Exdock.GitOps.Secrets do
  @moduledoc """
  Decrypts files that were encrypted with SOPS.

  This happens at the moment of a deployment. The database and the user
  interface only ever hold the encrypted files, as they are in Git.
  """

  alias Exdock.GitOps.Shell
  alias Exdock.Protocol.StackSpec

  # Hiding shorter values would garble ordinary output, such as ports.
  @min_redacted_length 5

  @type decrypted :: %{files: [StackSpec.file()], redact: [String.t()]}

  @doc "Decrypts what is encrypted and lists the values that must stay hidden."
  @spec decrypt([StackSpec.file()]) :: {:ok, decrypted()} | {:error, String.t()}
  def decrypt(files) do
    result =
      Exdock.Result.traverse(files, fn %{"content" => content} = file ->
        case format(content) do
          nil -> {:ok, {file, []}}
          format -> decrypt_file(file, format)
        end
      end)

    with {:ok, decrypted} <- result do
      {files, values} = Enum.unzip(decrypted)
      {:ok, %{files: files, redact: values |> List.flatten() |> Enum.uniq()}}
    end
  end

  @spec encrypted?(binary()) :: boolean()
  def encrypted?(content), do: format(content) != nil

  # SOPS adds its own section, whose shape gives the format away.
  defp format(content) do
    cond do
      not String.valid?(content) or not String.contains?(content, "ENC[AES256_GCM,") -> nil
      content =~ ~r/^sops_mac=/m -> "dotenv"
      content =~ ~r/^sops:\s*$/m -> "yaml"
      content =~ ~r/^\[sops\]\s*$/m -> "ini"
      content =~ ~r/"sops"\s*:\s*\{/ -> json_format(content)
      true -> nil
    end
  end

  # Files of any other type are wrapped in JSON with a single "data" value.
  defp json_format(content) do
    case JSON.decode(content) do
      {:ok, %{"data" => "ENC[" <> _, "sops" => _} = document} when map_size(document) == 2 -> "binary"
      {:ok, _document} -> "json"
      {:error, _reason} -> nil
    end
  end

  defp decrypt_file(%{"path" => path, "content" => content} = file, format) do
    with {:ok, plain} <- sops(content, format, format, path),
         {:ok, values} <- values(content, plain, format, path) do
      hidden =
        values
        |> Enum.flat_map(&String.split(&1, "\n"))
        |> Enum.map(&String.trim/1)
        # Values that can be read in the encrypted file are not secret.
        |> Enum.reject(&(String.length(&1) < @min_redacted_length or String.contains?(content, &1)))

      {:ok, {%{file | "content" => plain}, hidden}}
    end
  end

  defp values(_content, plain, "binary", _path), do: {:ok, if(String.valid?(plain), do: [plain], else: [])}
  defp values(_content, plain, format, _path) when format in ["dotenv", "ini"], do: {:ok, assignments(plain)}
  defp values(_content, plain, "json", path), do: decode(plain, path)

  defp values(content, _plain, "yaml", path) do
    with {:ok, json} <- sops(content, "yaml", "json", path), do: decode(json, path)
  end

  defp assignments(plain) do
    for line <- String.split(plain, "\n"), [_name, value] <- [String.split(line, "=", parts: 2)] do
      value |> String.trim() |> String.trim("\"") |> String.trim("'") |> String.replace("\\n", "\n")
    end
  end

  defp decode(json, path) do
    case JSON.decode(json) do
      {:ok, document} -> {:ok, leaves(document)}
      {:error, _reason} -> {:error, "Cannot decrypt #{path}: SOPS returned an unreadable result"}
    end
  end

  defp leaves(value) when is_map(value), do: value |> Map.values() |> Enum.flat_map(&leaves/1)
  defp leaves(value) when is_list(value), do: Enum.flat_map(value, &leaves/1)
  defp leaves(value) when is_binary(value), do: [value]
  defp leaves(value) when is_number(value), do: [to_string(value)]
  defp leaves(_value), do: []

  defp sops(content, input, output, path) do
    directory = Path.join(System.tmp_dir!(), "exdock-sops-#{Ecto.UUID.generate()}")
    # Only the encrypted form touches the disk.
    file = Path.join(directory, "encrypted")

    try do
      File.mkdir_p!(directory)
      File.write!(file, content)
      program = Application.get_env(:exdock, :sops_command, "sops")

      case Shell.run(program, ["decrypt", "--input-type", input, "--output-type", output, file], directory, keys()) do
        {:ok, plain} -> {:ok, plain}
        {:error, reason} -> {:error, "Cannot decrypt #{path}: #{describe(reason)}"}
      end
    after
      File.rm_rf(directory)
    end
  end

  defp keys do
    # Compose passes an unset variable on as an empty one.
    for {name, value} <- System.get_env(),
        value != "",
        String.starts_with?(name, "SOPS_") or name == "GNUPGHOME",
        do: {name, value}
  end

  defp describe(:not_installed), do: "the sops command is not installed on the Exdock server"
  defp describe({124, _error}), do: "SOPS did not finish in time"

  defp describe({_status, error}) do
    cond do
      error =~ ~r/MAC mismatch|message authentication failed/i ->
        "it was changed after it was encrypted. Edit it with the sops command and commit it again"

      error =~ ~r/data key/i and keys() == [] ->
        "the Exdock server has no key. Set SOPS_AGE_KEY on the server"

      error =~ ~r/data key/i ->
        "the key of the Exdock server does not fit. Encrypt the file for that key, or correct SOPS_AGE_KEY"

      true ->
        error |> String.split("\n", trim: true) |> List.first("unknown SOPS error") |> String.slice(0, 300)
    end
  end
end
