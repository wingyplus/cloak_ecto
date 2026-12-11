defmodule Cloak.Ecto.IntegerTest do
  use ExUnit.Case

  defmodule Field do
    use Cloak.Ecto.Integer, vault: Cloak.Ecto.TestVault
  end

  defmodule ClosureField do
    use Cloak.Ecto.Integer, vault: Cloak.Ecto.TestVault, closure: true
  end

  test ".type is :binary" do
    assert Field.type() == :binary
  end

  test ".cast rejects invalid input" do
    assert :error = Field.cast("21.5")
    assert :error = Field.cast(21.5)
    assert :error = Field.cast("blahblahblah")
  end

  test ".cast accepts valid input" do
    assert {:ok, 21} = Field.cast(21)
    assert {:ok, 21} = Field.cast("21")
  end

  test ".cast unwraps closures" do
    assert {:ok, 21} = Field.cast(fn -> 21 end)
    assert {:ok, 21} = Field.cast(fn -> "21" end)
  end

  test ".dump encrypts the integer" do
    {:ok, ciphertext} = Field.dump(100)
    assert {:ok, "100"} == Cloak.Ecto.TestVault.decrypt(ciphertext)
  end

  test ".load decrypts the integer" do
    {:ok, ciphertext} = Field.dump(100)
    assert {:ok, 100} = Field.load(ciphertext)
  end

  test ".load returns :error when the plaintext is not an integer" do
    for plaintext <- ["not an integer", "12abc", ""] do
      ciphertext = Cloak.Ecto.TestVault.encrypt!(plaintext)
      assert :error == Field.load(ciphertext)
    end
  end

  test ".load with closure option wraps decrypted value" do
    {:ok, ciphertext} = ClosureField.dump(100)
    assert {:ok, closure} = ClosureField.load(ciphertext)
    assert is_function(closure, 0)
    assert 100 = closure.()
  end

  test ".load reverses .dump for zero, negative and big integers" do
    for value <- [0, -100, 2 ** 80, -(2 ** 80)] do
      {:ok, ciphertext} = Field.dump(value)
      assert {:ok, ^value} = Field.load(ciphertext)
    end
  end
end
