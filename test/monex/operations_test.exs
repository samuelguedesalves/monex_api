defmodule Monex.OperationsTest do
  use Monex.DataCase, async: false

  import Monex.Factory

  alias Monex.Money
  alias Monex.Notifications.Notification
  alias Monex.Operations
  alias Monex.Operations.Transaction

  setup do
    {:ok, sender} = build(:user_params, %{email: "sender@example.com"}) |> Monex.Users.create_user()

    {:ok, receiver} =
      build(:user_params, %{email: "receiver@example.com", first_name: "Nassim", last_name: "Taleb"})
      |> Monex.Users.create_user()

    {:ok, transaction} =
      %{amount: sender.balance + 1, from_user: sender.id, to_user: receiver.id}
      |> Transaction.changeset()
      |> Repo.insert()

    %{sender: sender, receiver: receiver, transaction: transaction}
  end

  describe "process_transaction/1" do
    test "refusal sets status and creates one personal notification for the sender", ctx do
      assert :ok = Operations.process_transaction(ctx.transaction.id)
      assert %Transaction{status: "refuse"} = Repo.get!(Transaction, ctx.transaction.id)

      assert [%Notification{type: "personal", title: "Transaction refused", content: content, user_id: user_id}] =
               Repo.all(Notification)

      assert user_id == ctx.sender.id

      assert content ==
               "Your transfer of #{Money.format(ctx.transaction.amount)} to Nassim Taleb was refused due to insufficient balance."
    end

    test "re-processing a refused transaction does not create a second notification", ctx do
      assert :ok = Operations.process_transaction(ctx.transaction.id)
      assert :ok = Operations.process_transaction(ctx.transaction.id)
      assert Repo.aggregate(Notification, :count) == 1
    end

    test "settled transaction creates no notification", ctx do
      {:ok, small_tx} =
        %{amount: 100, from_user: ctx.sender.id, to_user: ctx.receiver.id}
        |> Transaction.changeset()
        |> Repo.insert()

      assert :ok = Operations.process_transaction(small_tx.id)
      assert Repo.aggregate(Notification, :count) == 0
    end
  end
end
