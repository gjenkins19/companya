import { json } from '@sveltejs/kit';
import type { RequestHandler } from './$types';
import { createSupabaseServerClient, extractBearerToken } from '$lib/supabaseServer';
import { normalizeAndMergeLineItems } from '$lib/pricing';

const UUID_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export const POST: RequestHandler = async ({ request }) => {
	let body: Record<string, unknown>;
	try {
		body = await request.json();
	} catch {
		return json({ error: 'Invalid JSON request body.' }, { status: 400 });
	}

	const startAt = typeof body.start_at === 'string' ? body.start_at.trim() : '';
	const endAt = typeof body.end_at === 'string' ? body.end_at.trim() : '';
	const items = normalizeAndMergeLineItems(body.items);

	const rawExcludeId =
		typeof body.exclude_booking_id === 'string'
			? body.exclude_booking_id.trim()
			: typeof body.excludeBookingId === 'string'
				? body.excludeBookingId.trim()
				: '';
	const requestedExcludeId = UUID_REGEX.test(rawExcludeId) ? rawExcludeId : null;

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
		const token = extractBearerToken(request);
		const supabase = createSupabaseServerClient(token);

		let userId: string | null = null;
		if (token) {
			const { data: userData } = await supabase.auth.getUser(token);
			userId = userData.user?.id ?? null;
		}

		// Security check: only honor exclude_booking_id if authenticated and the caller
		// owns the booking or is staff/admin (enforced by bookings_select_own_or_staff RLS).
		let verifiedExcludeBookingId: string | null = null;
		if (requestedExcludeId && userId) {
			const { data: bookingRow } = await supabase
				.from('bookings')
				.select('id')
				.eq('id', requestedExcludeId)
				.maybeSingle();

			if (bookingRow?.id) {
				verifiedExcludeBookingId = bookingRow.id;
			}
		}

		const rpcArgs: Record<string, unknown> = {
			p_start_at: startAt,
			p_end_at: endAt,
			p_items: items,
			p_user_id: userId
		};

		if (verifiedExcludeBookingId) {
			rpcArgs.p_exclude_booking_id = verifiedExcludeBookingId;
		}

		let { data, error } = await supabase.rpc('compute_quote', rpcArgs);

		// Graceful fallback if the live DB still has the 4-argument compute_quote signature.
		if (error && verifiedExcludeBookingId) {
			const errMsg = error.message?.toLowerCase() ?? '';
			const isSignatureMismatch =
				error.code === 'PGRST202' ||
				errMsg.includes('p_exclude_booking_id') ||
				errMsg.includes('schema cache') ||
				errMsg.includes('function');

			if (isSignatureMismatch) {
				const retry = await supabase.rpc('compute_quote', {
					p_start_at: startAt,
					p_end_at: endAt,
					p_items: items,
					p_user_id: userId
				});
				data = retry.data;
				error = retry.error;
			}
		}

		if (error) {
			return json({ error: error.message }, { status: 400 });
		}

		return json(data);
	} catch (err) {
		const message = err instanceof Error ? err.message : 'Unable to compute quote.';
		return json({ error: message }, { status: 500 });
	}
};
