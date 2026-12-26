<script lang="ts">
	interface Props {
		startAtLocal?: string;
		endAtLocal?: string;
		disabled?: boolean;
		onStartChange: () => void;
		onEndChange: () => void;
		onRefresh: () => void;
		onClear: () => void;
	}

	let {
		startAtLocal = $bindable(''),
		endAtLocal = $bindable(''),
		disabled = false,
		onStartChange,
		onEndChange,
		onRefresh,
		onClear
	}: Props = $props();
</script>

<section class="card date-bar" aria-label="Booking Dates">
	<div class="field">
		<label for="start-at">Start Date &amp; Time</label>
		<input
			id="start-at"
			type="datetime-local"
			bind:value={startAtLocal}
			onchange={onStartChange}
		/>
	</div>
	<div class="field">
		<label for="end-at">End Date &amp; Time</label>
		<input
			id="end-at"
			type="datetime-local"
			min={startAtLocal || undefined}
			bind:value={endAtLocal}
			onchange={onEndChange}
		/>
	</div>
	<div class="date-bar-actions">
		<button type="button" class="btn btn-secondary" onclick={onRefresh} {disabled}>
			Refresh Availability
		</button>
		<button
			type="button"
			class="btn btn-secondary"
			onclick={onClear}
			disabled={disabled || (!startAtLocal && !endAtLocal)}
		>
			Clear Dates
		</button>
	</div>
</section>

<style>
	.card {
		background: var(--surface);
		border: 1px solid var(--border);
		border-radius: var(--radius);
		box-shadow: var(--shadow);
		padding: 1.15rem;
	}

	.date-bar {
		display: grid;
		grid-template-columns: repeat(auto-fit, minmax(220px, 1fr));
		gap: 1rem;
		align-items: end;
		margin-bottom: 1.25rem;
	}

	.date-bar-actions {
		display: flex;
		flex-wrap: wrap;
		gap: 0.5rem;
		justify-content: flex-start;
	}

	.field {
		display: flex;
		flex-direction: column;
		gap: 0.3rem;
		margin-bottom: 0;
	}

	label {
		font-size: 0.82rem;
		font-weight: 600;
		color: var(--text-muted);
	}

	input {
		border: 1px solid var(--border);
		border-radius: 8px;
		padding: 0.55rem 0.7rem;
		background: var(--surface);
		font-size: 0.9rem;
	}

	input:focus {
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

	.btn-secondary {
		background: var(--surface);
		border-color: var(--border);
		color: var(--text);
	}

	.btn-secondary:hover:not(:disabled) {
		background: var(--surface-muted);
	}
</style>
