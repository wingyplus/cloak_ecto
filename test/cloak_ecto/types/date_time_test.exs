defmodule Cloak.Ecto.DateTimeTest do
  use ExUnit.Case, async: true

  defmodule Field do
    use Cloak.Ecto.DateTime, vault: Cloak.Ecto.TestVault
  end

  defmodule ClosureField do
    use Cloak.Ecto.DateTime, vault: Cloak.Ecto.TestVault, closure: true
  end

  setup_all do
    atom_map = %{year: 2017, month: 1, day: 5, hour: 12, minute: 0, second: 0}

    string_map = %{
      "year" => 2017,
      "month" => 1,
      "day" => 5,
      "hour" => 12,
      "minute" => 0,
      "second" => 0
    }

    dt = DateTime.from_naive!(~N[2017-01-05 12:00:00], "Etc/UTC")

    {:ok, atom_map: atom_map, string_map: string_map, dt: dt}
  end

  test ".type is :binary" do
    assert Field.type() == :binary
  end

  test ".cast rejects invalid input" do
    assert :error == Field.cast("invalid input")
  end

  test ".cast converts maps and strings to DateTimes", %{dt: dt} = state do
    assert {:ok, ^dt} = Field.cast("2017-01-05T12:00:00Z")
    assert {:ok, ^dt} = Field.cast(dt)
    assert {:ok, ^dt} = Field.cast(state[:atom_map])
    assert {:ok, ^dt} = Field.cast(state[:string_map])
  end

  test ".cast unwraps closures", %{dt: dt} = state do
    assert {:ok, ^dt} = Field.cast(fn -> "2017-01-05T12:00:00Z" end)
    assert {:ok, ^dt} = Field.cast(fn -> dt end)
    assert {:ok, ^dt} = Field.cast(fn -> state[:atom_map] end)
    assert {:ok, ^dt} = Field.cast(fn -> state[:string_map] end)
  end

  test ".dump encrypts the value", %{dt: dt} do
    {:ok, ciphertext} = Field.dump(dt)
    assert {:ok, "2017-01-05 12:00:00Z"} == Cloak.Ecto.TestVault.decrypt(ciphertext)
  end

  test ".load decrypts an encrypted value", %{dt: dt} do
    {:ok, ciphertext} = Field.dump(dt)
    assert {:ok, ^dt} = Field.load(ciphertext)
  end

  test ".load returns :error when the plaintext is not a datetime" do
    ciphertext = Cloak.Ecto.TestVault.encrypt!("not a datetime")
    assert :error == Field.load(ciphertext)
    assert :error == ClosureField.load(ciphertext)
  end

  test ".load with closure option wraps decrypted value", %{dt: dt} do
    {:ok, ciphertext} = ClosureField.dump(dt)
    assert {:ok, closure} = ClosureField.load(ciphertext)
    assert is_function(closure, 0)
    assert ^dt = closure.()
  end

  # The type casts with Ecto's :utc_datetime, which has second precision.
  test ".dump drops microseconds" do
    {:ok, ciphertext} = Field.dump(~U[2017-01-05 12:00:00.123456Z])
    assert {:ok, ~U[2017-01-05 12:00:00Z]} == Field.load(ciphertext)
  end

  test ".dump converts an offset to UTC" do
    {:ok, ciphertext} = Field.dump("2017-01-05T12:00:00+07:00")
    assert {:ok, ~U[2017-01-05 05:00:00Z]} == Field.load(ciphertext)
  end
end
