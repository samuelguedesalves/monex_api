import http from 'k6/http';
import { check } from 'k6';
import { Rate } from 'k6/metrics';

export const BASE_URL = __ENV.BASE_URL || 'http://localhost:4000';
const ENDPOINT = `${BASE_URL}/api`;

// Absinthe answers 200 even when the operation failed, so track GraphQL-level errors separately.
export const graphqlErrors = new Rate('graphql_errors');

/**
 * POST a GraphQL operation. `name` tags the request so thresholds and the summary
 * can be broken down per operation, e.g. `http_req_duration{name:transactionsFromUser}`.
 */
export function gql(name, query, variables = {}, token = null) {
  const headers = { 'Content-Type': 'application/json' };
  if (token) headers.Authorization = `Bearer ${token}`;

  const res = http.post(ENDPOINT, JSON.stringify({ query, variables }), {
    headers,
    tags: { name },
  });

  let body = null;
  try {
    body = res.json();
  } catch (_e) {
    // non-JSON body (e.g. 500 page); handled by the checks below
  }

  const errors = body && body.errors ? body.errors : null;
  graphqlErrors.add(errors !== null || res.status !== 200, { name });

  check(res, {
    [`${name}: status 200`]: (r) => r.status === 200,
    [`${name}: no graphql errors`]: () => body !== null && errors === null,
  });

  return { res, data: body ? body.data : null, errors };
}

export const AUTH_USER = `
  mutation AuthUser($input: AuthUserInput!) {
    authUser(input: $input) { token user { id } }
  }`;

export const CURRENT_USER = `
  query CurrentUser { user { id email balance } }`;

export const TRANSACTIONS_FROM_USER = `
  query TransactionsFromUser($page: Int!) {
    transactionsFromUser(page: $page) {
      page quantity nextPage previousPage
      transactions { id amount status processedAt senderUser { id } receiverUser { id } }
    }
  }`;

export const TRANSACTION = `
  query Transaction($id: Int!) {
    transaction(id: $id) { id amount status fromUser toUser }
  }`;

export const CREATE_TRANSACTION = `
  mutation CreateTransaction($input: CreateTransactionInput!) {
    createTransaction(input: $input) { id amount status }
  }`;

export function login(email, password) {
  const { data } = gql('authUser', AUTH_USER, { input: { email, password } });
  return data && data.authUser ? data.authUser.token : null;
}
