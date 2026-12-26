<script lang="ts">
	import { formatCurrency } from '$lib/pricing';
	import type { QuoteResponse } from '$lib/types';

	interface Props {
		totalSelectedCount: number;
		selectedPackageCount: number;
		selectedItemCount: number;
		hasDateRange: boolean;
		quote: QuoteResponse | null;
		quoteLoading: boolean;
		quoteError: string;
		loadedBookingNotice: string;
		loadedBookingId: string | null;
		bookingSuccess: string;
		bookingError: string;
		bookingLoading: boolean;
		isEditingActiveBooking: boolean;
		confirmingCancelBooking?: boolean;
		notes?: string;
		sessionUserExists: boolean;
		cardEl?: HTMLDivElement | null;
		onClearSelection: () => void;
		onRemoveLineItem: (type: 'item' | 'package', id: string) => void;
		onSubmitBooking: () => void;
		onUpdateBooking: () => void;
		onCancelBooking: () => void;
	}

	let {
		totalSelectedCount,
		selectedPackageCount,
		selectedItemCount,
		hasDateRange,
		quote,
		quoteLoading,
		quoteError,
		loadedBookingNotice,
		loadedBookingId,
		bookingSuccess,
		bookingError,
		bookingLoading,
		isEditingActiveBooking,
		confirmingCancelBooking = $bindable(false),
		notes = $bindable(''),
		sessionUserExists,
		cardEl = $bindable<HTMLDivElement | null>(null),
		onClearSelection,
		onRemoveLineItem,
		onSubmitBooking,
		onUpdateBooking,
		onCancelBooking
	}: Props = $props();
</script>

