import { json } from '@sveltejs/kit';
import type { RequestHandler } from './$types';
import { createSupabaseServerClient, extractBearerToken } from '$lib/supabaseServer';
import type { RequestedLineItem } from '$lib/types';

function normalizeItems(raw: unknown): RequestedLineItem[] {
	if (!Array.isArray(raw)) return [];
	return raw
		.filter(
			(entry): entry is Record<string, unknown> =>
				typeof entry === 'object' && entry !== null
		)
		.map((entry) => ({
			type: entry.type === 'package' ? ('package' as const) : ('item' as const),
			id: typeof entry.id === 'string' ? entry.id.trim() : '',
			qty: Math.floor(Number(entry.qty ?? 0))
		}))
		.filter((entry) => entry.id.length > 0 && Number.isFinite(entry.qty) && entry.qty > 0);
}

export const GET: RequestHandler = async ({ request }) => {
	const token = extractBearerToken(request);
	if (!token) {
		return json({ error: 'Authentication required.' }, { status: 401 });
	}

	try {
		const supabase = createSupabaseServerClient(token);
		const { data: userData, error: userError } = await supabase.auth.getUser(token);
		if (userError || !userData.user) {
			return json({ error: 'Invalid or expired session.' }, { status: 401 });
		}

		const { data, error } = await supabase
			.from('bookings')
			.select(
				'id, start_at, end_at, status, pricing_tier_snapshot, discount_pct_snapshot, subtotal, discount_amount, total_price, notes, created_at, booking_items(id, item_name_snapshot, qty, unit_price_snapshot, line_total)'
			)
			.order('created_at', { ascending: false })
			.limit(25);

		if (error) {
			return json({ error: error.message }, { status: 400 });
		}

		return json({ bookings: data ?? [] });
	} catch (err) {
		const message = err instanceof Error ? err.message : 'Unable to load bookings.';
		return json({ error: message }, { status: 500 });
	}
};

export const POST: RequestHandler = async ({ request }) => {
	const token = extractBearerToken(request);
	if (!token) {
		return json({ error: 'Please sign in before submitting a booking.' }, { status: 401 });
	}

	let body: Record<string, unknown>;
	try {
		body = await request.json();
	} catch {
		return json({ error: 'Invalid JSON request body.' }, { status: 400 });
	}

	const startAt = typeof body.start_at === 'string' ? body.start_at.trim() : '';
	const endAt = typeof body.end_at === 'string' ? body.end_at.trim() : '';
	const notes = typeof body.notes === 'string' ? body.notes.trim().slice(0, 1000) : null;
	const items = normalizeItems(body.items);

	if (!startAt || !endAt || Number.isNaN(Date.parse(startAt)) || Number.isNaN(Date.parse(endAt))) {
		return json({ error: 'Valid ISO start_at and end_at timestamps are required.' }, { status: 400 });
	}

	if (Date.parse(endAt) <= Date.parse(startAt)) {
		return json({ error: 'end_at must be later than start_at.' }, { status: 400 });
	}

	if (items.length === 0) {
		return json({ error: 'Select at least one item or package with qty > 0.' }, { status: 400 });
	}

	try {
		const supabase = createSupabaseServerClient(token);
		const { data: userData, error: userError } = await supabase.auth.getUser(token);
		if (userError || !userData.user) {
			return json({ error: 'Invalid or expired session. Please sign in again.' }, { status: 401 });
		}

		const { data, error } = await supabase.rpc('create_booking_atomic', {
			p_start_at: startAt,
			p_end_at: endAt,
			p_items: items,
			p_notes: notes || null,
			p_user_id: userData.user.id
		});

		if (error) {
			const isConflict = error.message.toLowerCase().includes('insufficient inventory');
			return json({ error: error.message }, { status: isConflict ? 409 : 400 });
		}

		return json(data, { status: 201 });
	} catch (err) {
		const message = err instanceof Error ? err.message : 'Unable to create booking.';
		return json({ error: message }, { status: 500 });
	}
};
