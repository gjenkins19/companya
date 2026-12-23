-- Company A, LLC — Sample Seed Data
-- Run this AFTER supabase/schema.sql in the Supabase SQL Editor.

-- Pricing Tiers
insert into public.pricing_tiers (name, discount_pct, description)
values
	('Standard', 0.00, 'Default retail pricing for standard bookings.'),
	('Partner', 10.00, 'Preferred rate for repeat commercial partners.'),
	('Enterprise', 20.00, 'Volume agreement pricing for enterprise accounts.')
on conflict (name) do update set
	discount_pct = excluded.discount_pct,
	description = excluded.description;

-- Inventory Items
insert into public.inventory_items (sku, name, description, total_qty, unit_price, active)
values
	('AV-PROJ-4K', '4K Laser Projector', '6,000-lumen laser projector with HDMI & SDI inputs.', 6, 175.00, true),
	('AV-SCRN-120', '120" Fast-Fold Screen', 'Portable front/rear projection screen with frame kit.', 4, 85.00, true),
	('AUD-SPK-12', 'Powered PA Speaker (12")', 'Active 1,000W speaker with tripod stand and XLR cable.', 12, 55.00, true),
	('AUD-MIC-WL', 'Wireless Handheld Mic Kit', 'Dual-channel UHF receiver with two handheld mics.', 8, 65.00, true),
	('PWR-DIST-20', '20A Power Distribution Box', 'Portable event power distro with surge protection.', 10, 40.00, true),
	('LGT-LED-BAR', 'LED Uplight Bar', 'RGBWA+UV battery-powered wireless uplight.', 16, 25.00, true)
on conflict (sku) do update set
	name = excluded.name,
	description = excluded.description,
	total_qty = excluded.total_qty,
	unit_price = excluded.unit_price,
	active = excluded.active;

-- Configured Packages
-- Note: fixed_price = NULL uses discounted sum of underlying items (discount_pct).
--       fixed_price != NULL overrides the sum with a flat daily rate.
insert into public.packages (name, description, fixed_price, discount_pct, active)
values
	(
		'Conference Room Starter',
		'4K projector, 120" screen, 2 PA speakers, and dual wireless mic kit.',
		null,
		12.00,
		true
	),
	(
		'Keynote Stage Bundle',
		'Flat-rate stage package with projection, sound, power, and accent lighting.',
		475.00,
		0.00,
		true
	),
	(
		'Ambient Lighting Kit',
		'Set of 4 battery-powered wireless LED uplight bars with power distro.',
		null,
		15.00,
		true
	)
on conflict (name) do update set
	description = excluded.description,
	fixed_price = excluded.fixed_price,
	discount_pct = excluded.discount_pct,
	active = excluded.active;

-- Package Contents
insert into public.package_items (package_id, inventory_item_id, qty)
select p.id, i.id, v.qty
from (values
	('Conference Room Starter', 'AV-PROJ-4K', 1),
	('Conference Room Starter', 'AV-SCRN-120', 1),
	('Conference Room Starter', 'AUD-SPK-12', 2),
	('Conference Room Starter', 'AUD-MIC-WL', 1),

	('Keynote Stage Bundle', 'AV-PROJ-4K', 1),
	('Keynote Stage Bundle', 'AV-SCRN-120', 1),
	('Keynote Stage Bundle', 'AUD-SPK-12', 2),
	('Keynote Stage Bundle', 'AUD-MIC-WL', 2),
	('Keynote Stage Bundle', 'PWR-DIST-20', 1),
	('Keynote Stage Bundle', 'LGT-LED-BAR', 4),

	('Ambient Lighting Kit', 'LGT-LED-BAR', 4),
	('Ambient Lighting Kit', 'PWR-DIST-20', 1)
) as v(package_name, item_sku, qty)
join public.packages p on p.name = v.package_name
join public.inventory_items i on i.sku = v.item_sku
on conflict (package_id, inventory_item_id) do update set
	qty = excluded.qty;
