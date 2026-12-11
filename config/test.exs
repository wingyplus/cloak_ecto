import Config

config :cloak_ecto, Cloak.Ecto.TestVault,
  ciphers: [
    default:
      {Cloak.Ciphers.AES.GCM,
       tag: "AES.GCM.V1", key: Base.decode64!("3Jnb0hZiHIzHTOih7t2cTEPEpY98Tu1wvQkPfq/XwqE=")},
    secondary:
      {Cloak.Ciphers.AES.GCM,
       tag: "AES.GCM.V0", key: Base.decode64!("9Pr8QVKzfcAWAzyzd+ctIn8PjfQ4GB6gcAOnYUqZqvs=")}
  ]

config :logger, level: :warning

config :cloak_ecto, ecto_repos: [Cloak.Ecto.TestRepo]

# Postgrex encodes jsonb columns with Jason unless told otherwise.
config :postgrex, :json_library, JSON
