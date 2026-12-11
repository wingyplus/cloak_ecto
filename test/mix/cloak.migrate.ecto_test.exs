defmodule Cloak.Ecto.MigrateTest do
  use Cloak.Ecto.DataCase, async: false

  import ExUnit.CaptureIO
  import IO.ANSI, only: [yellow: 0, green: 0, reset: 0]

  alias Cloak.Ecto.TestRepo, as: Repo
  alias Cloak.Ecto.TestVault, as: Vault

  setup do
    [user: Factory.create_user("test@email.com")]
  end

  # Decrypts with the :default cipher only, so it fails for rows that still
  # use the :secondary cipher the factory encrypts with.
  defp decrypt_default(ciphertext) do
    {cipher, opts} = Application.get_env(:cloak_ecto, Vault)[:ciphers][:default]
    cipher.decrypt(ciphertext, opts)
  end

  defp put_config(repo, schemas) do
    Application.put_env(:cloak_ecto, :cloak_repo, repo)
    Application.put_env(:cloak_ecto, :cloak_schemas, schemas)

    on_exit(fn ->
      Application.delete_env(:cloak_ecto, :cloak_repo)
      Application.delete_env(:cloak_ecto, :cloak_schemas)
    end)
  end

  defp user_email(user) do
    Repo.one(from(u in "users", where: u.id == ^user.id, select: u.email))
  end

  test "migrates existing rows to new version when command line args given", %{user: user} do
    output =
      capture_io(fn ->
        Mix.Task.rerun("cloak.migrate.ecto", [
          "-r",
          "Cloak.Ecto.TestRepo",
          "-s",
          "Cloak.Ecto.TestUser"
        ])
      end)

    assert output == """
           Migrating #{yellow()}Cloak.Ecto.TestUser#{reset()}...
           #{green()}Migration complete!#{reset()}
           """

    assert {:ok, "test@email.com"} == decrypt_default(user_email(user))
  end

  test "reads from configuration", %{user: user} do
    put_config(Cloak.Ecto.TestRepo, [Cloak.Ecto.TestUser])

    output =
      capture_io(fn ->
        Mix.Task.rerun("cloak.migrate.ecto", [])
      end)

    assert output == """
           Migrating #{yellow()}Cloak.Ecto.TestUser#{reset()}...
           #{green()}Migration complete!#{reset()}
           """

    assert {:ok, "test@email.com"} == decrypt_default(user_email(user))
  end

  test "migrates every schema listed in the configuration", %{user: user} do
    now = DateTime.truncate(DateTime.utc_now(), :second)

    Repo.insert_all("posts", [
      %{title: Vault.encrypt!("Title", :secondary), inserted_at: now, updated_at: now}
    ])

    put_config(Cloak.Ecto.TestRepo, [Cloak.Ecto.TestUser, Cloak.Ecto.TestPostByTime])

    output =
      capture_io(fn ->
        Mix.Task.rerun("cloak.migrate.ecto", [])
      end)

    assert output == """
           Migrating #{yellow()}Cloak.Ecto.TestUser#{reset()}...
           #{green()}Migration complete!#{reset()}
           Migrating #{yellow()}Cloak.Ecto.TestPostByTime#{reset()}...
           #{green()}Migration complete!#{reset()}
           """

    assert {:ok, "test@email.com"} == decrypt_default(user_email(user))
    assert {:ok, "Title"} == decrypt_default(Repo.one(from(p in "posts", select: p.title)))
  end

  test "accepts --batch-size, --max-concurrency and --timeout", %{user: user} do
    capture_io(fn ->
      Mix.Task.rerun("cloak.migrate.ecto", [
        "-r",
        "Cloak.Ecto.TestRepo",
        "-s",
        "Cloak.Ecto.TestUser",
        "--batch-size",
        "1",
        "--max-concurrency",
        "2",
        "--timeout",
        "10000"
      ])
    end)

    assert {:ok, "test@email.com"} == decrypt_default(user_email(user))
  end

  test "raises error for an invalid option or value" do
    base = ["-r", "Cloak.Ecto.TestRepo", "-s", "Cloak.Ecto.TestUser"]

    for {extra, message} <- [
          {["--timeout", "soon"], ~r/invalid option or value: --timeout/},
          {["--batch-size", "0"], ~r/--batch-size must be a positive integer/},
          {["--max-concurrency", "-1"], ~r/--max-concurrency must be a positive integer/},
          {["--schem", "Cloak.Ecto.TestUser"], ~r/invalid option or value: --schem/}
        ] do
      assert_raise Mix.Error, message, fn ->
        Mix.Task.rerun("cloak.migrate.ecto", base ++ extra)
      end
    end
  end

  test "raises error if a module given on the command line does not exist" do
    for {args, name} <- [
          {["-r", "Cloak.Ecto.NoSuchRepo", "-s", "Cloak.Ecto.TestUser"], "Cloak.Ecto.NoSuchRepo"},
          {["-r", "Cloak.Ecto.TestRepo", "-s", "Cloak.Ecto.NoSuchSchema"],
           "Cloak.Ecto.NoSuchSchema"}
        ] do
      assert_raise Mix.Error, ~r/could not find module #{name}/, fn ->
        Mix.Task.rerun("cloak.migrate.ecto", args)
      end
    end
  end

  test "raises error if called with incorrect arguments" do
    bad_args = [
      [],
      ["-r", "Cloak.Ecto.TestRepo"],
      ["-s", "Cloak.Ecto.TestSchema"]
    ]

    for args <- bad_args do
      assert_raise Mix.Error, fn ->
        Mix.Task.rerun("cloak.migrate.ecto", args)
      end
    end
  end
end
