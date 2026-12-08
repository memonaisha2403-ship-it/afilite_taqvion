# TAQVION Affiliate – Supabase backend

## Deploy
1. Create a Supabase project.
2. Open **SQL Editor**, paste `supabase/migrations/001_taqvion_affiliate.sql`, run it once.
3. **Create the founder (no public owner signup exists):**
   - Authentication → Users → Add user (your email + strong password).
   - Then run: `update profiles set role='owner', status='approved' where email='YOUR_EMAIL';`
4. Authentication → Providers → Email: keep email confirmation on. Set Site URL to `https://affiliate.taqvion.site`.
5. Frontend: host on Vercel. Put only the project URL and the **anon** key in the frontend. Never the service-role key.
6. Add a custom domain `affiliate.taqvion.site` in Vercel.

## How the backend maps to your spec
| Spec | Where |
|---|---|
| Server-side 10% commission | `record_payment()` (rate = affiliate custom → product → default setting) |
| No duplicate commissions | `commissions.payment_id` is UNIQUE |
| Immutable snapshot | `eligible_amount` and `rate` stored per commission |
| Partial payments | commission on each payment amount only |
| Refund / cancel reversal | `set_order_status()` reverses and debits the ledger |
| Ledger wallet | `wallet_transactions` is append-only; balance is its sum; affiliates have no write access |
| Withdrawals | `request_withdrawal()` holds funds; `review_withdrawal()` approves, rejects (releases) or marks paid with a reference |
| Referral ownership, 30 days | `record_visit()` is first-touch: another code cannot overwrite it |
| Strict RLS | owner sees all; affiliates only rows tied to their own id |
| Audit and notifications | `activity_logs`, `notifications` written inside the functions |

The commission logic runs as Postgres functions, not Edge Functions. This makes each payment, commission and wallet change one atomic transaction. Edge Functions are only needed later for email or WhatsApp notices.

> Run `003_fix_anon_permissions.sql` after 001 and 002. See DEPLOYMENT.md, "If it does not work after connecting".

## Frontend calls
- Visitor: `rpc('record_visit', {p_code, p_visitor, p_product})` (store a random `visitor_id` in a cookie for 30 days), then `rpc('public_submit_order', {...})`.
- Affiliate: `rpc('submit_order')`, `rpc('wallet_summary')`, `rpc('request_withdrawal')`, plus normal selects and `leads` inserts.
- Owner: `rpc('record_payment')`, `approve_commission`, `reject_commission`, `set_order_status`, `review_withdrawal` (`'approve' | 'reject' | 'paid'`), `create_manual_order`.
- Realtime: subscribe to `products`, `commissions`, `wallet_transactions`, `notifications`.

## Test the whole workflow (SQL or the app)
1. Owner adds a product (or use the seeded TAQVION HMS, ₹70,000).
2. Sign up an affiliate → status `pending`; owner runs `update profiles set status='approved' ...`.
3. Open `?ref=TQV1001`, call `record_visit`, then `public_submit_order` → order is attributed.
4. Owner `record_payment(order, 70000, 'UPI', 'ref')` → commission ₹7,000 `pending`.
5. Owner `approve_commission(id)` → `wallet_summary` shows available ₹7,000.
6. Affiliate `request_withdrawal(7000, 'UPI')` → available ₹0, request `requested`.
7. Owner `review_withdrawal(id,'approve')`, then `review_withdrawal(id,'paid','UTR123')`.
8. Negative tests: an affiliate calling `record_payment` fails ("Owner only"); updating own `status` fails; a second `record_payment` over the total fails; `set_order_status(order,'Refunded')` reverses the commission and debits the wallet.

## Frontend (`frontend/index.html`)
1. Set `SUPABASE_URL` and `SUPABASE_ANON_KEY` as Vercel environment variables. See `DEPLOYMENT.md`; nothing is pasted into the HTML.
2. Deploy the `frontend` folder to Vercel (static site) and attach `affiliate.taqvion.site`.
3. Supabase → Authentication → URL Configuration: add the same domain to Site URL and Redirect URLs.
4. It uses the original TQ logo, the TAQVION palette, light and dark themes, and live updates through Supabase Realtime.

### Added in the second pass
- **Run `002_storage_and_documents.sql` after 001.** It creates the buckets `product-images` (public), `invoices` and `order-docs` (private, 5 MB limit) with policies, and the `attach_order_document` function.
- **Uploads:** product images (owner), invoices (owner uploads, the order's affiliate can view), and customer documents (affiliate uploads, owner views). Private files open through 5-minute signed links.
- **Reports page:** daily, weekly, monthly and yearly sales, product-wise sales, commissions by status and affiliate conversion. **Export PDF** uses the browser print dialog (choose Save as PDF). CSV downloads for payments, orders and commissions.
- **PWA:** `manifest.json`, `sw.js` and the TQ icons (192 and 512 px) are in the `frontend` folder, so deploy the whole folder. Only the app shell is cached; Supabase data is never cached. It installs on Android, iPhone (Add to Home Screen) and desktop.
