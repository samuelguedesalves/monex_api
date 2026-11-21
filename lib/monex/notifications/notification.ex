defmodule Monex.Notifications.Notification do
  use Ecto.Schema

  import Ecto.Changeset

  @params [:title, :content, :type, :user_id]
  @required [:title, :content, :type]
  @allowed_types ~w(global personal)

  @derive {Jason.Encoder, except: [:__meta__]}

  schema "notifications" do
    field :title, :string
    field :content, :string
    field :type, :string
    field :user_id, :id
    field :read_at, :naive_datetime, virtual: true

    timestamps()
  end

  def changeset(attrs) do
    %__MODULE__{}
    |> cast(attrs, @params)
    |> validate_required(@required)
    |> validate_inclusion(:type, @allowed_types)
    |> check_constraint(:type, name: :notification_type_must_be_valid, message: "must be a valid type")
    |> check_constraint(:user_id, name: :notification_user_matches_type, message: "does not match notification type")
    |> foreign_key_constraint(:user_id)
  end
end
