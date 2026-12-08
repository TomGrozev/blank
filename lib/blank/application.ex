defmodule Blank.Application do
  @moduledoc false

  use Application

  alias Blank.Errors.InvalidConfigError
  alias Blank.Plugs.Auth

  # Boot-time configuration hints. Both are rendered by
  # `Blank.Errors.InvalidConfigError.message/1` under its app-env header, so they
  # carry only the hint text, not the offending value.
  @authorization_usage """
  The :roles key must be a list of atoms:

      config :blank, :authorization, roles: [:payment_manager, :content_editor]
  """

  @ueberauth_usage """
  Blank requires at least one Ueberauth provider to be configured when local auth is disabled.
  Please add providers to your Ueberauth config:

      config :ueberauth, Ueberauth,
        providers: [google: {Ueberauth.Strategy.Google, []}]

  Or enable local auth:

      config :blank, :auth, local_login: :enabled
  """

  @access_filter_usage """
  The :access_filter key must be a list of {claim, values} conditions:

      config :blank, access_filter: [{"groups", ["staff", "admins"]}]
  """

  @doc """
  Starts the blank application
  """
  @spec start(Application.start_type(), term()) ::
          {:ok, pid()} | {:error, {:already_started, pid()} | {:shutdown, term()} | term()}
  @impl true
  def start(_, _) do
    validate_ueberauth_config!()
    validate_authorization_config!()
    validate_access_filter!()

    children = [
      # {DynamicSupervisor, name: Blank.DynamicSupervisor, strategy: :one_for_one},
      {Phoenix.PubSub, name: Blank.PubSub},
      Blank.DownloadAgent,
      Blank.Presence
    ]

    Supervisor.start_link(children, strategy: :one_for_one)
  end

  defp validate_authorization_config! do
    roles = Blank.Config.configured_roles()

    unless is_list(roles) and Enum.all?(roles, &is_atom/1) do
      raise InvalidConfigError.from_app_env(
              caller: :authorization,
              module: Blank.Authorization,
              key: :roles,
              value: roles,
              usage: @authorization_usage
            )
    end

    # Compute and cache the allowed-set at boot
    Blank.Config.compute_and_cache_allowed_roles()
    :ok
  end

  defp validate_access_filter! do
    filter = Blank.Config.access_filter()

    case Blank.AccessFilter.validate(filter) do
      :ok ->
        :ok

      {:error, reason} ->
        raise InvalidConfigError.from_app_env(
                caller: :access_filter,
                module: Blank.AccessFilter,
                key: :access_filter,
                value: filter,
                usage: @access_filter_usage <> "\n" <> reason
              )
    end
  end

  defp validate_ueberauth_config! do
    # Only validate ueberauth config if local auth is disabled
    # (i.e., ueberauth is the only auth method)
    local_auth_enabled? = Auth.local_login_enabled?()

    if not local_auth_enabled? and Code.ensure_loaded?(Ueberauth) do
      config = Application.get_env(:ueberauth, Ueberauth, [])
      providers = Keyword.get(config, :providers, [])

      if providers == [] do
        raise InvalidConfigError.from_app_env(
                caller: Ueberauth,
                module: Blank.Ueberauth,
                key: :providers,
                value: providers,
                usage: @ueberauth_usage
              )
      end
    end
  end
end
