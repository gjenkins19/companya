-- Company A, LLC — Incremental Migration: Serialized Per-Unit Assets & QR Codes
-- Safe & idempotent: run in Supabase SQL Editor on existing databases.

create table if not exists public.inventory_units (
	id uuid primary key default gen_random_uuid(),
	inventory_item_id uuid not null references public.inventory_items (id) on delete cascade,
	asset_tag text not null unique,
	serial_number text,
	qr_code text not null unique,
	status text not null default 'available' check (status in ('available', 'broken', 'maintenance', 'retired')),
	issue_description text,
	notes text,
	created_at timestamptz not null default now(),
	updated_at timestamptz not null default now()
);

create index if not exists idx_inventory_units_item_id on public.inventory_units (inventory_item_id);
create index if not exists idx_inventory_units_status on public.inventory_units (status);

drop trigger if exists trg_inventory_units_updated_at on public.inventory_units;
create trigger trg_inventory_units_updated_at
	before update on public.inventory_units
	for each row execute function public.touch_updated_at();

-- Keep parent inventory_items.total_qty & broken_qty automatically synced with inventory_units
create or replace function public.sync_inventory_item_counts()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
	v_item_id uuid;
begin
	-- Handle insert, update, delete (including moving a unit between SKUs)
	for v_item_id in
		select distinct item_id
		from (
			values
				(case when tg_op in ('INSERT', 'UPDATE') then new.inventory_item_id else null end),
				(case when tg_op in ('UPDATE', 'DELETE') then old.inventory_item_id else null end)
		) as t(item_id)
		where item_id is not null
	loop
		update public.inventory_items i
		set
			total_qty = (
				select count(*)::integer
				from public.inventory_units u
				where u.inventory_item_id = v_item_id
					and u.status <> 'retired'
			),
			broken_qty = (
				select count(*)::integer
				from public.inventory_units u
				where u.inventory_item_id = v_item_id
					and u.status in ('broken', 'maintenance')
			)
		where i.id = v_item_id;
	end loop;

	if tg_op = 'DELETE' then
		return old;
	end if;
	return new;
end;
$$;

drop trigger if exists trg_sync_inventory_item_counts on public.inventory_units;
create trigger trg_sync_inventory_item_counts
	after insert or update or delete on public.inventory_units
	for each row execute function public.sync_inventory_item_counts();

-- Grants & RLS (internal unit asset data, QR codes, and repair notes are staff/admin only)
grant select, insert, update, delete on table public.inventory_units to authenticated;
alter table public.inventory_units enable row level security;

drop policy if exists "inventory_units_manage_staff" on public.inventory_units;
create policy "inventory_units_manage_staff"
	on public.inventory_units for all
	to authenticated
	using (public.is_staff_or_admin())
	with check (public.is_staff_or_admin());

-- Idempotent backfill: for any existing inventory_items row with fewer units than total_qty,
-- generate the missing <SKU>-NNN rows and mark the first broken_qty units as 'broken'.
do $$
declare
	v_item record;
	v_existing_total integer;
	v_existing_broken integer;
	v_needed integer;
	v_broken_needed integer;
	v_seq integer;
	v_tag text;
	v_status text;
	v_issue text;
	v_i integer;
begin
	for v_item in
		select id, sku, total_qty, broken_qty, issue_description
		from public.inventory_items
		order by created_at, sku
	loop
		select count(*)::integer
		into v_existing_total
		from public.inventory_units
		where inventory_item_id = v_item.id
			and status <> 'retired';

		select count(*)::integer
		into v_existing_broken
		from public.inventory_units
		where inventory_item_id = v_item.id
			and status in ('broken', 'maintenance');

		v_needed := greatest(0, v_item.total_qty - v_existing_total);
		v_broken_needed := greatest(0, v_item.broken_qty - v_existing_broken);
		v_seq := 1;

		for v_i in 1..v_needed loop
			loop
				v_tag := upper(v_item.sku) || '-' || lpad(v_seq::text, 3, '0');
				exit when not exists (
					select 1
					from public.inventory_units
					where asset_tag = v_tag or qr_code = v_tag
				);
				v_seq := v_seq + 1;
			end loop;

			if v_broken_needed > 0 then
				v_status := 'broken';
				v_issue := v_item.issue_description;
				v_broken_needed := v_broken_needed - 1;
			else
				v_status := 'available';
				v_issue := null;
			end if;

			insert into public.inventory_units (
				inventory_item_id,
				asset_tag,
				qr_code,
				status,
				issue_description
			)
			values (
				v_item.id,
				v_tag,
				v_tag,
				v_status,
				v_issue
			);

			v_seq := v_seq + 1;
		end loop;
	end loop;
end $$;
