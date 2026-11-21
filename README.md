![Monex - API](./assets/readme_cover.png)

# Monex

This project has created to simulate a finance app where user can made transactions with different values to existents users, and receive transactions too.

This app is built using Phoenix Framework and Elixir,the interface used to operate is GraphQL. The database is PostgreSQL.

## Load tests

The `loadtest/` folder contains [k6](https://grafana.com/docs/k6/) scenarios for the GraphQL API (smoke, read-heavy, transfer storm and auth). It also has a ledger check that confirms money is conserved under concurrent transfers. k6 runs through Docker:

```bash
USERS=100 mix run loadtest/seed.exs
docker compose --profile loadtest run --rm k6 run /loadtest/scenarios/smoke.js
```

See [loadtest/README.md](./loadtest/README.md) for every scenario, its settings and the ledger check.
