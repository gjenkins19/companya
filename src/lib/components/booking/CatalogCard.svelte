<script lang="ts">
	import { formatCurrency } from '$lib/pricing';
	import { sanitizeHttpUrl } from '$lib/url';

	interface IncludedItem {
		name: string;
		qty: number;
	}

	interface Props {
		name: string;
		sku?: string | null;
		badge?: string | null;
		description?: string | null;
		imageUrl?: string | null;
		infoUrl?: string | null;
		unitPrice: number;
		includedItems?: IncludedItem[];
		qty: number;
		expanded: boolean;
		availabilityLabel: string;
		availabilityOk: boolean;
		allocationNote?: string | null;
		canIncrement: boolean;
		onToggle: () => void;
		onAdjust: (delta: number) => void;
	}

	let {
		name,
		sku = null,
		badge = null,
		description = null,
		imageUrl = null,
		infoUrl = null,
		unitPrice,
		includedItems = [],
		qty,
		expanded,
		availabilityLabel,
		availabilityOk,
		allocationNote = null,
		canIncrement,
		onToggle,
		onAdjust
	}: Props = $props();

	let safeImageUrl = $derived(sanitizeHttpUrl(imageUrl));
	let safeInfoUrl = $derived(sanitizeHttpUrl(infoUrl));

	function handleKeydown(event: KeyboardEvent) {
		if (event.target === event.currentTarget && (event.key === 'Enter' || event.key === ' ')) {
			event.preventDefault();
			onToggle();
		}
	}
</script>

<article
	class="card item-card"
	class:selected={qty > 0}
	class:collapsed={!expanded}
	role="button"
	tabindex="0"
	aria-expanded={expanded}
	onclick={onToggle}
	onkeydown={handleKeydown}
