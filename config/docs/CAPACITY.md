# Capacity — API calls, storage and Site page views (TerraSky review G3)

Measured in sandbox `dev5` on 2026-11-30 with test rep `sr.sales@terrasky.co.th.dev5` (profile Sales), after the
call reductions of D-60. Covers LIFF (Sales Report) only; LINE OA numbers come from the LINE OA project.

## 1. How it was measured

- Every read step was run as the rep through the real session gate and JWT exchange, counting outbound calls with
  `Limits.getCallouts()` (24 full read flows, 288 calls).
- The org's **DailyApiRequests** counter (`/limits`) rose by **288** over that run, with about 25 of the rise coming
  from other `dev5` activity and the counter reads themselves. Result: **every call as the rep counts as one API
  request**, including `/userinfo`.
- The **JWT bearer token exchange** is not an Apex callout and left no room in the counter: **not counted**.
- **60 requests to the Site endpoint** (the LIFF page → Salesforce) moved the counter by 3, all from the counter
  reads: **Site Apex REST requests are not API requests.**
- Writes (Task create, Opportunity update, file upload) were not run in `dev5`; their counts come from the code path
  (each call site is one REST call, as the read measurement confirmed).

## 2. API calls per operation (after D-60)

| Step (one LIFF request) | API calls | Before D-60 |
|---|---|---|
| Open the LIFF page (`GET /connection`) | 0 | 1 |
| Log Activity form (`GET /activity`) | 2 | 3 |
| Account search, per search (`GET /accounts`) | 1 | 1 |
| Related To + Name (`GET /activity?accountId=`) | 2 (1 without Opportunity access) | 2 |
| Save Log Activity (`POST /activity`) | 4–6 (form 2, Account 1, Opportunity check 0–1, Contact check 0–1, create 1) | 5–7 |
| Attach a file (`POST /activity/files`) | 3 per file | 3 |
| Opportunity list (`GET /opportunities?accountId=`) | 1 | 1 |
| Update Opportunity form (`GET /opportunities?id=`) | 4 | 4 |
| Lookup search, per search (e.g. PreSales Engineer) | 1 | 1 |
| Save Update Opportunity (`POST /opportunities`) | 5 (read 1, form 3, update 1) | 5 |

**Typical operation** (page opened once, 2 Account searches, one Related To or Name check on save, no attachment):

| Operation | API calls | Before |
|---|---|---|
| Log Activity, rep with Opportunity access | **11** (0 + 2 + 2 + 2 + 5) | 14 |
| Log Activity, Platform / Platform Starter rep | **10** (0 + 2 + 2 + 1 + 5) | failed before D-59 |
| Update Opportunity | **12** (0 + 2 + 1 + 4 + 5) | 13 |

## 3. Daily API use — formula and two customers

`reps × operations per rep per day × 11 calls` (Log Activity; use 12 for Update Opportunity).
Assumption: 5 operations per rep per working day.

| Customer | Calls per day | Calls per 30 days | Daily allowance (Enterprise Edition: 100,000 + 200 per Platform Starter licence) | Share |
|---|---|---|---|---|
| 20 Platform Starter reps | 20 × 5 × 11 = **1,100** | 33,000 | 104,000 | ~1% |
| 100 Platform Starter reps | 100 × 5 × 11 = **5,500** | 165,000 | 120,000 | ~5% |

The daily allowance is a rolling 24-hour limit, so the per-day figure is the one to compare. The 200 calls per
Platform Starter licence are added to the edition's base allowance; editions with a lower base (e.g. Professional
with API access) need their own check.

## 4. Data storage

| What | Records | Size (2 KB per record) | Kept |
|---|---|---|---|
| Sales Report Log | Only WARN and ERROR at the default Log Level (WARN); a normal request writes **no** log | ~2 KB per problem | *Log Retention (days)*, blank = 30, then deleted nightly |
| LINE Link | 1 per rep per link, and a new one every 30 days (D-58) | 100 reps: ~1,200 records ≈ 2.4 MB per year | Kept as history (never deleted today) |
| Link Code | 1 per link | 2 KB | Deleted nightly, a day after it expires |
| Tasks, files, Opportunity changes | The customer's own business data | Standard Salesforce | Customer's policy |

Each Platform Starter licence adds 20 MB of data storage on top of the edition's base (10 GB on Enterprise Edition).
Open point: ended LINE Links are kept forever; a retention rule for them (e.g. delete after 2 years) would cap growth.

## 5. Site page views

- Each time the rep opens the LIFF app, the Site serves one Visualforce page (`SalesReport_Liff`): **1 page view per
  open**. The link page (`SalesReport_Link`) adds 1 per link (once per 30 days).
- The form's REST calls also go through the Site. Whether Salesforce counts them as page views was not measured;
  as an upper bound, a typical operation makes about 6 Site requests.
- 100 reps × 5 operations × 6 Site requests × 30 days = **90,000 per month** at most (Enterprise Edition Site
  allowance: 500,000 page views per month). Check *Setup → Sites → SalesReport_Site → Usage* after a pilot.
