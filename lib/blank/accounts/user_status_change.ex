defmodule Blank.Accounts.UserStatusChange do
  @moduledoc false

  use Blank.EctoSchema

  @type t :: %{
          id: term(),
          from_status: atom() | nil,
          to_status: atom(),
          reason: String.t() | nil,
          user_id: term(),
          actor_id: term() | nil,
          inserted_at: DateTime.t()
        }

  schema "blank_user_status_changes" do
    field(:from_status, Ecto.Enum, values: [:pending, :active, :rejected, :deactivated])
    field(:to_status, Ecto.Enum, values: [:pending, :active, :rejected, :deactivated])
    field(:reason, :string)

    belongs_to(:user, Blank.Accounts.User)
    belongs_to(:actor, Blank.Accounts.User)

    timestamps(updated_at: false)
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(_struct, _attrs) do
    raise "not implemented"
  end
end
