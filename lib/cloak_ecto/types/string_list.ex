defmodule Cloak.Ecto.StringList do
  @moduledoc """
  An `Ecto.Type` to encrypt a list of strings.

  ## Migration

  The database field must be of type `:binary`.

      add :encrypted_field, :binary

  ## Usage

  Define an `Encrypted.StringList` module in your project:

      defmodule MyApp.Encrypted.StringList do
        use Cloak.Ecto.StringList, vault: MyApp.Vault
      end

  Then, define the type of your desired fields:

      schema "table_name" do
        field :encrypted_field, MyApp.Encrypted.StringList
      end

  On encryption, the list will first be converted to JSON using Elixir's built-in
  `JSON` module, and then encrypted. On decryption, `JSON` will be used to
  convert it back to a list of strings.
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
        Ecto.Type.cast({:array, :string}, value)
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