>
	{#if expanded && safeImageUrl}
		<div class="card-media">
			<img src={safeImageUrl} alt={name} loading="lazy" />
		</div>
	{/if}

	<div class="item-head">
		<div class="item-title-col">
			<h3 class="item-title">
				<span class="chevron" aria-hidden="true">{expanded ? '▾' : '▸'}</span>
				<span>{name}</span>
			</h3>
			{#if expanded}
				{#if sku}
					<span class="sku">{sku}</span>
				{/if}
				{#if badge}
					<span class="pill">{badge}</span>
				{/if}
			{/if}
		</div>
		<div class="price">
			<strong>{formatCurrency(unitPrice)}</strong>
			<span>/ day</span>
		</div>
	</div>

	{#if expanded}
		{#if description}
			<p class="desc">{description}</p>
		{/if}
		{#if safeInfoUrl}
			<a
				class="info-link"
				href={safeInfoUrl}
				target="_blank"
				rel="noopener noreferrer"
				onclick={(event) => event.stopPropagation()}
			>
				Info / Data Sheet ↗
			</a>
		{/if}
		{#if includedItems.length > 0}
			<ul class="bundle-list">
				{#each includedItems as ref}
					<li>{ref.qty}× {ref.name}</li>
				{/each}
			</ul>
		{/if}
	{/if}

	<div class="item-foot">
		<div class="avail-wrap">
			<span class="avail" class:avail-ok={availabilityOk} class:avail-out={!availabilityOk}>
				{availabilityLabel}
			</span>
			{#if expanded && allocationNote}
				<small class="alloc-note">{allocationNote}</small>
			{/if}
		</div>
		<div
			class="stepper"
			role="presentation"
			aria-label={`Quantity for ${name}`}
			onclick={(event) => event.stopPropagation()}
			onkeydown={(event) => event.stopPropagation()}
		>
			<button
				type="button"
				onclick={(event) => {
					event.stopPropagation();
					onAdjust(-1);
				}}
				disabled={qty <= 0}
				aria-label={`Remove one ${name}`}
			>
				−
			</button>
			<span>{qty}</span>
			<button
				type="button"
				onclick={(event) => {
					event.stopPropagation();
					onAdjust(1);
				}}
				disabled={!canIncrement}
				aria-label={`Add one ${name}`}
			>
				+
			</button>
		</div>
	</div>
</article>

<style>
	.card {
		background: var(--surface);
		border: 1px solid var(--border);
		border-radius: var(--radius);
		box-shadow: var(--shadow);
		padding: 1.15rem;
	}

	.item-card {
		display: flex;
		flex-direction: column;
		gap: 0.65rem;
		cursor: pointer;
		transition: border-color 0.15s ease, box-shadow 0.15s ease;
	}

	.item-card:hover {
		border-color: var(--primary);
	}

	.item-card:focus-visible {
		outline: 2px solid var(--primary);
		outline-offset: 2px;
	}

	.item-card.collapsed {
		padding: 0.75rem 0.95rem;
		gap: 0.4rem;
	}

	.item-card.collapsed .item-foot {
		border-top: 0;
		padding-top: 0;
	}

	.item-card.selected {
		border-color: var(--primary);
		box-shadow: 0 0 0 2px var(--primary-soft);
	}

	.item-head {
		display: flex;
		justify-content: space-between;
		gap: 0.75rem;
		align-items: flex-start;
	}

	.item-title-col {
		min-width: 0;
	}

	.item-head h3 {
		margin: 0 0 0.2rem;
		font-size: 1rem;
	}

	.item-card.collapsed .item-head h3 {
		margin: 0;
		font-size: 0.95rem;
	}

	.item-title {
		display: flex;
		align-items: flex-start;
		gap: 0.35rem;
	}

	.chevron {
		color: var(--text-muted);
		font-size: 0.85em;
		line-height: 1.45;
		flex-shrink: 0;
	}

	.sku {
		display: block;
		margin-bottom: 0.2rem;
		font-size: 0.75rem;
		color: var(--text-muted);
		font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
	}

	.pill {
		display: inline-block;
		font-size: 0.72rem;
		font-weight: 600;
		padding: 0.15rem 0.5rem;
		border-radius: 999px;
		background: var(--surface-muted);
		color: var(--text-muted);
	}

	.price {
		text-align: right;
		white-space: nowrap;
	}

	.price strong {
		font-size: 1.05rem;
		display: block;
	}

	.price span {
		font-size: 0.75rem;
		color: var(--text-muted);
	}

	.desc {
		margin: 0;
		font-size: 0.875rem;
		color: var(--text-muted);
	}

	.bundle-list {
		margin: 0;
		padding-left: 1.15rem;
		font-size: 0.82rem;
		color: var(--text-muted);
	}

	.item-foot {
		margin-top: auto;
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 0.75rem;
		padding-top: 0.4rem;
		border-top: 1px solid var(--surface-muted);
	}

	.avail-wrap {
		display: flex;
		flex-direction: column;
		gap: 0.1rem;
	}

	.avail {
		font-size: 0.8rem;
		font-weight: 600;
	}

	.alloc-note {
		font-size: 0.72rem;
		color: var(--text-muted);
	}

	.avail-ok {
		color: var(--success);
	}

	.avail-out {
		color: var(--danger);
	}

	.stepper {
		display: inline-flex;
		align-items: center;
		border: 1px solid var(--border);
		border-radius: 8px;
		overflow: hidden;
		background: var(--surface);
	}

	.stepper button {
		width: 30px;
		height: 30px;
		border: 0;
		background: var(--surface-muted);
		cursor: pointer;
		font-weight: 700;
	}

	.stepper button:disabled {
		opacity: 0.4;
		cursor: not-allowed;
	}

	.stepper span {
		min-width: 28px;
		text-align: center;
		font-size: 0.875rem;
		font-weight: 600;
	}

	.card-media {
		width: 100%;
		aspect-ratio: 16 / 9;
		border-radius: 8px;
		overflow: hidden;
		background: var(--surface-muted);
		border: 1px solid var(--border);
		margin-bottom: 0.35rem;
	}

	.card-media img {
		width: 100%;
		height: 100%;
		object-fit: cover;
		display: block;
	}

	.info-link {
		display: inline-flex;
		align-items: center;
		gap: 0.2rem;
		font-size: 0.8rem;
		font-weight: 600;
		color: var(--primary);
		text-decoration: none;
		width: fit-content;
	}

	.info-link:hover {
		text-decoration: underline;
	}
</style>
