-- Company A, LLC — Sample Seed Data
-- Run this AFTER supabase/migrations/20261225000000_init_schema.sql (automatically run by `supabase db reset --remote`).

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
insert into public.inventory_items (sku, name, description, total_qty, broken_qty, retail_price, unit_price, image_url, info_url, active)
values
	('AV-PROJ-4K', '4K Laser Projector', '6,000-lumen laser projector with HDMI & SDI inputs.', 6, 0, null, 175.00, null, null, true),
	('AV-SCRN-120', '120" Fast-Fold Screen', 'Portable front/rear projection screen with frame kit.', 4, 0, null, 85.00, null, null, true),
	('AUD-SPK-12', 'Powered PA Speaker (12")', 'Active 1,000W speaker with tripod stand and XLR cable.', 12, 0, null, 55.00, null, null, true),
	('AUD-MIC-WL', 'Wireless Handheld Mic Kit', 'Dual-channel UHF receiver with two handheld mics.', 8, 0, null, 65.00, null, null, true),
	('PWR-DIST-20', '20A Power Distribution Box', 'Portable event power distro with surge protection.', 10, 0, null, 40.00, null, null, true),
	('LGT-LED-BAR', 'LED Uplight Bar', 'RGBWA+UV battery-powered wireless uplight.', 16, 0, null, 25.00, null, null, true),
	(
		'AUD-SPK-CP12',
		'QSC CP12 Loudspeaker',
		'QSC CP12 Loudspeaker',
		5,
		0,
		649.99,
		32.50,
		'https://www.qscaudio.com/uploads/pics/cp12_carousel1_01.png',
		'https://www.qscaudio.com/solutions-products/loudspeakers/portable/powered/portable-pa/cp-series/cp12/',
		true
	),
	(
		'AUD-SPK-K12.2',
		'QSC K12.2 Loudspeaker',
		'QSC K12.2 Loudspeaker',
		4,
		0,
		899.99,
		45.00,
		'https://www.qscaudio.com/fileadmin/images/hero/rebrand2024/spk/k2/K12_2_Hero_Angles_01_1250x615.png',
		'https://www.qscaudio.com/solutions-products/loudspeakers/portable/powered/portable-pa/k2-series/k122/',
		true
	),
	(
		'AUD-SPK-KS118',
		'QSC KS118 Sub Woofer',
		'QSC KS118 Sub Woofer',
		8,
		0,
		2199.99,
		110.00,
		'https://www.qscaudio.com/uploads/pics/01_01.png',
		'https://www.qscaudio.com/products-solutions/loudspeakers/portable/powered/subwoofers/ks-series/ks118/',
		true
	),
	(
		'AUD-MIX-UI24R',
		'Soundcraft Ui24R 24-Channel Digital Mixer',
		'Rack-mountable 24-channel remote-controlled digital mixer and multi-track USB recorder with 20 Studer mic preamps and dual-band Wi-Fi.',
		1,
		0,
		1499.00,
		74.95,
		null,
		'https://www.soundcraft.com/en-US/products/ui24r',
		true
	),
	(
		'AUD-MIX-UI12',
		'Soundcraft Ui12 12-Channel Digital Mixer',
		'Compact 12-channel remote-controlled digital mixer with built-in Wi-Fi, 4 XLR/TRS combo inputs, 4 XLR mic inputs, Lexicon FX, and dbx feedback suppression.',
		1,
		0,
		489.00,
		24.45,
		null,
		'https://www.harmanaudio.com/Ui12.html',
		true
	),
	(
		'AUD-MIX-LV7',
		'Harbinger LV7 7-Channel Analog Mixer with Bluetooth',
		'Compact 7-channel analog mixer with Bluetooth audio streaming.',
		1,
		0,
		99.99,
		5.00,
		null,
		'https://harbingeraudio.com/dp/lv7-7-channel-mixer-with-bluetooth/',
		true
	),
	(
		'AUD-MIX-LV12',
		'Harbinger LV12 12-Channel Analog Mixer with Bluetooth',
		'12-channel analog mixer with Bluetooth audio streaming.',
		1,
		0,
		199.99,
		10.00,
		null,
		'https://harbingeraudio.com/dp/lv12-12-channel-mixer-with-bluetooth/',
		true
	),
	(
		'AUD-MIX-SQ5',
		'Allen & Heath SQ-5 48-Channel Digital Mixer',
		'48-channel 96kHz digital mixer with motorized faders and onboard mic preamps.',
		1,
		0,
		3799.00,
		189.95,
		null,
		'https://www.allen-heath.com/hardware/sq/sq-5/',
		true
	),
	(
		'AUD-STN-SPS502',
		'Proline SPS502 Speaker Stand 2-Pack with Carry Bag',
		'Pair of steel tripod speaker stands with aluminum center shafts, 120 lb capacity per stand, 3.5'' to 6'' adjustable height (11 locking-pin holes), and padded carry bag.',
		1,
		0,
		159.99,
		8.00,
		null,
		'https://prolinestands.com/sps502-speaker-stand-two-pack/',
		true
	),
	(
		'AUD-STN-GFWID',
		'Gator Frameworks GFW-ID-SPKR ID Series Lift-Assisted Speaker Stand',
		'Lightweight 13 lb aluminum tripod speaker stand (60 lb capacity) with Lift-EEZ piston assist, 48"–75" height adjustment, leveling third leg for uneven surfaces, and 35mm sliding adapter.',
		1,
		0,
		219.99,
		11.00,
		null,
		'https://gatorco.com/product/gfw-id-spkr/',
		true
	)
on conflict (sku) do update set
	name = excluded.name,
	description = excluded.description,
	total_qty = excluded.total_qty,
	broken_qty = excluded.broken_qty,
	retail_price = excluded.retail_price,
	unit_price = excluded.unit_price,
	image_url = excluded.image_url,
	info_url = excluded.info_url,
	active = excluded.active;

-- Configured Packages
-- Note: fixed_price = NULL uses discounted sum of underlying items (discount_pct).
--       fixed_price != NULL overrides the sum with a flat daily rate.
insert into public.packages (sku, name, description, fixed_price, discount_pct, active)
values
	(
		'PKG-CONF-START',
		'Conference Room Starter',
		'4K projector, 120" screen, 2 PA speakers, and dual wireless mic kit.',
		null,
		12.00,
		true
	),
	(
		'PKG-KEYNOTE',
		'Keynote Stage Bundle',
		'Flat-rate stage package with projection, sound, power, and accent lighting.',
		475.00,
		0.00,
		true
	),
	(
		'PKG-LGT-AMB',
		'Ambient Lighting Kit',
		'Set of 4 battery-powered wireless LED uplight bars with power distro.',
		null,
		15.00,
		true
	)
on conflict (name) do update set
	sku = excluded.sku,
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

-- Serialized Physical Units (idempotent backfill matching seeded total_qty / broken_qty)
-- Note: insert into inventory_units fires trg_sync_inventory_item_counts, which keeps
-- parent inventory_items.total_qty and broken_qty in sync automatically.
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
		order by sku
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
			)
			on conflict (asset_tag) do nothing;

			v_seq := v_seq + 1;
		end loop;
	end loop;
end $$;
