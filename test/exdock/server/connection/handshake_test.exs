defmodule Exdock.Server.Connection.HandshakeTest do
  use ExUnit.Case, async: true

  alias Exdock.Server.Connection.Handshake

  test "auth token comparison accepts only equal binary tokens" do
    assert Handshake.valid_auth_token?("same-token", "same-token")
    refute Handshake.valid_auth_token?("same-token", "other-toke")
    refute Handshake.valid_auth_token?("same-token", "short")
    refute Handshake.valid_auth_token?("same-token", nil)
  end

  test "handshake validates release, credentials, and bundle acknowledgement" do
    assert :ok = Handshake.validate_client("1.2.0", "same-token", "same-token")
    assert {:error, :invalid_auth} = Handshake.validate_client("1.2.0", "same-token", "wrong-token")

    assert {:error, {:version_requirement, "~> 1.2.0"}} =
             Handshake.validate_client("2.0.0", "same-token", "same-token")

    assert Handshake.ready?("1", "digest", "1", "digest")
    refute Handshake.ready?("1", "digest", "2", "digest")
    refute Handshake.ready?("1", "digest", "1", "other")
  end
end
