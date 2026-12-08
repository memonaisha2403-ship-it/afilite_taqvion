-- Storage buckets, policies and document attachment. Run after 001.
alter table orders add column if not exists documents text[] not null default '{}';

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values
 ('product-images','product-images', true,  5242880, array['image/jpeg','image/png','image/webp']),
 ('invoices',      'invoices',       false, 5242880, array['application/pdf','image/jpeg','image/png']),
 ('order-docs',    'order-docs',     false, 5242880, array['application/pdf','image/jpeg','image/png','application/vnd.openxmlformats-officedocument.wordprocessingml.document','text/plain'])
on conflict (id) do nothing;

-- product images: public read (public bucket), owner-only write
create policy pi_owner_write on storage.objects for all to authenticated
  using (bucket_id = 'product-images' and public.is_owner()) with check (bucket_id = 'product-images' and public.is_owner());

-- invoices: owner manages; an affiliate may read invoices of their own orders (folder = order id)
create policy inv_owner on storage.objects for all to authenticated
  using (bucket_id = 'invoices' and public.is_owner()) with check (bucket_id = 'invoices' and public.is_owner());
create policy inv_affiliate_read on storage.objects for select to authenticated
  using (bucket_id = 'invoices' and exists (select 1 from public.orders o where o.id::text = (storage.foldername(name))[1] and o.affiliate_id = auth.uid()));

-- order documents: affiliates upload into their own folder (folder = user id); owner reads all
create policy od_affiliate_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'order-docs' and (storage.foldername(name))[1] = auth.uid()::text);
create policy od_read on storage.objects for select to authenticated
  using (bucket_id = 'order-docs' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_owner()));

-- link an uploaded file to the affiliate's own order (affiliates cannot update orders directly)
create or replace function attach_order_document(p_order uuid, p_path text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_path not like auth.uid()::text || '/%' then raise exception 'Invalid file path'; end if;
  update orders set documents = array_append(documents, p_path) where id = p_order and affiliate_id = auth.uid();
  if not found then raise exception 'Order not found'; end if;
  perform notify(null, true, 'Customer document added to an order');
end $$;
revoke execute on function attach_order_document(uuid, text) from public, anon;
grant execute on function attach_order_document(uuid, text) to authenticated;
