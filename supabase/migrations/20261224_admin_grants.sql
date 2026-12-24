-- Company A, LLC — Incremental Migration (2026-12-24, Admin Grants)
-- Safe and idempotent: run in Supabase SQL Editor if you want explicit DML grants
-- for authenticated users (existing RLS policies restrict writes to staff/admin only).

grant usage on schema public to anon, authenticated;

-- Public catalog reads (RLS hides inactive items/packages from non-staff)
grant select on table public.pricing_tiers to anon, authenticated;
grant select on table public.inventory_items to anon, authenticated;
grant select on table public.packages to anon, authenticated;
grant select on table public.package_items to anon, authenticated;

-- Staff/admin catalog management (enforced by RLS is_staff_or_admin())
grant insert, update, delete on table public.pricing_tiers to authenticated;
grant insert, update, delete on table public.inventory_items to authenticated;
grant insert, update, delete on table public.packages to authenticated;
grant insert, update, delete on table public.package_items to authenticated;

-- Profiles & Bookings (enforced by RLS own-row / is_staff_or_admin())
grant select, update on table public.profiles to authenticated;
grant select, insert, update on table public.bookings to authenticated;
grant select, insert on table public.booking_items to authenticated;
