defmodule Blank.Accounts do
  @moduledoc false

  import Ecto.Query, warn: false

  alias Blank.Accounts.{User, UserStatusChange, UserToken}
  alias Blank.Audit
  alias Blank.Types.UserStatus

  @doc """
  Get all users
  """
  @spec list_users() :: [User.t()]
  def list_users do
    Blank.Config.repo().all(User)
  end

  @doc """
  Gets a user by email.
  """
  @spec get_user_by_email(String.t()) :: User.t() | nil
  def get_user_by_email(email) when is_binary(email) do
    Blank.Config.repo().get_by(User, email: email)
  end

  @doc """
  Gets a user by email and password.
  """
  @spec get_user_by_email_and_password(String.t(), String.t()) ::
          User.t()
          | nil
  def get_user_by_email_and_password(email, password)
      when is_binary(email) and is_binary(password) do
    user = Blank.Config.repo().get_by(User, email: email)
    if User.valid_password?(user, password), do: user
  end

  @doc """
  Gets a single user.

  Raises `Ecto.NoResultsError` if the User does not exist.
  """
  @spec get_user!(integer()) :: User.t()
  def get_user!(id), do: Blank.Config.repo().get!(User, id)

  @doc """
  Gets a single user, or `nil` when it does not exist.
  """
  @spec get_user(term()) :: User.t() | nil
  def get_user(id), do: Blank.Config.repo().get(User, id)

  ## User Registration

  @doc """
  Registers a user.

  For available options refer to
  `Blank.Accounts.User.registration_changeset/3`
  """
  @spec register_user(map(), Keyword.t()) :: {:ok, User.t()} | {:error, Ecto.Changeset.t()}
  def register_user(attrs, opts \\ []) do
    %User{}
    |> User.registration_changeset(attrs, opts)
    |> Blank.Config.repo().insert()
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking user changes.
  """
  @spec change_user_registration(User.t(), map()) :: Ecto.Changeset.t()
  def change_user_registration(%User{} = user, attrs \\ %{}) do
    User.registration_changeset(user, attrs, hash_password: false, validate_email: false)
  end

  @doc """
  Gets a user by provider and external UID.
  """
  @spec get_user_by_provider_and_uid(atom(), String.t()) :: User.t() | nil
  def get_user_by_provider_and_uid(provider, external_uid)
      when is_atom(provider) and is_binary(external_uid) do
    Blank.Config.repo().get_by(User,
      provider: Atom.to_string(provider),
      external_uid: external_uid
    )
  end

  @doc """
  Creates a user from ueberauth data.
  """
  @spec create_ueberauth_user(map()) :: {:ok, User.t()} | {:error, Ecto.Changeset.t()}
  def create_ueberauth_user(attrs) do
    %User{}
    |> User.ueberauth_changeset(attrs)
    |> Blank.Config.repo().insert()
  end

  @doc """
  Refreshes email and name for an existing ueberauth user.
  """
  @spec refresh_ueberauth_user(User.t(), map()) :: {:ok, User.t()} | {:error, Ecto.Changeset.t()}
  def refresh_ueberauth_user(%User{} = user, attrs) do
    user
    |> User.ueberauth_changeset(attrs)
    |> Blank.Config.repo().update()
  end

  @doc """
  Deletes a user.
  """
  @spec delete_user(User.t()) :: {:ok, User.t()} | {:error, Ecto.Changeset.t()}
  def delete_user(%User{} = user) do
    Blank.Config.repo().delete(user)
  end

  ## Settings

  @doc """
  Returns an `%Ecto.Changeset{}` for changing the user password.
  """
  @spec change_user_password(User.t(), map()) :: Ecto.Changeset.t()
  def change_user_password(user, attrs \\ %{}) do
    User.password_changeset(user, attrs, hash_password: false)
  end

  @doc """
  Updates the user password.
  """
  @spec update_user_password(User.t(), String.t(), map()) ::
          {:ok, User.t()}
          | {:error, Ecto.Changeset.t()}
  def update_user_password(user, password, attrs) do
    changeset =
      user
      |> User.password_changeset(attrs)
      |> User.validate_current_password(password)

    Ecto.Multi.new()
    |> Ecto.Multi.update(:user, changeset)
    |> Ecto.Multi.delete_all(:tokens, UserToken.by_user_and_contexts_query(user, :all))
    |> Blank.Config.repo().transaction()
    |> case do
      {:ok, %{user: user}} -> {:ok, user}
      {:error, :user, changeset, _} -> {:error, changeset}
    end
  end

  ## Session

  @doc """
  Generates a session token.
  """
  @spec generate_user_session_token(User.t()) :: String.t()
  def generate_user_session_token(user) do
    {token, user_token} = UserToken.build_session_token(user)
    Blank.Config.repo().insert!(user_token)
    token
  end

  @doc """
  Gets the user with the given signed token.
  """
  @spec get_user_by_session_token(String.t()) :: User.t()
  def get_user_by_session_token(token) do
    {:ok, query} = UserToken.verify_session_token_query(token)
    Blank.Config.repo().one(query)
  end

  @doc """
  Deletes the signed token with the given context.
  """
  @spec delete_user_session_token(String.t()) :: :ok
  def delete_user_session_token(token) do
    Blank.Config.repo().delete_all(UserToken.by_token_and_context_query(token, "session"))
    :ok
  end

  @doc """
  Updates a user's roles and emits an audit log entry.

  Wraps the role update and audit emission in an `Ecto.Multi`, calling
  `Blank.Audit.multi/4` to record the change.

  `opts` must include:
    * `:source` - a string identifying the origin of the change (e.g. `"admin_ui"`)
    * `:audit_context` - a `Blank.Audit.AuditLog` struct

  ## Examples

      update_roles(user, [:admin, :editor], source: "admin_ui", audit_context: audit_log)
      #=> {:ok, %User{roles: [:admin, :editor]}}

  """
  @spec update_roles(User.t(), [atom()], Keyword.t()) ::
          {:ok, User.t()} | {:error, Ecto.Changeset.t()}
  def update_roles(%User{} = user, roles, opts) do
    before_roles = user.roles
    source = Keyword.fetch!(opts, :source)
    audit_context = Keyword.fetch!(opts, :audit_context)

    changeset = Ecto.Changeset.cast(user, %{roles: roles}, [:roles])

    Ecto.Multi.new()
    |> Ecto.Multi.update(:user, changeset)
    |> Audit.multi(audit_context, "accounts.roles_updated", fn audit_log, %{user: updated_user} ->
      %{
        audit_log
        | params: %{
            user_id: updated_user.id,
            roles: updated_user.roles,
            before_roles: before_roles,
            source: source
          }
      }
    end)
    |> Blank.Config.repo().transaction()
    |> case do
      {:ok, %{user: user}} -> {:ok, user}
      {:error, :user, changeset, _} -> {:error, changeset}
    end
  end

  @doc """
  Sets or clears a user's external_id and emits an audit log entry.

  A `nil` or blank/whitespace-only string clears the value to `nil`. The
  changeset enforces uniqueness of non-nil values.

  `opts` must include:
    * `:source` - a string identifying the origin of the change (e.g. `"admin_ui"`)
    * `:audit_context` - a `Blank.Audit.AuditLog` struct

  ## Examples

      update_external_id(user, "employee-42", source: "admin_ui", audit_context: audit_log)
      #=> {:ok, %User{external_id: "employee-42"}}

  """
  @spec update_external_id(User.t(), String.t() | nil, Keyword.t()) ::
          {:ok, User.t()} | {:error, Ecto.Changeset.t()}
  def update_external_id(%User{} = user, external_id, opts) do
    before_external_id = user.external_id
    source = Keyword.fetch!(opts, :source)
    audit_context = Keyword.fetch!(opts, :audit_context)

    changeset =
      user
      |> Ecto.Changeset.cast(%{external_id: normalize_external_id(external_id)}, [:external_id])
      |> Ecto.Changeset.unique_constraint(:external_id)

    Ecto.Multi.new()
    |> Ecto.Multi.update(:user, changeset)
    |> Audit.multi(
      audit_context,
      "accounts.external_id_updated",
      fn audit_log, %{user: updated_user} ->
        %{
          audit_log
          | params: %{
              user_id: updated_user.id,
              external_id: updated_user.external_id,
              before_external_id: before_external_id,
              source: source
            }
        }
      end
    )
    |> Blank.Config.repo().transaction()
    |> case do
      {:ok, %{user: user}} -> {:ok, user}
      {:error, :user, changeset, _} -> {:error, changeset}
    end
  end

  defp normalize_external_id(value) when is_binary(value) do
    if String.trim(value) == "", do: nil, else: value
  end

  defp normalize_external_id(_value), do: nil

  ## Status

  @doc """
  Changes a user's status and records the change.

  This is the only write path for a user's status. It allows these changes and
  rejects all others:

    * `:pending` to `:active` (approve) or `:rejected` (reject);
    * `:active` to `:deactivated` (deactivate);
    * `:deactivated` or `:rejected` to `:active` (reactivate) or `:pending` (reopen).

  The user row, the history row and the audit event are written in one
  transaction. When the user leaves `:active`, every session of the user is
  ended afterwards: Blank broadcasts `"disconnect"` on each of their live socket
  ids and deletes all their session tokens.
  """
  @spec change_status(User.t(), UserStatus.t(), Blank.Audit.AuditLog.t(), String.t() | nil) ::
          {:ok, User.t()} | {:error, Ecto.Changeset.t() | :invalid_transition}
  def change_status(%User{} = user, new_status, audit_context, reason) do
    case allowed_transition?(user.status, new_status) do
      true -> write_status_change(user, new_status, audit_context, reason)
      false -> {:error, :invalid_transition}
    end
  end

  defp allowed_transition?(:pending, status) when status in [:active, :rejected], do: true
  defp allowed_transition?(:active, :deactivated), do: true
  defp allowed_transition?(:deactivated, status) when status in [:active, :pending], do: true
  defp allowed_transition?(:rejected, status) when status in [:active, :pending], do: true
  defp allowed_transition?(_current, _new), do: false

  defp write_status_change(user, new_status, audit_context, reason) do
    from_status = user.status

    user_changeset = Ecto.Changeset.cast(user, %{status: new_status}, [:status])

    status_change_changeset =
      UserStatusChange.changeset(%UserStatusChange{}, %{
        user_id: user.id,
        from_status: from_status,
        to_status: new_status,
        reason: reason,
        actor_id: actor_id(audit_context)
      })

    Ecto.Multi.new()
    |> Ecto.Multi.update(:user, user_changeset)
    |> Ecto.Multi.insert(:status_change, status_change_changeset)
    |> Audit.multi(audit_context, "accounts.status_changed", %{
      user_id: user.id,
      from_status: from_status,
      to_status: new_status,
      reason: reason
    })
    |> Blank.Config.repo().transaction()
    |> normalize_status_result(user)
  end

  defp normalize_status_result({:ok, %{user: updated_user}}, user) do
    maybe_end_sessions(user, updated_user.status)
    {:ok, updated_user}
  end

  defp normalize_status_result({:error, :user, changeset, _changes}, _user),
    do: {:error, changeset}

  defp normalize_status_result({:error, :status_change, changeset, _changes}, _user),
    do: {:error, changeset}

  defp maybe_end_sessions(%User{status: :active} = user, new_status) do
    if UserStatus.refused?(new_status), do: end_sessions(user), else: :ok
  end

  defp maybe_end_sessions(_user, _new_status), do: :ok

  defp end_sessions(user) do
    endpoint = Application.fetch_env!(:blank, :endpoint)
    query = UserToken.by_user_and_contexts_query(user, :all)
    tokens = Blank.Config.repo().all(query)

    Enum.each(tokens, fn token ->
      endpoint.broadcast("users_sessions:" <> Base.url_encode64(token.token), "disconnect", %{})
    end)

    Blank.Config.repo().delete_all(query)
    :ok
  end

  defp actor_id(%{user: %{id: id}}), do: id
  defp actor_id(_audit_context), do: nil

  @doc """
  Returns the newest status change for the user, or `nil` when none exists.
  """
  @spec latest_status_change(User.t()) :: UserStatusChange.t() | nil
  def latest_status_change(%User{} = user) do
    Blank.Config.repo().one(
      from(change in UserStatusChange,
        where: change.user_id == ^user.id,
        order_by: [desc: :inserted_at, desc: :id],
        limit: 1
      )
    )
  end
end
