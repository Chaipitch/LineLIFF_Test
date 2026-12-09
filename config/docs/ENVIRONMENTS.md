# Environments — configuration values

Non-secret identifiers per environment. **No secrets here** (channel secrets, access tokens, consumer secrets, private
keys, passwords). Values marked *pending* are filled in as each milestone delivers them.
Settings values are entered into the *Sales Report Setting* custom metadata record **Default** (`SalesReport_Setting__mdt`, D-61) by an admin ([HUMAN]); this file is the reference.

## Sandbox `dev5` (development)

| Item | Value | Source / where used | Received |
|---|---|---|---|
| Salesforce org | TerraSky (Thailand) Co., Ltd. — sandbox `dev5`, Enterprise Edition | CLI alias `lineliff-sbx` | 2026-10-28 |
| My Domain | `https://terraskyth--dev5.sandbox.my.salesforce.com` | Link page, JWT token endpoint (build from `URL.getOrgDomainUrl()`) | 2026-10-28 |
| LINE Connect installed | `tsthlineoa` 0.1.0.10 "MVP" | `COEXISTENCE.md` | 2026-10-28 |
| LINE provider | Terrasky Sales Report | OA and LINE Login channel share it (`LINE-SETUP.md` §0) | 2026-10-29 |
| Messaging API channel ID | 2012272508 | Not used until OA messages are added (out of scope) | 2026-10-29 |
| LINE Login channel ID | 2012273127 | `SalesReport_Setting__mdt.Line_Login_Channel_Id__c`; ID-token verify `client_id` and expected `aud` | 2026-10-29 |
| OA basic ID | @939eyqft | Friend link `https://line.me/R/ti/p/@939eyqft` for reps/testers | 2026-10-29 |
| OA settings | Webhook off, auto-response off, linked to the LINE Login channel — confirmed by user. Not registered in LINE Connect — confirmed by user and by query (0 `tsthlineoa__LINE_OA_Configuration__c` records with these channel IDs / basic ID, 2026-10-29) | `LINE-SETUP.md` §2, §5 | 2026-10-29 |
| LINE Login channel status | **Published** (user, 2026-11-19) — any LINE user who adds the OA can open the LIFF app; access still needs a Salesforce login with Sales Report User. Tester roles no longer needed | Done early (was planned for L8) | 2026-11-19 |
| LINE testers (Tester role) | TerraskyDev (the user) | Device QA | 2026-10-29 |
| Sales Report Setting, record Default (custom metadata since 2026-11-30, D-61; values moved from the old custom setting) | LINE Login Channel ID = 2012273127, Log Level = WARN; LIFF ID = 2012273127-wBh0Giwq; ECA Consumer Key (below); **Attachments Enabled = true** (2026-11-04); other fields blank = code defaults. 7 fields since 2026-11-04 (D-48, D-49): Update Opportunity is always on | Set by Claude via CLI / user | 2026-10-29, 2026-11-02 |
| Code deployed | L2–L5c and L7: Apex REST `/connection` (was `/me` until 2026-11-02), `/link/start`, `/accounts`, `/activity`, `/activity/files`, `/opportunities`; VF `SalesReport_Liff`, `SalesReport_Link`; LIFF bundle; objects (LINE Link, Link Code, Log), link trigger, layout + Revoke action, labels, permission sets, remote site, field sets, Platform Cache partition (1 MB). 151 tests, 97% coverage | `sf project deploy start --source-dir sales-report` (Setup guide Part B) | latest 2026-11-04 |
| Site | `SalesReport_Site` (label "Sales Report"), active, `https://terraskyth--dev5.sandbox.my.salesforce-sites.com/salesreport/`, home page `SalesReport_Liff`, guest default record owner = the admin. Guest profile "Sales Report Profile": Apex = the `SalesReport*Controller` REST classes (Connection, Link, Account, Activity, ActivityFile, Opportunity), VF `SalesReport_Liff` + default Site pages, no object access (checked by query). Lightning features for guests off, redirect to custom domain off. Public checks (2026-10-29, re-checked 2026-11-02 after the rename): `/connection` → 401 `TOKEN_MISSING` / `TOKEN_INVALID` (real LINE verify), page 200 with `apiBase` `/salesreport/services/apexrest/salesreport/v1`, guest `/services/data` → 401, guest log entries written (owner = default record owner). | Created by user, checked by Claude | 2026-10-29 |
| LIFF ID | 2012273127-wBh0Giwq (endpoint `https://terraskyth--dev5.sandbox.my.salesforce-sites.com/salesreport/SalesReport_Liff`, scopes openid profile, size Full) | `SalesReport_Setting__mdt.Liff_Id__c` (set by Claude); rich menu URLs `https://liff.line.me/2012273127-wBh0Giwq?form=activity` / `?form=opportunity` | 2026-10-29 |
| External Client App consumer key | `SalesReport_App` (Local): 3MVG9xw0daOIgBi48.nHolrfFG1uJ5pVn9Ob3uIJgfz82Agb0czJ.CR9cwsS5EDAGQOrgquTuwh8EdvlYOSip (not a secret) | `SalesReport_Setting__mdt.Eca_Consumer_Key__c` (set by Claude) | 2026-10-29 |
| JWT certificate | `SalesReport_JWT_Signing`, 2048-bit, expires 2027-10-29 — renew before then and re-upload to the ECA | Created by user | 2026-10-29 |
| Scheduled job | "Sales Report cleanup", nightly 02:00 Asia/Bangkok, owner = the admin (wchaipitch) | `scripts/apex/schedule-cleanup.apex` | 2026-10-30 |
| Platform Cache | Partition `SalesReportCache` deployed with 0 MB — the org has no free capacity; not used (D-36) | `FILE-INVENTORY.md` | 2026-10-30 |
| Test users | **Non-admin test reps (2026-11-30; admins were refused by D-57 until D-65, 2026-12-03):** `sr.platform@terrasky.co.th.dev5` (*Sales Report Rep Platform (test)*, profile EngineerGroupMember, Salesforce Platform licence, no Opportunity access) and `sr.sales@terrasky.co.th.dev5` (*Sales Report Rep Sales (test)*, profile Sales, full Salesforce licence — the last free one, now 9 of 9 used). Both have `SalesReport_User`, manager HQ Members, email wchaipitch@terrasky.co.th (welcome email sent); not linked yet. D-57 deployed 2026-11-30; the cleanup was run once by hand and ended the two admin links LL-000003 (wchaipitch) and LL-000008 (Admin TestUser), reason *Access removed*. **Manager test user (2026-11-19): HQ Members** (`hq@terrasky.co.th.dev5`, System Administrator, full Salesforce licence) given `SalesReport_User`; not linked yet. Its email belongs to another staff member (password reset and verification codes go there) — the admin arranges the login. Links (2026-11-03): LL-000000 LINE "Chaipitch" → TerraSky admin2Thailand and LL-000001 another LINE account → **Admin TestUser** (`testuserline@gmail.com`, System Administrator, both Sales Report permission sets) — both **ended** (Unlinked, reason Admin; leftover keys cleared 2026-11-03). Linking again creates a new link record (D-44). Candidate non-admin rep: Earth-Kanin (`lkanin@terrasky.co.th.dev5`, active, Platform licence, not yet given `SalesReport_User` — on hold). All 9 full Salesforce licences in use | Device QA (L8) | 2026-11-19 |

## Production

Not set up. Before go-live, record the production values here (a separate LIFF app / LINE Login channel endpoint
pointing at the production Site may be needed — decide in L8).
