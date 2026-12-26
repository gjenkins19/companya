-- Company A, LLC — Baseline Supabase / PostgreSQL Schema
-- Single squashed baseline migration. Run via `supabase db reset --remote`
-- (or paste into Supabase SQL Editor), followed by supabase/seed.sql.

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------------
-- 1. Enums
-- ---------------------------------------------------------------------------
do $$
begin
	if not exists (select 1 from pg_type where typname = 'user_role') then
		create type public.user_role as enum ('admin', 'staff', 'customer');
	end if;

	if not exists (select 1 from pg_type where typname = 'booking_status') then
		create type public.booking_status as enum ('pending', 'confirmed', 'cancelled', 'completed');
	end if;
end $$;

-- ---------------------------------------------------------------------------
-- 2. Tables
-- ---------------------------------------------------------------------------
create table if not exists public.pricing_tiers (
	id uuid primary key default gen_random_uuid(),
	name text not null unique,
	discount_pct numeric(5, 2) not null default 0 check (discount_pct >= 0 and discount_pct <= 100),
	description text,
	created_at timestamptz not null default now()
);

create table if not exists public.profiles (
	id uuid primary key references auth.users (id) on delete cascade,
	email text,
	full_name text,
	role public.user_role not null default 'customer',
	pricing_tier_id uuid references public.pricing_tiers (id) on delete set null,
	created_at timestamptz not null default now(),
	updated_at timestamptz not null default now()
);

create table if not exists public.inventory_items (
	id uuid primary key default gen_random_uuid(),
	sku text not null unique,
	name text not null,
	description text,
	total_qty integer not null default 0 check (total_qty >= 0),
	broken_qty integer not null default 0,
	issue_description text,
	retail_price numeric(10, 2) check (retail_price is null or retail_price >= 0),
	unit_price numeric(10, 2) not null default 0 check (unit_price >= 0),
	image_url text,
	info_url text,
	constraint inventory_items_broken_qty_check check (broken_qty >= 0 and broken_qty <= total_qty),
	active boolean not null default true,
	created_at timestamptz not null default now()
);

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

create table if not exists public.packages (
	id uuid primary key default gen_random_uuid(),
	sku text unique,
	name text not null unique,
	description text,
	fixed_price numeric(10, 2) check (fixed_price is null or fixed_price >= 0),
	discount_pct numeric(5, 2) not null default 0 check (discount_pct >= 0 and discount_pct <= 100),
	image_url text,
	info_url text,
	active boolean not null default true,
	created_at timestamptz not null default now()
);

create table if not exists public.package_items (
	package_id uuid not null references public.packages (id) on delete cascade,
	inventory_item_id uuid not null references public.inventory_items (id) on delete restrict,
	qty integer not null check (qty > 0),
	primary key (package_id, inventory_item_id)
);

create table if not exists public.bookings (
	id uuid primary key default gen_random_uuid(),
	user_id uuid not null references auth.users (id) on delete restrict,
	start_at timestamptz not null,
	end_at timestamptz not null,
	status public.booking_status not null default 'pending',
	pricing_tier_snapshot text not null default 'Standard',
	discount_pct_snapshot numeric(5, 2) not null default 0 check (discount_pct_snapshot >= 0 and discount_pct_snapshot <= 100),
	subtotal numeric(12, 2) not null default 0 check (subtotal >= 0),
	discount_amount numeric(12, 2) not null default 0 check (discount_amount >= 0),
	total_price numeric(12, 2) not null default 0 check (total_price >= 0),
	notes text,
	created_at timestamptz not null default now(),
	constraint bookings_valid_range check (end_at >= start_at)
);

create table if not exists public.booking_items (
	id uuid primary key default gen_random_uuid(),
	booking_id uuid not null references public.bookings (id) on delete cascade,
	inventory_item_id uuid references public.inventory_items (id) on delete restrict,
	package_id uuid references public.packages (id) on delete restrict,
	item_name_snapshot text not null,
	qty integer not null check (qty > 0),
	unit_price_snapshot numeric(10, 2) not null check (unit_price_snapshot >= 0),
	line_total numeric(12, 2) not null check (line_total >= 0),
	constraint booking_items_exactly_one_target check (
		(inventory_item_id is not null)::int + (package_id is not null)::int = 1
	)
);

create index if not exists idx_bookings_range_status
	on public.bookings (start_at, end_at)
	where status = 'confirmed';

