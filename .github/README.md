![Monex - API](./readme_cover.png)

# Monex

Monex is a finance API that simulates a digital wallet. Users sign up with an initial balance and send money to
other users. They can also read their transaction history and get notified when something happens to their account.

Clients talk to the API only through **GraphQL**. There are no REST endpoints.

## Highlights

- **Asynchronous settlement**: `createTransaction` returns right away with a `pending` transaction. An Oban job
  settles it later inside a single database transaction.
- **Ledger safety**: the balance check, the debit and the credit all run in one `Ecto.Multi`. Database check
  constraints keep amounts positive and balances non-negative.
- **Idempotent refusals**: when the sender's balance is too low, the transaction becomes `refuse` and the sender gets
  a personal notification. The update only applies while the row is still `pending`, so job retries never create
  duplicate notifications.
- **Notifications with per-user read tracking**: global notifications (for every user) and personal ones. Each user
  has their own read state.
- **Email**: a welcome email on signup and an email when a transaction settles.
- **Load tested**: k6 scenarios plus a ledger check that proves no money is created or lost under concurrent transfers.

## Tech stack

| Layer | Technology |
|---|---|
| Language / runtime | Elixir 1.18, Erlang/OTP 27 |
| Web framework | Phoenix 1.6 |
| API | GraphQL with Absinthe 1.7 (`absinthe_plug`, GraphQL Playground) |
| Database | PostgreSQL 17 with Ecto 3 |
| Background jobs | Oban 2 (`:transactions` queue) |
| Auth | `Phoenix.Token` bearer tokens, Pbkdf2 password hashing |
| Email | Swoosh + Phoenix.Swoosh (local mailbox preview in dev) |
| Storage | AWS S3 through `ex_aws`, emulated by LocalStack in dev |
| Testing | ExUnit, ExMachina, Ecto SQL Sandbox |
| Code quality | `mix format`, Credo (strict) |
| Load testing | k6 (run in Docker) |
| API client | Bruno collection |
| CI | GitHub Actions: compile with warnings as errors, format check, Credo, tests |

## Getting started

### Requirements

- Elixir 1.18 / OTP 27 (see `.tool-versions`)
- Docker and Docker Compose

### Run locally

```bash
cp .env.example .env                 # then set LOCALSTACK_AUTH_TOKEN
docker-compose up -d db localstack   # PostgreSQL + LocalStack (S3)
mix setup                            # deps.get + ecto.create + ecto.migrate + seeds
mix phx.server                       # http://localhost:4000
```

| URL | What it is |
|---|---|
| `POST http://localhost:4000/api` | GraphQL endpoint |
| `http://localhost:4000/graphiql` | GraphQL Playground |
| `http://localhost:4000/dev/mailbox` | Email preview (dev only) |

You can also run the whole stack, app included, with `docker-compose up -d`.

### Tests and code quality

```bash
mix test              # creates and migrates the test DB automatically
mix format
mix credo --strict
```

## Architecture

```
MonexWeb   GraphQL layer
  ├─ Plugs/SetCurrentUser       reads "Authorization: Bearer <token>" and puts current_user in the context
  ├─ Middlewares/Authentication stops protected fields with :unauthenticated
  ├─ Schema                     Absinthe types, queries and mutations
  └─ Resolvers                  turn GraphQL args into context calls

Monex      business logic
  ├─ Users          user CRUD, authentication, emails
  ├─ Operations     transactions + Oban worker
  ├─ Notifications  global/personal notifications, read tracking
  └─ Money          formats cents for user-facing text

Monex.Repo PostgreSQL
```

Tokens carry only the user id and expire after 24 hours. The user is loaded fresh from the database on every request.

### Transaction lifecycle

```mermaid
flowchart LR
    A[createTransaction] -->|insert + enqueue job| P[pending]
    P -->|Oban worker| C{sender has enough balance?}
    C -->|yes| D[done<br/>debit sender, credit receiver,<br/>email both users]
    C -->|no| R[refuse<br/>personal notification<br/>to the sender]
```

The worker runs on the `:transactions` queue with up to 3 attempts. It skips transactions that are no longer
`pending`, so retries are safe.

## Entities

Amounts and balances are integers in cents. New users start with `10_000` ($ 100.00). Text that users read, such as
the refusal notification and the transaction emails, formats amounts with `Monex.Money.format/1`
(`10_000` → `"$ 100.00"`, `123_456` → `"$ 1,234.56"`). That matches the web client's `formatMoney`.

```mermaid
erDiagram
    USERS ||--o{ TRANSACTIONS : sends
    USERS ||--o{ TRANSACTIONS : receives
    USERS ||--o{ NOTIFICATIONS : "owns (personal)"
    USERS ||--o{ NOTIFICATION_READS : reads
    NOTIFICATIONS ||--o{ NOTIFICATION_READS : "is read in"

    USERS {
        bigint id PK
        string first_name
        string last_name
        string email UK
        integer balance
        string password_hash
        timestamp inserted_at
        timestamp updated_at
    }
    TRANSACTIONS {
        bigint id PK
        integer amount
        bigint from_user FK
        bigint to_user FK
        string status
        timestamp processed_at
        timestamp updated_at
    }
    NOTIFICATIONS {
        bigint id PK
        string title
        text content
        string type
        bigint user_id FK
        timestamp inserted_at
        timestamp updated_at
    }
    NOTIFICATION_READS {
        bigint id PK
        bigint notification_id FK
        bigint user_id FK
        timestamp read_at
    }
```

