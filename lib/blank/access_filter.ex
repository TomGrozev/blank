defmodule Blank.AccessFilter do
  @moduledoc """
  Decides whether an identity provider sign-in passes the configured access filter.

  Configure the filter with `config :blank, :access_filter`. Every condition in
  the filter must match for a sign-in to be admitted. Values compare as strings
  with case ignored.

      config :blank,
        access_filter: [
          {"groups", ["staff", "admins"]},
          {"department", ["engineering"]}
        ]

  An empty filter admits everyone, and a user who holds `:system_admin` skips
  the filter. `validate/1` checks the configured shape, and Blank calls it at
  boot so a malformed filter fails fast instead of at the first sign-in.
  """

  @type claim :: atom() | String.t()
  @type filter :: [{claim(), [String.t()]}]

  @doc """
  Validates an access filter.

  A valid filter is a list of `{claim, values}` pairs, where the claim is an
  atom or a string and the values are a list of strings. An empty list is valid.
  Returns `:ok` or `{:error, reason}` with a short reason.
  """
  @spec validate(term()) :: :ok | {:error, String.t()}
  def validate(filter) when is_list(filter) do
    Enum.reduce_while(filter, :ok, fn entry, :ok ->
      case validate_entry(entry) do
        :ok -> {:cont, :ok}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
  end

  def validate(other) do
    {:error, "expected a list of {claim, values} entries, got: #{inspect(other)}"}
  end

  @doc """
  Returns true when the sign-in passes the configured access filter.

  An empty filter admits everyone, and a user holding `:system_admin` skips the
  filter. Otherwise every condition must match a claim in the live claims that
  the identity provider returned with the sign-in.
  """
  @spec allows?(Ueberauth.Auth.t(), [atom()]) :: boolean()
  def allows?(%Ueberauth.Auth{} = auth, roles) do
    filter = Blank.Config.access_filter()

    cond do
      filter == [] -> true
      :system_admin in roles -> true
      true -> Enum.all?(filter, fn {claim, values} -> matches?(auth, claim, values) end)
    end
  end

  defp validate_entry({claim, values}) when is_atom(claim) or is_binary(claim) do
    validate_values(values)
  end

  defp validate_entry({_claim, _values} = entry) do
    {:error, "expected the claim in #{inspect(entry)} to be an atom or a string"}
  end

  defp validate_entry(entry) do
    {:error, "expected each filter entry to be a {claim, values} tuple, got: #{inspect(entry)}"}
  end

  defp validate_values(values) when is_list(values) do
    case Enum.find(values, &(not is_binary(&1))) do
      nil -> :ok
      value -> {:error, "expected every value in the list to be a string, got: #{inspect(value)}"}
    end
  end

  defp validate_values(values) do
    {:error, "expected the values to be a list of strings, got: #{inspect(values)}"}
  end

  defp matches?(auth, claim, values) do
    auth
    |> raw_info()
    |> fetch_claim(claim)
    |> matches_any?(values)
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

  defp matches_any?(claim_value, values) when is_binary(claim_value) do
    downcased = String.downcase(claim_value)
    Enum.any?(values, &(is_binary(&1) and String.downcase(&1) == downcased))
  end

  defp matches_any?(claim_values, values) when is_list(claim_values) do
    Enum.any?(claim_values, &matches_any?(&1, values))
  end

  defp matches_any?(_claim_value, _values), do: false
end
