-- Company A, LLC — Incremental Migration: Broken Inventory Tracking
-- Safe & idempotent: run in Supabase SQL Editor on existing databases.

alter table public.inventory_items
	add column if not exists broken_qty integer not null default 0;

alter table public.inventory_items
	add column if not exists issue_description text;

do $$
begin
	if not exists (
		select 1
		from pg_constraint
		where conname = 'inventory_items_broken_qty_check'
			and conrelid = 'public.inventory_items'::regclass
	) then
		alter table public.inventory_items
			add constraint inventory_items_broken_qty_check
			check (broken_qty >= 0 and broken_qty <= total_qty);
	end if;
end $$;

-- Update live availability RPC so broken units are subtracted from rentable stock.
-- Because compute_quote() and create_booking_atomic() both read from get_availability(),
-- this automatically blocks overbooking broken units on the server.
create or replace function public.get_availability(
	p_start_at timestamptz,
	p_end_at timestamptz
)
returns table (
	inventory_item_id uuid,
	sku text,
	name text,
	total_qty integer,
	reserved_qty integer,
	available_qty integer
)
language sql
stable
security definer
set search_path = public
as $$
	with reserved_direct as (
		select
			bi.inventory_item_id,
			sum(bi.qty)::integer as qty
		from public.booking_items bi
		join public.bookings b on b.id = bi.booking_id
		where bi.inventory_item_id is not null
			and b.status in ('pending', 'confirmed')
			and b.start_at < p_end_at
			and b.end_at > p_start_at
		group by bi.inventory_item_id
	),
	reserved_from_packages as (
		select
			pi.inventory_item_id,
			sum(bi.qty * pi.qty)::integer as qty
		from public.booking_items bi
		join public.bookings b on b.id = bi.booking_id
		join public.package_items pi on pi.package_id = bi.package_id
		where bi.package_id is not null
			and b.status in ('pending', 'confirmed')
			and b.start_at < p_end_at
			and b.end_at > p_start_at
		group by pi.inventory_item_id
	),
	combined_reserved as (
		select
			inventory_item_id,
			sum(qty)::integer as reserved_qty
		from (
			select inventory_item_id, qty from reserved_direct
			union all
			select inventory_item_id, qty from reserved_from_packages
		) r
		group by inventory_item_id
	)
	select
		i.id as inventory_item_id,
		i.sku,
		i.name,
		i.total_qty,
		coalesce(cr.reserved_qty, 0)::integer as reserved_qty,
		greatest(0, greatest(0, i.total_qty - i.broken_qty) - coalesce(cr.reserved_qty, 0))::integer as available_qty
	from public.inventory_items i
	left join combined_reserved cr on cr.inventory_item_id = i.id
	where i.active = true
	order by i.name;
$$;

grant execute on function public.get_availability(timestamptz, timestamptz) to anon, authenticated;
