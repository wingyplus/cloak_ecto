defmodule Cloak.Ecto.PBKDF2Test do
  use ExUnit.Case

  defmodule Field do
    use Cloak.Ecto.PBKDF2, otp_app: :cloak

    @impl true
    def init(_config) do
      {:ok, [algorithm: :sha256, iterations: 1, secret: "secret", size: 32]}
    end
  end

  defmodule ConfiguredField do
    use Cloak.Ecto.PBKDF2, otp_app: :cloak

    @impl true
    def init(_config) do
      {:ok, Application.get_env(:cloak_ecto, __MODULE__)}
    end
  end

  @invalid_types [%{}, [], 123, 123.22]

  defp dump_with(config) do
    Application.put_env(:cloak_ecto, ConfiguredField, config)
    ConfiguredField.dump("password")
  after
    Application.delete_env(:cloak_ecto, ConfiguredField)
  end

  describe ".type/0" do
    test "returns :binary" do
      assert :binary == Field.type()
    end
  end

  describe ".cast/1" do
    test "leaves nil unchanged" do
      assert {:ok, nil} = Field.cast(nil)
    end

    test "leaves binary values unchanged" do
      assert {:ok, "value"} = Field.cast("value")
      assert {:ok, <<1>>} = Field.cast(<<1>>)
    end

    test "returns :error for all other types" do
      for type <- @invalid_types do
        assert :error = Field.cast(type)
      end
    end
  end

  describe ".dump/1" do
    test "returns nils unchanged" do
      assert {:ok, nil} = Field.dump(nil)
    end

    test "derives a key for binaries" do
      assert {:ok, key} = Field.dump("value")
      assert 32 == byte_size(key)
    end

    test "returns :error for all other types" do
      for type <- @invalid_types do
        assert :error = Field.dump(type)
      end
    end

    test "matches the PBKDF2-HMAC-SHA256 test vector" do
      expected =
        Base.decode16!("120FB6CFFCF8B32C43E7225256C4F837A86548C92CCC35480805987CB70BE17B")

      assert {:ok, ^expected} =
               dump_with(algorithm: :sha256, iterations: 1, secret: "salt", size: 32)
    end

    test "derives a key of the configured :size" do
      assert {:ok, key} = dump_with(algorithm: :sha256, iterations: 1, secret: "salt", size: 64)
      assert 64 == byte_size(key)
    end

    test "uses the configured :iterations" do
      config = [algorithm: :sha256, secret: "salt", size: 32]
      assert {:ok, one} = dump_with([iterations: 1] ++ config)
      assert {:ok, two} = dump_with([iterations: 2] ++ config)
      assert one != two
    end

    test "rejects algorithms :crypto.pbkdf2_hmac/5 does not support" do
      assert_raise Cloak.InvalidConfig, fn ->
        dump_with(algorithm: :md5, iterations: 1, secret: "salt", size: 32)
      end
    end
  end

  describe ".load/1" do
    test "returns value unchanged" do
      assert {:ok, "value"} = Field.load("value")
    end
  end
end
