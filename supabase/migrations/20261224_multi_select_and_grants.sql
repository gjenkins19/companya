-- Company A, LLC — Incremental Migration (2026-12-24)
-- Safe and idempotent: run in Supabase SQL Editor on an existing database.
-- 1. Ensures explicit schema/table GRANTs and RLS policies for catalog reads (anon + authenticated).
-- 2. Updates compute_quote to return combined inventory_demand across packages + standalone items.

-- ---------------------------------------------------------------------------
-- 1. Explicit Schema & Table Privileges
-- ---------------------------------------------------------------------------
grant usage on schema public to anon, authenticated;

grant select on table public.pricing_tiers to anon, authenticated;
grant select on table public.inventory_items to anon, authenticated;
grant select on table public.packages to anon, authenticated;
grant select on table public.package_items to anon, authenticated;

grant select on table public.profiles to authenticated;
grant select, insert on table public.bookings to authenticated;
grant select, insert on table public.booking_items to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Tighten package_items public read policy to active packages (or staff/admin)
-- ---------------------------------------------------------------------------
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

-- ---------------------------------------------------------------------------
-- 3. Enhanced compute_quote with combined package + standalone demand breakdown
-- ---------------------------------------------------------------------------
create or replace function public.compute_quote(
	p_start_at timestamptz,
	p_end_at timestamptz,
	p_items jsonb,
	p_user_id uuid default auth.uid()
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
	if p_start_at is null or p_end_at is null or p_end_at <= p_start_at then
		raise exception 'Invalid date range: end_at must be after start_at';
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
			select id, name, fixed_price, discount_pct, active
			into v_pkg
			from public.packages
			where id = v_id and active = true;

			if not found then
				raise exception 'Package % not found or inactive', v_id;
			end if;

			-- Effective daily package rate: fixed_price override OR discounted sum of component items
			if v_pkg.fixed_price is not null then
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
				'qty', v_qty,
				'days', v_days,
				'unit_price', v_pkg_unit_price,
				'pricing_mode', case when v_pkg.fixed_price is not null then 'fixed_price' else 'discounted_sum' end,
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
		from public.get_availability(p_start_at, p_end_at)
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

grant execute on function public.is_staff_or_admin() to authenticated;
grant execute on function public.get_availability(timestamptz, timestamptz) to anon, authenticated;
grant execute on function public.compute_quote(timestamptz, timestamptz, jsonb, uuid) to anon, authenticated;
grant execute on function public.create_booking_atomic(timestamptz, timestamptz, jsonb, text, uuid) to authenticated, service_role;
