create table if not exists public.sku_categories (
	code text primary key check (code ~ '^[A-Z0-9]{3}$'),
	label text not null,
	sort_order integer not null default 100,
	created_at timestamptz not null default now()
);

create table if not exists public.sku_subcategories (
	category_code text not null references public.sku_categories(code) on update cascade on delete cascade,
	code text not null check (code ~ '^[A-Z0-9]{3}$'),
	label text not null,
	sort_order integer not null default 100,
	created_at timestamptz not null default now(),
	primary key (category_code, code)
);

create index if not exists idx_sku_subcategories_category_sort
	on public.sku_subcategories (category_code, sort_order, code);

alter table public.sku_categories enable row level security;
alter table public.sku_subcategories enable row level security;

drop policy if exists "sku_categories_select_public" on public.sku_categories;
create policy "sku_categories_select_public"
	on public.sku_categories for select
	to anon, authenticated
	using (true);

drop policy if exists "sku_categories_insert_admin" on public.sku_categories;
create policy "sku_categories_insert_admin"
	on public.sku_categories for insert
	to authenticated
	with check (
		exists (
			select 1
			from public.profiles p
			where p.id = auth.uid()
				and p.role = 'admin'
		)
	);

drop policy if exists "sku_categories_update_admin" on public.sku_categories;
create policy "sku_categories_update_admin"
	on public.sku_categories for update
	to authenticated
	using (
		exists (
			select 1
			from public.profiles p
			where p.id = auth.uid()
				and p.role = 'admin'
		)
	)
	with check (
		exists (
			select 1
			from public.profiles p
			where p.id = auth.uid()
				and p.role = 'admin'
		)
	);

drop policy if exists "sku_categories_delete_admin" on public.sku_categories;
create policy "sku_categories_delete_admin"
	on public.sku_categories for delete
	to authenticated
	using (
		exists (
			select 1
			from public.profiles p
			where p.id = auth.uid()
				and p.role = 'admin'
		)
	);

drop policy if exists "sku_subcategories_select_public" on public.sku_subcategories;
create policy "sku_subcategories_select_public"
	on public.sku_subcategories for select
	to anon, authenticated
	using (true);

drop policy if exists "sku_subcategories_insert_admin" on public.sku_subcategories;
create policy "sku_subcategories_insert_admin"
	on public.sku_subcategories for insert
	to authenticated
	with check (
		exists (
			select 1
			from public.profiles p
			where p.id = auth.uid()
				and p.role = 'admin'
		)
	);

drop policy if exists "sku_subcategories_update_admin" on public.sku_subcategories;
create policy "sku_subcategories_update_admin"
	on public.sku_subcategories for update
	to authenticated
	using (
		exists (
			select 1
			from public.profiles p
			where p.id = auth.uid()
				and p.role = 'admin'
		)
	)
	with check (
		exists (
			select 1
			from public.profiles p
			where p.id = auth.uid()
				and p.role = 'admin'
		)
	);

drop policy if exists "sku_subcategories_delete_admin" on public.sku_subcategories;
create policy "sku_subcategories_delete_admin"
	on public.sku_subcategories for delete
	to authenticated
	using (
		exists (
			select 1
			from public.profiles p
			where p.id = auth.uid()
				and p.role = 'admin'
		)
	);

grant select on public.sku_categories, public.sku_subcategories to anon, authenticated;
grant insert, update, delete on public.sku_categories, public.sku_subcategories to authenticated;

insert into public.sku_categories (code, label, sort_order)
values
	('AUD', 'Audio', 10),
	('MIC', 'Microphones', 20),
	('LGT', 'Lighting', 30),
	('VID', 'Video', 40),
	('PWR', 'Power', 50),
	('STG', 'Staging', 60),
	('CAB', 'Cables', 70),
	('GEN', 'General', 80)
on conflict (code) do nothing;

insert into public.sku_categories (code, label, sort_order)
select distinct parsed.category_code, parsed.category_code, 100
from (
	select left(upper(regexp_replace(sku, '[^A-Za-z0-9]', '', 'g')), 3) as category_code,
		upper(regexp_replace(sku, '[^A-Za-z0-9]', '', 'g')) as normalized_sku
	from public.inventory_items
) parsed
where length(parsed.normalized_sku) >= 3
on conflict (code) do nothing;

insert into public.sku_subcategories (category_code, code, label, sort_order)
values
	('AUD', 'SPK', 'Speakers', 10),
	('AUD', 'MIX', 'Mixers', 20),
	('AUD', 'STN', 'Stands', 30),
	('AUD', 'SUB', 'Subwoofers', 40),
	('AUD', 'MON', 'Monitors', 50),
	('AUD', 'AMP', 'Amplifiers', 60),
	('AUD', 'DSP', 'Processors', 70),
	('AUD', 'DIA', 'Direct Boxes', 80),
	('AUD', 'ACC', 'Accessories', 90),
	('AUD', 'CON', 'Consoles', 100),
	('AUD', 'MNT', 'Mounts', 110),
	('AUD', 'RCK', 'Racks', 120),
	('AUD', 'MIC', 'Microphones', 130),
	('AUD', 'CAB', 'Cables', 140),
	('AUD', 'GEN', 'General', 150)
on conflict (category_code, code) do nothing;

insert into public.sku_subcategories (category_code, code, label, sort_order)
select distinct parsed.category_code, parsed.subcategory_code, parsed.subcategory_code, 100
from (
	select
		left(normalized_sku, 3) as category_code,
		substr(normalized_sku, 4, 3) as subcategory_code,
		normalized_sku
	from (
		select upper(regexp_replace(sku, '[^A-Za-z0-9]', '', 'g')) as normalized_sku
		from public.inventory_items
	) normalized
) parsed
where length(parsed.normalized_sku) >= 6
on conflict (category_code, code) do nothing;
