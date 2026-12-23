defmodule Exdock.GitOps.SecretsTest do
  # The command is configured globally, so these tests cannot run concurrently.
  use ExUnit.Case, async: false

  alias Exdock.GitOps.Secrets
  alias Exdock.Protocol.StackSpec

  @moduletag :tmp_dir

  setup do
    on_exit(fn -> Application.delete_env(:exdock, :sops_command) end)
  end

  test "leaves ordinary files alone without needing the command" do
    Application.put_env(:exdock, :sops_command, "/missing/sops")
    files = [StackSpec.file("compose.yaml", "services: {}"), StackSpec.file("logo.png", <<255, 0>>)]
    assert {:ok, %{files: ^files, redact: []}} = Secrets.decrypt(files)
  end

  test "decrypts a dotenv file and hides only what was secret", %{tmp_dir: tmp} do
    fake_sops!(tmp, ~S"""
    [ "$1 $2 $3 $4 $5" = "decrypt --input-type dotenv --output-type dotenv" ] || exit 9
    grep -q ENC "$6" || exit 8
    printf 'PUBLIC=visible-value\nPASSWORD="hunter22"\nPORT=80\n'
    """)

    env = "PUBLIC=visible-value\nPASSWORD=ENC[AES256_GCM,data:x]\nPORT=ENC[AES256_GCM,data:y]\nsops_mac=ENC[AES256_GCM,z]"
    assert {:ok, %{files: [file], redact: ["hunter22"]}} = Secrets.decrypt([StackSpec.file(".env", env)])
    assert file["content"] =~ ~s(PASSWORD="hunter22")
    assert file["path"] == ".env"
  end

  test "hides values from YAML, including nested and multi-line ones", %{tmp_dir: tmp} do
    fake_sops!(tmp, ~S"""
    if [ "$5" = json ]; then printf '{"image":"nginx","db":{"password":"s3cr3t-pw","key":"line-one\\nline-two"}}'
    else printf 'image: nginx\ndb: {}\n'; fi
    """)

    yaml = "image: nginx\ndb:\n  password: ENC[AES256_GCM,data:x]\nsops:\n  mac: ENC[AES256_GCM,z]\n"
    assert {:ok, %{redact: redact}} = Secrets.decrypt([StackSpec.file("conf.yaml", yaml)])
    assert Enum.sort(redact) == ["line-one", "line-two", "s3cr3t-pw"]
  end

  test "recognizes JSON and wrapped binary files" do
    assert Secrets.encrypted?(~s({"data":"ENC[AES256_GCM,x]","sops":{"mac":"y"}}))
    assert Secrets.encrypted?(~s({"a":"ENC[AES256_GCM,x]","sops":{"mac":"y"}}))
    refute Secrets.encrypted?("mentions sops: and ENC[AES256_GCM, in a text")
    refute Secrets.encrypted?("sops:\n  mac: missing")
  end

  test "explains why a file cannot be decrypted", %{tmp_dir: tmp} do
    file = StackSpec.file(".env", "A=ENC[AES256_GCM,data:x]\nsops_mac=ENC[AES256_GCM,z]")

    fake_sops!(tmp, "echo 'Failed to get the data key required to decrypt the SOPS file.' >&2; exit 128")
    assert {:error, "Cannot decrypt .env: " <> reason} = Secrets.decrypt([file])
    assert reason =~ "SOPS_AGE_KEY"

    System.put_env("SOPS_AGE_KEY", "")
    on_exit(fn -> System.delete_env("SOPS_AGE_KEY") end)
    assert {:error, message} = Secrets.decrypt([file])
    assert message =~ "has no key"

    System.put_env("SOPS_AGE_KEY", "AGE-SECRET-KEY-OTHER")
    assert {:error, message} = Secrets.decrypt([file])
    assert message =~ "does not fit"

    fake_sops!(tmp, "echo 'MAC mismatch. File has 1, computed 2' >&2; exit 51")
    assert {:error, message} = Secrets.decrypt([file])
    assert message =~ "changed after it was encrypted"

    Application.put_env(:exdock, :sops_command, "/missing/sops")
    assert {:error, message} = Secrets.decrypt([file])
    assert message =~ "not installed"
  end

  test "does not hand the server's secrets to the command", %{tmp_dir: tmp} do
    System.put_env("DB_VAULT_KEY_TEST", "vault-secret")
    on_exit(fn -> System.delete_env("DB_VAULT_KEY_TEST") end)
    fake_sops!(tmp, "echo \"A=[$DB_VAULT_KEY_TEST]\"")
    file = StackSpec.file(".env", "A=ENC[AES256_GCM,data:x]\nsops_mac=ENC[AES256_GCM,z]")
    assert {:ok, %{files: [%{"content" => "A=[]\n"}]}} = Secrets.decrypt([file])
  end

  defp fake_sops!(tmp, script) do
    path = Path.join(tmp, "sops-#{System.unique_integer([:positive])}")
    File.write!(path, "#!/bin/sh\n" <> script)
    File.chmod!(path, 0o755)
    Application.put_env(:exdock, :sops_command, path)
  end
end
