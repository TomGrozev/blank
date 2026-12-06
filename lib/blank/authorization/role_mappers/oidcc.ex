defmodule Blank.Authorization.RoleMappers.OIDCC do
  @moduledoc """
  Built-in OIDCC group → role mapper.

  Reads OIDC group claims from the `claims` field of the
  `%UeberauthOidcc.RawInfo{}` struct that `ueberauth_oidcc` puts in
  `auth.extra.raw_info`, falling back to the struct's `userinfo` field. A
  plain map with a `"groups"` key also works.

  ## Consumer config

      config :blank, :authorization,
        role_mapper:
          {Blank.Authorization.RoleMappers.OIDCC,
           groups_to_roles: %{
             "admin" => :system_admin,
             "payments" => :payment_manager
           }}

  A user whose IdP carries `groups: ["admin"]` will receive `:system_admin` in
  their `User.roles` after the ueberauth callback.

  ## Semantics

    * Group names are matched as exact strings against the keys of the
      `groups_to_roles` map.
    * The returned list is de-duplicated — a user in multiple groups that map
      to the same role receives that role only once.
    * If no groups match (or no groups are present), an empty list is returned.
      The caller applies role-floor semantics (`[]` → `[:member]`).
  """

  use Blank.Authorization.RoleMapper

  @spec map_claims(Ueberauth.Auth.t(), keyword()) :: [atom()]
  @impl true
  def map_claims(%Ueberauth.Auth{} = auth, opts) do
    groups_to_roles = Keyword.get(opts, :groups_to_roles)

    if is_map(groups_to_roles) do
      do_map_claims(auth, groups_to_roles)
    else
      []
    end
  end

  defp do_map_claims(%Ueberauth.Auth{} = auth, groups_to_roles) do
    auth
    |> get_groups()
    |> Enum.flat_map(fn group ->
      case Map.get(groups_to_roles, group) do
        nil -> []
        role -> [role]
      end
    end)
    |> Enum.uniq()
  end

  defp get_groups(%Ueberauth.Auth{extra: %Ueberauth.Auth.Extra{raw_info: raw_info}})
       when is_map(raw_info) do
    raw_info
    |> groups_from_raw_info()
    |> groups_or_empty()
  end

  defp get_groups(_), do: []

  # ueberauth_oidcc keeps the ID token claims in `claims`. Some providers
  # return the groups claim only in the userinfo response.
  defp groups_from_raw_info(%{claims: claims} = raw_info) do
    case claims_groups(claims) do
      nil -> groups_from_userinfo(raw_info)
      groups -> groups
    end
  end

  defp groups_from_raw_info(raw_info), do: Map.get(raw_info, "groups")

  defp claims_groups(claims) when is_map(claims), do: Map.get(claims, "groups")
  defp claims_groups(_), do: nil

  defp groups_from_userinfo(%{userinfo: userinfo}) when is_map(userinfo),
    do: Map.get(userinfo, "groups")

  defp groups_from_userinfo(_), do: nil

  defp groups_or_empty(groups) when is_list(groups), do: groups
  defp groups_or_empty(_), do: []
end
