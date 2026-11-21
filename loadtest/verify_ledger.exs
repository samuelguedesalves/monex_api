# Checks money conservation for the load-test users after a k6 run.
#
#     mix run loadtest/verify_ledger.exs
#
# Transfers only move money between users created by seed.exs, so once every
# settlement job has finished, the sum of their balances must equal
# `users * initial_balance`. Any difference means updates were lost (or money
# was created) under concurrency. Exits non-zero on failure so it can gate CI.
#
# - WAIT: max seconds to wait for pending transactions / Oban jobs to drain (default 60)

Logger.configure(level: :info)

import Ecto.Query

alias Monex.Operations.Transaction
alias Monex.Repo
alias Monex.Users.User

domain = "loadtest.monex"
initial_balance = 10_000
max_wait = String.to_integer(System.get_env("WAIT", "60"))

load_user_ids = from(u in User, where: like(u.email, ^"%@#{domain}"), select: u.id)

pending_count = fn ->
  pending_tx =
    Repo.aggregate(
      from(t in Transaction, where: t.status in ["pending", "processing"] and t.from_user in subquery(load_user_ids)),
      :count
    )

  pending_jobs =
    Repo.aggregate(
      from(j in Oban.Job,
        where: j.queue == "transactions" and j.state in ["available", "scheduled", "executing", "retryable"]
      ),
      :count
    )

  {pending_tx, pending_jobs}
end

wait_until_drained = fn wait_fun, waited ->
  case pending_count.() do
    {0, 0} ->
      :drained

    {tx, jobs} when waited >= max_wait ->
      IO.puts("still #{tx} pending transactions and #{jobs} queued jobs after #{max_wait}s")
      :timeout

    {tx, jobs} ->
      IO.puts("waiting: #{tx} pending transactions, #{jobs} queued jobs")
      Process.sleep(1_000)
      wait_fun.(wait_fun, waited + 1)
  end
end

drain = wait_until_drained.(wait_until_drained, 0)

%{users: users, total: total, min: min} =
  Repo.one(
    from(u in User,
      where: like(u.email, ^"%@#{domain}"),
      select: %{users: count(u.id), total: coalesce(sum(u.balance), 0), min: min(u.balance)}
    )
  )

statuses =
  Repo.all(
    from(t in Transaction,
      where: t.from_user in subquery(load_user_ids),
      group_by: t.status,
      select: {t.status, count(t.id)}
    )
  )

total = Decimal.to_integer(Decimal.new(total))
expected = users * initial_balance
drift = total - expected

IO.puts("""

users:            #{users}
transactions:     #{inspect(Map.new(statuses))}
expected total:   #{expected}
actual total:     #{total}
drift:            #{drift}
min balance:      #{inspect(min)}
""")

cond do
  users == 0 ->
    IO.puts("FAIL: no load-test users found, run loadtest/seed.exs first")
    System.halt(1)

  drift != 0 ->
    IO.puts("FAIL: ledger is not conserved (#{drift}), updates were lost under concurrency")
    System.halt(1)

  drain == :timeout ->
    IO.puts("FAIL: queue did not drain in time; totals above may be incomplete")
    System.halt(1)

  true ->
    IO.puts("OK: ledger conserved")
end
