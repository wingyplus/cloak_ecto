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

  # Uses the default init/1, which adds defaults to the app config.
  defmodule DefaultField do
    use Cloak.Ecto.PBKDF2, otp_app: :cloak_ecto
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

  describe "configuration" do
    @valid [algorithm: :sha256, iterations: 1, secret: "salt", size: 32]

    test "default init/1 fills in the algorithm, iterations and size" do
      assert {:ok, config} = DefaultField.init(secret: "salt")
      assert config[:algorithm] == :sha256
      assert config[:iterations] == 600_000
      assert config[:size] == 32
      assert config[:secret] == "salt"
    end

    test "default init/1 lets the config override the defaults" do
      assert {:ok, config} = DefaultField.init(algorithm: :sha512, iterations: 5, size: 16)
      assert config[:algorithm] == :sha512
      assert config[:iterations] == 5
      assert config[:size] == 16
    end

    test "dump/1 reads the app config through the default init/1" do
      Application.put_env(:cloak_ecto, DefaultField, secret: "salt", iterations: 2, size: 20)

      assert {:ok, :crypto.pbkdf2_hmac(:sha256, "password", "salt", 2, 20)} ==
               DefaultField.dump("password")
    after
      Application.delete_env(:cloak_ecto, DefaultField)
    end

    test "supports each documented algorithm" do
      for algorithm <- [:sha, :sha224, :sha256, :sha384, :sha512] do
        assert {:ok, key} = dump_with(Keyword.put(@valid, :algorithm, algorithm))
        assert 32 == byte_size(key)
      end
    end

    test "raises Cloak.InvalidConfig without a binary secret" do
      for secret <- [nil, :salt, 123] do
        assert_raise Cloak.InvalidConfig, ~r/invalid secret/, fn ->
          dump_with(Keyword.put(@valid, :secret, secret))
        end
      end
    end

    test "raises Cloak.InvalidConfig unless :iterations is a positive integer" do
      for iterations <- [nil, 0, -1, 1.5, "1"] do
        assert_raise Cloak.InvalidConfig, ~r/Iterations must be a positive integer/, fn ->
          dump_with(Keyword.put(@valid, :iterations, iterations))
        end
      end
    end

    test "raises Cloak.InvalidConfig unless :size is a positive integer" do
      for size <- [nil, 0, -1, 1.5, "32"] do
        assert_raise Cloak.InvalidConfig, ~r/Size should be a positive integer/, fn ->
          dump_with(Keyword.put(@valid, :size, size))
        end
      end
    end
  end

  defmodule FailingInit do
    use Cloak.Ecto.PBKDF2, otp_app: :cloak_ecto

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

  defmodule OverridingField do
    use Cloak.Ecto.PBKDF2, otp_app: :cloak_ecto

    @impl Ecto.Type
    def embed_as(_format), do: :dump

    @impl Ecto.Type
    def equal?(term1, term2), do: String.downcase(term1) == String.downcase(term2)
  end

  describe "embed_as/1 and equal?/2" do
    test "default to embedding as itself and comparing values directly" do
      assert :self == Field.embed_as(:json)
      assert Field.equal?("a", "a")
      refute Field.equal?("a", "A")
    end

    test "can be overridden" do
      assert :dump == OverridingField.embed_as(:json)
      assert OverridingField.equal?("a", "A")
    end
  end
end