<div class="card quote-card" bind:this={cardEl}>
	<div class="quote-head">
		<h2>Quote Summary</h2>
		{#if totalSelectedCount > 0}
			<button type="button" class="link-btn subtle-link" onclick={onClearSelection}>
				Clear all
			</button>
		{/if}
	</div>

	{#if totalSelectedCount > 0}
		<p class="selection-summary">
			{selectedPackageCount} package{selectedPackageCount === 1 ? '' : 's'}
			• {selectedItemCount} individual item{selectedItemCount === 1 ? '' : 's'}
		</p>
	{/if}

	{#if loadedBookingNotice}
		<div class="alert alert-info">{loadedBookingNotice}</div>
	{/if}

	{#if bookingSuccess}
		<div class="alert alert-success">{bookingSuccess}</div>
	{/if}

	{#if bookingError}
		<div class="alert alert-danger">{bookingError}</div>
	{/if}

	{#if quoteError}
		<div class="alert alert-danger">{quoteError}</div>
	{/if}

	{#if totalSelectedCount === 0}
		<p class="muted">
			Select one or more packages and/or individual items to preview combined live availability and
			your tier-adjusted quote.
		</p>
	{:else if !hasDateRange}
		<p class="muted">Select start and end dates above to calculate your quote.</p>
	{:else if quoteLoading}
		<p class="muted">Calculating server-side quote…</p>
	{:else if quote}
		<div class="quote-lines">
			{#each quote.line_items as line (`${line.type}:${line.id}`)}
				<div class="quote-line">
					<div>
						<div class="quote-line-title">
							<span class="type-chip type-{line.type}">
								{line.type === 'package' ? 'Package' : 'Item'}
							</span>
							<strong>{line.qty}× {line.name}</strong>
						</div>
						<small>
							{formatCurrency(line.unit_price)}/day × {line.days} day{line.days === 1 ? '' : 's'}
						</small>
					</div>
					<div class="quote-line-right">
						<span>{formatCurrency(line.line_total)}</span>
						<button
							type="button"
							class="remove-btn"
							onclick={() => onRemoveLineItem(line.type, line.id)}
							aria-label={`Remove ${line.name}`}
						>
							Remove
						</button>
					</div>
				</div>
			{/each}
		</div>

		{#if quote.inventory_demand && quote.inventory_demand.length > 0}
			<details class="demand-details">
				<summary>Inventory allocation ({quote.inventory_demand.length} SKUs)</summary>
				<ul class="demand-list">
					{#each quote.inventory_demand as demand (demand.inventory_item_id)}
						<li class:demand-short={demand.total_requested_qty > demand.available_qty}>
							<span>{demand.name}</span>
							<span class="demand-nums">
								{demand.total_requested_qty}/{demand.available_qty}
								{#if demand.from_packages_qty > 0 && demand.standalone_qty > 0}
									<small>({demand.from_packages_qty} pkg + {demand.standalone_qty} solo)</small>
								{/if}
							</span>
						</li>
					{/each}
				</ul>
			</details>
		{/if}

		<div class="totals">
			<div class="total-row">
				<span>Subtotal</span>
				<span>{formatCurrency(quote.subtotal)}</span>
			</div>
			<div class="total-row">
				<span>Tier Discount ({quote.pricing_tier} {quote.discount_pct}%)</span>
				<span class="discount">−{formatCurrency(quote.discount_amount)}</span>
			</div>
			<div class="total-row grand">
				<span>Estimated Total</span>
				<span>{formatCurrency(quote.total_price)}</span>
			</div>
		</div>

		{#if !quote.availability_ok && quote.shortages.length > 0}
			<div class="alert alert-danger">
				<strong>Insufficient inventory:</strong>
				<ul class="shortage-list">
					{#each quote.shortages as shortage}
						<li>
							{shortage.name}: requested {shortage.requested_qty}, available
							{shortage.available_qty}
						</li>
					{/each}
				</ul>
			</div>
		{/if}

		<div class="field">
			<label for="booking-notes">Notes (optional)</label>
			<textarea
				id="booking-notes"
				rows="2"
				placeholder="Pickup window, site contact, or special instructions…"
				bind:value={notes}
			></textarea>
		</div>

		{#if isEditingActiveBooking}
			<div class="quote-actions-stack">
				<button
					type="button"
					class="btn btn-primary btn-block"
					onclick={onUpdateBooking}
					disabled={bookingLoading || !quote.availability_ok}
				>
					{bookingLoading ? 'Updating Booking…' : 'Update Booking'}
				</button>

				{#if confirmingCancelBooking}
					<div class="inline-cancel-confirm">
						<span>Cancel booking #{loadedBookingId?.slice(0, 8)}?</span>
						<div class="inline-cancel-actions">
							<button
								type="button"
								class="btn btn-danger btn-sm"
								onclick={onCancelBooking}
								disabled={bookingLoading}
							>
								{bookingLoading ? 'Cancelling…' : 'Yes, Cancel'}
							</button>
							<button
								type="button"
								class="btn btn-secondary btn-sm"
								onclick={() => (confirmingCancelBooking = false)}
								disabled={bookingLoading}
							>
								Keep
							</button>
						</div>
					</div>
				{:else}
					<button
						type="button"
						class="btn btn-danger-outline btn-block"
						onclick={() => (confirmingCancelBooking = true)}
						disabled={bookingLoading}
					>
						Cancel Booking
					</button>
				{/if}

				<button
					type="button"
					class="link-btn subtle-link start-new-link"
					onclick={onClearSelection}
				>
					Start New Booking
				</button>
			</div>
		{:else}
			<button
				type="button"
				class="btn btn-primary btn-block"
				onclick={onSubmitBooking}
				disabled={bookingLoading || !quote.availability_ok}
			>
				{#if bookingLoading}
					Submitting Booking…
				{:else if sessionUserExists}
					Submit Booking Request
				{:else}
					Sign In to Book
				{/if}
			</button>
		{/if}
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

	.quote-head {
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 0.5rem;
		margin-bottom: 0.35rem;
	}

	.quote-card h2 {
		margin: 0;
		font-size: 1.05rem;
	}

	.selection-summary {
		margin: 0 0 0.75rem;
		font-size: 0.8rem;
		color: var(--text-muted);
	}

	.subtle-link {
		font-size: 0.8rem;
		font-weight: 500;
	}

	.start-new-link {
		align-self: center;
		margin-top: 0.15rem;
	}

	.quote-lines {
		display: flex;
		flex-direction: column;
		gap: 0.65rem;
		margin-bottom: 0.85rem;
	}

	.quote-line {
		display: flex;
		justify-content: space-between;
		gap: 0.5rem;
		font-size: 0.875rem;
	}

	.quote-line-title {
		display: flex;
		align-items: center;
		gap: 0.35rem;
		flex-wrap: wrap;
	}

	.type-chip {
		font-size: 0.66rem;
		font-weight: 700;
		text-transform: uppercase;
		letter-spacing: 0.02em;
		padding: 0.1rem 0.4rem;
		border-radius: 4px;
	}

	.type-package {
		background: var(--primary-soft);
		color: var(--primary);
	}

	.type-item {
		background: var(--surface-muted);
		color: var(--text-muted);
	}

	.quote-line small {
		display: block;
		color: var(--text-muted);
		font-size: 0.76rem;
		margin-top: 0.1rem;
	}

	.quote-line-right {
		text-align: right;
		white-space: nowrap;
	}

	.remove-btn {
		display: block;
		margin-left: auto;
		margin-top: 0.15rem;
		padding: 0;
		border: 0;
		background: transparent;
		color: var(--danger);
		font-size: 0.72rem;
		cursor: pointer;
	}

	.demand-details {
		border-top: 1px solid var(--surface-muted);
		padding: 0.55rem 0;
		margin-bottom: 0.4rem;
		font-size: 0.8rem;
	}

	.demand-details summary {
		cursor: pointer;
		font-weight: 600;
		color: var(--text-muted);
	}

	.demand-list {
		list-style: none;
		margin: 0.5rem 0 0;
		padding: 0;
		display: flex;
		flex-direction: column;
		gap: 0.3rem;
	}

	.demand-list li {
		display: flex;
		justify-content: space-between;
		gap: 0.5rem;
		color: var(--text-muted);
	}

	.demand-list li.demand-short {
		color: var(--danger);
		font-weight: 600;
	}

	.demand-nums {
		text-align: right;
		white-space: nowrap;
	}

	.demand-nums small {
		display: block;
		font-size: 0.7rem;
	}

	.totals {
		border-top: 1px solid var(--border);
		padding-top: 0.7rem;
		margin-bottom: 0.9rem;
		display: flex;
		flex-direction: column;
		gap: 0.35rem;
		font-size: 0.875rem;
	}

	.total-row {
		display: flex;
		justify-content: space-between;
	}

	.total-row.grand {
		border-top: 1px dashed var(--border);
		padding-top: 0.45rem;
		margin-top: 0.2rem;
		font-weight: 700;
		font-size: 1rem;
	}

	.discount {
		color: var(--success);
		font-weight: 600;
	}

	.field {
		display: flex;
		flex-direction: column;
		gap: 0.3rem;
		margin-bottom: 0.75rem;
	}

	label {
		font-size: 0.82rem;
		font-weight: 600;
		color: var(--text-muted);
	}

	textarea {
		border: 1px solid var(--border);
		border-radius: 8px;
		padding: 0.55rem 0.7rem;
		background: var(--surface);
		font-size: 0.9rem;
	}

	textarea:focus {
		outline: 2px solid var(--primary-soft);
		border-color: var(--primary);
	}

	.btn {
		border: 1px solid transparent;
		border-radius: 8px;
		padding: 0.55rem 0.95rem;
		font-size: 0.9rem;
		font-weight: 600;
		cursor: pointer;
		transition: background 0.15s ease;
	}

	.btn:disabled {
		opacity: 0.55;
		cursor: not-allowed;
	}

	.btn-primary {
		background: var(--primary);
		color: #fff;
	}

	.btn-primary:hover:not(:disabled) {
		background: var(--primary-hover);
	}

	.btn-secondary {
		background: var(--surface);
		border-color: var(--border);
		color: var(--text);
	}

	.btn-secondary:hover:not(:disabled) {
		background: var(--surface-muted);
	}

	.btn-block {
		width: 100%;
	}

	.btn-sm {
		padding: 0.35rem 0.7rem;
		font-size: 0.82rem;
	}

	.btn-danger {
		background: var(--danger);
		color: #fff;
	}

	.btn-danger:hover:not(:disabled) {
		filter: brightness(0.92);
	}

	.btn-danger-outline {
		background: var(--surface);
		border-color: var(--danger);
		color: var(--danger);
	}

	.btn-danger-outline:hover:not(:disabled) {
		background: var(--danger-soft);
	}

	.quote-actions-stack {
		display: flex;
		flex-direction: column;
		gap: 0.5rem;
	}

	.inline-cancel-confirm {
		display: flex;
		flex-direction: column;
		gap: 0.45rem;
		padding: 0.65rem 0.75rem;
		border-radius: 8px;
		background: var(--danger-soft);
		color: var(--danger);
		font-size: 0.84rem;
		font-weight: 600;
	}

	.inline-cancel-actions {
		display: flex;
		gap: 0.45rem;
	}

	.alert {
		border-radius: 8px;
		padding: 0.65rem 0.8rem;
		font-size: 0.85rem;
		margin-bottom: 0.85rem;
	}

	.alert-info {
		background: #eff6ff;
		color: #1e40af;
		border: 1px solid #bfdbfe;
	}

	.alert-success {
		background: var(--success-soft);
		color: var(--success);
	}

	.alert-danger {
		background: var(--danger-soft);
		color: var(--danger);
	}

	.shortage-list {
		margin: 0.35rem 0 0;
		padding-left: 1.15rem;
	}

	.muted {
		color: var(--text-muted);
		font-size: 0.875rem;
		margin: 0;
	}

	.link-btn {
		border: 0;
		background: transparent;
		color: var(--primary);
		font-weight: 600;
		cursor: pointer;
		padding: 0;
	}
</style>
