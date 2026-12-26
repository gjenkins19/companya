import { json } from '@sveltejs/kit';
import type { RequestHandler } from './$types';
import { createSupabaseServerClient, extractBearerToken } from '$lib/supabaseServer';
import { normalizeAndMergeLineItems } from '$lib/pricing';

const UUID_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function mapBookingErrorStatus(message: string): number {
	const lower = message.toLowerCase();
	if (lower.includes('not authorized') || lower.includes('forbidden')) return 403;
	if (lower.includes('not found')) return 404;
	if (lower.includes('insufficient inventory')) return 409;
	return 400;
}

export const PATCH: RequestHandler = async ({ params, request }) => {
	const bookingId = params.id?.trim() ?? '';
	if (!UUID_REGEX.test(bookingId)) {
		return json({ error: 'Valid booking ID is required.' }, { status: 400 });
	}

	const token = extractBearerToken(request);
	if (!token) {
		return json({ error: 'Please sign in before updating a booking.' }, { status: 401 });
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
	const items = normalizeAndMergeLineItems(body.items);

	if (!startAt || !endAt || Number.isNaN(Date.parse(startAt)) || Number.isNaN(Date.parse(endAt))) {
		return json({ error: 'Valid ISO start_at and end_at timestamps are required.' }, { status: 400 });
	}

	if (Date.parse(endAt) < Date.parse(startAt)) {
		return json({ error: 'end_at must be on or after start_at.' }, { status: 400 });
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

		const { data, error } = await supabase.rpc('update_booking_atomic', {
			p_booking_id: bookingId,
			p_start_at: startAt,
			p_end_at: endAt,
			p_items: items,
			p_notes: notes || null,
			p_user_id: userData.user.id
		});

		if (error) {
			return json({ error: error.message }, { status: mapBookingErrorStatus(error.message) });
		}

		return json(data, { status: 200 });
	} catch (err) {
		const message = err instanceof Error ? err.message : 'Unable to update booking.';
		return json({ error: message }, { status: 500 });
	}
};

export const DELETE: RequestHandler = async ({ params, request }) => {
	const bookingId = params.id?.trim() ?? '';
	if (!UUID_REGEX.test(bookingId)) {
		return json({ error: 'Valid booking ID is required.' }, { status: 400 });
	}

	const token = extractBearerToken(request);
	if (!token) {
		return json({ error: 'Please sign in before cancelling a booking.' }, { status: 401 });
	}

	try {
		const supabase = createSupabaseServerClient(token);
		const { data: userData, error: userError } = await supabase.auth.getUser(token);
		if (userError || !userData.user) {
			return json({ error: 'Invalid or expired session. Please sign in again.' }, { status: 401 });
		}

		const { data, error } = await supabase.rpc('cancel_booking', {
			p_booking_id: bookingId
		});

		if (error) {
			return json({ error: error.message }, { status: mapBookingErrorStatus(error.message) });
		}

		return json(data, { status: 200 });
	} catch (err) {
		const message = err instanceof Error ? err.message : 'Unable to cancel booking.';
		return json({ error: message }, { status: 500 });
	}
};
