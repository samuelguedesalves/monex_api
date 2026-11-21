// Isolated login benchmark. auth_user verifies a Pbkdf2 hash, which is CPU-bound by design,
// so this scenario finds how many logins/s the node sustains before latency climbs.
import { PASSWORD, users } from '../lib/users.js';
import { login } from '../lib/graphql.js';

const RATE = parseInt(__ENV.RATE || '5', 10);

export const options = {
  scenarios: {
    logins: {
      executor: 'constant-arrival-rate',
      rate: RATE,
      timeUnit: '1s',
      duration: __ENV.DURATION || '1m',
      preAllocatedVUs: Math.max(5, RATE * 2),
      maxVUs: RATE * 10,
    },
  },
  thresholds: {
    graphql_errors: ['rate<0.01'],
    'http_req_duration{name:authUser}': ['p(95)<1000'],
  },
};

export default function () {
  const user = users[Math.floor(Math.random() * users.length)];
  login(user.email, PASSWORD);
}
