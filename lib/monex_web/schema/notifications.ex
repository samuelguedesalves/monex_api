defmodule MonexWeb.Schema.Notifications do
  use Absinthe.Schema.Notation

  @desc "Notification visible to the current user"
  object :notification do
    field :id, non_null(:integer), description: "notification id"
    field :title, non_null(:string), description: "notification title"
    field :content, non_null(:string), description: "notification content"
    field :type, non_null(:string), description: "global (every user) or personal (current user only)"

    field :read, non_null(:boolean), description: "whether the current user has read it" do
      resolve fn notification, _args, _resolution -> {:ok, not is_nil(notification.read_at)} end
    end

    field :read_at, :datetime, description: "when the current user read it; null when unread"
    field :inserted_at, non_null(:datetime), description: "when the notification was created"
  end

  object :notifications_pagination do
    field :page, :integer
    field :notifications, list_of(:notification)
    field :quantity, :integer
    field :next_page, :integer
    field :previous_page, :integer
  end
end
