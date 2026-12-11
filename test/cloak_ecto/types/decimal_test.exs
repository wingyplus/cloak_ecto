defmodule Cloak.Ecto.DecimalTest do
  use ExUnit.Case

  defmodule Field do
    use Cloak.Ecto.Decimal, vault: Cloak.Ecto.TestVault
  end

  defmodule ClosureField do
    use Cloak.Ecto.Decimal, vault: Cloak.Ecto.TestVault, closure: true
  end

  test ".type is :binary" do
    assert Field.type() == :binary
  end

  test ".cast rejects invalid input" do
    assert :error == Field.cast("blahblah")
  end

  test ".cast converts integers, floats and string to Decimals" do
    assert {:ok, Decimal.from_float(21.0)} == Field.cast(21.0)
    assert {:ok, Decimal.new(21)} == Field.cast(21)
    assert {:ok, Decimal.new(21)} == Field.cast("21")
    assert {:ok, Decimal.from_float(21.0)} == Field.cast("21.0")
  end

  test ".cast unwraps closures" do
    assert {:ok, Decimal.from_float(21.0)} == Field.cast(fn -> 21.0 end)
    assert {:ok, Decimal.new(21)} == Field.cast(fn -> 21 end)
    assert {:ok, Decimal.new(21)} == Field.cast(fn -> "21" end)
    assert {:ok, Decimal.from_float(21.0)} == Field.cast(fn -> "21.0" end)
  end

  test ".dump encrypts the value" do
    {:ok, ciphertext} = Field.dump(1.0)
    assert {:ok, "1.0"} == Cloak.Ecto.TestVault.decrypt(ciphertext)
  end

  test ".load decrypts an encrypted value" do
    {:ok, ciphertext} = Field.dump(1.0)
    assert {:ok, Decimal.from_float(1.0)} == Field.load(ciphertext)
  end

  test ".load returns :error when the plaintext is not a decimal" do
    for plaintext <- ["not a decimal", "12abc", ""] do
      ciphertext = Cloak.Ecto.TestVault.encrypt!(plaintext)
      assert :error == Field.load(ciphertext)
    end
  end

  test ".load with closure option wraps decrypted value" do
    {:ok, ciphertext} = ClosureField.dump(1.0)
    assert {:ok, closure} = ClosureField.load(ciphertext)
    assert is_function(closure, 0)
    assert Decimal.from_float(1.0) == closure.()
  end

  test ".load reverses .dump for decimals, keeping their precision" do
    for value <- [Decimal.new("1.10"), Decimal.new("-0.001"), Decimal.new("1E+3")] do
      {:ok, ciphertext} = Field.dump(value)
      assert {:ok, ^value} = Field.load(ciphertext)
    end
  end
end
