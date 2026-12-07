defmodule Blank.Types.UserStatusTest do
  use ExUnit.Case, async: true

  alias Blank.Types.UserStatus

  @values [:pending, :active, :rejected, :deactivated]
  @params UserStatus.init([])
  @nil_params UserStatus.init(nil_status: nil)
  @status_type {:parameterized, {UserStatus, @params}}

  describe "type/1" do
    test "returns :string" do
      assert UserStatus.type(@params) == :string
    end
  end

  describe "cast/2" do
    test "returns {:ok, atom} for every valid status atom" do
      for value <- @values do
        assert UserStatus.cast(value, @params) == {:ok, value}
      end
    end

    test "returns {:ok, atom} for every valid status string" do
      for value <- @values do
        assert UserStatus.cast(Atom.to_string(value), @params) == {:ok, value}
      end
    end

    test "returns :error for an unknown atom" do
      assert UserStatus.cast(:unknown, @params) == :error
    end

    test "returns :error for an unknown string" do
      assert UserStatus.cast("unknown", @params) == :error
    end

    test "returns :error for non-atom, non-string values" do
      assert UserStatus.cast(123, @params) == :error
      assert UserStatus.cast(nil, @params) == :error
    end
  end

  describe "load/3" do
    test "returns {:ok, :active} for a missing value by default" do
      assert UserStatus.load(nil, &Ecto.Type.load/2, @params) == {:ok, :active}
    end

    test "returns {:ok, nil} for a missing value when nil_status is nil" do
      assert UserStatus.load(nil, &Ecto.Type.load/2, @nil_params) == {:ok, nil}
    end

    test "returns {:ok, :active} for a missing value through Ecto.Type.load/2" do
      assert Ecto.Type.load(@status_type, nil) == {:ok, :active}
    end

    test "returns {:ok, atom} for every valid status string" do
      for value <- @values do
        assert UserStatus.load(Atom.to_string(value), &Ecto.Type.load/2, @params) == {:ok, value}
      end
    end

    test "returns :error for an unknown string" do
      assert UserStatus.load("unknown", &Ecto.Type.load/2, @params) == :error
    end

    test "returns :error for non-string values" do
      assert UserStatus.load(:active, &Ecto.Type.load/2, @params) == :error
      assert UserStatus.load(123, &Ecto.Type.load/2, @params) == :error
    end
  end

  describe "dump/3" do
    test "returns {:ok, string} for each valid status atom" do
      for value <- @values do
        assert UserStatus.dump(value, &Ecto.Type.dump/2, @params) == {:ok, Atom.to_string(value)}
      end
    end

    test "returns {:ok, nil} for nil" do
      assert UserStatus.dump(nil, &Ecto.Type.dump/2, @params) == {:ok, nil}
    end

    test "returns :error for a string status" do
      assert UserStatus.dump("active", &Ecto.Type.dump/2, @params) == :error
    end

    test "returns :error for an unknown value" do
      assert UserStatus.dump(:unknown, &Ecto.Type.dump/2, @params) == :error
    end

    test "with a dumped status, loads it back to the same atom" do
      for value <- @values do
        assert {:ok, dumped} = UserStatus.dump(value, &Ecto.Type.dump/2, @params)
        assert UserStatus.load(dumped, &Ecto.Type.load/2, @params) == {:ok, value}
      end
    end
  end

  describe "refused?/1" do
    test "returns true for rejected and deactivated" do
      assert UserStatus.refused?(:rejected)
      assert UserStatus.refused?(:deactivated)
    end

    test "returns false for pending, active and nil" do
      refute UserStatus.refused?(:pending)
      refute UserStatus.refused?(:active)
      refute UserStatus.refused?(nil)
    end
  end

  describe "equal?/3" do
    test "returns true for equal statuses" do
      assert UserStatus.equal?(:pending, :pending, @params)
    end

    test "returns false for different statuses" do
      refute UserStatus.equal?(:pending, :active, @params)
    end
  end

  describe "embed_as/2" do
    test "returns :self" do
      assert UserStatus.embed_as(:json, @params) == :self
    end
  end
end
