defmodule Cloak.Ecto.Map do
  @moduledoc """
  An `Ecto.Type` to encrypt maps.

  ## Migration

  The database field must be of type `:binary`.

      add :encrypted_field, :binary

  ## Usage

  Define an `Encrypted.Map` module in your project:

      defmodule MyApp.Encrypted.Map do
        use Cloak.Ecto.Map, vault: MyApp.Vault
      end

  Then, define the type of your desired fields:

      schema "table_name" do
        field :encrypted_field, MyApp.Encrypted.Map
      end

  On encryption, the map will first be converted to JSON using Elixir's built-in
  `JSON` module, and then encrypted. On decryption, `JSON` will be used to
  convert it back to a map.

  This means that on decryption, atom keys will become string keys.

      # ON WRITE
      %{hello: "world"}

      # ON READ
      # Keys converted to strings
      %{"hello" => "world"}
  """

  defmacro __using__(opts) do
    opts = Keyword.merge(opts, vault: Keyword.fetch!(opts, :vault))

    quote location: :keep do
      use Cloak.Ecto.Type, unquote(opts)

      alias Cloak.Config

      def cast(closure) when is_function(closure, 0) do
        cast(closure.())
      end

      def cast(value) do
        Ecto.Type.cast(:map, value)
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