| Entity | Rules |
|---|---|
| **User** | First and last name 2–12 chars, password 6–30 chars, unique email, `balance` must not be negative. |
| **Transaction** | `amount` must be positive. `status` is one of `pending`, `processing`, `done`, `refuse`. |
| **Notification** | `type` is `global` (no `user_id`, shown to users who signed up before it was created) or `personal` (has a `user_id`, shown only to that user). |
| **NotificationRead** | One row per user and notification (unique). A notification with no row is unread. |

## GraphQL API

All operations go to `POST /api`. Every operation except `authUser` and `createUser` needs the
`Authorization: Bearer <token>` header. Errors come back in the standard `errors` field. Validation errors are
readable messages such as `"email has already been taken"`.

### Queries

| Query | Arguments | Returns |
|---|---|---|
| `user` | – | The current user, including `balance` |
| `userByEmail` | `email` | A user's public profile (no `balance`) |
| `transaction` | `id` | One transaction where the current user is the sender or the receiver |
| `transactionsFromUser` | `page` | The current user's transactions, 10 per page, refused ones hidden |
| `notifications` | `page` | Personal notifications plus globals created after signup, 10 per page, each with `read` / `readAt` |
| `unreadNotificationsCount` | – | How many visible notifications are still unread |

Paginated queries return `{ page, quantity, nextPage, previousPage }` plus the list (`transactions` or
`notifications`).

### Mutations

| Mutation | Arguments | Returns |
|---|---|---|
| `createUser` | `input: { firstName, lastName, email, password }` | `{ user, token }` (no auth needed) |
| `authUser` | `input: { email, password }` | `{ user, token }` (no auth needed) |
| `updateUser` | `input: { firstName?, lastName?, email?, password? }` | The updated user |
| `createTransaction` | `input: { userId, amount }` | The new `pending` transaction |
| `markNotificationAsRead` | `id` | The notification. Idempotent. Returns `"notification is not found"` if the user can't see it |
| `markAllNotificationsAsRead` | – | How many notifications were newly marked |

### Examples

Sign up and get a token:

```graphql
mutation {
  createUser(input: { firstName: "John", lastName: "Doe", email: "john.doe@example.com", password: "123456" }) {
    token
    user { id email balance }
  }
}
```

Send $ 1.00 to user `2`:

```graphql
mutation {
  createTransaction(input: { userId: 2, amount: 100 }) {
    id
    amount
    status
    senderUser { id firstName }
    receiverUser { id firstName }
  }
}
```

List the first page of transactions:

```graphql
query {
  transactionsFromUser(page: 1) {
    page
    quantity
    nextPage
    previousPage
    transactions { id amount status processedAt fromUser toUser }
  }
}
```

Read notifications:

```graphql
query {
  unreadNotificationsCount
  notifications(page: 1) {
    notifications { id title content type read readAt insertedAt }
    nextPage
  }
}
```

## Bruno requests

[`bruno_requests/`](../bruno_requests) is a [Bruno](https://www.usebruno.com/) collection with every query and
mutation, grouped into `Users`, `Transactions` and `Notifications`.

1. In Bruno, choose **Open Collection** and pick the `bruno_requests/` folder.
2. Select the `local` environment (`baseUrl` is `http://localhost:4000`).
3. Run **Create User** or **Auth User**. A post-response script saves the token to `token`, and every protected
   request sends it as a bearer token.
4. Run **Create Transaction**. It sends money to `receiverId` (default `2`) and saves the new id to `transactionId`,
   which **Transaction [Query]** then uses.

Set `receiverId` to another user's id before sending money. You can find it with **User By Email**.

## Load tests

[`loadtest/`](../loadtest) has [k6](https://grafana.com/docs/k6/) scenarios for the GraphQL API. k6 runs in Docker,
so you don't need to install anything.

```bash
mix phx.server
USERS=100 HISTORY=50 mix run loadtest/seed.exs     # creates user{1..N}@loadtest.monex
docker compose --profile loadtest run --rm k6 run /loadtest/scenarios/smoke.js
```

| Scenario | What it does |
|---|---|
| `smoke.js` | One virtual user calls every operation. Run it first. |
| `read_heavy.js` | Ramps up virtual users that call `user`, `transactionsFromUser` and `transaction`. |
| `transfer_storm.js` | Sends `createTransaction` at a fixed rate inside a small pool of users, then checks the pool's total balance didn't change. |
| `auth.js` | Calls `authUser` at a fixed rate to measure the Pbkdf2 cost on its own. |

Settlement is asynchronous, so after a transfer run you can confirm the ledger still balances:

```bash
mix run loadtest/verify_ledger.exs   # waits for the queue to drain, exits 1 if money was created or lost
```

See [loadtest/README.md](../loadtest/README.md) for every scenario setting, the thresholds and tips for realistic
numbers.

## Production

`Dockerfile.prod` builds a release image. Run migrations inside the release with `Monex.Release.migrate/0`, so Mix
isn't needed at runtime.
