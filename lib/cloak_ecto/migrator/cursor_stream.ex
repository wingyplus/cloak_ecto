defmodule Cloak.Ecto.Migrator.CursorStream do
  @moduledoc false
  # Returns a stream of primary key values from a database table associated
  # with an Ecto.Schema.
  #
  # By default, uses the primary key as the cursor. Users can specify a
  # custom list of cursor fields using the Cloak.Ecto.CustomCursor behaviour.

  import Ecto.Query

  def new(repo, schema, limit) do
    Stream.resource(
      fn ->
        [primary_key | _] = schema.__schema__(:primary_key)
        cursor_fields = fields_for_cursor(schema, primary_key)

        select_fields =
          [primary_key]
          |> Enum.concat(cursor_fields)
          |> Enum.uniq()

        query =
          schema
          |> select(^select_fields)
          |> order_by(^cursor_fields)

        config = %{
          results: [],
          repo: repo,
          schema: schema,
          query: query,
          cursor: nil,
          cursor_fields: cursor_fields,
          primary_key: primary_key,
          limit: limit
        }

        # An empty table has no first row, and leaves the cursor nil.
        case query |> first() |> repo.one() do
          nil ->
            config

          record ->
            %{
              config
              | results: [Map.get(record, primary_key)],
                cursor: Map.take(record, cursor_fields)
            }
        end
      end,
      &next/1,
      fn _config -> :ok end
    )
  end

  defp next(%{cursor: nil} = config) do
    {:halt, config}
  end

  defp next(%{results: [head | tail]} = config) do
    {[head], %{config | results: tail}}
  end

  defp next(%{results: []} = config) do
    results =
      config
      |> query_by_cursor()
      |> limit(^config.limit)
      |> config.repo.all()

    case length(results) do
      0 ->
        {:halt, config}

      _ ->
        new_cursor =
          results
          |> List.last()
          |> Map.take(config.cursor_fields)

        [head | tail] = Enum.map(results, &Map.get(&1, config.primary_key))
        {[head], %{config | cursor: new_cursor, results: tail}}
    end
  end

  defp fields_for_cursor(schema, primary_key) do
    if function_exported?(schema, :__cloak_cursor_fields__, 0) do
      schema.__cloak_cursor_fields__()
    else
      [primary_key]
    end
  end

  # Selects the rows that come after the cursor in the query's sort order,
  # comparing the cursor fields as one tuple. For [a, b] that is:
  #
  #     a > ^a OR (a = ^a AND b > ^b)
  #
  # Filtering each field on its own (a > ^a AND b > ^b) would skip every row
  # that sorts later on a but lower on b.
  defp query_by_cursor(config) do
    where(config.query, ^after_cursor(config.cursor_fields, config.cursor))
  end

  defp after_cursor([field], cursor) do
    value = cursor[field]
    dynamic([s], field(s, ^field) > ^value)
  end

  defp after_cursor([field | rest], cursor) do
    value = cursor[field]

    dynamic(
      [s],
      field(s, ^field) > ^value or
        (field(s, ^field) == ^value and ^after_cursor(rest, cursor))
    )
  end
end
