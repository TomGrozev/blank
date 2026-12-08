defmodule Blank.Accounts.UserStatusChange do
  @moduledoc false

  use Blank.EctoSchema
  import Ecto.Changeset

  alias Blank.Types.UserStatus

  @type t :: %{
          id: term(),
          from_status: UserStatus.t() | nil,
          to_status: UserStatus.t(),
          reason: String.t() | nil,
          user_id: term(),
          actor_id: term() | nil,
          inserted_at: DateTime.t()
        }

  schema "blank_user_status_changes" do
    field(:from_status, UserStatus, nil_status: nil)
    field(:to_status, UserStatus, nil_status: nil)
    field(:reason, :string)

    belongs_to(:user, Blank.Accounts.User)
    belongs_to(:actor, Blank.Accounts.User)

    timestamps(updated_at: false)
  end

  @doc false
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(struct, attrs) do
    struct
    |> cast(attrs, [:from_status, :to_status, :reason, :user_id, :actor_id])
    |> validate_required([:to_status])
    |> validate_reason_required()
  end

  defp validate_reason_required(changeset) do
    if UserStatus.refused?(get_field(changeset, :to_status)) do
      validate_required(changeset, [:reason])
    else
      changeset
    end
  end
end
