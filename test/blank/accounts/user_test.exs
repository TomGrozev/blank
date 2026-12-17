defmodule Blank.Accounts.UserTest do
  use TestApp.DataCase

  alias Blank.Accounts
  alias Blank.Accounts.User

  import Blank.Fixtures

  @valid_email "user@example.com"
  @valid_password "Str0ng!Passw0rd"

  # ── registration_changeset/2,3 ──

  describe "registration_changeset/2,3" do
    test "valid email + valid password produces a valid changeset" do
      changeset =
        User.registration_changeset(%User{}, %{email: @valid_email, password: @valid_password})

      assert changeset.valid?
    end

    test "missing email produces an error" do
      changeset = User.registration_changeset(%User{}, %{password: @valid_password})
      refute changeset.valid?
      assert errors_on(changeset)[:email]
    end

    test "email too long (>160 chars) produces an error" do
      long_email = String.duplicate("a", 161) <> "@example.com"

      changeset =
        User.registration_changeset(%User{}, %{email: long_email, password: @valid_password})

      refute changeset.valid?
      assert errors_on(changeset)[:email]
    end

    test "invalid email format (no @ sign) produces an error" do
      changeset =
        User.registration_changeset(%User{}, %{email: "notanemail", password: @valid_password})

      refute changeset.valid?
      assert errors_on(changeset)[:email]
    end

    test "password too short (<12 chars) produces an error" do
      changeset =
        User.registration_changeset(%User{}, %{email: @valid_email, password: "Short1!"})

      refute changeset.valid?
      assert errors_on(changeset)[:password]
    end

    test "password too long (>72 chars) produces an error" do
      long_password = String.duplicate("A", 73) <> "1a!"

      changeset =
        User.registration_changeset(%User{}, %{email: @valid_email, password: long_password})

      refute changeset.valid?
      assert errors_on(changeset)[:password]
    end

    test "password missing lowercase produces an error" do
      changeset =
        User.registration_changeset(%User{}, %{
          email: @valid_email,
          password: "NOLOWERCASE1234!"
        })

      refute changeset.valid?
      assert errors_on(changeset)[:password]
    end

    test "password missing uppercase produces an error" do
      changeset =
        User.registration_changeset(%User{}, %{
          email: @valid_email,
          password: "nouppercase1234!"
        })

      refute changeset.valid?
      assert errors_on(changeset)[:password]
    end

    test "password missing digit-or-punct produces an error" do
      changeset =
        User.registration_changeset(%User{}, %{email: @valid_email, password: "NoDigitsHereABC"})

      refute changeset.valid?
      assert errors_on(changeset)[:password]
    end

    test "duplicate email produces a unique constraint error" do
      _user = user_fixture(%{email: @valid_email})

      changeset =
        User.registration_changeset(%User{}, %{email: @valid_email, password: @valid_password})

      assert {:error, changeset} = TestApp.Repo.insert(changeset)
      assert %{email: _} = errors_on(changeset)
    end

    test "hashed_password is set when hash_password: true (default)" do
      changeset =
        User.registration_changeset(%User{}, %{email: @valid_email, password: @valid_password})

      assert Ecto.Changeset.get_change(changeset, :hashed_password)
    end

    test "hashed_password is not set when hash_password: false" do
      changeset =
        User.registration_changeset(%User{}, %{email: @valid_email, password: @valid_password},
          hash_password: false
        )

      refute Ecto.Changeset.get_change(changeset, :hashed_password)
    end
  end

  # ── password_changeset/2,3 ──

  describe "password_changeset/2,3" do
    test "matching password and password_confirmation is valid" do
      user = user_fixture()

      changeset =
        User.password_changeset(user, %{
          password: "N3w!Password123",
          password_confirmation: "N3w!Password123"
        })

      assert changeset.valid?
    end

    test "non-matching password and password_confirmation produces an error" do
      user = user_fixture()

      changeset =
        User.password_changeset(user, %{
          password: "N3w!Password123",
          password_confirmation: "D1ff3rent!Pass"
        })

      refute changeset.valid?
      assert errors_on(changeset)[:password_confirmation]
    end
  end

  # ── valid_password?/2 ──

  describe "valid_password?/2" do
    test "returns true with the correct password" do
      user = user_fixture(%{password: @valid_password})
      assert User.valid_password?(user, @valid_password)
    end

    test "returns false with the wrong password" do
      user = user_fixture(%{password: @valid_password})
      refute User.valid_password?(user, "WRONG_password123!")
    end
  end

  # ── validate_current_password/2 ──

  describe "validate_current_password/2" do
    test "returns changeset without error when password is correct" do
      user = user_fixture(%{password: @valid_password})
      changeset = Ecto.Changeset.change(user)
      result = User.validate_current_password(changeset, @valid_password)
      refute result.errors[:current_password]
    end

    test "adds error to changeset when password is wrong" do
      user = user_fixture(%{password: @valid_password})
      changeset = Ecto.Changeset.change(user)
      result = User.validate_current_password(changeset, "WRONG_password123!")
      assert {"is not valid", _} = result.errors[:current_password]
    end
  end

  # ── ueberauth_changeset/2 external_id ──

  describe "ueberauth_changeset/2 external_id" do
    test "returns an error when two users hold the same external_id" do
      assert {:ok, _first} =
               Accounts.create_ueberauth_user(%{
                 email: "external_one@example.com",
                 name: "External One",
                 provider: "oidcc",
                 external_uid: "uid_external_one",
                 external_id: "employee-42"
               })

      assert {:error, changeset} =
               Accounts.create_ueberauth_user(%{
                 email: "external_two@example.com",
                 name: "External Two",
                 provider: "oidcc",
                 external_uid: "uid_external_two",
                 external_id: "employee-42"
               })

      assert %{external_id: ["has already been taken"]} = errors_on(changeset)
    end

    test "returns nil for multiple users without an external_id" do
      assert {:ok, first} =
               Accounts.create_ueberauth_user(%{
                 email: "nil_one@example.com",
                 name: "Nil One",
                 provider: "oidcc",
                 external_uid: "uid_nil_one"
               })

      assert {:ok, second} =
               Accounts.create_ueberauth_user(%{
                 email: "nil_two@example.com",
                 name: "Nil Two",
                 provider: "oidcc",
                 external_uid: "uid_nil_two"
               })

      assert first.external_id == nil
      assert second.external_id == nil
    end
  end

  # ── roles field ──

  describe "roles field" do
    test "casts valid role strings through the type" do
      changeset =
        %User{}
        |> User.registration_changeset(%{email: @valid_email, password: @valid_password})
        |> Ecto.Changeset.cast(%{roles: ["system_admin", "member"]}, [:roles])

      assert changeset.valid?
      assert Ecto.Changeset.get_change(changeset, :roles) == [:system_admin, :member]
    end

    test "rejects invalid role strings through the type" do
      changeset =
        %User{}
        |> User.registration_changeset(%{email: @valid_email, password: @valid_password})
        |> Ecto.Changeset.cast(%{roles: ["nonexistent_role"]}, [:roles])

      refute changeset.valid?
      assert errors_on(changeset)[:roles]
    end
  end
end
