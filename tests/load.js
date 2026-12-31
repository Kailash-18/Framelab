import http from 'k6/http';
import { check } from 'k6';
import { Counter } from 'k6/metrics';

const accepted = new Counter('accepted_jobs');
const users = JSON.parse(open(__ENV.FIXTURE));
const base = __ENV.LAB_URL;
if (!/^http:\/\/127\.0\.0\.1:\d+$/.test(base)) throw new Error('Local lab only');

export const options = {
  scenarios: { burst: { executor: 'per-vu-iterations', vus: 50, iterations: 1, maxDuration: '40s' } },
  thresholds: { accepted_jobs: ['count==50'], http_req_failed: ['rate==0'], checks: ['rate==1'] }
};

export default function () {
  const user = users[__VU - 1];
  const res = http.post(base + '/api/generate', null, {
    headers: { Authorization: 'Bearer ' + user.token, 'Idempotency-Key': user.key },
    timeout: '15s'
  });
  const ok = check(res, { 'accepted with ID': r => r.status === 202 && /^[a-f0-9]{32}$/.test(r.json('id')) });
  accepted.add(ok ? 1 : 0);
}
