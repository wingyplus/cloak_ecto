defmodule Cloak.Ecto.BinaryTest do
  use ExUnit.Case

  defmodule Field do
    use Cloak.Ecto.Binary, vault: Cloak.Ecto.TestVault
  end

  defmodule ClosureField do
    use Cloak.Ecto.Binary, vault: Cloak.Ecto.TestVault, closure: true
  end

  defmodule LabelField do
    use Cloak.Ecto.Binary, vault: Cloak.Ecto.TestVault, label: :secondary
  end

  @invalid_types [%{}, 123, 123.33, []]

  describe ".type/0" do
    test "returns :binary" do
      assert Field.type() == :binary
    end
  end

  describe ".cast/1" do
    test "leaves nil unchanged" do
      assert {:ok, nil} == Field.cast(nil)
    end

    test "leaves binaries unchanged" do
      assert {:ok, "binary"} = Field.cast("binary")
    end

    test "unwraps closures" do
      assert {:ok, "binary"} = Field.cast(fn -> "binary" end)
    end

    test "returns :error on other types" do
      for invalid <- @invalid_types do
        assert :error == Field.cast(invalid)
      end
    end
  end

  describe "dump/1" do
    test "leaves nil unchanged" do
      assert {:ok, nil} == Field.dump(nil)
    end

    test "encrypts binaries" do
      {:ok, ciphertext} = Field.dump("value")
      assert {:ok, "value"} == Cloak.Ecto.TestVault.decrypt(ciphertext)
    end

    test "returns :error on other types" do
      for invalid <- @invalid_types do
        assert :error == Field.dump(invalid)
      end
    end
  end

  describe ".load/1" do
    test "decrypts the ciphertext" do
      {:ok, ciphertext} = Field.dump("value")
      assert {:ok, "value"} = Field.load(ciphertext)
    end

    test "closure option wraps decrypted value" do
      {:ok, ciphertext} = ClosureField.dump("value")
      assert {:ok, closure} = ClosureField.load(ciphertext)
      assert is_function(closure, 0)
      assert "value" = closure.()
    end
  end

  describe ".equal?/1" do
    test "unwraps closures to compare equality" do
      schema = {
        # values in the schema right now
        %{value: fn -> "value" end},
        # type definitons
        %{value: ClosureField}
      }

      # Build a changeset where the value of the field hasn't actually changed
      changeset =
        Ecto.Changeset.cast(
          schema,
          %{value: "value"},
          [:value]
        )

      # The changeset should not make any changes
      assert changeset.changes == %{}

      # Simulate a changeset where the value of the field has changed
      changeset =
        Ecto.Changeset.cast(
          schema,
          %{value: "something else"},
          [:value]
        )

      # The changeset should now have a change for the field
      assert changeset.changes == %{value: "something else"}
    end
  end

  describe ".__cloak__/0" do
    test "returns the type's options" do
      assert [vault: Cloak.Ecto.TestVault, label: nil, closure: false] == Field.__cloak__()
      assert [vault: Cloak.Ecto.TestVault, label: nil, closure: true] == ClosureField.__cloak__()

      assert [vault: Cloak.Ecto.TestVault, label: :secondary, closure: false] ==
               LabelField.__cloak__()
    end
  end

  describe ":label option" do
    test "encrypts with the labelled cipher" do
      {:ok, ciphertext} = LabelField.dump("value")

      {cipher, opts} =
        Application.get_env(:cloak_ecto, Cloak.Ecto.TestVault)[:ciphers][:secondary]

      assert {:ok, "value"} == cipher.decrypt(ciphertext, opts)
      assert {:ok, "value"} == LabelField.load(ciphertext)
    end
  end

  describe "edge cases" do
    test ".cast returns nil from a closure that returns nil" do
      assert {:ok, nil} == Field.cast(fn -> nil end)
    end

    test ".load leaves nil unchanged" do
      assert {:ok, nil} == Field.load(nil)
      assert {:ok, nil} == ClosureField.load(nil)
    end

    test ".load returns :error for a value that is not ciphertext" do
      assert :error == Field.load("not ciphertext")
    end

    test ".load reverses .dump for empty and non-UTF-8 binaries" do
      for value <- ["", <<0xFF, 0x00, 0xFE>>] do
        {:ok, ciphertext} = Field.dump(value)
        assert {:ok, ^value} = Field.load(ciphertext)
      end
    end
  end

  defmodule UpcaseField do
    use Cloak.Ecto.Binary, vault: Cloak.Ecto.TestVault

    # Overrides cast/1 itself, as types written before cast_value/1 do.
    def cast(value) when is_binary(value), do: {:ok, String.upcase(value)}
    def cast(_value), do: :error
  end

  describe "overriding cast/1" do
    test "still works, and dump/1 uses the override" do
      assert {:ok, "VALUE"} == UpcaseField.cast("value")
      assert :error == UpcaseField.cast(123)

      {:ok, ciphertext} = UpcaseField.dump("value")
      assert {:ok, "VALUE"} == Cloak.Ecto.TestVault.decrypt(ciphertext)
    end
  end

  defmodule RejectingField do
    use Cloak.Ecto.Binary, vault: Cloak.Ecto.TestVault

    def before_encrypt("reject"), do: :error
    def before_encrypt(value), do: value
  end

  describe "before_encrypt/1 returning :error" do
    test "makes dump/1 return :error" do
      assert :error == RejectingField.dump("reject")
      assert {:ok, _ciphertext} = RejectingField.dump("accept")
    end
  end
end