create index if not exists idx_bookings_user_id on public.bookings (user_id);
create index if not exists idx_booking_items_booking_id on public.booking_items (booking_id);
create index if not exists idx_package_items_inventory_item_id on public.package_items (inventory_item_id);
create index if not exists idx_inventory_units_item_status on public.inventory_units (inventory_item_id, status);

-- ---------------------------------------------------------------------------
-- 3. Auth Helper Functions & Triggers
-- ---------------------------------------------------------------------------
create or replace function public.is_staff_or_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
	select exists (
		select 1
		from public.profiles
		where id = auth.uid()
			and role in ('admin', 'staff')
	);
$$;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
	v_role public.user_role := 'customer';
	v_tier_id uuid;
begin
	if lower(coalesce(new.email, '')) = 'gary@companya.net' then
		v_role := 'admin';
		select id
		into v_tier_id
		from public.pricing_tiers
		where name = 'Enterprise'
		limit 1;
	end if;

	if v_tier_id is null then
		select id
		into v_tier_id
		from public.pricing_tiers
		where name = 'Standard'
		limit 1;
	end if;

	insert into public.profiles (id, email, full_name, role, pricing_tier_id)
	values (
		new.id,
		new.email,
		coalesce(new.raw_user_meta_data ->> 'full_name', split_part(new.email, '@', 1)),
		v_role,
		v_tier_id
	)
	on conflict (id) do nothing;

	return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
	after insert on auth.users
	for each row execute function public.handle_new_user();

create or replace function public.touch_updated_at()
returns trigger
language plpgsql
as $$
begin
	new.updated_at = now();
	return new;
end;
$$;

drop trigger if exists trg_profiles_updated_at on public.profiles;
create trigger trg_profiles_updated_at
	before update on public.profiles
	for each row execute function public.touch_updated_at();

drop trigger if exists trg_inventory_units_updated_at on public.inventory_units;
create trigger trg_inventory_units_updated_at
	before update on public.inventory_units
	for each row execute function public.touch_updated_at();

create or replace function public.sync_inventory_item_counts()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
	v_item_id uuid;
	v_total integer;
	v_broken integer;
begin
	for v_item_id in
		select distinct x.id
		from (
			select case when tg_op in ('INSERT', 'UPDATE') then new.inventory_item_id else null end as id
			union all
			select case when tg_op in ('UPDATE', 'DELETE') then old.inventory_item_id else null end as id
		) x
		where x.id is not null
	loop
		-- Only recalculate if the parent SKU still exists (guards cascade deletes)
		if exists (select 1 from public.inventory_items where id = v_item_id) then
			select
				count(*) filter (where status <> 'retired')::integer,
				count(*) filter (where status in ('broken', 'maintenance'))::integer
			into v_total, v_broken
			from public.inventory_units
			where inventory_item_id = v_item_id;

			update public.inventory_items
			set
				total_qty = coalesce(v_total, 0),
				broken_qty = coalesce(v_broken, 0)
			where id = v_item_id;
		end if;
	end loop;

	return coalesce(new, old);
end;
$$;

drop trigger if exists trg_sync_inventory_item_counts on public.inventory_units;
create trigger trg_sync_inventory_item_counts
	after insert or update of inventory_item_id, status or delete on public.inventory_units
	for each row execute function public.sync_inventory_item_counts();

