defmodule Cloak.Ecto.IntegerList do
  @moduledoc """
  An `Ecto.Type` to encrypt a list of integers.

  ## Migration

  The database field must be of type `:binary`.

      add :encrypted_field, :binary

  ## Usage

  Define an `Encrypted.IntegerList` module in your project:

      defmodule MyApp.Encrypted.IntegerList do
        use Cloak.Ecto.IntegerList, vault: MyApp.Vault
      end

  Then, define the type of your desired fields:

      schema "table_name" do
        field :encrypted_field, MyApp.Encrypted.IntegerList
      end
  """

  @doc false
  defmacro __using__(opts) do
    opts = Keyword.merge(opts, vault: Keyword.fetch!(opts, :vault))

    quote location: :keep do
      use Cloak.Ecto.Type, unquote(opts)

      alias Cloak.Config

      def cast(closure) when is_function(closure, 0) do
        cast(closure.())
      end

      def cast(value) do
        Ecto.Type.cast({:array, :integer}, value)
      end

      def before_encrypt(value) do
        JSON.encode!(value)
      end

      def after_decrypt(json) do
        case JSON.decode(json) do
          {:ok, value} -> value
          _error -> :error
        end
      end
    end
  end
end
