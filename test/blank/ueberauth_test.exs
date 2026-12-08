defmodule Blank.UeberauthTest do
  # Not async: mutates the global :blank application config
  use ExUnit.Case, async: false

  doctest Blank.Ueberauth, import: true

  alias Blank.Ueberauth

  describe "provider_display_name/1 with atom" do
    test "converts atom to string and humanizes" do
      # No config for :github, so falls back to Phoenix.Naming.humanize("github")
      assert Ueberauth.provider_display_name(:github) == "Github"
    end

    test "converts atom to string and returns config name when configured" do
      original_auth = Application.get_env(:blank, :auth, [])

      try do
        Application.put_env(:blank, :auth, providers: %{google: %{name: "Google Cloud"}})

        assert Ueberauth.provider_display_name(:google) == "Google Cloud"
      after
        Application.put_env(:blank, :auth, original_auth)
      end
    end
  end

  describe "provider_display_name/1 with string" do
    test "returns config name when configured" do
      original_auth = Application.get_env(:blank, :auth, [])

      try do
        Application.put_env(:blank, :auth, providers: %{github: %{name: "GitHub Enterprise"}})

        assert Ueberauth.provider_display_name("github") == "GitHub Enterprise"
      after
        Application.put_env(:blank, :auth, original_auth)
      end
    end

    test "falls back to Phoenix.Naming.humanize when no config" do
      assert Ueberauth.provider_display_name("github") == "Github"
    end

    test "falls back to Phoenix.Naming.humanize when providers not configured" do
      original_auth = Application.get_env(:blank, :auth, [])

      try do
        Application.put_env(:blank, :auth, [])

        assert Ueberauth.provider_display_name("google") == "Google"
      after
        Application.put_env(:blank, :auth, original_auth)
      end
    end
  end

  describe "provider_display_name/1 with unknown type" do
    test "returns Nil for nil (nil is an atom, goes through atom clause)" do
      # nil is an atom, so it matches the is_atom clause:
      # Atom.to_string(nil) => "nil", then humanize("nil") => "Nil"
      assert Ueberauth.provider_display_name(nil) == "Nil"
    end

    test "returns Unknown for integer" do
      assert Ueberauth.provider_display_name(42) == "Unknown"
    end

    test "returns Unknown for list" do
      assert Ueberauth.provider_display_name([:google]) == "Unknown"
    end
  end

  describe "provider_display_name/1 atom-to-string delegation" do
    test "atom delegates to string version" do
      # :github -> "github" -> humanize -> "Github"
      result_atom = Ueberauth.provider_display_name(:github)
      result_string = Ueberauth.provider_display_name("github")
      assert result_atom == result_string
    end
  end

  describe "provider_display_name/1 security" do
    test "with an unknown provider string, does not create an atom" do
      # Build a string that is not an existing atom. The atom table is global,
      # so the test checks this one string only: if the call interned it, the
      # string would be an atom afterwards.
      unique = "totally_unknown_provider_#{System.unique_integer([:positive])}"

      assert_raise ArgumentError, fn -> String.to_existing_atom(unique) end

      result = Ueberauth.provider_display_name(unique)

      # Should still return a humanized string (not crash)
      assert is_binary(result)
      assert result != ""

      assert_raise ArgumentError, fn -> String.to_existing_atom(unique) end
    end

    test "returns humanized name for unknown provider string" do
      unique = "custom_provider_xyz"
      result = Ueberauth.provider_display_name(unique)
      # Should fall back to Phoenix.Naming.humanize
      assert result == Phoenix.Naming.humanize(unique)
    end
  end

  describe "external_id/1" do
    test "with a plain string-keyed raw info map, returns the claim value" do
      with_external_id_claim(%{google: "external_id"}, fn ->
        auth = auth(%{"external_id" => "EXT-1"})

        assert Ueberauth.external_id(auth) == "EXT-1"
      end)
    end

    test "with a claims map, returns the claim value" do
      with_external_id_claim(%{google: "external_id"}, fn ->
        auth = auth(%{"claims" => %{"external_id" => "EXT-2"}})

        assert Ueberauth.external_id(auth) == "EXT-2"
      end)
    end

    test "with a userinfo map, returns the claim value" do
      with_external_id_claim(%{google: "external_id"}, fn ->
        auth = auth(%{"userinfo" => %{"external_id" => "EXT-3"}})

        assert Ueberauth.external_id(auth) == "EXT-3"
      end)
    end

    test "with all three sources present, returns the claims value" do
      with_external_id_claim(%{google: "external_id"}, fn ->
        auth =
          auth(%{
            "external_id" => "from_raw",
            "claims" => %{"external_id" => "from_claims"},
            "userinfo" => %{"external_id" => "from_userinfo"}
          })

        assert Ueberauth.external_id(auth) == "from_claims"
      end)
    end

    test "with an integer claim value, returns it as a string" do
      with_external_id_claim(%{google: "external_id"}, fn ->
        auth = auth(%{"external_id" => 12_345})

        assert Ueberauth.external_id(auth) == "12345"
      end)
    end

    test "with a claims map without the claim, returns the userinfo value" do
      with_external_id_claim(%{google: "external_id"}, fn ->
        auth =
          auth(%{
            "claims" => %{"sub" => "subject"},
            "userinfo" => %{"external_id" => "EXT-4"}
          })

        assert Ueberauth.external_id(auth) == "EXT-4"
      end)
    end

    test "returns nil when the claim is missing" do
      with_external_id_claim(%{google: "external_id"}, fn ->
        auth = auth(%{"sub" => "subject"})

        assert Ueberauth.external_id(auth) == nil
      end)
    end

    test "returns nil when no claim is configured for the provider" do
      with_external_id_claim(%{github: "external_id"}, fn ->
        auth = auth(%{"external_id" => "EXT-1"})

        assert Ueberauth.external_id(auth) == nil
      end)
    end

    test "returns nil when the auth has no raw info" do
      with_external_id_claim(%{google: "external_id"}, fn ->
        auth = %Elixir.Ueberauth.Auth{provider: :google, uid: "uid-1"}

        assert Ueberauth.external_id(auth) == nil
      end)
    end
  end

  defp auth(raw_info) do
    %Elixir.Ueberauth.Auth{
      provider: :google,
      uid: "uid-1",
      extra: %Elixir.Ueberauth.Auth.Extra{raw_info: raw_info}
    }
  end

  defp with_external_id_claim(claims, fun) do
    original = Application.get_env(:blank, :identity)

    on_exit(fn ->
      case original do
        nil -> Application.delete_env(:blank, :identity)
        value -> Application.put_env(:blank, :identity, value)
      end
    end)

    Application.put_env(:blank, :identity, external_id_claim: claims)
    fun.()
  end
end
