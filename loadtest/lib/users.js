import { SharedArray } from 'k6/data';
import { fail } from 'k6';
import { login } from './graphql.js';

// Written by `mix run loadtest/seed.exs`. Override with USERS_FILE if running from elsewhere.
const seed = JSON.parse(open(__ENV.USERS_FILE || '../data/users.json'));

export const PASSWORD = seed.password;
export const INITIAL_BALANCE = seed.initial_balance;
export const users = new SharedArray('users', () => seed.users);

let session = null;

/**
 * Each VU logs in once as "its" user and reuses the token. auth_user runs Pbkdf2, so
 * logging in on every iteration would turn every scenario into a password-hashing benchmark.
 */
export function vuSession() {
  if (session) return session;

  const user = users[(__VU - 1) % users.length];
  const token = login(user.email, PASSWORD);
  if (!token) fail(`could not log in as ${user.email}; did you run loadtest/seed.exs against this database?`);

  session = { user, token };
  return session;
}

export function randomOtherUser(selfId, pool = users.length) {
  const size = Math.min(pool, users.length);
  for (;;) {
    const candidate = users[Math.floor(Math.random() * size)];
    if (candidate.id !== selfId) return candidate;
  }
}
