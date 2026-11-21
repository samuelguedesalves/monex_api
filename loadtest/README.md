# Load tests (k6)

GraphQL load tests for the Monex API using [k6](https://grafana.com/docs/k6/), run through Docker
so nothing needs to be installed locally.

## Quick start

```bash
docker-compose up -d db                         # plus localstack if you need it
mix phx.server                                  # or the prod image, see "Realistic numbers"

USERS=100 HISTORY=50 mix run loadtest/seed.exs  # creates user{1..N}@loadtest.monex, writes loadtest/data/users.json

docker compose --profile loadtest run --rm k6 run /loadtest/scenarios/smoke.js
```

Pass scenario knobs with `-e`, e.g.
`docker compose --profile loadtest run --rm -e RATE=200 -e DURATION=2m k6 run /loadtest/scenarios/transfer_storm.js`.
Point at another host with `-e BASE_URL=http://host:4000`.

## Scenarios

| Script | What it does | Knobs |
|---|---|---|
| `smoke.js` | 1 VU calls every operation. Run it first, and on PRs. | `DURATION` |
| `read_heavy.js` | Ramps up to `MAX_VUS` doing `user`, `transactionsFromUser` (random page) and `transaction` | `MAX_VUS`, `MAX_PAGE` |
| `transfer_storm.js` | Fixed rate of `createTransaction` calls inside a small hot pool of users, then checks the pool's total balance hasn't changed | `RATE`, `DURATION`, `POOL`, `SETTLE_SECONDS` |
| `auth.js` | Fixed rate of `authUser` calls, to measure the Pbkdf2 cost on its own | `RATE`, `DURATION` |

Each VU logs in once and reuses its token (`lib/users.js`). Otherwise every scenario would
mostly measure password hashing. Requests are tagged by operation name, so thresholds and the
summary can be broken down per operation (`http_req_duration{name:createTransaction}`).
`graphql_errors` counts responses that came back 200 but with an `errors` field.

## Ledger check

Settlement happens later in an Oban job, so latency numbers alone can't show whether transfers
are correct. After a transfer run:

```bash
mix run loadtest/verify_ledger.exs   # waits for the queue to drain, exits 1 if sum(balance) != users * 10_000
```

`transfer_storm.js` runs a lighter version of the same check in `teardown` (`ledger_drift` threshold).

## Realistic numbers

The thresholds in the scripts are starting points. In dev mode (code reloader, debug logging)
latency is much worse than in a release, so tune the thresholds against the prod image
(`Dockerfile.prod`, `MIX_ENV=prod`) rather than `mix phx.server`. Re-run `seed.exs` between
runs for a clean ledger. It only removes `@loadtest.monex` users and their transactions.
