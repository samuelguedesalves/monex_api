# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Monex is a finance API that allows users to send and receive transactions. Built with Phoenix 1.6 + Elixir 1.14 / Erlang 25. All client interactions happen via GraphQL (Absinthe) — there are no REST endpoints.

## Commands

```bash
# Start dependencies (PostgreSQL + LocalStack for S3)
docker-compose up -d

# First-time setup
mix setup                        # deps.get + ecto.create + ecto.migrate + seeds

# Development
mix phx.server                   # start server on http://localhost:4000
# GraphQL playground: http://localhost:4000/graphiql
# Email preview (dev): http://localhost:4000/dev/mailbox

# Database
mix ecto.reset                   # drop + recreate + migrate + seeds
mix ecto.migrate

# Testing
mix test                         # auto-creates and migrates test DB
mix test test/path/to/file.exs   # single file
mix test test/path/to/file.exs:42  # single test by line

# Code quality
mix format
mix credo
```

## Architecture

### Layer structure

```
MonexWeb (GraphQL layer)
  Schema (Absinthe types/schema)
  Resolvers (translate GraphQL args → context calls)
  Middlewares (Authentication: checks current_user in context)
  Plugs (SetCurrentUser: populates context from Bearer token)

Monex (business logic / context layer)
  Users       — user CRUD, auth
  Operations  — transactions (Ecto.Multi for atomicity)
  Notifications — global/personal notifications with per-user read tracking

Monex.Repo   — single PostgreSQL repo
```

### Request flow

1. `SetCurrentUser` plug parses `Authorization: Bearer <token>` and puts `current_user` into the Absinthe context.
2. `Authentication` middleware (on protected fields) halts resolution with `{:error, :unauthenticated}` if `current_user` is absent.
3. Resolvers (`MonexWeb.Resolvers.*`) call into context modules (`Monex.Users`, `Monex.Operations`).

### GraphQL schema

Queries (all require authentication except where noted):
- `user` — current user profile
- `user_by_email(email)` — lookup user by email
- `transaction(id)` — single transaction (sender or receiver must be current user)
- `transactions_from_user(page)` — paginated list (excludes `refuse` transactions); returns `{page, transactions, quantity, next_page, previous_page}` with page size of 10
- `notifications(page)` — paginated list of the current user's personal notifications plus globals created after signup; same pagination shape (`notifications` instead of `transactions`), page size 10; each item has `read`/`read_at` for the current user
- `unread_notifications_count` — number of visible notifications the current user hasn't read

Mutations:
- `auth_user(input)` — authenticate, returns user + token (no auth required)
- `create_user(input)` — register, returns user + token (no auth required)
- `update_user(input)` — update current user profile
- `create_transaction(input)` — send funds to another user
- `mark_notification_as_read(id)` — idempotent; returns "notification is not found" for ids not visible to the user
- `mark_all_notifications_as_read` — returns how many notifications were newly marked

### Authentication

`MonexWeb.AuthToken` uses `Phoenix.Token` (signed with a static salt, 24h max age). Tokens carry only `user.id`. Decoded user is fetched fresh from DB on every request.

### Transactions

`Monex.Operations.create_transaction/2` validates the receiver, inserts a `pending` transaction and enqueues
`Monex.Operations.Worker` (Oban, `:transactions` queue, 3 attempts). The worker calls `process_transaction/1`, which
skips non-pending transactions and then either:
- **settles** it in one `Ecto.Multi` (verify balance, debit sender, credit receiver, status `done`) and sends the email
  notification, or
- on insufficient balance, **refuses** it: status `refuse` and a personal notification for the sender ("Transaction
  refused") are written in the same DB transaction, guarded on the row still being `pending` so retries don't duplicate.

### Error handling

Resolvers convert `Ecto.Changeset` errors using `MonexWeb.Helpers.TranslateErrors.call/1`, which traverses the changeset and returns a flat list of human-readable strings (e.g. `["email has already been taken"]`).

### Email

`Monex.Users.Email` sends welcome and transaction notification emails via `Monex.Mailer` (Swoosh). Templates use Phoenix.Swoosh. In dev, emails are stored locally and viewable at `/dev/mailbox`. In test, `Swoosh.Adapters.Test` is used.

### External services

LocalStack (port 4566) emulates AWS S3 in dev. Configured via `ex_aws` in `config/dev.exs`. `localstack-init.sh` runs on container start.

### Balance

Stored as integer (smallest currency unit). New users receive an initial balance of `10_000`. All transaction amounts must be positive (enforced via DB check constraint).

### Production

`Monex.Release` provides `migrate/0` for running Ecto migrations at runtime without Mix (used in the Docker release image via `Dockerfile.prod`).

## Testing

Uses `ExMachina` factories (`Monex.Factory`) with `Ecto.Adapters.SQL.Sandbox`. Tests live in `test/monex_web/schema/` and target the GraphQL layer. Oban is set to `testing: :inline` in test env.

## Credo

Max line length is 120. `ModuleDoc` check is disabled. Run `mix credo --strict` to see low-priority checks.
