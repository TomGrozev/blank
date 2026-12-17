defmodule Blank.Claims do
  @moduledoc false

  @type claim :: atom() | String.t()

  @doc false
  @spec fetch(Ueberauth.Auth.t(), claim()) :: term()
  def fetch(%Ueberauth.Auth{} = auth, claim) do
    auth
    |> raw_info()
    |> fetch_claim(claim)
  end

  defp raw_info(%Ueberauth.Auth{extra: %{raw_info: raw_info}}), do: raw_info
  defp raw_info(_auth), do: nil

  # ueberauth_oidcc keeps the ID token claims in `claims`; some providers return
  # the claim only in the userinfo response.
  defp fetch_claim(%{claims: claims} = raw_info, claim) do
    case lookup(claims, claim) do
      nil -> lookup(Map.get(raw_info, :userinfo), claim)
      value -> value
    end
  end

  defp fetch_claim(raw_info, claim), do: lookup(raw_info, claim)

  defp lookup(map, claim) when is_map(map) and is_atom(claim) do
    case Map.fetch(map, Atom.to_string(claim)) do
      {:ok, value} -> value
      :error -> Map.get(map, claim)
    end
  end

  defp lookup(map, claim) when is_map(map) and is_binary(claim), do: Map.get(map, claim)
  defp lookup(_map, _claim), do: nil
end
