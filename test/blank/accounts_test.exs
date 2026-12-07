defmodule Blank.AccountsTest do
  use TestApp.DataCase

  alias Blank.Accounts
  alias Blank.Accounts.{User, UserStatusChange, UserToken}
  alias Blank.Audit.AuditLog

  import Blank.Fixtures

  @allowed_status_transitions [
    {:pending, :active, nil},
    {:pending, :rejected, "does not work here"},
    {:active, :deactivated, "left the company"},
    {:deactivated, :active, nil},
    {:deactivated, :pending, nil},
    {:rejected, :active, nil},
    {:rejected, :pending, nil}
  ]

  @valid_email "user@example.com"
  @valid_password "Str0ng!Passw0rd"

  # ── list_users/0 ──

  describe "list_users/0" do
    test "returns all users" do
      user1 = user_fixture(%{email: "one@example.com"})
      user2 = user_fixture(%{email: "two@example.com"})

      users = Accounts.list_users()
      ids = Enum.map(users, & &1.id)

      assert user1.id in ids
      assert user2.id in ids
    end

    test "returns empty list when no users exist" do
      assert Accounts.list_users() == []
    end
  end

  # ── get_user_by_email/1 ──

  describe "get_user_by_email/1" do
    test "returns the user with the given email" do
      user = user_fixture(%{email: @valid_email})
      result = Accounts.get_user_by_email(@valid_email)

      assert %User{} = result
      assert result.id == user.id
    end

    test "returns nil for unknown email" do
      assert is_nil(Accounts.get_user_by_email("unknown@example.com"))
    end
  end

  # ── get_user_by_email_and_password/2 ──

  describe "get_user_by_email_and_password/2" do
    test "returns the user with valid credentials" do
      user = user_fixture(%{email: @valid_email, password: @valid_password})
      result = Accounts.get_user_by_email_and_password(@valid_email, @valid_password)

      assert %User{} = result
      assert result.id == user.id
    end

    test "returns nil with invalid email" do
      assert is_nil(Accounts.get_user_by_email_and_password("noone@example.com", @valid_password))
    end

    test "returns nil with invalid password" do
      user_fixture(%{email: @valid_email, password: @valid_password})
      assert is_nil(Accounts.get_user_by_email_and_password(@valid_email, "WRONG_password123!"))
    end
  end

  # ── get_user!/1 ──

  describe "get_user!/1" do
    test "returns the user" do
      user = user_fixture()
      result = Accounts.get_user!(user.id)

      assert %User{} = result
      assert result.id == user.id
    end

    test "raises for non-existent id" do
      assert_raise Ecto.NoResultsError, fn ->
        Accounts.get_user!(0)
      end
    end
  end

  # ── register_user/2 ──

  describe "register_user/2" do
    test "creates a new user with valid attributes" do
      assert {:ok, %User{} = user} =
               Accounts.register_user(%{email: "new@example.com", password: @valid_password})

      assert user.email == "new@example.com"
    end

    test "returns error changeset with invalid attributes" do
      assert {:error, %Ecto.Changeset{} = changeset} =
               Accounts.register_user(%{email: "bad"})

      refute changeset.valid?
    end
  end

  # ── change_user_registration/2 ──

  describe "change_user_registration/2" do
    test "returns an Ecto.Changeset" do
      user = %User{}
      changeset = Accounts.change_user_registration(user)

      assert %Ecto.Changeset{} = changeset
    end
  end

  # ── delete_user/1 ──

  describe "delete_user/1" do
    test "removes the user from the database" do
      user = user_fixture()
      assert {:ok, %User{}} = Accounts.delete_user(user)

      assert is_nil(TestApp.Repo.get(User, user.id))
    end
  end

  # ── change_user_password/2 ──

  describe "change_user_password/2" do
    test "returns an Ecto.Changeset" do
      user = user_fixture()
      changeset = Accounts.change_user_password(user)

      assert %Ecto.Changeset{} = changeset
    end
  end

  # ── update_user_password/3 ──

  describe "update_user_password/3" do
    test "updates the password and deletes all tokens" do
      user = user_fixture(%{password: @valid_password})

      # Create a session token so we can verify it's deleted
      token = Accounts.generate_user_session_token(user)
      assert TestApp.Repo.one(from(t in UserToken, where: t.token == ^token))

      new_password = "N3w!Password123"

      assert {:ok, %User{}} =
               Accounts.update_user_password(user, @valid_password, %{password: new_password})

      # Token should be gone
      assert is_nil(TestApp.Repo.one(from(t in UserToken, where: t.token == ^token)))
    end

    test "returns error changeset when current password is wrong" do
      user = user_fixture()

      assert {:error, %Ecto.Changeset{}} =
               Accounts.update_user_password(user, "WRONG_password123!", %{
                 password: "N3w!Password123"
               })
    end
  end

  # ── generate_user_session_token/1 ──

  describe "generate_user_session_token/1" do
    test "creates a session token in the database" do
      user = user_fixture()
      token = Accounts.generate_user_session_token(user)

      assert is_binary(token)

      db_token = TestApp.Repo.one(from(t in UserToken, where: t.token == ^token))
      assert db_token
      assert db_token.user_id == user.id
      assert db_token.context == "session"
    end
  end

  # ── get_user_by_session_token/1 ──

  describe "get_user_by_session_token/1" do
    test "returns the user for a valid token" do
      user = user_fixture()
      token = Accounts.generate_user_session_token(user)

      result = Accounts.get_user_by_session_token(token)
      assert result.id == user.id
    end

    test "returns nil for an invalid token" do
      assert is_nil(Accounts.get_user_by_session_token("invalid_token"))
    end
  end

  # ── delete_user_session_token/1 ──

  describe "delete_user_session_token/1" do
    test "removes the specific token" do
      user = user_fixture()
      token = Accounts.generate_user_session_token(user)

      assert :ok = Accounts.delete_user_session_token(token)

      assert is_nil(TestApp.Repo.one(from(t in UserToken, where: t.token == ^token)))
    end
  end

  # ── change_status/4 ──

  describe "change_status/4" do
    test "returns ok with the new status and one history row for every allowed transition" do
      for {from, to, reason} <- @allowed_status_transitions do
        user = user_fixture(%{status: from})
        audit_before = audit_count()

        assert {:ok, %User{status: ^to}} =
                 Accounts.change_status(user, to, AuditLog.system(), reason)

        assert history_count(user) == 1
        assert audit_count() == audit_before + 1

        assert %UserStatusChange{
                 from_status: ^from,
                 to_status: ^to,
                 reason: ^reason,
                 user_id: user_id
               } = Accounts.latest_status_change(user)

        assert user_id == user.id
      end
    end

    test "returns invalid_transition for a transition ADR 0008 does not allow" do
      user = user_fixture(%{status: :active})
      audit_before = audit_count()

      assert {:error, :invalid_transition} =
               Accounts.change_status(user, :pending, AuditLog.system(), "not allowed")

      assert Accounts.get_user!(user.id).status == :active
      assert history_count(user) == 0
      assert audit_count() == audit_before
    end

    test "returns invalid_transition when the status does not change" do
      user = user_fixture(%{status: :active})
      audit_before = audit_count()

      assert {:error, :invalid_transition} =
               Accounts.change_status(user, :active, AuditLog.system(), nil)

      assert Accounts.get_user!(user.id).status == :active
      assert history_count(user) == 0
      assert audit_count() == audit_before
    end

    test "returns an error changeset and writes nothing when a rejection has no reason" do
      user = user_fixture(%{status: :pending})
      audit_before = audit_count()

      assert {:error, %Ecto.Changeset{} = changeset} =
               Accounts.change_status(user, :rejected, AuditLog.system(), nil)

      assert %{reason: ["can't be blank"]} = errors_on(changeset)
      assert Accounts.get_user!(user.id).status == :pending
      assert history_count(user) == 0
      assert audit_count() == audit_before
    end

    test "returns an error changeset and writes nothing when a deactivation has no reason" do
      user = user_fixture(%{status: :active})
      audit_before = audit_count()

      assert {:error, %Ecto.Changeset{} = changeset} =
               Accounts.change_status(user, :deactivated, AuditLog.system(), nil)

      assert %{reason: ["can't be blank"]} = errors_on(changeset)
      assert Accounts.get_user!(user.id).status == :active
      assert history_count(user) == 0
      assert audit_count() == audit_before
    end

    test "with a deactivation, returns the updated user, deletes every session token and broadcasts disconnect on each" do
      user = user_fixture(%{status: :active})

      tokens = [
        Accounts.generate_user_session_token(user),
        Accounts.generate_user_session_token(user)
      ]

      for token <- tokens do
        TestAppWeb.Endpoint.subscribe("users_sessions:" <> Base.url_encode64(token))
      end

      assert {:ok, %User{status: :deactivated}} =
               Accounts.change_status(user, :deactivated, AuditLog.system(), "left the company")

      for token <- tokens do
        topic = "users_sessions:" <> Base.url_encode64(token)
        assert_receive %Phoenix.Socket.Broadcast{topic: ^topic, event: "disconnect"}
      end

      assert TestApp.Repo.all(UserToken.by_user_and_contexts_query(user, :all)) == []
    end

    test "with a reactivated user, returns the active user and keeps their session tokens" do
      user = user_fixture(%{status: :deactivated})
      token = Accounts.generate_user_session_token(user)

      assert {:ok, %User{status: :active}} =
               Accounts.change_status(user, :active, AuditLog.system(), nil)

      assert TestApp.Repo.one(from(t in UserToken, where: t.token == ^token))
      assert history_count(user) == 1
    end

    test "with an audit context, records the acting admin" do
      actor = user_fixture()
      user = user_fixture(%{status: :pending})
      audit_context = %AuditLog{AuditLog.system() | user: actor}

      assert {:ok, %User{status: :active}} =
               Accounts.change_status(user, :active, audit_context, nil)

      assert %UserStatusChange{actor_id: actor_id} = Accounts.latest_status_change(user)
      assert actor_id == actor.id
    end
  end

  # ── latest_status_change/1 ──

  describe "latest_status_change/1" do
    test "returns nil when the user has no history" do
      user = user_fixture()

      assert Accounts.latest_status_change(user) == nil
    end

    test "returns the newest history row" do
      user = user_fixture(%{status: :active})

      first = status_change_fixture(user)

      second =
        status_change_fixture(user, %{
          from_status: :deactivated,
          to_status: :active,
          reason: nil
        })

      latest = Accounts.latest_status_change(user)

      assert latest.id == second.id
      refute latest.id == first.id
    end
  end

  defp history_count(user) do
    TestApp.Repo.aggregate(
      from(c in UserStatusChange, where: c.user_id == ^user.id),
      :count
    )
  end

  defp audit_count do
    TestApp.Repo.aggregate(AuditLog, :count)
  end
end
