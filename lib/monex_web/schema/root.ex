defmodule MonexWeb.Schema.Root do
  use Absinthe.Schema.Notation

  alias MonexWeb.Middlewares.Authentication
  alias MonexWeb.Resolvers.Notifications, as: NotificationsResolver
  alias MonexWeb.Resolvers.Operations, as: OperationsResolver
  alias MonexWeb.Resolvers.User, as: UsersResolver

  # custom types
  import_types MonexWeb.Schema.Types.Custom.UUID4
  import_types MonexWeb.Schema.Types.Custom.DateTime

  # schemas
  import_types MonexWeb.Schema.Users
  import_types MonexWeb.Schema.Operations
  import_types MonexWeb.Schema.Notifications

  object :root_query do
    @desc "show current user"
    field :user, type: :user do
      middleware Authentication

      resolve &UsersResolver.get/2
    end

    @desc "show user by email"
    field :user_by_email, type: :user_by_email do
      arg :email, :string

      middleware Authentication

      resolve &UsersResolver.get/2
    end

    @desc "show one transaction by user"
    field :transaction, type: :transaction do
      arg :id, non_null(:integer), description: "transaction id"

      middleware Authentication

      resolve &OperationsResolver.get_transaction_by_id/2
    end

    @desc "list transactions by user"
    field :transactions_from_user, type: :transactions_pagination do
      arg :page, non_null(:integer), description: "page number"

      middleware Authentication

      resolve &OperationsResolver.list_transactions_by_user_id/2
    end

    @desc "list notifications visible to the current user"
    field :notifications, type: :notifications_pagination do
      arg :page, non_null(:integer), description: "page number"

      middleware Authentication

      resolve &NotificationsResolver.list_notifications/2
    end

    @desc "count unread notifications of the current user"
    field :unread_notifications_count, type: non_null(:integer) do
      middleware Authentication

      resolve &NotificationsResolver.unread_count/2
    end
  end

  object :root_mutation do
    @desc "Auth user"
    field :auth_user, type: :user_and_token do
      arg :input, non_null(:auth_user_input)

      resolve &UsersResolver.auth/2
    end

    @desc "Create a new user"
    field :create_user, type: :user_and_token do
      arg :input, non_null(:create_user_input)

      resolve &UsersResolver.create/2
    end

    @desc "Update user"
    field :update_user, type: :user do
      arg :input, non_null(:update_user_input)

      middleware Authentication

      resolve &UsersResolver.update/2
    end

    @desc "Create a new transaction"
    field :create_transaction, type: :transaction do
      arg :input, non_null(:create_transaction_input)

      middleware Authentication

      resolve &OperationsResolver.create_transaction/2
    end

    @desc "Mark a notification as read for the current user"
    field :mark_notification_as_read, type: :notification do
      arg :id, non_null(:integer), description: "notification id"

      middleware Authentication

      resolve &NotificationsResolver.mark_as_read/2
    end

    @desc "Mark all notifications as read for the current user; returns how many were newly marked"
    field :mark_all_notifications_as_read, type: non_null(:integer) do
      middleware Authentication

      resolve &NotificationsResolver.mark_all_as_read/2
    end
  end
end
