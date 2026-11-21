# Seeds users (and optionally transaction history) for k6 load tests.
#
#     USERS=200 HISTORY=50 mix run loadtest/seed.exs
#
# - USERS:    number of load-test users to create (default 100)
# - HISTORY:  settled transactions to insert per user, to make paginated reads realistic (default 0)
# - PASSWORD: password shared by every load-test user (default "loadtest123")
#
# The script is idempotent: it first deletes every user under the @loadtest.monex domain
# (and their transactions), then recreates them. Balances start at the regular initial
# balance; history rows are inserted as already settled and do not move balances, so the
# ledger invariant checked by verify_ledger.exs stays `sum(balance) == USERS * 10_000`.
#
# Writes loadtest/data/users.json, which the k6 scenarios read.

Logger.configure(level: :info)

import Ecto.Query

alias Monex.Operations.Transaction
alias Monex.Repo
alias Monex.Users.User

users_count = String.to_integer(System.get_env("USERS", "100"))
history_per_user = String.to_integer(System.get_env("HISTORY", "0"))
password = System.get_env("PASSWORD", "loadtest123")
initial_balance = 10_000
domain = "loadtest.monex"
out_path = Path.join([__DIR__, "data", "users.json"])

load_user_ids = from(u in User, where: like(u.email, ^"%@#{domain}"), select: u.id)

{deleted_tx, _} =
  Repo.delete_all(
    from(t in Transaction, where: t.from_user in subquery(load_user_ids) or t.to_user in subquery(load_user_ids))
  )

{deleted_users, _} = Repo.delete_all(from(u in User, where: like(u.email, ^"%@#{domain}")))
IO.puts("cleaned #{deleted_users} users and #{deleted_tx} transactions from previous runs")

# Pbkdf2 is intentionally slow, so hash once and share it across all users.
%{password_hash: password_hash} = Pbkdf2.add_hash(password)
now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

users =
  for i <- 1..users_count do
    %{
      first_name: "Load",
      last_name: "User#{i}" |> String.slice(0, 12),
      email: "user#{i}@#{domain}",
      balance: initial_balance,
      password_hash: password_hash,
      inserted_at: now,
      updated_at: now
    }
  end

inserted =
  users
  |> Enum.chunk_every(5_000)
  |> Enum.flat_map(fn chunk ->
    {_, rows} = Repo.insert_all(User, chunk, returning: [:id, :email])
    rows
  end)
  |> Enum.sort_by(& &1.id)

IO.puts("inserted #{length(inserted)} users")

if history_per_user > 0 and length(inserted) > 1 do
  ids = Enum.map(inserted, & &1.id)

  ids
  |> Stream.flat_map(fn from_id ->
    for n <- 1..history_per_user do
      to_id = Enum.random(ids -- [from_id])
      at = NaiveDateTime.add(now, -n * 60, :second)

      %{
        amount: Enum.random(1..500),
        from_user: from_id,
        to_user: to_id,
        status: "done",
        processed_at: at,
        updated_at: at
      }
    end
  end)
  |> Stream.chunk_every(10_000)
  |> Enum.each(&Repo.insert_all(Transaction, &1))

  IO.puts("inserted #{history_per_user * length(ids)} historical transactions")
end

File.mkdir_p!(Path.dirname(out_path))

File.write!(
  out_path,
  Jason.encode!(
    %{
      password: password,
      initial_balance: initial_balance,
      users: Enum.map(inserted, &%{id: &1.id, email: &1.email})
    },
    pretty: true
  )
)

IO.puts("wrote #{out_path}")
