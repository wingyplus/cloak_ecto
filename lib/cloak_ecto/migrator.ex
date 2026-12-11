defmodule Cloak.Ecto.Migrator do
  @moduledoc false

  import Ecto.Query

  alias Ecto.Changeset
  alias Cloak.Ecto.Migrator.CursorStream

  @defaults [batch_size: 100, timeout: 5_000]

  # Options:
  #
  #   * :batch_size - primary keys to read per query, default 100
  #   * :max_concurrency - rows to migrate at once, default
  #     System.schedulers_online/0
  #   * :timeout - milliseconds, or :infinity, that one row may take before
  #     it counts as failed, default 5_000
  def migrate(repo, schema, opts \\ []) when is_atom(repo) and is_atom(schema) do
    validate(repo, schema)
    opts = validate_opts!(opts)
    migrate_rows(repo, schema, opts)
  end

  # Migrates every row, then raises if any failed.
  defp migrate_rows(repo, schema, opts) do
    fields = cloak_fields(schema)

    failures =
      repo
      |> CursorStream.new(schema, opts[:batch_size])
      |> run_each(&migrate_row(&1, repo, schema, fields), opts)

    if failures != [] do
      raise Cloak.Ecto.MigrationError, schema: schema, failures: failures
    end

    :ok
  end

  # Calls fun on each input, :max_concurrency at a time, and returns an
  # {input, reason} tuple for each call that returned {:error, reason},
  # raised, exited or took longer than :timeout. Each call runs in an
  # unlinked task, so one failing call can't stop the others, nor crash the
  # caller before it can say which inputs failed.
  @doc false
  def run_each(inputs, fun, opts) do
    {:ok, supervisor} = Task.Supervisor.start_link()

    try do
      supervisor
      |> Task.Supervisor.async_stream_nolink(inputs, &{&1, fun.(&1)},
        max_concurrency: opts[:max_concurrency],
        timeout: opts[:timeout],
        on_timeout: :kill_task,
        zip_input_on_exit: true
      )
      |> Enum.flat_map(fn
        {:ok, {input, {:error, reason}}} -> [{input, reason}]
        {:ok, {_input, _result}} -> []
        {:exit, {input, reason}} -> [{input, reason}]
      end)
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

  defp validate_opts!(opts) do
    opts =
      @defaults
      |> Keyword.put(:max_concurrency, System.schedulers_online())
      |> Keyword.merge(opts)

    for {key, value} <- opts do
      valid? =
        case key do
          :timeout -> value == :infinity or (is_integer(value) and value > 0)
          key when key in [:batch_size, :max_concurrency] -> is_integer(value) and value > 0
          _unknown -> raise ArgumentError, "unknown option #{inspect(key)}"
        end

      unless valid? do
        expected =
          if key == :timeout, do: "a positive integer or :infinity", else: "a positive integer"

        raise ArgumentError, "#{inspect(key)} must be #{expected}, got: #{inspect(value)}"
      end
    end

    opts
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
