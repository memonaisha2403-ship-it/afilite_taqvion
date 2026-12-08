# Permanent Supabase connection: deployment

## What was wrong
The earlier single file saved the Supabase URL and key in each browser's own `localStorage`. localStorage is private to one browser on one device, so every new browser, computer or phone asked again, and clearing site data asked again.

## What changed
The project is plain HTML/vanilla JS with no framework (so the `VITE_` names do not apply natively). Plain HTML cannot read Vercel environment variables at runtime, so a small build step (`frontend/build.js`, no dependencies) writes them into `config.js` at deploy time. The app reads `config.js`, creates **one** Supabase client (`sb`) that every module uses, and checks the connection on start.
- No setup screen and nothing typed by visitors. Nothing about the project is stored in localStorage or sessionStorage.
- A status badge at the bottom-left shows **Connected**, **Configuration Missing** or **Connection Error**.
- Missing config shows a clear error page (no input fields). A database error shows the error and a Retry button.
- Founder and Affiliate login logic, the database and the SQL are unchanged. Supabase Auth keeps its normal session in the browser.
- The build stops if the key is a service-role or secret key.

## Vercel setup (exact)
1. Put the contents of the `frontend` folder at the root of your Vercel project or Git repository (index.html, build.js, package.json, vercel.json, manifest.json, sw.js, icons).
2. Project, Settings, **Environment Variables**. Add these two. Tick Production, Preview and Development.

| Name | Value |
|---|---|
| `SUPABASE_URL` | `https://YOUR-PROJECT.supabase.co` (Supabase, Project Settings, API, Project URL) |
| `SUPABASE_ANON_KEY` | your `sb_publishable_...` key (or the legacy `anon` key) |

   The build also accepts `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY` as aliases, so use these if you prefer. Do **not** add the service-role or secret key anywhere.
3. Settings, Build and Output: this is already set by `vercel.json` (Build Command `node build.js`, Output Directory `dist`, Framework Preset `Other`). Leave the dashboard fields empty or matching.
4. **Deploy.** Environment variable changes only apply after a new deployment, so press Redeploy after any change.
5. Supabase, Authentication, URL Configuration: set Site URL to your Vercel URL and add it to Redirect URLs.

## Check after deploying
- Open the site: the badge shows Connected. Open it on another browser and a phone: it shows Connected with nothing entered.
- If the badge shows Configuration Missing, the variables were not set for that environment or you did not redeploy.
- Visit `/config.js`: it must contain your URL and the publishable key only.

## If it does not work after connecting
1. **Run `supabase/migrations/003_fix_anon_permissions.sql` once** in the SQL Editor. Without it, logged-out visitors get `permission denied for function is_owner` when the site reads products and categories, and the site shows Connection Error.
2. **The Founder must exist as a profile.** Create the user in Supabase, Authentication, Users, Add user, with **Auto Confirm User ticked**. Then run:
   `update profiles set role='owner', status='approved' where email='YOUR_EMAIL';`
   It must say 1 row affected. If it says 0 rows, the user was created before the SQL setup ran: delete the user and create it again.
3. **Log in on the right page.** Founder: `https://YOUR-SITE/#admin`. Affiliates: `#login`. Each page rejects the other role with a clear message.
4. **Affiliates and email confirmation.** With confirmation on, a new affiliate must click the email link before logging in. For quick testing, turn it off in Authentication, Providers, Email.
5. In the Admin panel open **Settings, Run system check**. It tests every table and shows the exact error for any that fails.

## Admin (Founder) panel
Reach it at `#admin` (also linked as "Admin" in the top bar). Sidebar: Dashboard, Affiliates, Products, Orders, Reports, Commissions, Withdrawals, Leads, Activity log, Settings.
