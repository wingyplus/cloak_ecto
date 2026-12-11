# Changelog

This fork starts from upstream Cloak.Ecto 1.3.0. For changes up to that
release, see the [upstream changelog](https://github.com/danielberkompas/cloak_ecto/blob/v1.3.0/CHANGELOG.md).

This fork depends on the [Cloak fork](https://github.com/wingyplus/cloak). To
move a vault from upstream Cloak, follow its
[migration guide](https://github.com/wingyplus/cloak/blob/main/guides/how_to/migrate_from_upstream.md).

## Unreleased

### Breaking changes

- Require Elixir 1.20 or later.
- Depend on the [Cloak fork](https://github.com/wingyplus/cloak) instead of
  Cloak from Hex. The fork removes `Cloak.Ciphers.AES.CTR`, so re-encrypt
  AES.CTR data with `Cloak.Ciphers.AES.GCM` before upgrading.
- `Cloak.Ecto.Map`, `Cloak.Ecto.StringList` and `Cloak.Ecto.IntegerList`
  encode and decode with Elixir's built-in `JSON` module. They no longer call
  the vault's `json_library/0`, which the Cloak fork removes, so remove the
  `:json_library` setting from your vault configuration. Data that is already
  stored decodes the same way.
- `Cloak.Ecto.PBKDF2` honours `:iterations` and `:size`. Before, it passed
  `:size` to `:pbkdf2` as the iteration count, ignored `:iterations`, and
  always returned a digest-sized key. With the defaults it ran 32 iterations
  instead of 600,000. Hashes stored by earlier versions no longer match:
  recompute every PBKDF2 hash column from its source value.
- `Cloak.Ecto.PBKDF2` supports only the `:sha`, `:sha224`, `:sha256`,
  `:sha384` and `:sha512` algorithms. It raises `Cloak.InvalidConfig` for
  `:md4`, `:md5` and `:ripemd160`.

### Changed

- `mix cloak.migrate.ecto` takes `--batch-size`, `--max-concurrency` and
  `--timeout`, so you can keep it within your repo's connection pool. A row
  that takes longer than the timeout, 5 seconds by default, is reported as
  failed instead of crashing the run. The task also rejects unknown options
  instead of ignoring them.
- `Cloak.Ecto.PBKDF2` derives keys with Erlang's built-in
  `:crypto.pbkdf2_hmac/5`. It no longer needs the `:pbkdf2` library, which you
  can remove from your dependencies, and it is always defined.

### Fixed

- Cloak.Ecto compiles without warnings on Elixir 1.20.
- `mix cloak.migrate.ecto` migrates every row of a schema that defines more
  than one cursor field with `Cloak.Ecto.CustomCursor`. Before, it skipped
  the rows that sort later on one field but lower on a later one, and left
  them encrypted with the old key. If you rotated keys with a custom cursor,
  run the task again before you retire the old key.
- `load/1` returns `:error` when a decrypted value does not parse. Before, the
  date and time types loaded the atom `:error` into the field, and the
  number and JSON types raised.
- `mix cloak.migrate.ecto -r` and `-s` raise a `Mix.Error` naming a module
  they can't find, and accept modules that are not loaded yet.
- When a row fails, `mix cloak.migrate.ecto` migrates the other rows and then
  raises `Cloak.Ecto.MigrationError`, listing the rows that failed and why.
  Before, the first failure crashed the run partway through without naming
  the row, and a caller that trapped exits got `:ok` back.
- `Cloak.Ecto.HMAC` and `Cloak.Ecto.PBKDF2` raise `Cloak.InvalidConfig` with
  the reason when `init/1` returns `{:error, reason}`, as its callback allows.
  Before, they failed with a `MatchError`.
- `Cloak.Ecto.SHA256.cast/1` returns `:error` for values that can't become a
  string, such as maps and tuples. Before, it raised.
- `dump/1` returns `:error` when a type's `before_encrypt/1` returns `:error`.
  Before, it passed `:error` to the cipher, which raised.
- A `Cloak.Ecto.PBKDF2` type can override `embed_as/1` and `equal?/2`, as a
  `Cloak.Ecto.HMAC` type can. Before, an override never ran.
