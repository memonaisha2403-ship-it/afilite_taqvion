-- 003: fix "permission denied for function is_owner" for logged-out visitors. Safe to run once; changes no data.
-- Why: 001 revoked EXECUTE on all functions from anon. But the row-level-security policies on products and
-- product_categories call is_owner(), so even a plain visitor's SELECT needs permission to run it.
-- is_owner() only answers true/false for the current user (false when logged out), so granting it is safe.
grant execute on function public.is_owner() to anon;
