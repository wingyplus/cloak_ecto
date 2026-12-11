defmodule Cloak.Ecto.TestPostByTime do
  @moduledoc false
  # The posts table again, paged with a cursor that sorts by time first.
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: true}

  @behaviour Cloak.Ecto.CustomCursor

  schema "posts" do
    field(:title, Cloak.Ecto.Encrypted.Binary)
    timestamps(type: :utc_datetime)
  end

  @impl Cloak.Ecto.CustomCursor
  def __cloak_cursor_fields__, do: [:inserted_at, :id]
end
