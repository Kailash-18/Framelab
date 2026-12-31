# What can a browser agent access in FrameLab?

> **Assignment prompt (Page 5):** *If an AI browser agent or an unauthorized user interacts with a web application, how would you determine what they can see, what they can access, what they can extract and what controls would reduce that risk?*

A browser agent can copy anything the application sends to its session, including fields the page never displays. Compare the page, browser storage and API responses while signed out, then repeat with Kailash, Kishore and Operations. Check each action against the permissions that account should have.

## What the local checks showed

| Scenario | Result |
|---|---|
| Signed out | The page, scripts, styles and public API path were visible. Balance and metrics requests returned 401. |
| Kailash opened his own job | The API returned the job ID, state and attempt number. |
| Kishore requested the same job | The API returned 404, just as it would for a missing job. |
| Kailash requested the Operations dashboard | The API returned 403. Operations saw an alert after five denials. |
| A user requested the examples 15 times in quick succession | Five requests succeeded and ten returned 429. A slow client could still copy all three examples. |

## What reduces the risk

Check ownership and role on every request. Return only the fields each user needs. Keep credentials and billing decisions on the server. Limit bulk reads by account and monitor repeated denials. With multiple API replicas, enforce shared quotas because each process currently counts requests separately.

The [local report](../evidence/security-after.json) covers FastAPI and SQLite. Repeat the checks through Nginx and Cloudflare with PostgreSQL before claiming those layers passed.
