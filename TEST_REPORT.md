# Test report

Environment: Linux sandbox, Node and headless Chromium (Playwright). **No access to your Supabase project or Vercel.** In the browser tests the Supabase JS library was replaced by a small mock, so they prove the app's connection logic and screens, not your real database.

## Executed and passed
| # | Test | Result |
|---|---|---|
| B1 | Build with `SUPABASE_URL` + `SUPABASE_ANON_KEY` writes `config.js` | Pass |
| B2 | `VITE_SUPABASE_*` aliases accepted | Pass |
| B3 | Build with no env variables succeeds, empty config, warning printed | Pass |
| B4 | Build refuses a service-role JWT (exit 1) | Pass |
| B5 | Build refuses an `sb_secret_` key (exit 1) | Pass |
| B6 | No service-role text in the built config | Pass |
| E1 | Configured site shows badge "Connected" on first load | Pass (mock) |
| E2 | No URL/key input fields shown | Pass |
| E3 | Products loaded through the shared client appear on the landing page | Pass (mock data) |
| E4 | Badge after page refresh | Pass (mock) |
| E5 | localStorage contains no Supabase URL/key (only the referral visitor id `tq_vid`) | Pass |
| E6 | Tab closed and reopened in the same browser profile | Pass (mock) |
| E7 | Brand-new browser profile (stands in for another browser/computer) | Pass (mock) |
| E8 | Phone-sized viewport with iPhone user agent | Pass (emulation only) |
| E9 | No config: badge "Configuration Missing" | Pass |
| E10 | No config: clear error, no credential inputs | Pass |
| E11 | Database error: badge "Connection Error" | Pass (mock) |
| E12 | Database error: error page with Retry | Pass (mock) |
| E13 | No JavaScript errors in any run | Pass |
Syntax check of the app script: pass.

## NOT executed (cannot be done from here)
- Real connection to your Supabase project, and the Vercel deployment itself.
- Founder login, Affiliate login, separation of the two roles against real Auth and RLS.
- Real products, categories, orders and dashboard data.
- Real Android/iPhone devices, other computers.
Run these yourself after deploying. The checklist at the end of DEPLOYMENT.md covers the connection. Then log in as Founder and as an affiliate and open Products, Orders and the Dashboard.

## Note
`tq_vid` (anonymous referral visitor id) and `tq_p` (product preselect) remain in localStorage by design. Neither is Supabase configuration.

## Second round: Admin login and login fixes (executed, mocked Supabase library)
| # | Test | Result |
|---|---|---|
| A1 | `#admin` shows the Founder / Admin login | Pass |
| A2 | Owner logs in at Admin login and reaches the dashboard; sidebar shows Reports, Leads, Activity log, Settings | Pass |
| A3-A4 | Settings has "Run system check", which lists each table as OK or FAIL | Pass |
| A5 | Affiliate account blocked at Admin login, message stays visible | Pass |
| A6 | Owner account blocked at Affiliate login, message stays visible | Pass |
| A7 | Affiliate login reaches the affiliate dashboard | Pass |
| A8 | No JavaScript errors | Pass |
Testing found and fixed one bug: after a rejected login the page re-rendered and erased the message.

Not reproduced here: the Supabase login deadlock and the `is_owner` permission error. Both come from reading the code and the SQL, not from running against your project. After you apply the fixes, confirm with Settings, Run system check.
