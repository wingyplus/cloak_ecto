defmodule Cloak.Ecto.Migrator.CursorStreamTest do
  use Cloak.Ecto.DataCase

  alias Cloak.Ecto.Migrator.CursorStream
  alias Cloak.Ecto.TestUser, as: User

  test "is empty for an empty table" do
    assert [] == Repo |> CursorStream.new(User, 10) |> Enum.to_list()
  end

  test "returns every primary key in order, across batches" do
    ids = for i <- 1..7, do: Factory.create_user("#{i}@email.com").id

    for batch_size <- [1, 3, 7, 100] do
      assert ids == Repo |> CursorStream.new(User, batch_size) |> Enum.to_list()
    end
  end
end
