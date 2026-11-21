defmodule Monex.Notifications.NotificationRead do
  use Ecto.Schema

  import Ecto.Changeset

  @params [:notification_id, :user_id, :read_at]

  schema "notification_reads" do
    field :notification_id, :id
    field :user_id, :id
    field :read_at, :naive_datetime
  end

  def changeset(attrs) do
    %__MODULE__{}
    |> cast(attrs, @params)
    |> validate_required(@params)
    |> unique_constraint([:notification_id, :user_id])
    |> foreign_key_constraint(:notification_id)
    |> foreign_key_constraint(:user_id)
  end
end
