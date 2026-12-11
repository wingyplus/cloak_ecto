defmodule Cloak.Ecto.Migrator do
  @moduledoc false

  import Ecto.Query

  alias Ecto.Changeset
  alias Cloak.Ecto.Migrator.CursorStream

  def migrate(repo, schema) when is_atom(repo) and is_atom(schema) do
    validate(repo, schema)

    [primary_key | _] = schema.__schema__(:primary_key)

    case repo.aggregate(schema, :count, primary_key) do
      0 -> :ok
      _ -> migrate_schema_with_data(repo, schema)
    end
  end

  # Migrates every row, then raises if any failed. Each row runs in an
  # unlinked task, so one failing row can't stop the others, nor crash the
  # caller before it can say which rows failed.
  defp migrate_schema_with_data(repo, schema) do
    fields = cloak_fields(schema)
    {:ok, supervisor} = Task.Supervisor.start_link()

    try do
      failures =
        supervisor
        |> Task.Supervisor.async_stream_nolink(
          CursorStream.new(repo, schema, 100),
          fn id -> {id, migrate_row(id, repo, schema, fields)} end,
          zip_input_on_exit: true
        )
        |> Enum.flat_map(fn
          {:ok, {_id, {:ok, _result}}} -> []
          {:ok, {id, {:error, reason}}} -> [{id, reason}]
          {:exit, {id, reason}} -> [{id, reason}]
        end)

      if failures != [] do
        raise Cloak.Ecto.MigrationError, schema: schema, failures: failures
      end

      :ok
    after
      Supervisor.stop(supervisor)
    end
  end

  defp migrate_row(id, repo, schema, fields) do
    [primary_key | _] = schema.__schema__(:primary_key)

    repo.transaction(fn ->
      query =
        schema
        |> where([s], field(s, ^primary_key) == ^id)
        |> lock("FOR UPDATE")

      case repo.one(query) do
        nil ->
          :noop

        row ->
          case row |> force_changes(fields) |> repo.update() do
            {:ok, _row} -> :ok
            {:error, changeset} -> repo.rollback(changeset)
          end
      end
    end)
  end

  defp force_changes(row, fields) do
    Enum.reduce(fields, Changeset.change(row), fn field, changeset ->
      Changeset.force_change(changeset, field, Map.get(row, field))
    end)
  end

  defp cloak_fields(schema) do
    :fields
    |> schema.__schema__()
    |> Enum.map(fn field ->
      {field, schema.__schema__(:type, field)}
    end)
    |> Enum.filter(&cloak_field?/1)
    |> Enum.map(fn {field, _type} ->
      field
    end)
  end

  defp cloak_field?({_field, {:embed, %Ecto.Embedded{}}}) do
    false
  end

  defp cloak_field?({_field, {:parameterized, Ecto.Embedded, %Ecto.Embedded{}}}) do
    false
  end

  defp cloak_field?({_field, {:parameterized, Ecto.Enum, _opts}}) do
    false
  end

  # Ecto 3.12 and later represent parameterized types as
  # {:parameterized, {module, params}}.
  defp cloak_field?({_field, {:parameterized, {Ecto.Embedded, %Ecto.Embedded{}}}}) do
    false
  end

  defp cloak_field?({_field, {:parameterized, {Ecto.Enum, _params}}}) do
    false
  end

  defp cloak_field?({field, {kind, inner_type}}) when kind in [:array, :map] do
    cloak_field?({field, inner_type})
  end

  defp cloak_field?({_field, type}) when is_atom(type) do
    Code.ensure_loaded?(type) && function_exported?(type, :__cloak__, 0)
  end

  defp cloak_field?({_field, _type}) do
    false
  end

  defp validate(repo, schema) do
    unless ecto_repo?(repo) do
      raise ArgumentError, "#{inspect(repo)} is not an Ecto.Repo"
    end

    unless ecto_schema?(schema) do
      raise ArgumentError, "#{inspect(schema)} is not an Ecto.Schema"
    end
  end

  defp ecto_repo?(repo) do
    Code.ensure_loaded?(repo) && function_exported?(repo, :__adapter__, 0)
  end

  defp ecto_schema?(schema) do
    Code.ensure_loaded?(schema) && function_exported?(schema, :__schema__, 1)
  end
end
