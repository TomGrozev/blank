defmodule Blank.Accounts.User do
  @moduledoc """
  The unified User Ecto schema for the Blank panel.

  Every identity that logs into the panel is a row in `blank_users`. The schema
  is fixed, not configurable. Fields: `:email`, `:name`, `:password` (virtual),
  `:hashed_password`, `:current_password` (virtual), `:provider`,
  `:external_uid`, `:external_id`, `:roles`, plus `:inserted_at` and
  `:updated_at` timestamps.
  Uses `Blank.EctoSchema` for `@binary_type` and related configuration.
  """

  use Blank.EctoSchema
  import Ecto.Changeset

  @derive {
    Blank.Schema,
    fields: [
      email: [searchable: true],
      status: [
        filter: [
          type: "select",
          op: :==,
          prompt: "All statuses",
          options: [
            {"Pending", "pending"},
            {"Active", "active"},
            {"Rejected", "rejected"},
            {"Deactivated", "deactivated"}
          ]
        ]
      ],
      hashed_password: [viewable: false],
      current_password: [module: Blank.Fields.Password, viewable: false],
      password: [module: Blank.Fields.Password]
    ],
    identity_field: :email,
    create_changeset: &__MODULE__.registration_changeset/2,
    update_changeset: &__MODULE__.password_changeset/2
  }

  @type t :: %{
          email: String.t(),
          name: String.t() | nil,
          password: String.t(),
          hashed_password: String.t(),
          current_password: String.t(),
          provider: String.t() | nil,
          external_uid: String.t() | nil,
          external_id: String.t() | nil,
          roles: [atom()],
          status: Blank.Types.UserStatus.t(),
          inserted_at: DateTime.t(),
          updated_at: DateTime.t()
        }

  schema "blank_users" do
    field(:email, :string)
    field(:name, :string)
    field(:password, :string, virtual: true, redact: true)
    field(:hashed_password, :string, redact: true)
    field(:current_password, :string, virtual: true, redact: true)
    field(:provider, :string)
    field(:external_uid, :string)
    field(:external_id, :string)
    field(:roles, {:array, Blank.Types.Role}, default: [])

    field(:status, Blank.Types.UserStatus, default: :active)

    timestamps(type: :utc_datetime)
  end

  @doc """
  A user changeset for registration.

  It is important to validate the length of both email and password.
  Otherwise databases may truncate the email without warnings, which
  could lead to unpredictable or insecure behaviour. Long passwords may
  also be very expensive to hash for certain algorithms.

  ## Options

    * `:hash_password` - Hashes the password so it can be stored securely
      in the database and ensures the password field is cleared to prevent
      leaks in the logs. If password hashing is not needed and clearing the
      password field is not desired (like when using this changeset for
      validations on a LiveView form), this option can be set to `false`.
      Defaults to `true`.

    * `:validate_email` - Validates the uniqueness of the email, in case
      you don't want to validate the uniqueness of the email (like when
      using this changeset for validations on a LiveView form before
      submitting the form), this option can be set to `false`.
      Defaults to `true`.

    * `:repo` - The repo to use for validation
  """
  @spec registration_changeset(t(), map(), Keyword.t()) :: Ecto.Changeset.t()
  def registration_changeset(user, attrs, opts \\ []) do
    user
    |> cast(attrs, [:email, :password])
    |> validate_email(opts)
    |> validate_password(opts)
  end

  defp validate_email(changeset, opts) do
    changeset
    |> validate_required([:email])
    |> validate_format(:email, ~r/^[^\s]+@[^\s]+$/, message: "must have the @ sign and no spaces")
    |> validate_length(:email, max: 160)
    |> maybe_validate_unique_email(opts)
  end

  defp validate_password(changeset, opts) do
    changeset
    |> validate_required([:password])
    |> validate_length(:password, min: 12, max: 72)
    |> validate_format(:password, ~r/[a-z]/, message: "at least one lower case character")
    |> validate_format(:password, ~r/[A-Z]/, message: "at least one upper case character")
    |> validate_format(:password, ~r/[!?@#$%^&*_0-9]/,
      message: "at least one digit or punctuation character"
    )
    |> maybe_hash_password(opts)
  end

  defp maybe_hash_password(changeset, opts) do
    hash_password? = Keyword.get(opts, :hash_password, true)
    password = get_change(changeset, :password)

    if hash_password? && password && changeset.valid? do
      changeset
      # If using Bcrypt, then further validate it is at most 72 bytes long
      |> validate_length(:password, max: 72, count: :bytes)
      # Hashing could be done with `Ecto.Changeset.prepare_changes/2`, but that
      # would keep the database transaction open longer and hurt performance.
      |> put_change(:hashed_password, Bcrypt.hash_pwd_salt(password))
      |> delete_change(:password)
    else
      changeset
    end
  end

  defp maybe_validate_unique_email(changeset, opts) do
    if Keyword.get(opts, :validate_email, true) do
      repo = Keyword.get_lazy(opts, :repo, &Blank.Config.repo/0)

      changeset
      |> unsafe_validate_unique(:email, repo)
      |> unique_constraint(:email)
    else
      changeset
    end
  end

  @doc """
  Changeset for ueberauth-based user creation/updates.
  Does not require a password.
  """
  @spec ueberauth_changeset(t(), map()) :: Ecto.Changeset.t()
  def ueberauth_changeset(user, attrs) do
    user
    |> cast(attrs, [:email, :name, :provider, :external_uid, :roles, :external_id, :status])
    |> put_external_id(attrs)
    |> validate_required([:email, :provider, :external_uid])
    |> validate_format(:email, ~r/^[^\s]+@[^\s]+$/, message: "must have the @ sign and no spaces")
    |> validate_length(:email, max: 160)
    |> unique_constraint([:provider, :external_uid])
    |> unique_constraint(:external_id)
  end

  # `cast/4` treats a nil parameter as missing, but a sign-in without a claim
  # must overwrite a stored value, so an explicit nil is written through.
  defp put_external_id(changeset, attrs) do
    case Map.fetch(attrs, :external_id) do
      {:ok, external_id} -> put_change(changeset, :external_id, external_id)
      :error -> changeset
    end
  end

  @doc """
  Changeset for an admin to set or clear a user's external ID.

  The value is trimmed, and a blank value becomes `nil`.
  """
  @spec external_id_changeset(t(), map()) :: Ecto.Changeset.t()
  def external_id_changeset(user, attrs) do
    user
    # `cast/4` treats nil as missing; an admin clearing the value needs it written.
    |> cast(attrs, [:external_id], empty_values: [])
    |> update_change(:external_id, &normalize_external_id/1)
    |> validate_length(:external_id, max: 255)
    |> unique_constraint(:external_id)
  end

  defp normalize_external_id(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp normalize_external_id(value), do: value

  @doc """
  A user changeset for changing the password.

  ## Options

    * `:hash_password` - Hashes the password so it can be stored securely
      in the database and ensures the password field is cleared to prevent
      leaks in the logs. If password hashing is not needed and clearing the
      password field is not desired (like when using this changeset for
      validations on a LiveView form), this option can be set to `false`.
      Defaults to `true`.
  """
  @spec password_changeset(t(), map(), Keyword.t()) :: Ecto.Changeset.t()
  def password_changeset(user, attrs, opts \\ []) do
    user
    |> cast(attrs, [:password])
    |> validate_confirmation(:password, message: "does not match password")
    |> validate_password(opts)
  end

  @doc """
  Verifies the password.

  If there is no user or the user doesn't have a password, we call
  `Bcrypt.no_user_verify/0` to avoid timing attacks.
  """
  @spec valid_password?(t(), String.t()) :: boolean()
  def valid_password?(%Blank.Accounts.User{hashed_password: hashed_password}, password)
      when is_binary(hashed_password) and byte_size(password) > 0 do
    Bcrypt.verify_pass(password, hashed_password)
  end

  def valid_password?(_, _) do
    Bcrypt.no_user_verify()
    false
  end

  @doc """
  Validates the current password otherwise adds an error to the changeset.
  """
  @spec validate_current_password(Ecto.Changeset.t(), String.t()) :: Ecto.Changeset.t()
  def validate_current_password(changeset, password) do
    changeset = cast(changeset, %{current_password: password}, [:current_password])

    if valid_password?(changeset.data, password) do
      changeset
    else
      add_error(changeset, :current_password, "is not valid")
    end
  end
end
