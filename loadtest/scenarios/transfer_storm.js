// Many concurrent transfers between a small "hot" pool of users, so settlement jobs for
// the same sender/receiver overlap. Measures create_transaction latency AND checks that
// money is conserved: the pool's total balance must not change.
//
//   POOL=10 RATE=100 DURATION=1m k6 run loadtest/scenarios/transfer_storm.js
//   mix run loadtest/verify_ledger.exs     # authoritative check over all load users
import { sleep } from 'k6';
import { Counter } from 'k6/metrics';
import exec from 'k6/execution';
import { CREATE_TRANSACTION, CURRENT_USER, gql, login } from '../lib/graphql.js';
import { PASSWORD, users } from '../lib/users.js';

const POOL = Math.min(parseInt(__ENV.POOL || '10', 10), users.length);
const RATE = parseInt(__ENV.RATE || '100', 10);
const SETTLE_SECONDS = parseInt(__ENV.SETTLE_SECONDS || '20', 10);

const ledgerDrift = new Counter('ledger_drift');

export const options = {
  setupTimeout: '2m',
  teardownTimeout: `${SETTLE_SECONDS + 60}s`,
  scenarios: {
    transfers: {
      executor: 'constant-arrival-rate',
      rate: RATE,
      timeUnit: '1s',
      duration: __ENV.DURATION || '1m',
      preAllocatedVUs: Math.max(10, Math.ceil(RATE / 2)),
      maxVUs: RATE * 2,
    },
  },
  thresholds: {
    graphql_errors: ['rate<0.01'],
    'http_req_duration{name:createTransaction}': ['p(95)<300'],
    ledger_drift: ['count==0'],
  },
};

function poolBalance(sessions) {
  return sessions.reduce((sum, s) => {
    const { data } = gql('user', CURRENT_USER, {}, s.token);
    return sum + (data && data.user ? data.user.balance : 0);
  }, 0);
}

export function setup() {
  if (POOL < 2) exec.test.abort('transfer_storm needs at least 2 seeded users');

  const sessions = users.slice(0, POOL).map((u) => {
    const token = login(u.email, PASSWORD);
    if (!token) exec.test.abort(`could not log in as ${u.email}`);
    return { id: u.id, token };
  });

  const startBalance = poolBalance(sessions);
  console.log(`pool of ${POOL} users, starting total balance ${startBalance}`);
  return { sessions, startBalance };
}

export default function ({ sessions }) {
  const sender = sessions[Math.floor(Math.random() * sessions.length)];
  let receiver = sender;
  while (receiver.id === sender.id) receiver = sessions[Math.floor(Math.random() * sessions.length)];

  const amount = 1 + Math.floor(Math.random() * 20);
  gql('createTransaction', CREATE_TRANSACTION, { input: { amount, userId: receiver.id } }, sender.token);
}

export function teardown({ sessions, startBalance }) {
  // Settlement is asynchronous (Oban), give the queue time to drain before comparing.
  console.log(`waiting ${SETTLE_SECONDS}s for settlement jobs to finish`);
  sleep(SETTLE_SECONDS);

  const endBalance = poolBalance(sessions);
  const drift = endBalance - startBalance;
  console.log(`pool total balance: start=${startBalance} end=${endBalance} drift=${drift}`);
  ledgerDrift.add(Math.abs(drift));
}
