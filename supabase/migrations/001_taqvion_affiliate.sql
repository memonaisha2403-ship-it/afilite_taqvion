-- TAQVION AFFILIATE: schema, RLS, commission engine, wallet ledger
-- Run in Supabase SQL editor (or `supabase db push`). All money logic is server-side.

create extension if not exists pgcrypto;
create sequence if not exists affiliate_seq start 1001;

-- ---------- generic ----------
create or replace function touch_updated_at() returns trigger language plpgsql as $$
begin new.updated_at = now(); return new; end $$;

-- ---------- tables ----------
create table profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'affiliate' check (role in ('owner','affiliate')),
  status text not null default 'pending' check (status in ('pending','approved','rejected','suspended')),
  affiliate_code text unique,
  full_name text, email text, phone text, whatsapp text,
  address text, city text, state text, country text,
  upi_id text, bank_details text,
  custom_rate numeric(5,2) check (custom_rate between 0 and 100),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table system_settings (
  key text primary key, value jsonb not null,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table product_categories (
  name text primary key,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table products (
  id uuid primary key default gen_random_uuid(),
  category text not null references product_categories(name),
  name text not null, image_url text, description text, features text[] default '{}',
  price numeric(12,2) not null check (price >= 0),
  commission_rate numeric(5,2) check (commission_rate between 0 and 100),
  delivery_info text, active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table customers (
  id uuid primary key default gen_random_uuid(),
  name text not null, phone text, email text, notes text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table orders (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references customers(id),
  affiliate_id uuid references profiles(id),
  status text not null default 'Order Requested' check (status in ('New Lead','Order Requested','Quotation Sent','Payment Pending','Payment Received','In Development','Testing','Delivered','Completed','Cancelled','Refunded')),
  total numeric(12,2) not null check (total >= 0),
  requirements text, invoice_url text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references orders(id) on delete cascade,
  product_id uuid not null references products(id),
  qty int not null default 1 check (qty > 0),
  unit_price numeric(12,2) not null check (unit_price >= 0),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table payments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references orders(id),
  amount numeric(12,2) not null check (amount > 0),
  method text, reference text, received_by uuid references profiles(id),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table commissions (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null unique references payments(id),      -- one commission per payment: no duplicates
  order_id uuid not null references orders(id),
  affiliate_id uuid not null references profiles(id),
  eligible_amount numeric(12,2) not null,                        -- immutable snapshot
  rate numeric(5,2) not null,                                    -- immutable snapshot
  amount numeric(12,2) not null,
  status text not null default 'pending' check (status in ('pending','approved','rejected','reversed')),
  reason text, approved_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table wallet_transactions (   -- append-only ledger; balance = sum(amount)
  id uuid primary key default gen_random_uuid(),
  affiliate_id uuid not null references profiles(id),
  type text not null check (type in ('commission_approved','commission_reversal','withdrawal_hold','withdrawal_release')),
  amount numeric(12,2) not null, ref_id uuid, note text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table withdrawal_requests (
  id uuid primary key default gen_random_uuid(),
  affiliate_id uuid not null references profiles(id),
  amount numeric(12,2) not null check (amount > 0),
  method text not null check (method in ('UPI','Bank Transfer')),
  destination text,
  status text not null default 'requested' check (status in ('requested','approved','rejected','paid')),
  reference text, completed_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table leads (
  id uuid primary key default gen_random_uuid(),
  affiliate_id uuid not null references profiles(id),
  name text not null, phone text, email text,
  product_id uuid references products(id), budget numeric(12,2), notes text, follow_up date,
  status text not null default 'New' check (status in ('New','Contacted','Interested','Quotation Sent','Converted','Lost')),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table referral_visits (
  id uuid primary key default gen_random_uuid(),
  affiliate_id uuid not null references profiles(id),
  visitor_id text not null, product_id uuid references products(id),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table notifications (
  id uuid primary key default gen_random_uuid(),
  recipient_id uuid references profiles(id), for_owner boolean not null default false,
  body text not null, read boolean not null default false,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table activity_logs (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid, action text not null, entity text, entity_id uuid, meta jsonb,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);

create index on orders(affiliate_id); create index on orders(status);
create index on order_items(order_id); create index on payments(order_id);
create index on commissions(affiliate_id, status); create index on wallet_transactions(affiliate_id);
create index on withdrawal_requests(affiliate_id, status); create index on leads(affiliate_id);
create index on referral_visits(visitor_id, created_at); create index on referral_visits(affiliate_id);
create index on notifications(recipient_id, read); create index on activity_logs(entity, entity_id);

do $$ declare t text; begin
  for t in select unnest(array['profiles','system_settings','product_categories','products','customers','orders','order_items','payments','commissions','wallet_transactions','withdrawal_requests','leads','referral_visits','notifications','activity_logs']) loop
    execute format('create trigger trg_touch before update on %I for each row execute function touch_updated_at()', t);
    execute format('alter table %I enable row level security', t);
  end loop;
end $$;

-- ---------- helpers ----------
create or replace function is_owner() returns boolean language sql stable security definer set search_path = public as
$$ select exists (select 1 from profiles where id = auth.uid() and role = 'owner') $$;

create or replace function setting_num(k text, d numeric) returns numeric language sql stable security definer set search_path = public as
$$ select coalesce((select (value #>> '{}')::numeric from system_settings where key = k), d) $$;

create or replace function notify(p_user uuid, p_owner boolean, p_body text) returns void language sql security definer set search_path = public as
$$ insert into notifications(recipient_id, for_owner, body) values (p_user, p_owner, p_body) $$;

create or replace function log_act(p_action text, p_entity text, p_id uuid, p_meta jsonb default null) returns void language sql security definer set search_path = public as
$$ insert into activity_logs(actor_id, action, entity, entity_id, meta) values (auth.uid(), p_action, p_entity, p_id, p_meta) $$;

-- signup: always an affiliate, always pending. Owner is promoted manually (see README).
create or replace function handle_new_user() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into profiles(id, email, full_name, phone, whatsapp, address, city, state, country, upi_id, bank_details, affiliate_code)
  values (new.id, new.email, new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'phone', new.raw_user_meta_data->>'whatsapp',
          new.raw_user_meta_data->>'address', new.raw_user_meta_data->>'city', new.raw_user_meta_data->>'state', new.raw_user_meta_data->>'country',
          new.raw_user_meta_data->>'upi_id', new.raw_user_meta_data->>'bank_details', 'TQV' || nextval('affiliate_seq'));
  perform notify(null, true, 'New affiliate application: ' || coalesce(new.raw_user_meta_data->>'full_name', new.email));
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function handle_new_user();

-- non-owners can never change role/status/rate/code
create or replace function guard_profile() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not is_owner() and (new.role, new.status, new.custom_rate, new.affiliate_code) is distinct from (old.role, old.status, old.custom_rate, old.affiliate_code) then
    raise exception 'Not allowed to change role, status, rate or code';
  end if;
  return new;
end $$;
create trigger trg_guard_profile before update on profiles for each row execute function guard_profile();

-- ---------- RLS ----------
create policy owner_all_profiles on profiles for all using (is_owner()) with check (is_owner());
create policy own_profile_read on profiles for select using (id = auth.uid());
create policy own_profile_update on profiles for update using (id = auth.uid()) with check (id = auth.uid());

create policy settings_read on system_settings for select to authenticated using (true);
create policy settings_owner on system_settings for all using (is_owner()) with check (is_owner());
create policy cats_read on product_categories for select using (true);
create policy cats_owner on product_categories for all using (is_owner()) with check (is_owner());
create policy products_public on products for select using (active or is_owner());
create policy products_owner on products for all using (is_owner()) with check (is_owner());

create policy owner_customers on customers for all using (is_owner()) with check (is_owner());
create policy aff_customers on customers for select using (exists (select 1 from orders o where o.customer_id = customers.id and o.affiliate_id = auth.uid()));
create policy owner_orders on orders for all using (is_owner()) with check (is_owner());
create policy aff_orders on orders for select using (affiliate_id = auth.uid());
create policy owner_items on order_items for all using (is_owner()) with check (is_owner());
create policy aff_items on order_items for select using (exists (select 1 from orders o where o.id = order_id and o.affiliate_id = auth.uid()));
create policy owner_payments on payments for all using (is_owner()) with check (is_owner());
create policy aff_payments on payments for select using (exists (select 1 from orders o where o.id = order_id and o.affiliate_id = auth.uid()));
create policy owner_comm on commissions for all using (is_owner()) with check (is_owner());
create policy aff_comm on commissions for select using (affiliate_id = auth.uid());
create policy owner_wallet on wallet_transactions for select using (is_owner());
create policy aff_wallet on wallet_transactions for select using (affiliate_id = auth.uid());
create policy owner_wd on withdrawal_requests for select using (is_owner());
create policy aff_wd on withdrawal_requests for select using (affiliate_id = auth.uid());
create policy owner_leads on leads for all using (is_owner()) with check (is_owner());
create policy aff_leads on leads for all using (affiliate_id = auth.uid()) with check (affiliate_id = auth.uid());
create policy owner_visits on referral_visits for select using (is_owner());
create policy aff_visits on referral_visits for select using (affiliate_id = auth.uid());
create policy notif_read on notifications for select using (recipient_id = auth.uid() or (for_owner and is_owner()));
create policy notif_mark on notifications for update using (recipient_id = auth.uid() or (for_owner and is_owner()));
create policy owner_logs on activity_logs for select using (is_owner());
-- No insert/update/delete policies on payments, commissions, wallet, withdrawals for affiliates:
-- every money change goes through the security-definer functions below.

-- ---------- referral attribution (first touch wins, 30 days) ----------
create or replace function attributed_affiliate(p_visitor text) returns uuid language sql stable security definer set search_path = public as $$
  select v.affiliate_id from referral_visits v join profiles p on p.id = v.affiliate_id
  where v.visitor_id = p_visitor and p.status = 'approved'
    and v.created_at > now() - make_interval(days => setting_num('attribution_days', 30)::int)
  order by v.created_at asc limit 1 $$;

create or replace function record_visit(p_code text, p_visitor text, p_product uuid default null) returns text
language plpgsql security definer set search_path = public as $$
declare a uuid; c text;
begin
  if length(coalesce(p_visitor,'')) < 8 then raise exception 'Invalid visitor'; end if;
  a := attributed_affiliate(p_visitor);
  if a is null then
    select id into a from profiles where affiliate_code = p_code and status = 'approved' and role = 'affiliate';
    if a is not null then insert into referral_visits(affiliate_id, visitor_id, product_id) values (a, p_visitor, p_product); end if;
  end if;
  select affiliate_code into c from profiles where id = a;
  return c;
end $$;

-- ---------- orders ----------
create or replace function _create_order(p_aff uuid, p_name text, p_phone text, p_email text, p_product uuid, p_req text, p_status text) returns uuid
language plpgsql security definer set search_path = public as $$
declare cid uuid; oid uuid; pr numeric;
begin
  if length(trim(coalesce(p_name,''))) < 2 or length(coalesce(p_phone,'')) < 6 then raise exception 'Customer name and phone are required'; end if;
  select price into pr from products where id = p_product and active;
  if pr is null then raise exception 'Product not available'; end if;
  insert into customers(name, phone, email) values (left(p_name,120), left(p_phone,30), left(p_email,160)) returning id into cid;
  insert into orders(customer_id, affiliate_id, status, total, requirements) values (cid, p_aff, p_status, pr, left(p_req,2000)) returning id into oid;
  insert into order_items(order_id, product_id, unit_price) values (oid, p_product, pr);
  perform notify(null, true, 'New order from ' || p_name);
  if p_aff is not null then perform notify(p_aff, false, 'Order submitted for ' || p_name); end if;
  return oid;
end $$;

create or replace function submit_order(p_name text, p_phone text, p_email text, p_product uuid, p_req text) returns uuid
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles where id = auth.uid() and role = 'affiliate' and status = 'approved') then raise exception 'Affiliate not approved'; end if;
  return _create_order(auth.uid(), p_name, p_phone, p_email, p_product, p_req, 'Order Requested');
end $$;

create or replace function public_submit_order(p_visitor text, p_name text, p_phone text, p_email text, p_product uuid, p_req text) returns uuid
language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from customers where phone = p_phone and created_at > now() - interval '1 hour') >= 3 then raise exception 'Too many requests, try later'; end if;
  return _create_order(attributed_affiliate(p_visitor), p_name, p_phone, p_email, p_product, p_req, 'Order Requested');
end $$;

create or replace function create_manual_order(p_name text, p_phone text, p_email text, p_product uuid, p_affiliate uuid, p_req text) returns uuid
language plpgsql security definer set search_path = public as $$
begin
  if not is_owner() then raise exception 'Owner only'; end if;
  return _create_order(p_affiliate, p_name, p_phone, p_email, p_product, p_req, 'Order Requested');
end $$;

-- ---------- commission engine ----------
create or replace function record_payment(p_order uuid, p_amount numeric, p_method text, p_ref text) returns uuid
language plpgsql security definer set search_path = public as $$
declare o orders; paid numeric; pid uuid; r numeric; aff profiles; prod products; amt numeric;
begin
  if not is_owner() then raise exception 'Owner only'; end if;
  select * into o from orders where id = p_order for update;
  if o.id is null then raise exception 'Order not found'; end if;
  if o.status in ('Cancelled','Refunded') then raise exception 'Order is cancelled or refunded'; end if;
  select coalesce(sum(amount),0) into paid from payments where order_id = p_order;
  if p_amount <= 0 or paid + p_amount > o.total then raise exception 'Amount must be between 0 and %', o.total - paid; end if;
  insert into payments(order_id, amount, method, reference, received_by) values (p_order, p_amount, p_method, p_ref, auth.uid()) returning id into pid;
  if o.status in ('New Lead','Order Requested','Quotation Sent','Payment Pending') then update orders set status = 'Payment Received' where id = p_order; end if;
  if o.affiliate_id is not null then
    select * into aff from profiles where id = o.affiliate_id;
    if aff.status = 'approved' then
      select p.* into prod from order_items i join products p on p.id = i.product_id where i.order_id = p_order limit 1;
      r := coalesce(aff.custom_rate, prod.commission_rate, setting_num('default_commission_rate', 10));
      amt := round(p_amount * r / 100, 2);
      insert into commissions(payment_id, order_id, affiliate_id, eligible_amount, rate, amount) values (pid, p_order, o.affiliate_id, p_amount, r, amt);
      perform notify(o.affiliate_id, false, 'Commission generated: ' || amt);
    end if;
  end if;
  perform log_act('payment_recorded', 'payment', pid, jsonb_build_object('amount', p_amount));
  return pid;
end $$;

create or replace function approve_commission(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare c commissions;
begin
  if not is_owner() then raise exception 'Owner only'; end if;
  update commissions set status = 'approved', approved_at = now() where id = p_id and status = 'pending' returning * into c;
  if c.id is null then raise exception 'Commission is not pending'; end if;
  insert into wallet_transactions(affiliate_id, type, amount, ref_id, note) values (c.affiliate_id, 'commission_approved', c.amount, c.id, 'Order commission');
  perform notify(c.affiliate_id, false, 'Commission approved: ' || c.amount);
  perform log_act('commission_approved', 'commission', c.id);
end $$;

create or replace function reject_commission(p_id uuid, p_reason text) returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_owner() then raise exception 'Owner only'; end if;
  if length(trim(coalesce(p_reason,''))) = 0 then raise exception 'Reason is required'; end if;
  update commissions set status = 'rejected', reason = p_reason where id = p_id and status = 'pending';
  if not found then raise exception 'Commission is not pending'; end if;
  perform log_act('commission_rejected', 'commission', p_id, jsonb_build_object('reason', p_reason));
end $$;

create or replace function set_order_status(p_order uuid, p_status text) returns void language plpgsql security definer set search_path = public as $$
declare c commissions;
begin
  if not is_owner() then raise exception 'Owner only'; end if;
  update orders set status = p_status where id = p_order;
  if not found then raise exception 'Order not found'; end if;
  if p_status in ('Cancelled','Refunded') then
    for c in update commissions set status = 'reversed', reason = p_status where order_id = p_order and status in ('pending','approved') returning * loop
      -- approved commissions already credited to the wallet are debited back (balance may go negative: recover from future earnings)
      if c.approved_at is not null then
        insert into wallet_transactions(affiliate_id, type, amount, ref_id, note) values (c.affiliate_id, 'commission_reversal', -c.amount, c.id, p_status);
      end if;
    end loop;
  end if;
  if p_status = 'Delivered' then perform notify((select affiliate_id from orders where id = p_order), false, 'An order was delivered'); end if;
  perform log_act('order_status', 'order', p_order, jsonb_build_object('status', p_status));
end $$;

-- ---------- wallet & withdrawals ----------
create or replace function wallet_summary(p_affiliate uuid default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a uuid := coalesce(p_affiliate, auth.uid());
begin
  if a <> auth.uid() and not is_owner() then raise exception 'Not allowed'; end if;
  return jsonb_build_object(
    'available', coalesce((select sum(amount) from wallet_transactions where affiliate_id = a), 0),
    'pending',   coalesce((select sum(amount) from commissions where affiliate_id = a and status = 'pending'), 0),
    'earned',    coalesce((select sum(amount) from commissions where affiliate_id = a and status = 'approved'), 0),
    'withdrawn', coalesce((select sum(amount) from withdrawal_requests where affiliate_id = a and status = 'paid'), 0));
end $$;

create or replace function request_withdrawal(p_amount numeric, p_method text) returns uuid language plpgsql security definer set search_path = public as $$
declare p profiles; bal numeric; wid uuid;
begin
  select * into p from profiles where id = auth.uid() and role = 'affiliate' and status = 'approved' for update;  -- serialises concurrent requests
  if p.id is null then raise exception 'Affiliate not approved'; end if;
  if p_amount < setting_num('min_withdrawal', 500) then raise exception 'Minimum withdrawal is %', setting_num('min_withdrawal', 500); end if;
  select coalesce(sum(amount),0) into bal from wallet_transactions where affiliate_id = p.id;
  if p_amount > bal then raise exception 'Amount exceeds available balance'; end if;
  insert into withdrawal_requests(affiliate_id, amount, method, destination) values (p.id, p_amount, p_method, case when p_method = 'UPI' then p.upi_id else p.bank_details end) returning id into wid;
  insert into wallet_transactions(affiliate_id, type, amount, ref_id, note) values (p.id, 'withdrawal_hold', -p_amount, wid, p_method);
  perform notify(null, true, 'Withdrawal requested: ' || p_amount);
  return wid;
end $$;

create or replace function review_withdrawal(p_id uuid, p_action text, p_ref text default null) returns void language plpgsql security definer set search_path = public as $$
declare w withdrawal_requests;
begin
  if not is_owner() then raise exception 'Owner only'; end if;
  select * into w from withdrawal_requests where id = p_id for update;
  if w.id is null then raise exception 'Not found'; end if;
  if p_action = 'approve' and w.status = 'requested' then update withdrawal_requests set status = 'approved' where id = p_id;
  elsif p_action = 'reject' and w.status in ('requested','approved') then
    update withdrawal_requests set status = 'rejected' where id = p_id;
    insert into wallet_transactions(affiliate_id, type, amount, ref_id, note) values (w.affiliate_id, 'withdrawal_release', w.amount, w.id, 'Rejected');
  elsif p_action = 'paid' and w.status = 'approved' then
    if length(trim(coalesce(p_ref,''))) = 0 then raise exception 'Payment reference is required'; end if;
    update withdrawal_requests set status = 'paid', reference = p_ref, completed_at = now() where id = p_id;
    perform notify(w.affiliate_id, false, 'Withdrawal paid: ' || w.amount);
  else raise exception 'Invalid action for status %', w.status; end if;
  perform log_act('withdrawal_' || p_action, 'withdrawal', p_id);
end $$;

-- ---------- grants ----------
revoke execute on all functions in schema public from public, anon;
grant execute on function is_owner(), wallet_summary(uuid), submit_order(text,text,text,uuid,text), request_withdrawal(numeric,text),
  create_manual_order(text,text,text,uuid,uuid,text), record_payment(uuid,numeric,text,text), approve_commission(uuid), reject_commission(uuid,text),
  set_order_status(uuid,text), review_withdrawal(uuid,text,text) to authenticated;
grant execute on function record_visit(text,text,uuid), public_submit_order(text,text,text,text,uuid,text) to anon, authenticated;

-- ---------- realtime ----------
alter publication supabase_realtime add table products, orders, commissions, wallet_transactions, withdrawal_requests, notifications;

-- ---------- seed ----------
insert into system_settings(key, value) values ('default_commission_rate','10'), ('min_withdrawal','500'), ('attribution_days','30');
insert into product_categories(name) values ('Website Development'),('Custom Software Development'),('Android Applications'),('iOS Applications'),('TAQVION ERP'),('TAQVION CRM'),('TAQVION HMS'),('AI Chatbots'),('AI Automation'),('Data Analytics & Power BI'),('Custom Enterprise Solutions');
insert into products(category, name, price, delivery_info) values
 ('Website Development','Business Website',25000,'2-3 weeks'),('Custom Software Development','Custom Software',55000,'4-8 weeks'),
 ('TAQVION ERP','TAQVION ERP',55000,'3-6 weeks'),('TAQVION CRM','TAQVION CRM',55000,'3-6 weeks'),
 ('TAQVION HMS','TAQVION HMS',70000,'4-8 weeks'),('Android Applications','Mobile App',80000,'6-10 weeks');
