defmodule Blank.Ueberauth do
  @moduledoc """
  Ueberauth utilities for Blank.
  """

  @doc """
  Returns a human-readable display name for a ueberauth provider.

  Checks config first: `config :blank, :auth, providers: %{google: %{name: "Google"}}`
  Falls back to Phoenix.Naming.humanize/1.

  ## Configuration

      # config :blank, :auth, providers: %{github: %{name: "GitHub"}}
      provider_display_name("github") #=> "GitHub"

  ## Examples

      iex> provider_display_name(:google)
      "Google"
  """
  @spec provider_display_name(atom() | String.t()) :: String.t()
  def provider_display_name(provider) when is_atom(provider) do
    provider |> Atom.to_string() |> provider_display_name()
  end

  def provider_display_name(provider) when is_binary(provider) do
    # Use to_existing_atom to avoid atom exhaustion from untrusted input
    provider_atom =
      try do
        String.to_existing_atom(provider)
      rescue
        ArgumentError -> nil
      end

    config_name =
      with atom when not is_nil(atom) <- provider_atom,
           config when is_list(config) <- Application.get_env(:blank, :auth, []),
           providers when is_map(providers) <- Keyword.get(config, :providers, %{}),
           provider_config when is_map(provider_config) <- Map.get(providers, atom) do
        Map.get(provider_config, :name)
      else
        _ -> nil
      end

    config_name || Phoenix.Naming.humanize(provider)
  end

  def provider_display_name(_), do: "Unknown"

  @doc """
  Returns the configured external ID claim value for a ueberauth auth, or `nil`.

  Reads the claim named by `config :blank, :identity, external_id_claim: %{provider => claim}`
  from the raw info. It looks in a `claims` map first, then a `userinfo` map,
  then the raw info map itself, using string keys. This covers
  `%UeberauthOidcc.RawInfo{}` and plain provider maps. An integer value is
  returned as a string; any other non-binary value is `nil`.

  Returns `nil` when no claim is configured for the provider or the auth has no
  raw info.

  ## Configuration

      # config :blank, :identity, external_id_claim: %{google: "external_id"}
      external_id(auth) #=> "EXT-100"
  """
  @spec external_id(Ueberauth.Auth.t()) :: String.t() | nil
  def external_id(%Ueberauth.Auth{provider: provider, extra: %{raw_info: raw_info}}) do
    with claim when is_binary(claim) <- Blank.Config.external_id_claim(provider),
         value when not is_nil(value) <- claim_value(raw_info, claim) do
      external_id_value(value)
    end
  end

  def external_id(_), do: nil

  defp claim_value(raw_info, claim) when is_map(raw_info) do
    [map_get(raw_info, :claims), map_get(raw_info, :userinfo), raw_info]
    |> Enum.find_value(fn source ->
      if is_map(source), do: Map.get(source, claim)
    end)
  end

  defp claim_value(_raw_info, _claim), do: nil

  # Raw info from `%UeberauthOidcc.RawInfo{}` has atom keys. A plain provider
  # map has string keys, so both shapes are read.
  defp map_get(map, key) do
    Map.get(map, key) || Map.get(map, Atom.to_string(key))
  end

  defp external_id_value(value) when is_binary(value), do: value
  defp external_id_value(value) when is_integer(value), do: Integer.to_string(value)
  defp external_id_value(_value), do: nil
end
