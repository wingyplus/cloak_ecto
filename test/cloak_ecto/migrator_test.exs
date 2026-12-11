defmodule Cloak.Ecto.MigratorTest do
  use Cloak.Ecto.DataCase

  import ExUnit.CaptureIO
  import ExUnit.CaptureLog

  alias Cloak.Ecto.Migrator
  alias Cloak.Ecto.TestUser, as: User
  alias Cloak.Ecto.TestVault, as: Vault

  @email "test@email.com"

  # Raises when it re-encrypts the plaintext "fail", to make one row fail.
  defmodule FailingBinary do
    use Cloak.Ecto.Binary, vault: Cloak.Ecto.TestVault

    def before_encrypt("fail"), do: raise("cannot encrypt")
    def before_encrypt(value), do: value
  end

  defmodule FailingUser do
    use Ecto.Schema

    schema "users" do
      field(:email, FailingBinary)
      timestamps(type: :utc_datetime)
    end
  end

  defp create_user(_) do
    for _ <- 1..200 do
      Factory.create_user("#{32 |> :crypto.strong_rand_bytes() |> Base.encode16()}@email.com")
    end

    [user: Factory.create_user(@email, %{status: "active"})]
  end

  defp migrate(context) do
    Migrator.migrate(Repo, User)

    updated =
      from(
        u in "users",
        where: u.id == ^context[:user].id,
        select: [:id, :name, :email, :email_hash, :status]
      )
      |> Repo.one()

    [updated: updated]
  end

  describe ".migrate/2 with integer IDs" do
    setup [:create_user, :migrate]

    test "migrates cloak fields to default cipher", %{user: user, updated: updated} do
      assert updated.email != user.email, ":email was not migrated"

      assert {:ok, @email} == decrypt(updated.email, :default),
             ":email not encrypted with default cipher"
    end

    test "migrates every row" do
      emails = Repo.all(from(u in "users", select: u.email))

      assert length(emails) == 201

      assert Enum.all?(emails, &match?({:ok, _}, decrypt(&1, :default))),
             "Not all emails were migrated!"
    end

    test "leaves non-encrypted fields untouched", %{user: user, updated: updated} do
      assert updated.name == user.name
      assert updated.email_hash == user.email_hash
      assert updated.status == "active"
    end

    test "can decrypt full schema struct after fetch", %{user: user} do
      fetched = Repo.get(User, user.id)
      assert fetched.name == user.name
      assert fetched.email == @email
      assert fetched.email_hash == user.email_hash
      assert fetched.status == :active
    end

    test "can run again over rows that are already migrated", %{user: user} do
      assert :ok = Migrator.migrate(Repo, User)

      email = Repo.one(from(u in "users", where: u.id == ^user.id, select: u.email))
      assert {:ok, @email} == decrypt(email, :default)
    end
  end

  describe ".migrate/2" do
    test "returns :ok for an empty table" do
      assert :ok == Migrator.migrate(Repo, User)
      assert [] == Repo.all(User)
    end

    test "raises error if repo is not an Ecto.Repo" do
      for invalid <- [:string, Vault] do
        assert_raise ArgumentError, fn ->
          Migrator.migrate(invalid, User)
        end
      end
    end

    test "raises error if schema is not an Ecto.Schema" do
      for invalid <- [:map, Vault] do
        assert_raise ArgumentError, fn ->
          Migrator.migrate(Repo, invalid)
        end
      end
    end
  end

  describe ".migrate/2 when a row fails" do
    setup do
      users = for email <- ["a@email.com", "fail", "b@email.com"], do: Factory.create_user(email)
      [failing: Enum.at(users, 1), users: users]
    end

    test "migrates the other rows, then raises naming the failed row", context do
      %{failing: failing, users: users} = context

      log =
        capture_log(fn ->
          error =
            assert_raise Cloak.Ecto.MigrationError, fn ->
              Migrator.migrate(Repo, FailingUser)
            end

          assert error.schema == FailingUser
          assert [{id, {%RuntimeError{message: "cannot encrypt"}, _stacktrace}}] = error.failures
          assert id == failing.id
          assert Exception.message(error) =~ "1 row(s) of #{inspect(FailingUser)}"
          assert Exception.message(error) =~ "* #{failing.id}: cannot encrypt"
        end)

      assert log =~ "cannot encrypt"

      for user <- users, user.id != failing.id do
        email = Repo.one(from(u in "users", where: u.id == ^user.id, select: u.email))
        assert {:ok, _plaintext} = decrypt(email, :default), "user #{user.id} was not migrated"
      end

      email = Repo.one(from(u in "users", where: u.id == ^failing.id, select: u.email))
      assert {:ok, "fail"} = decrypt(email, :secondary), "the failed row changed"
    end
  end

  describe ".migrate/3 options" do
    test ":batch_size pages through the table in batches of that size" do
      users = for i <- 1..5, do: Factory.create_user("#{i}@email.com")

      assert :ok == Migrator.migrate(Repo, User, batch_size: 1, max_concurrency: 1)

      for user <- users do
        email = Repo.one(from(u in "users", where: u.id == ^user.id, select: u.email))
        assert {:ok, _plaintext} = decrypt(email, :default), "user #{user.id} was not migrated"
      end
    end

    test "raises ArgumentError for invalid options" do
      for opts <- [
            [batch_size: 0],
            [max_concurrency: -1],
            [timeout: 0],
            [timeout: "5000"],
            [unknown: 1]
          ] do
        assert_raise ArgumentError, fn -> Migrator.migrate(Repo, User, opts) end
      end

      assert :ok == Migrator.migrate(Repo, User, timeout: :infinity)
    end
  end

  # Without a database: the test sandbox shares one connection between all
  # processes, and killing a task that holds it, as a timeout does, would
  # break it for the rest of the test.
  describe ".run_each/3" do
    @opts [max_concurrency: 3, timeout: 100]

    test "returns no failures when every call succeeds" do
      assert [] == Migrator.run_each([1, 2, 3], &{:ok, &1}, @opts)
    end

    test "returns the inputs whose calls returned {:error, reason}" do
      fun = fn
        2 -> {:error, :invalid}
        input -> {:ok, input}
      end

      assert [{2, :invalid}] == Migrator.run_each([1, 2, 3], fun, @opts)
    end

    test "returns the inputs whose calls raised, and runs the others" do
      test = self()

      fun = fn
        2 ->
          raise "boom"

        input ->
          send(test, {:ran, input})
          {:ok, input}
      end

      capture_log(fn ->
        assert [{2, {%RuntimeError{message: "boom"}, _stacktrace}}] =
                 Migrator.run_each([1, 2, 3], fun, @opts)
      end)

      assert_received {:ran, 1}
      assert_received {:ran, 3}
    end

    test "returns the inputs whose calls took longer than :timeout" do
      fun = fn
        2 -> Process.sleep(1_000)
        input -> {:ok, input}
      end

      assert [{2, :timeout}] == Migrator.run_each([1, 2, 3], fun, @opts)
    end
  end

  @post_title "Test Title"
  @post_tags ["test", "encryption"]

  describe ".migrate/2 with binary ids" do
    setup do
      now = DateTime.truncate(DateTime.utc_now(), :second)
      encrypted_title = Vault.encrypt!(@post_title, :secondary)
      encrypted_tags = Enum.map(@post_tags, &Vault.encrypt!(&1, :secondary))

      # Spread the rows over 50 timestamps, so that a cursor which pages on
      # :inserted_at as well as :id sees both ties and changes in time.
      posts =
        for i <- 1..500 do
          inserted_at = DateTime.add(now, rem(i, 50))

          %{
            title: encrypted_title,
            tags: encrypted_tags,
            comments: [%{author: "Daniel", body: "Comment"}],
            inserted_at: inserted_at,
            updated_at: inserted_at
          }
        end

      Repo.insert_all("posts", posts)

      :ok
    end

    test "migrates all the rows to the new cipher" do
      io =
        capture_io(fn ->
          Migrator.migrate(Repo, Cloak.Ecto.TestPost)
        end)

      assert io =~ "__cloak_cursor_fields__", "Did not call __cloak_cursor_fields__ on schema!"

      titles =
        "posts"
        |> select([:title])
        |> Repo.all()
        |> Enum.map(&decrypt(&1.title, :default))
        |> Enum.uniq()

      assert titles == [{:ok, @post_title}], "Not all titles were migrated!"

      tags =
        "posts"
        |> select([:tags])
        |> Repo.all()
        |> Enum.map(fn %{tags: tags} ->
          tags
          |> Enum.map(&decrypt(&1, :default))
          |> Enum.map(&elem(&1, 1))
        end)
        |> Enum.uniq()
        |> List.flatten()

      assert tags == @post_tags, "Not all tags were migrated!"
    end

    test "migrates every row when the cursor sorts by time first" do
      Migrator.migrate(Repo, Cloak.Ecto.TestPostByTime)

      titles =
        "posts"
        |> select([:title])
        |> Repo.all()
        |> Enum.map(&decrypt(&1.title, :default))

      assert length(titles) == 500
      assert Enum.uniq(titles) == [{:ok, @post_title}], "Not all titles were migrated!"
    end
  end

  defp decrypt(ciphertext, label) do
    {cipher, opts} = Application.get_env(:cloak_ecto, Vault)[:ciphers][label]
    cipher.decrypt(ciphertext, opts)
  end
end