-- ---------------------------------------------------------------------------
-- 4. Availability, Quote & Atomic Booking RPCs
-- ---------------------------------------------------------------------------
drop function if exists public.get_availability(timestamptz, timestamptz);
create or replace function public.get_availability(
	p_start_at timestamptz,
	p_end_at timestamptz,
	p_exclude_booking_id uuid default null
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
			and b.status = 'confirmed'
			and (p_exclude_booking_id is null or b.id <> p_exclude_booking_id)
			and (
				(b.start_at < p_end_at and b.end_at > p_start_at)
				or (b.start_at = b.end_at and b.start_at >= p_start_at and b.start_at <= p_end_at)
				or (p_start_at = p_end_at and p_start_at >= b.start_at and p_start_at <= b.end_at)
			)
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
			and b.status = 'confirmed'
			and (p_exclude_booking_id is null or b.id <> p_exclude_booking_id)
			and (
				(b.start_at < p_end_at and b.end_at > p_start_at)
				or (b.start_at = b.end_at and b.start_at >= p_start_at and b.start_at <= p_end_at)
				or (p_start_at = p_end_at and p_start_at >= b.start_at and p_start_at <= b.end_at)
			)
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

-- p_items JSONB format (supports multiple packages AND standalone items together):
-- [
--   { "type": "package", "id": "<package_uuid>", "qty": 1 },
--   { "type": "item", "id": "<inventory_item_uuid>", "qty": 2 }
-- ]
drop function if exists public.compute_quote(timestamptz, timestamptz, jsonb, uuid);
create or replace function public.compute_quote(
	p_start_at timestamptz,
	p_end_at timestamptz,
	p_items jsonb,
	p_user_id uuid default auth.uid(),
	p_exclude_booking_id uuid default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
	v_days integer;
	v_tier_name text := 'Standard';
	v_tier_discount numeric(5, 2) := 0;
	v_subtotal numeric(12, 2) := 0;
	v_discount_amount numeric(12, 2) := 0;
	v_total_price numeric(12, 2) := 0;
	v_elem record;
	v_type text;
	v_id uuid;
	v_qty integer;
	v_item record;
	v_pkg record;
	v_pkg_unit_price numeric(10, 2);
	v_line_total numeric(12, 2);
	v_line_items jsonb := '[]'::jsonb;
	v_shortages jsonb := '[]'::jsonb;
	v_inventory_demand jsonb := '[]'::jsonb;
	v_standalone_map jsonb := '{}'::jsonb;
	v_package_map jsonb := '{}'::jsonb;
	v_requested_map jsonb := '{}'::jsonb;
	v_pkg_item record;
	v_avail record;
	v_prev_qty integer;
	v_req_key text;
	v_req_qty integer;
	v_from_pkg_qty integer;
	v_standalone_qty integer;
begin
	if p_start_at is null or p_end_at is null or p_end_at < p_start_at then
		raise exception 'Invalid date range: end_at must be on or after start_at';
	end if;

	if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
		raise exception 'At least one item or package is required';
	end if;

	-- Minimum 1 rental day, rounded up to whole days
	v_days := greatest(1, ceil(extract(epoch from (p_end_at - p_start_at)) / 86400.0))::integer;

	-- Resolve user's pricing tier if present
	if p_user_id is not null then
		select
			coalesce(pt.name, 'Standard'),
			coalesce(pt.discount_pct, 0)
		into v_tier_name, v_tier_discount
		from public.profiles p
		left join public.pricing_tiers pt on pt.id = p.pricing_tier_id
		where p.id = p_user_id;

		if not found then
			v_tier_name := 'Standard';
			v_tier_discount := 0;
		end if;
	end if;

	-- Merge duplicate (type, id) entries before pricing & allocation
	for v_elem in
		select
			lower(coalesce(e ->> 'type', '')) as item_type,
			nullif(e ->> 'id', '')::uuid as item_id,
			sum(coalesce((e ->> 'qty')::integer, 0))::integer as qty
		from jsonb_array_elements(p_items) as e
		group by 1, 2
		order by 1 desc, 2
	loop
		v_type := v_elem.item_type;
		v_id := v_elem.item_id;
		v_qty := v_elem.qty;

		if v_id is null or v_qty <= 0 then
			raise exception 'Each line item requires a valid id and qty > 0';
		end if;

		if v_type = 'item' then
			select id, sku, name, unit_price, total_qty, active
			into v_item
			from public.inventory_items
			where id = v_id and active = true;

			if not found then
				raise exception 'Inventory item % not found or inactive', v_id;
			end if;

			v_line_total := round(v_item.unit_price * v_qty * v_days, 2);
			v_subtotal := v_subtotal + v_line_total;

			v_line_items := v_line_items || jsonb_build_object(
				'type', 'item',
				'id', v_item.id,
				'name', v_item.name,
				'sku', v_item.sku,
				'qty', v_qty,
				'days', v_days,
				'unit_price', v_item.unit_price,
				'line_total', v_line_total
			);

			v_req_key := v_item.id::text;
			v_prev_qty := coalesce((v_standalone_map ->> v_req_key)::integer, 0);
			v_standalone_map := jsonb_set(v_standalone_map, array[v_req_key], to_jsonb(v_prev_qty + v_qty));

			v_prev_qty := coalesce((v_requested_map ->> v_req_key)::integer, 0);
			v_requested_map := jsonb_set(v_requested_map, array[v_req_key], to_jsonb(v_prev_qty + v_qty));

		elsif v_type = 'package' then
			select id, sku, name, fixed_price, discount_pct, active
			into v_pkg
			from public.packages
			where id = v_id and active = true;

			if not found then
				raise exception 'Package % not found or inactive', v_id;
			end if;

			-- Effective daily package rate: fixed_price override OR discounted sum of component items
			if v_pkg.fixed_price is not null and v_pkg.fixed_price > 0 then
				v_pkg_unit_price := round(v_pkg.fixed_price, 2);
			else
				select round(
					coalesce(sum(i.unit_price * pi.qty), 0) * (1 - v_pkg.discount_pct / 100.0),
					2
				)
				into v_pkg_unit_price
				from public.package_items pi
				join public.inventory_items i on i.id = pi.inventory_item_id
				where pi.package_id = v_pkg.id;
			end if;

			v_line_total := round(v_pkg_unit_price * v_qty * v_days, 2);
			v_subtotal := v_subtotal + v_line_total;

			v_line_items := v_line_items || jsonb_build_object(
				'type', 'package',
				'id', v_pkg.id,
				'name', v_pkg.name,
				'sku', v_pkg.sku,
				'qty', v_qty,
				'days', v_days,
				'unit_price', v_pkg_unit_price,
				'pricing_mode', case when v_pkg.fixed_price is not null and v_pkg.fixed_price > 0 then 'fixed_price' else 'discounted_sum' end,
				'line_total', v_line_total
			);

			-- Expand package into underlying inventory item quantities
			for v_pkg_item in
				select pi.inventory_item_id, pi.qty
				from public.package_items pi
				where pi.package_id = v_pkg.id
			loop
				v_req_key := v_pkg_item.inventory_item_id::text;
				v_prev_qty := coalesce((v_package_map ->> v_req_key)::integer, 0);
				v_package_map := jsonb_set(
					v_package_map,
					array[v_req_key],
					to_jsonb(v_prev_qty + (v_pkg_item.qty * v_qty))
				);

				v_prev_qty := coalesce((v_requested_map ->> v_req_key)::integer, 0);
				v_requested_map := jsonb_set(
					v_requested_map,
					array[v_req_key],
					to_jsonb(v_prev_qty + (v_pkg_item.qty * v_qty))
				);
			end loop;

		else
			raise exception 'Unsupported line item type: %', v_type;
		end if;
	end loop;

	-- Check live availability across combined package + standalone inventory requirements
	for v_req_key, v_req_qty in
		select key, value::integer
		from jsonb_each_text(v_requested_map)
		order by key
	loop
		v_from_pkg_qty := coalesce((v_package_map ->> v_req_key)::integer, 0);
		v_standalone_qty := coalesce((v_standalone_map ->> v_req_key)::integer, 0);

		select *
		into v_avail
		from public.get_availability(p_start_at, p_end_at, p_exclude_booking_id)
		where inventory_item_id = v_req_key::uuid;

		if not found then
			v_inventory_demand := v_inventory_demand || jsonb_build_object(
				'inventory_item_id', v_req_key,
				'name', 'Unavailable item',
				'from_packages_qty', v_from_pkg_qty,
				'standalone_qty', v_standalone_qty,
				'total_requested_qty', v_req_qty,
				'available_qty', 0
			);
			v_shortages := v_shortages || jsonb_build_object(
				'inventory_item_id', v_req_key,
				'name', 'Unavailable item',
				'requested_qty', v_req_qty,
				'available_qty', 0
			);
		else
			v_inventory_demand := v_inventory_demand || jsonb_build_object(
				'inventory_item_id', v_avail.inventory_item_id,
				'sku', v_avail.sku,
				'name', v_avail.name,
				'from_packages_qty', v_from_pkg_qty,
				'standalone_qty', v_standalone_qty,
				'total_requested_qty', v_req_qty,
				'available_qty', v_avail.available_qty
			);

			if v_req_qty > v_avail.available_qty then
				v_shortages := v_shortages || jsonb_build_object(
					'inventory_item_id', v_avail.inventory_item_id,
					'sku', v_avail.sku,
					'name', v_avail.name,
					'requested_qty', v_req_qty,
					'available_qty', v_avail.available_qty
				);
			end if;
		end if;
	end loop;

	v_discount_amount := round(v_subtotal * (v_tier_discount / 100.0), 2);
	v_total_price := greatest(0, round(v_subtotal - v_discount_amount, 2));

	return jsonb_build_object(
		'start_at', p_start_at,
		'end_at', p_end_at,
		'days', v_days,
		'pricing_tier', v_tier_name,
		'discount_pct', v_tier_discount,
		'subtotal', v_subtotal,
		'discount_amount', v_discount_amount,
		'total_price', v_total_price,
		'line_items', v_line_items,
		'inventory_demand', v_inventory_demand,
		'availability_ok', jsonb_array_length(v_shortages) = 0,
		'shortages', v_shortages
	);
end;
$$;

create or replace function public.create_booking_atomic(
	p_start_at timestamptz,
	p_end_at timestamptz,
	p_items jsonb,
	p_notes text default null,
	p_user_id uuid default auth.uid()
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
	v_actor uuid;
	v_quote jsonb;
	v_booking_id uuid;
	v_line jsonb;
begin
	-- Prevent callers from booking on behalf of another user unless running as service_role
	if auth.role() = 'service_role' then
		v_actor := p_user_id;
	else
		v_actor := auth.uid();
	end if;

	if v_actor is null then
		raise exception 'Authentication required to create a booking';
	end if;

	-- Serialize concurrent booking writes to eliminate double-booking races
	perform pg_advisory_xact_lock(hashtext('companya_booking_lock'));

	-- Lock active inventory rows in deterministic order
	perform id
	from public.inventory_items
	where active = true
	order by id
	for update;

	v_quote := public.compute_quote(p_start_at, p_end_at, p_items, v_actor);

	if coalesce((v_quote ->> 'availability_ok')::boolean, false) is false then
		raise exception 'Insufficient inventory for selected dates: %', v_quote -> 'shortages';
	end if;

	insert into public.bookings (
		user_id,
		start_at,
		end_at,
		status,
		pricing_tier_snapshot,
		discount_pct_snapshot,
		subtotal,
		discount_amount,
		total_price,
		notes
	)
	values (
		v_actor,
		p_start_at,
		p_end_at,
		'pending',
		v_quote ->> 'pricing_tier',
		(v_quote ->> 'discount_pct')::numeric(5, 2),
		(v_quote ->> 'subtotal')::numeric(12, 2),
		(v_quote ->> 'discount_amount')::numeric(12, 2),
		(v_quote ->> 'total_price')::numeric(12, 2),
		p_notes
	)
	returning id into v_booking_id;

	for v_line in select * from jsonb_array_elements(v_quote -> 'line_items')
	loop
		insert into public.booking_items (
			booking_id,
			inventory_item_id,
			package_id,
			item_name_snapshot,
			qty,
			unit_price_snapshot,
			line_total
		)
		values (
			v_booking_id,
			case when v_line ->> 'type' = 'item' then (v_line ->> 'id')::uuid else null end,
			case when v_line ->> 'type' = 'package' then (v_line ->> 'id')::uuid else null end,
			v_line ->> 'name',
			(v_line ->> 'qty')::integer,
			(v_line ->> 'unit_price')::numeric(10, 2),
			(v_line ->> 'line_total')::numeric(12, 2)
		);
	end loop;

	return jsonb_build_object(
		'id', v_booking_id,
		'status', 'pending',
		'quote', v_quote
	);
end;
$$;

create or replace function public.update_booking_atomic(
	p_booking_id uuid,
	p_start_at timestamptz,
	p_end_at timestamptz,
	p_items jsonb,
	p_notes text default null,
	p_user_id uuid default auth.uid()
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
	v_actor uuid;
	v_booking record;
	v_quote jsonb;
	v_line jsonb;
begin
	if auth.role() = 'service_role' then
		v_actor := p_user_id;
	else
		v_actor := auth.uid();
	end if;

	if v_actor is null then
		raise exception 'Authentication required to update a booking';
	end if;

	perform pg_advisory_xact_lock(hashtext('companya_booking_lock'));

	select *
	into v_booking
	from public.bookings
	where id = p_booking_id
	for update;

	if not found then
		raise exception 'Booking not found';
	end if;

	if v_booking.user_id <> v_actor then
		raise exception 'Not authorized to update this booking';
	end if;

	if v_booking.status in ('cancelled', 'completed') then
		raise exception 'Cancelled or completed bookings cannot be updated';
	end if;

	perform id
	from public.inventory_items
	where active = true
	order by id
	for update;

	v_quote := public.compute_quote(p_start_at, p_end_at, p_items, v_actor, p_booking_id);

	if coalesce((v_quote ->> 'availability_ok')::boolean, false) is false then
		raise exception 'Insufficient inventory for selected dates: %', v_quote -> 'shortages';
	end if;

	update public.bookings
	set
		start_at = p_start_at,
		end_at = p_end_at,
		status = 'pending',
		pricing_tier_snapshot = v_quote ->> 'pricing_tier',
		discount_pct_snapshot = (v_quote ->> 'discount_pct')::numeric(5, 2),
		subtotal = (v_quote ->> 'subtotal')::numeric(12, 2),
		discount_amount = (v_quote ->> 'discount_amount')::numeric(12, 2),
		total_price = (v_quote ->> 'total_price')::numeric(12, 2),
		notes = p_notes
	where id = p_booking_id;

	delete from public.booking_items
	where booking_id = p_booking_id;

	for v_line in select * from jsonb_array_elements(v_quote -> 'line_items')
	loop
		insert into public.booking_items (
			booking_id,
			inventory_item_id,
			package_id,
			item_name_snapshot,
			qty,
			unit_price_snapshot,
			line_total
		)
		values (
			p_booking_id,
			case when v_line ->> 'type' = 'item' then (v_line ->> 'id')::uuid else null end,
			case when v_line ->> 'type' = 'package' then (v_line ->> 'id')::uuid else null end,
			v_line ->> 'name',
			(v_line ->> 'qty')::integer,
			(v_line ->> 'unit_price')::numeric(10, 2),
			(v_line ->> 'line_total')::numeric(12, 2)
		);
	end loop;

	return jsonb_build_object(
		'id', p_booking_id,
		'status', 'pending',
		'quote', v_quote
	);
end;
$$;

create or replace function public.cancel_booking(
	p_booking_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
	v_actor uuid;
	v_booking record;
begin
	v_actor := auth.uid();

	if v_actor is null and auth.role() <> 'service_role' then
		raise exception 'Authentication required to cancel a booking';
	end if;

	select *
	into v_booking
	from public.bookings
	where id = p_booking_id
	for update;

	if not found then
		raise exception 'Booking not found';
	end if;

	if auth.role() <> 'service_role' and v_booking.user_id <> v_actor and not public.is_staff_or_admin() then
		raise exception 'Not authorized to cancel this booking';
	end if;

	if v_booking.status = 'completed' then
		raise exception 'Completed bookings cannot be cancelled';
	end if;

	update public.bookings
	set status = 'cancelled'
	where id = p_booking_id;

	return jsonb_build_object(
		'id', p_booking_id,
		'status', 'cancelled'
	);
end;
$$;

create or replace function public.confirm_booking_atomic(
	p_booking_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
	v_booking record;
	v_req record;
	v_avail record;
	v_shortages jsonb := '[]'::jsonb;
begin
	if auth.role() <> 'service_role' and not public.is_staff_or_admin() then
		raise exception 'Not authorized to confirm bookings';
	end if;

	perform pg_advisory_xact_lock(hashtext('companya_booking_lock'));

	select *
	into v_booking
	from public.bookings
	where id = p_booking_id
	for update;

	if not found then
		raise exception 'Booking not found';
	end if;

	if v_booking.status = 'confirmed' then
		return jsonb_build_object('id', p_booking_id, 'status', 'confirmed');
	end if;

	perform id
	from public.inventory_items
	where active = true
	order by id
	for update;

	for v_req in
		with demand as (
			select bi.inventory_item_id, bi.qty
			from public.booking_items bi
			where bi.booking_id = p_booking_id
				and bi.inventory_item_id is not null
			union all
			select pi.inventory_item_id, (bi.qty * pi.qty)::integer as qty
			from public.booking_items bi
			join public.package_items pi on pi.package_id = bi.package_id
			where bi.booking_id = p_booking_id
				and bi.package_id is not null
		)
		select
			d.inventory_item_id,
			sum(d.qty)::integer as requested_qty
		from demand d
		group by d.inventory_item_id
	loop
		select *
		into v_avail
		from public.get_availability(v_booking.start_at, v_booking.end_at, p_booking_id)
		where inventory_item_id = v_req.inventory_item_id;

		if not found then
			v_shortages := v_shortages || jsonb_build_object(
				'inventory_item_id', v_req.inventory_item_id,
				'name', 'Unavailable item',
				'requested_qty', v_req.requested_qty,
				'available_qty', 0
			);
		elsif v_req.requested_qty > v_avail.available_qty then
			v_shortages := v_shortages || jsonb_build_object(
				'inventory_item_id', v_avail.inventory_item_id,
				'name', v_avail.name,
				'requested_qty', v_req.requested_qty,
				'available_qty', v_avail.available_qty
			);
		end if;
	end loop;

	if jsonb_array_length(v_shortages) > 0 then
		raise exception 'Insufficient inventory to confirm booking: %', v_shortages;
	end if;

	update public.bookings
	set status = 'confirmed'
	where id = p_booking_id;

	return jsonb_build_object(
		'id', p_booking_id,
		'status', 'confirmed'
	);
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Schema/Table Privileges & Row-Level Security (RLS)
-- ---------------------------------------------------------------------------
grant usage on schema public to anon, authenticated;

grant select on table public.pricing_tiers to anon, authenticated;
-- Column-level grant hides retail_price from unauthenticated (anon) PostgREST queries
grant select (id, sku, name, description, total_qty, broken_qty, issue_description, unit_price, image_url, info_url, active, created_at) on table public.inventory_items to anon;
grant select on table public.inventory_items to authenticated;
grant select on table public.packages to anon, authenticated;
grant select on table public.package_items to anon, authenticated;

grant insert, update, delete on table public.pricing_tiers to authenticated;
grant insert, update, delete on table public.inventory_items to authenticated;
grant select, insert, update, delete on table public.inventory_units to authenticated;
grant insert, update, delete on table public.packages to authenticated;
grant insert, update, delete on table public.package_items to authenticated;

grant select, update on table public.profiles to authenticated;
grant select, insert, update on table public.bookings to authenticated;
grant select, insert on table public.booking_items to authenticated;

alter table public.pricing_tiers enable row level security;
alter table public.profiles enable row level security;
alter table public.inventory_items enable row level security;
alter table public.inventory_units enable row level security;
alter table public.packages enable row level security;
alter table public.package_items enable row level security;
alter table public.bookings enable row level security;
alter table public.booking_items enable row level security;

-- pricing_tiers: public read, staff/admin manage
drop policy if exists "pricing_tiers_select_public" on public.pricing_tiers;
create policy "pricing_tiers_select_public"
	on public.pricing_tiers for select
	to anon, authenticated
	using (true);

drop policy if exists "pricing_tiers_manage_staff" on public.pricing_tiers;
create policy "pricing_tiers_manage_staff"
	on public.pricing_tiers for all
	to authenticated
	using (public.is_staff_or_admin())
	with check (public.is_staff_or_admin());

-- profiles: users read own profile; staff/admin manage all
drop policy if exists "profiles_select_own_or_staff" on public.profiles;
create policy "profiles_select_own_or_staff"
	on public.profiles for select
	to authenticated
	using (id = auth.uid() or public.is_staff_or_admin());

drop policy if exists "profiles_update_staff" on public.profiles;
create policy "profiles_update_staff"
	on public.profiles for update
	to authenticated
	using (public.is_staff_or_admin())
	with check (public.is_staff_or_admin());

-- inventory_items: public read active items, staff/admin manage all
drop policy if exists "inventory_items_select_public" on public.inventory_items;
create policy "inventory_items_select_public"
	on public.inventory_items for select
	to anon, authenticated
	using (active = true or public.is_staff_or_admin());

drop policy if exists "inventory_items_manage_staff" on public.inventory_items;
create policy "inventory_items_manage_staff"
	on public.inventory_items for all
	to authenticated
	using (public.is_staff_or_admin())
	with check (public.is_staff_or_admin());

-- inventory_units: internal asset tags, QR records, and issue notes are staff/admin only
drop policy if exists "inventory_units_manage_staff" on public.inventory_units;
create policy "inventory_units_manage_staff"
	on public.inventory_units for all
	to authenticated
	using (public.is_staff_or_admin())
	with check (public.is_staff_or_admin());

-- packages: public read active packages, staff/admin manage all
drop policy if exists "packages_select_public" on public.packages;
create policy "packages_select_public"
	on public.packages for select
	to anon, authenticated
	using (active = true or public.is_staff_or_admin());

drop policy if exists "packages_manage_staff" on public.packages;
create policy "packages_manage_staff"
	on public.packages for all
	to authenticated
	using (public.is_staff_or_admin())
	with check (public.is_staff_or_admin());

-- package_items: public read for active packages only, staff/admin manage all
drop policy if exists "package_items_select_public" on public.package_items;
create policy "package_items_select_public"
	on public.package_items for select
	to anon, authenticated
	using (
		exists (
			select 1
			from public.packages p
			where p.id = package_items.package_id
				and p.active = true
		)
		or public.is_staff_or_admin()
	);

drop policy if exists "package_items_manage_staff" on public.package_items;
create policy "package_items_manage_staff"
	on public.package_items for all
	to authenticated
	using (public.is_staff_or_admin())
	with check (public.is_staff_or_admin());

-- bookings: customers read/create own bookings; staff/admin manage all
drop policy if exists "bookings_select_own_or_staff" on public.bookings;
create policy "bookings_select_own_or_staff"
	on public.bookings for select
	to authenticated
	using (user_id = auth.uid() or public.is_staff_or_admin());

drop policy if exists "bookings_insert_own" on public.bookings;
create policy "bookings_insert_own"
	on public.bookings for insert
	to authenticated
	with check (user_id = auth.uid());

drop policy if exists "bookings_manage_staff" on public.bookings;
create policy "bookings_manage_staff"
	on public.bookings for update
	to authenticated
	using (public.is_staff_or_admin())
	with check (public.is_staff_or_admin());

-- booking_items: readable if parent booking is readable; insert own via booking
drop policy if exists "booking_items_select_own_or_staff" on public.booking_items;
create policy "booking_items_select_own_or_staff"
	on public.booking_items for select
	to authenticated
	using (
		exists (
			select 1 from public.bookings b
			where b.id = booking_items.booking_id
				and (b.user_id = auth.uid() or public.is_staff_or_admin())
		)
	);

drop policy if exists "booking_items_insert_own" on public.booking_items;
create policy "booking_items_insert_own"
	on public.booking_items for insert
	to authenticated
	with check (
		exists (
			select 1 from public.bookings b
			where b.id = booking_items.booking_id
				and b.user_id = auth.uid()
		)
	);

-- Function execution privileges
grant execute on function public.is_staff_or_admin() to authenticated;
grant execute on function public.get_availability(timestamptz, timestamptz, uuid) to anon, authenticated;
grant execute on function public.compute_quote(timestamptz, timestamptz, jsonb, uuid, uuid) to anon, authenticated;
grant execute on function public.create_booking_atomic(timestamptz, timestamptz, jsonb, text, uuid) to authenticated, service_role;
grant execute on function public.update_booking_atomic(uuid, timestamptz, timestamptz, jsonb, text, uuid) to authenticated, service_role;
grant execute on function public.cancel_booking(uuid) to authenticated, service_role;
grant execute on function public.confirm_booking_atomic(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 6. Storage Bucket & Policies (catalog-media)
-- Folder convention:
--   items/images/, items/docs/, packages/images/, packages/docs/
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('catalog-media', 'catalog-media', true)
on conflict (id) do nothing;

drop policy if exists "catalog_media_select_public" on storage.objects;
create policy "catalog_media_select_public"
	on storage.objects for select
	to anon, authenticated
	using (bucket_id = 'catalog-media');

drop policy if exists "catalog_media_insert_staff" on storage.objects;
create policy "catalog_media_insert_staff"
	on storage.objects for insert
	to authenticated
	with check (bucket_id = 'catalog-media' and public.is_staff_or_admin());

drop policy if exists "catalog_media_update_staff" on storage.objects;
create policy "catalog_media_update_staff"
	on storage.objects for update
	to authenticated
	using (bucket_id = 'catalog-media' and public.is_staff_or_admin())
	with check (bucket_id = 'catalog-media' and public.is_staff_or_admin());

drop policy if exists "catalog_media_delete_staff" on storage.objects;
create policy "catalog_media_delete_staff"
	on storage.objects for delete
	to authenticated
	using (bucket_id = 'catalog-media' and public.is_staff_or_admin());
