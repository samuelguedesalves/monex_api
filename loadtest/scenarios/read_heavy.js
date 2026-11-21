// Ramping read traffic: profile, paginated history and single-transaction lookups.
// Seed with history so pagination has real work to do:
//   USERS=200 HISTORY=200 mix run loadtest/seed.exs
import { sleep } from 'k6';
import { CURRENT_USER, TRANSACTION, TRANSACTIONS_FROM_USER, gql } from '../lib/graphql.js';
import { vuSession } from '../lib/users.js';

const MAX_VUS = parseInt(__ENV.MAX_VUS || '50', 10);
const MAX_PAGE = parseInt(__ENV.MAX_PAGE || '10', 10);

export const options = {
  scenarios: {
    reads: {
      executor: 'ramping-vus',
      startVUs: 0,
      stages: [
        { duration: '30s', target: MAX_VUS },
        { duration: '1m', target: MAX_VUS },
        { duration: '15s', target: 0 },
      ],
      gracefulRampDown: '5s',
    },
  },
  thresholds: {
    graphql_errors: ['rate<0.01'],
    'http_req_duration{name:user}': ['p(95)<200'],
    'http_req_duration{name:transaction}': ['p(95)<200'],
    'http_req_duration{name:transactionsFromUser}': ['p(95)<400'],
  },
};

export default function () {
  const { token } = vuSession();

  gql('user', CURRENT_USER, {}, token);

  const page = 1 + Math.floor(Math.random() * MAX_PAGE);
  const { data } = gql('transactionsFromUser', TRANSACTIONS_FROM_USER, { page }, token);
  const txs = data && data.transactionsFromUser ? data.transactionsFromUser.transactions : [];

  if (txs.length > 0) {
    const tx = txs[Math.floor(Math.random() * txs.length)];
    gql('transaction', TRANSACTION, { id: tx.id }, token);
  }

  sleep(0.5 + Math.random());
}
