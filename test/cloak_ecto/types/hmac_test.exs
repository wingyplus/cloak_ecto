defmodule Cloak.Ecto.HMACTest do
  use ExUnit.Case

  alias Cloak.Ecto.Crypto

  defmodule HMAC do
    use Cloak.Ecto.HMAC, otp_app: :cloak

    @impl true
    def init(_config) do
      {:ok,
       [
         algorithm: :sha512,
         secret: "secret"
       ]}
    end
  end

  # Uses the default init/1, which reads the app config.
  defmodule ConfiguredHMAC do
    use Cloak.Ecto.HMAC, otp_app: :cloak_ecto
  end

  @invalid_types [%{}, [], 123, 123.22]

  defp dump_with(config) do
    Application.put_env(:cloak_ecto, ConfiguredHMAC, config)
    ConfiguredHMAC.dump("plaintext")
  after
    Application.delete_env(:cloak_ecto, ConfiguredHMAC)
  end

  describe ".type/0" do
    test "returns :binary" do
      assert :binary == HMAC.type()
    end
  end

  describe ".cast/1" do
    test "returns nils unchanged" do
      assert {:ok, nil} = HMAC.cast(nil)
    end

    test "returns binaries unchanged" do
      assert {:ok, "binary"} = HMAC.cast("binary")
      assert {:ok, <<1>>} = HMAC.cast(<<1>>)
    end

    test "returns :error for all other types" do
      for type <- @invalid_types do
        assert :error = HMAC.cast(type)
      end
    end
  end

  describe ".dump/1" do
    test "returns nils unchanged" do
      assert {:ok, nil} = HMAC.dump(nil)
    end

    test "hashes binaries" do
      assert {:ok, hash} = HMAC.dump("plaintext")
      assert hash == Crypto.hmac(:sha512, "secret", "plaintext")
    end

    test "returns :error for all other types" do
      for type <- @invalid_types do
        assert :error = HMAC.dump(type)
      end
    end
  end

  describe ".load/1" do
    test "returns value unchanged" do
      assert {:ok, "value"} = HMAC.load("value")
    end
  end

  describe "configuration" do
    test "reads :algorithm and :secret from the app config" do
      assert {:ok, hash} = dump_with(algorithm: :sha256, secret: "secret")
      assert hash == Crypto.hmac(:sha256, "secret", "plaintext")
    end

    test "matches the RFC 4231 HMAC-SHA256 test vector" do
      Application.put_env(:cloak_ecto, ConfiguredHMAC, algorithm: :sha256, secret: "Jefe")

      expected =
        Base.decode16!("5BDCC146BF60754E6A042426089575C75A003F089D2739839DEC58B964EC3843")

      assert {:ok, expected} == ConfiguredHMAC.dump("what do ya want for nothing?")
    after
      Application.delete_env(:cloak_ecto, ConfiguredHMAC)
    end

    test "supports each documented algorithm" do
      for {algorithm, size} <- [
            md5: 16,
            ripemd160: 20,
            sha: 20,
            sha224: 28,
            sha256: 32,
            sha384: 48,
            sha512: 64
          ] do
        assert {:ok, hash} = dump_with(algorithm: algorithm, secret: "secret")
        assert byte_size(hash) == size, "wrong hash size for #{algorithm}"
      end
    end

    test "raises Cloak.InvalidConfig without a binary secret" do
      for secret <- [nil, :secret, 123] do
        assert_raise Cloak.InvalidConfig, ~r/invalid secret/, fn ->
          dump_with(algorithm: :sha256, secret: secret)
        end
      end
    end

    test "raises Cloak.InvalidConfig for an unsupported algorithm" do
      for algorithm <- [nil, :sha3_256, "sha256"] do
        assert_raise Cloak.InvalidConfig, ~r/invalid hash algorithm/, fn ->
          dump_with(algorithm: algorithm, secret: "secret")
        end
      end
    end

    test "does not read the config for nil" do
      assert {:ok, nil} == ConfiguredHMAC.dump(nil)
    end
  end

  describe ".equal?/2 and .embed_as/1" do
    test "compare values directly and embed as themselves" do
      assert HMAC.equal?("a", "a")
      refute HMAC.equal?("a", "b")
      assert :self == HMAC.embed_as(:json)
    end
  end

  defmodule FailingInit do
    use Cloak.Ecto.HMAC, otp_app: :cloak_ecto

    @impl true
    def init(_config), do: Process.get(:init_result)
  end

  describe "init/1 failures" do
    test "raise Cloak.InvalidConfig with the reason for {:error, reason}" do
      Process.put(:init_result, {:error, :no_secret})

      assert_raise Cloak.InvalidConfig, ~r/init\/1 failed: :no_secret/, fn ->
        FailingInit.dump("value")
      end
    end

    test "raise Cloak.InvalidConfig for any other return value" do
      Process.put(:init_result, :ok)

      assert_raise Cloak.InvalidConfig,
                   ~r/must return \{:ok, config\} or \{:error, reason\}, got: :ok/,
                   fn ->
                     FailingInit.dump("value")
                   end
    end
  end
end
