defmodule Blank.Types.UserStatus do
  @moduledoc """
  Parameterized Ecto type for user status atoms.

  Stores `:pending`, `:active`, `:rejected` and `:deactivated` as strings.
  A missing value loads as `:active`: a user row written before the status
  column existed was a working user, so the legacy default is active (ADR 0008).
  That keeps a schemaless store, which has no column default, in line with the
  SQL backfill.

  The type is parameterized because `Ecto.Type.load/3` answers `nil` with
  `{:ok, nil}` before a plain type's `load/1` runs; only a parameterized type
  receives the nil. Schema fields also default to `:active`, covering a
  document that omits the key entirely.
  """

  use Ecto.ParameterizedType

  @values [:pending, :active, :rejected, :deactivated]

  @type t :: :pending | :active | :rejected | :deactivated

  @doc """
  Initializes the type. `:nil_status` chooses what a stored nil loads as;
  it defaults to `:active`, the legacy value for user rows (ADR 0008).
  """
  @spec init(Keyword.t()) :: map()
  @impl true
  def init(opts), do: %{nil_status: Keyword.get(opts, :nil_status, :active)}

  @doc """
  The underlying database type.
  """
  @spec type(map()) :: :string
  @impl true
  def type(_params), do: :string

  @doc """
  Casts a status atom or its string form to an atom.

  Returns `:error` for anything outside the four values.
  """
  @spec cast(any(), map()) :: {:ok, t()} | :error
  @impl true
  def cast(value, _params) when value in @values, do: {:ok, value}

  def cast(value, _params) when is_binary(value) do
    case Enum.find(@values, &(Atom.to_string(&1) == value)) do
      nil -> :error
      status -> {:ok, status}
    end
  end

  def cast(_value, _params), do: :error

  @doc """
  Loads a stored status. A missing value is the field's `:nil_status`,
  `:active` by default.
  """
  @spec load(any(), Ecto.Type.loader(), map()) :: {:ok, t() | nil} | :error
  @impl true
  def load(nil, _loader, %{nil_status: nil_status}), do: {:ok, nil_status}

  def load(value, _loader, params) when is_binary(value), do: cast(value, params)

  def load(_value, _loader, _params), do: :error

  @doc """
  Dumps a status atom to its string form for database storage.

  A nil dumps as nil so the field stays nullable; only `:to_status` is required.
  """
  @spec dump(any(), Ecto.Type.dumper(), map()) :: {:ok, String.t() | nil} | :error
  @impl true
  def dump(nil, _dumper, _params), do: {:ok, nil}

  def dump(value, _dumper, _params) when value in @values, do: {:ok, Atom.to_string(value)}

  def dump(_value, _dumper, _params), do: :error

  @doc """
  Returns whether the status refuses access: `:rejected` or `:deactivated`.
  """
  @spec refused?(t() | nil) :: boolean()
  def refused?(status), do: status in [:rejected, :deactivated]

  @doc """
  Uses itself in an embed.
  """
  @spec embed_as(atom(), map()) :: :self
  @impl true
  def embed_as(_format, _params), do: :self

  @doc """
  Checks if two status atoms are equal.
  """
  @spec equal?(t(), t(), map()) :: boolean()
  @impl true
  def equal?(status1, status2, _params), do: status1 == status2
end
