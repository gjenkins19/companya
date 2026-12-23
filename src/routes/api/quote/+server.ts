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

export const POST: RequestHandler = async ({ request }) => {
	let body: Record<string, unknown>;
	try {
		body = await request.json();
	} catch {
		return json({ error: 'Invalid JSON request body.' }, { status: 400 });
	}

	const startAt = typeof body.start_at === 'string' ? body.start_at.trim() : '';
	const endAt = typeof body.end_at === 'string' ? body.end_at.trim() : '';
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
		const token = extractBearerToken(request);
		const supabase = createSupabaseServerClient(token);

		let userId: string | null = null;
		if (token) {
			const { data: userData } = await supabase.auth.getUser(token);
			userId = userData.user?.id ?? null;
		}

		const { data, error } = await supabase.rpc('compute_quote', {
			p_start_at: startAt,
			p_end_at: endAt,
			p_items: items,
			p_user_id: userId
		});

		if (error) {
			return json({ error: error.message }, { status: 400 });
		}

		return json(data);
	} catch (err) {
		const message = err instanceof Error ? err.message : 'Unable to compute quote.';
		return json({ error: message }, { status: 500 });
	}
};
