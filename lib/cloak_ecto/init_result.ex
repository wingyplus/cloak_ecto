defmodule Cloak.Ecto.InitResult do
  @moduledoc false
  # Unwraps what a hashed type's init/1 returns. This lives outside the
  # types' __using__ code so that the type checker doesn't warn, in a user's
  # module whose init/1 always returns {:ok, config}, that the error
  # clauses can never match.

  def unwrap!(_module, {:ok, config}), do: config

  def unwrap!(module, {:error, reason}) do
    raise Cloak.InvalidConfig, "#{inspect(module)}.init/1 failed: #{inspect(reason)}"
  end

  def unwrap!(module, other) do
    raise Cloak.InvalidConfig,
          "#{inspect(module)}.init/1 must return {:ok, config} or " <>
            "{:error, reason}, got: #{inspect(other)}"
  end
end
