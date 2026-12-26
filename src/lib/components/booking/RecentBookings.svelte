<script lang="ts">
	import { formatCurrency } from '$lib/pricing';
	import type { BookingSummary } from '$lib/types';

	interface Props {
		bookings: BookingSummary[];
		loadedBookingId: string | null;
		onSelectBooking: (booking: BookingSummary) => void;
	}

	let { bookings, loadedBookingId, onSelectBooking }: Props = $props();

	function formatDateRange(start: string, end: string): string {
		const opts: Intl.DateTimeFormatOptions = {
			month: 'short',
			day: 'numeric',
			year: 'numeric',
			hour: 'numeric',
			minute: '2-digit'
		};
		return `${new Date(start).toLocaleString('en-US', opts)} — ${new Date(end).toLocaleString(
			'en-US',
			opts
		)}`;
	}
</script>

<div class="card bookings-card">
	<h3>Your Recent Bookings</h3>
	{#if bookings.length === 0}
		<p class="muted">You have no bookings yet.</p>
	{:else}
		<p class="booking-history-hint muted">Select a booking to load it into Quote Summary.</p>
		<ul class="booking-history">
			{#each bookings as booking (booking.id)}
				<li>
					<button
						type="button"
						class="booking-history-btn"
						class:is-loaded={loadedBookingId === booking.id}
						onclick={() => onSelectBooking(booking)}
					>
						<div class="booking-head">
							<span class="status status-{booking.status}">{booking.status}</span>
							<strong>{formatCurrency(Number(booking.total_price))}</strong>
						</div>
						<p class="booking-dates">{formatDateRange(booking.start_at, booking.end_at)}</p>
						<small class="muted">
							{booking.pricing_tier_snapshot} tier •
							{booking.booking_items?.map((bi) => `${bi.qty}× ${bi.item_name_snapshot}`).join(', ') ?? ''}
						</small>
					</button>
				</li>
			{/each}
		</ul>
	{/if}
</div>

<style>
	.card {
		background: var(--surface);
		border: 1px solid var(--border);
		border-radius: var(--radius);
		box-shadow: var(--shadow);
		padding: 1.15rem;
	}

	.bookings-card h3 {
		margin: 0 0 0.75rem;
		font-size: 1.05rem;
	}

	.booking-history {
		list-style: none;
		margin: 0;
		padding: 0;
		display: flex;
		flex-direction: column;
		gap: 0.7rem;
	}

	.booking-history-hint {
		margin: 0 0 0.55rem;
		font-size: 0.78rem;
	}

	.booking-history li {
		border-top: 1px solid var(--surface-muted);
		padding-top: 0.45rem;
	}

	.booking-history-btn {
		width: 100%;
		text-align: left;
		background: transparent;
		border: 1px solid transparent;
		border-radius: 0.55rem;
		padding: 0.45rem 0.5rem;
		cursor: pointer;
		font: inherit;
		color: inherit;
		transition: background-color 0.15s ease, border-color 0.15s ease;
	}

	.booking-history-btn:hover {
		background: var(--surface-muted);
		border-color: var(--border);
	}

	.booking-history-btn:focus-visible {
		outline: 2px solid var(--accent, #2563eb);
		outline-offset: 2px;
	}

	.booking-history-btn.is-loaded {
		background: var(--surface-muted);
		border-color: var(--accent, #2563eb);
	}

	.booking-head {
		display: flex;
		justify-content: space-between;
		align-items: center;
		margin-bottom: 0.2rem;
	}

	.booking-dates {
		margin: 0 0 0.15rem;
		font-size: 0.8rem;
		color: var(--text);
	}

	.status {
		text-transform: capitalize;
		font-size: 0.72rem;
		font-weight: 700;
		padding: 0.15rem 0.5rem;
		border-radius: 999px;
		background: var(--surface-muted);
	}

	.status-pending {
		background: var(--warning-soft);
		color: var(--warning);
	}

	.status-confirmed {
		background: var(--success-soft);
		color: var(--success);
	}

	.status-cancelled {
		background: var(--danger-soft);
		color: var(--danger);
	}

	.muted {
		color: var(--text-muted);
		font-size: 0.875rem;
		margin: 0;
	}
</style>
