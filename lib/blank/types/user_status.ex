defmodule Blank.Types.UserStatus do
  @moduledoc """
  Custom Ecto type for user status atoms.

  Stores `:pending`, `:active`, `:rejected` and `:deactivated` as strings.
  A missing value loads as `:active`: a user row written before the status
  column existed was a working user, so the legacy default is active (ADR 0008).
  That keeps a schemaless store, which has no column default, in line with the
  SQL backfill.
  """

  use Ecto.Type

  @values [:pending, :active, :rejected, :deactivated]

  @doc """
  The underlying database type.
  """
  @spec type() :: :string
  @impl true
  def type, do: :string

  @doc """
  Casts a status atom or its string form to an atom.

  Returns `:error` for anything outside the four values.
  """
  @spec cast(any()) :: {:ok, atom()} | :error
  @impl true
  def cast(value) when value in @values, do: {:ok, value}

  def cast(value) when is_binary(value) do
    case Enum.find(@values, &(Atom.to_string(&1) == value)) do
      nil -> :error
      status -> {:ok, status}
    end
  end

  def cast(_), do: :error

  @doc """
  Loads a stored status. A missing value is `:active`.
  """
  @spec load(any()) :: {:ok, atom()} | :error
  @impl true
  def load(nil), do: {:ok, :active}

  def load(value) when is_binary(value), do: cast(value)

  def load(_), do: :error

  @doc """
  Dumps a status atom to its string form for database storage.
  """
  @spec dump(any()) :: {:ok, String.t()} | :error
  @impl true
  def dump(value) when value in @values, do: {:ok, Atom.to_string(value)}

  def dump(_), do: :error

  @doc """
  Uses itself in an embed.
  """
  @spec embed_as(any()) :: :self
  @impl true
  def embed_as(_), do: :self

  @doc """
  Checks if two status atoms are equal.
  """
  @spec equal?(atom(), atom()) :: boolean()
  @impl true
  def equal?(status1, status2), do: status1 == status2
end
