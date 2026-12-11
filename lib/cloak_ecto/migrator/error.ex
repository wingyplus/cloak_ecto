defmodule Cloak.Ecto.MigrationError do
  @moduledoc """
  Raised by `mix cloak.migrate.ecto` when some rows of a schema could not be
  migrated to the default cipher.

  Every other row is still migrated. `:failures` holds a `{primary_key,
  reason}` tuple for each row that failed. Those rows stay encrypted with
  their old cipher, so fix the cause and run the task again before retiring
  the old key.
  """

  defexception [:schema, :failures]

  @shown 10

  @impl true
  def message(%{schema: schema, failures: failures}) do
    shown =
      failures
      |> Enum.take(@shown)
      |> Enum.map_join("\n", fn {id, reason} -> "  * #{inspect(id)}: #{format(reason)}" end)

    more =
      case length(failures) - @shown do
        hidden when hidden > 0 -> "\n  ... and #{hidden} more"
        _none -> ""
      end

    """
    #{length(failures)} row(s) of #{inspect(schema)} could not be migrated \
    and are still encrypted with their old cipher:

    #{shown}#{more}
    """
  end

  defp format({exception, stacktrace}) when is_exception(exception) and is_list(stacktrace) do
    Exception.message(exception)
  end

  defp format(%Ecto.Changeset{errors: errors}), do: "invalid changeset: #{inspect(errors)}"
  defp format(reason), do: inspect(reason)
end
