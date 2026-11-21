// Sanity check: one VU exercises every operation. Run this before heavier scenarios
// (and on PRs) to catch broken queries or a misconfigured target.
import { sleep } from 'k6';
import { CREATE_TRANSACTION, CURRENT_USER, TRANSACTION, TRANSACTIONS_FROM_USER, gql } from '../lib/graphql.js';
import { randomOtherUser, vuSession } from '../lib/users.js';

export const options = {
  vus: 1,
  duration: __ENV.DURATION || '30s',
  thresholds: {
    checks: ['rate>0.99'],
    graphql_errors: ['rate<0.01'],
    http_req_duration: ['p(95)<500'],
  },
};

export default function () {
  const { user, token } = vuSession();

  gql('user', CURRENT_USER, {}, token);

  const { data } = gql('transactionsFromUser', TRANSACTIONS_FROM_USER, { page: 1 }, token);
  const txs = data && data.transactionsFromUser ? data.transactionsFromUser.transactions : [];
  if (txs.length > 0) gql('transaction', TRANSACTION, { id: txs[0].id }, token);

  const receiver = randomOtherUser(user.id);
  gql('createTransaction', CREATE_TRANSACTION, { input: { amount: 1, userId: receiver.id } }, token);

  sleep(1);
}
