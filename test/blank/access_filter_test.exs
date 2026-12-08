defmodule Blank.AccessFilterTest do
  # Not async: mutates the :blank, :access_filter application env
  use ExUnit.Case

  alias Blank.AccessFilter

  setup do
    original = Application.get_env(:blank, :access_filter)

    on_exit(fn ->
      case original do
        nil -> Application.delete_env(:blank, :access_filter)
        value -> Application.put_env(:blank, :access_filter, value)
      end
    end)

    :ok
  end

  describe "validate/1" do
    test "returns :ok for an empty filter" do
      assert AccessFilter.validate([]) == :ok
    end

    test "returns :ok for a well-formed filter" do
      filter = [{"groups", ["staff", "admins"]}, {:roles, ["content_editor"]}]
      assert AccessFilter.validate(filter) == :ok
    end

    test "with a non-list returns an error" do
      assert {:error, reason} = AccessFilter.validate(%{"groups" => ["staff"]})
      assert is_binary(reason)
      assert reason =~ "list"
    end

    test "with a non-tuple entry returns an error" do
      assert {:error, reason} = AccessFilter.validate(["groups"])
      assert is_binary(reason)
      assert reason =~ "tuple"
    end

    test "with a tuple of the wrong arity returns an error" do
      assert {:error, reason} = AccessFilter.validate([{"groups"}])
      assert is_binary(reason)
      assert reason =~ "tuple"
    end

    test "with a non-atom, non-string claim returns an error" do
      assert {:error, reason} = AccessFilter.validate([{123, ["staff"]}])
      assert is_binary(reason)
      assert reason =~ "claim"
    end

    test "with non-list values returns an error" do
      assert {:error, reason} = AccessFilter.validate([{:groups, "staff"}])
      assert is_binary(reason)
      assert reason =~ "values"
    end

    test "with a non-string value returns an error" do
      assert {:error, reason} = AccessFilter.validate([{:groups, ["staff", :admins]}])
      assert is_binary(reason)
      assert reason =~ "value"
    end
  end

  describe "allows?/2" do
    test "with an empty filter returns true" do
      Application.put_env(:blank, :access_filter, [])
      assert AccessFilter.allows?(auth(%{"groups" => []}), [])
    end

    test "with a system_admin returns true even when the filter would deny" do
      Application.put_env(:blank, :access_filter, [{"groups", ["admins"]}])
      assert AccessFilter.allows?(auth(%{}), [:system_admin])
    end

    test "returns true when every condition matches" do
      Application.put_env(:blank, :access_filter, [
        {"groups", ["staff"]},
        {"department", ["engineering"]}
      ])

      assert AccessFilter.allows?(
               auth(%{"groups" => ["staff"], "department" => ["engineering"]}),
               []
             )
    end

    test "returns false when one condition fails" do
      Application.put_env(:blank, :access_filter, [
        {"groups", ["staff"]},
        {"department", ["engineering"]}
      ])

      refute AccessFilter.allows?(auth(%{"groups" => ["staff"]}), [])
    end

    test "with cases that differ only in case returns true in both directions" do
      Application.put_env(:blank, :access_filter, [{"groups", ["ADMINS"]}])
      assert AccessFilter.allows?(auth(%{"groups" => ["admins"]}), [])

      Application.put_env(:blank, :access_filter, [{"groups", ["admins"]}])
      assert AccessFilter.allows?(auth(%{"groups" => ["ADMINS"]}), [])
    end

    test "with a claim value list matches when any element is configured" do
      Application.put_env(:blank, :access_filter, [{"groups", ["admins"]}])
      assert AccessFilter.allows?(auth(%{"groups" => ["staff", "admins"]}), [])
    end

    test "with a missing claim returns false" do
      Application.put_env(:blank, :access_filter, [{"groups", ["admins"]}])
      refute AccessFilter.allows?(auth(%{"department" => ["engineering"]}), [])
    end

    test "with an empty values list matches nothing" do
      Application.put_env(:blank, :access_filter, [{"groups", []}])
      refute AccessFilter.allows?(auth(%{"groups" => ["admins"]}), [])
    end

    test "with a non-string claim value returns false" do
      Application.put_env(:blank, :access_filter, [{"groups", ["admins"]}])
      refute AccessFilter.allows?(auth(%{"groups" => 42}), [])
    end

    test "with a claim in the struct claims map returns true" do
      Application.put_env(:blank, :access_filter, [{"groups", ["admins"]}])

      raw_info = %UeberauthOidcc.RawInfo{claims: %{"groups" => ["admins"]}}
      assert AccessFilter.allows?(auth(raw_info), [])
    end

    test "with the claim only in the struct userinfo map returns true" do
      Application.put_env(:blank, :access_filter, [{"groups", ["admins"]}])

      raw_info = %UeberauthOidcc.RawInfo{claims: %{}, userinfo: %{"groups" => ["admins"]}}
      assert AccessFilter.allows?(auth(raw_info), [])
    end

    test "with a plain map raw_info returns true" do
      Application.put_env(:blank, :access_filter, [{"groups", ["admins"]}])
      assert AccessFilter.allows?(auth(%{"groups" => ["admins"]}), [])
    end

    test "with an atom claim name reads the string key first, then the atom key" do
      Application.put_env(:blank, :access_filter, [{:groups, ["admins"]}])
      assert AccessFilter.allows?(auth(%{"groups" => ["admins"]}), [])
      assert AccessFilter.allows?(auth(%{groups: ["admins"]}), [])
    end

    test "with nil extra returns false without crashing" do
      Application.put_env(:blank, :access_filter, [{"groups", ["admins"]}])
      refute AccessFilter.allows?(%Ueberauth.Auth{extra: nil}, [])
    end

    test "with a non-map raw_info returns false without crashing" do
      Application.put_env(:blank, :access_filter, [{"groups", ["admins"]}])
      refute AccessFilter.allows?(auth("not-a-map"), [])
    end
  end

  defp auth(raw_info) do
    %Ueberauth.Auth{
      provider: :oidcc,
      uid: "uid-123",
      info: %Ueberauth.Auth.Info{},
      extra: %Ueberauth.Auth.Extra{raw_info: raw_info}
    }
  end
end
