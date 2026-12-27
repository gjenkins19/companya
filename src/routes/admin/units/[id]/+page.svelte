<script lang="ts">
	import { onMount } from 'svelte';
	import { page } from '$app/state';
	import type { SupabaseClient, User } from '@supabase/supabase-js';
	import QRCode from 'qrcode';
	import { getSupabaseBrowserClient } from '$lib/supabase';
	import type { InventoryUnit, Profile, UnitStatus } from '$lib/types';

	const UNIT_STATUSES: UnitStatus[] = ['available', 'broken', 'maintenance', 'retired'];

	let supabase = $state<SupabaseClient | null>(null);
	let envError = $state('');
	let authReady = $state(false);

	// Auth state
	let sessionUser = $state<User | null>(null);
	let profile = $state<Profile | null>(null);
	let authEmail = $state('');
	let authPassword = $state('');
	let authLoading = $state(false);
	let authError = $state('');

	// Unit state
	let loadingUnit = $state(false);
	let busy = $state(false);
	let feedbackMessage = $state('');
	let errorMessage = $state('');
	let unit = $state<InventoryUnit | null>(null);
	let qrSvg = $state('');

	// Editable fields
	let editStatus = $state<UnitStatus>('available');
	let editSerial = $state('');
	let editIssue = $state('');
	let editNotes = $state('');

	let unitId = $derived.by(() => page.params.id ?? '');
	let isStaffOrAdmin = $derived.by(
		() => profile?.role === 'admin' || profile?.role === 'staff'
	);

	function clearAlerts() {
		feedbackMessage = '';
		errorMessage = '';
	}

	async function renderQrCode(id: string) {
		if (typeof window === 'undefined' || !id) return;
		try {
			const scanUrl = `${window.location.origin}/admin/units/${id}`;
			qrSvg = await QRCode.toString(scanUrl, {
				type: 'svg',
				margin: 1,
				width: 160,
				errorCorrectionLevel: 'M'
			});
		} catch {
			qrSvg = '';
		}
	}

	async function loadProfile(userId: string) {
		if (!supabase) return;
		const { data, error } = await supabase
			.from('profiles')
			.select('id, email, full_name, role, pricing_tier_id')
			.eq('id', userId)
			.maybeSingle();

		if (error) {
			errorMessage = error.message;
			return;
		}
		profile = (data as Profile | null) ?? null;
	}

	async function loadUnit() {
		if (!supabase || !isStaffOrAdmin || !unitId) return;
		loadingUnit = true;
		clearAlerts();
		try {
			const { data, error } = await supabase
				.from('inventory_units')
				.select(
					'id, inventory_item_id, asset_tag, serial_number, qr_code, status, issue_description, notes, created_at, updated_at, inventory_item:inventory_items(id, sku, name, unit_price, active)'
				)
				.eq('id', unitId)
				.maybeSingle();

			if (error) throw error;
			const loaded = (data as unknown as InventoryUnit | null) ?? null;
			unit = loaded;

			if (loaded) {
				editStatus = loaded.status;
				editSerial = loaded.serial_number ?? '';
				editIssue = loaded.issue_description ?? '';
				editNotes = loaded.notes ?? '';
				await renderQrCode(loaded.id);
			}
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : 'Failed to load unit.';
		} finally {
			loadingUnit = false;
		}
	}

	async function quickSetStatus(nextStatus: UnitStatus) {
		if (!supabase || !unit) return;
		editStatus = nextStatus;
		busy = true;
		clearAlerts();
		try {
			const { error } = await supabase
				.from('inventory_units')
				.update({ status: nextStatus })
				.eq('id', unit.id);
			if (error) throw error;
			unit = { ...unit, status: nextStatus };
			feedbackMessage = `Unit marked ${nextStatus}. Parent SKU counts synced automatically.`;
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : 'Could not update unit status.';
		} finally {
			busy = false;
		}
	}

	async function saveUnit(event: SubmitEvent) {
		event.preventDefault();
		if (!supabase || !unit) return;
		busy = true;
		clearAlerts();
		try {
			const payload = {
				status: editStatus,
				serial_number: editSerial.trim() || null,
				issue_description: editIssue.trim() || null,
				notes: editNotes.trim() || null
			};

			const { error } = await supabase
				.from('inventory_units')
				.update(payload)
				.eq('id', unit.id);
			if (error) throw error;

			unit = { ...unit, ...payload };
			feedbackMessage = 'Unit updated. Parent SKU totals synced automatically.';
		} catch (err) {
			errorMessage = err instanceof Error ? err.message : 'Could not save unit.';
		} finally {
			busy = false;
		}
	}

	async function handleSignIn(event: SubmitEvent) {
		event.preventDefault();
		if (!supabase) return;
		authLoading = true;
		authError = '';
		try {
			const { error } = await supabase.auth.signInWithPassword({
				email: authEmail.trim(),
				password: authPassword
			});
			if (error) throw error;
			authPassword = '';
		} catch (err) {
			authError = err instanceof Error ? err.message : 'Sign-in failed.';
		} finally {
			authLoading = false;
		}
	}

	async function handleSignOut() {
		if (!supabase) return;
		await supabase.auth.signOut();
		sessionUser = null;
		profile = null;
		unit = null;
	}

	onMount(() => {
		let unsubscribe: (() => void) | undefined;

		try {
			const client = getSupabaseBrowserClient();
			supabase = client;

			void client.auth.getSession().then(async ({ data }) => {
				if (data.session?.user) {
					sessionUser = data.session.user;
					await loadProfile(data.session.user.id);
					if (profile?.role === 'admin' || profile?.role === 'staff') {
						await loadUnit();
					}
				}
				authReady = true;
			});

			const { data: listener } = client.auth.onAuthStateChange((_event, session) => {
				sessionUser = session?.user ?? null;
				if (session?.user) {
					void loadProfile(session.user.id).then(() => {
						if (profile?.role === 'admin' || profile?.role === 'staff') {
							void loadUnit();
						}
					});
				} else {
					profile = null;
					unit = null;
				}
				authReady = true;
			});
			unsubscribe = () => listener.subscription.unsubscribe();
		} catch (err) {
			envError = err instanceof Error ? err.message : 'Supabase is not configured.';
			authReady = true;
		}

		return () => {
			unsubscribe?.();
		};
	});
</script>

<div class="page">
	<header class="topbar no-print">
		<div class="topbar-left">
			<a class="brand-link" href="/" aria-label="Company A home">
				<img class="brand-logo" src="/companya.png" alt="Company A" />
			</a>
			<a class="back-link" href="/admin/units">← All Units &amp; QR Labels</a>
		</div>
		{#if sessionUser}
			<button class="btn btn-secondary btn-sm" onclick={handleSignOut}>Sign out</button>
		{/if}
	</header>

	{#if envError}
		<div class="alert alert-danger no-print">{envError}</div>
	{:else if !authReady}
		<div class="card empty-state no-print">Checking session…</div>
	{:else if !sessionUser}
		<div class="card auth-card no-print">
			<h2>Staff Sign In</h2>
			<p class="muted">Sign in to inspect or update this scanned unit.</p>
			{#if authError}
				<div class="alert alert-danger">{authError}</div>
			{/if}
			<form onsubmit={handleSignIn} class="stack">
				<div class="field">
					<label for="unit-login-email">Email</label>
					<input id="unit-login-email" type="email" required bind:value={authEmail} />
				</div>
				<div class="field">
					<label for="unit-login-password">Password</label>
					<input id="unit-login-password" type="password" required bind:value={authPassword} />
				</div>
				<button class="btn btn-primary" type="submit" disabled={authLoading}>
					{authLoading ? 'Signing in…' : 'Sign in'}
				</button>
			</form>
		</div>
	{:else if !isStaffOrAdmin}
		<div class="card auth-card no-print">
			<h2>Access Restricted</h2>
			<p class="muted">
				Signed in as <strong>{sessionUser.email}</strong> (role: <code>{profile?.role ?? 'customer'}</code>).
				Admin or staff access is required for asset management.
			</p>
			<a class="btn btn-primary btn-link" href="/bookings">Return to Booking Page</a>
		</div>
	{:else if loadingUnit}
		<div class="card empty-state no-print">Loading unit…</div>
	{:else if !unit}
		<div class="card empty-state no-print">
			<p>Unit not found.</p>
			<a class="btn btn-secondary btn-link" href="/admin/units">Back to Units</a>
		</div>
	{:else}
		<div class="card label-header">
			<div class="qr-box">
				{#if qrSvg}
					{@html qrSvg}
				{/if}
			</div>
			<div class="unit-meta">
				<p class="eyebrow">{unit.inventory_item?.sku ?? 'SKU'} · Company A, LLC</p>
				<h1>{unit.asset_tag}</h1>
				<p class="item-title">{unit.inventory_item?.name ?? 'Inventory item'}</p>
				{#if unit.serial_number}
					<p class="mono muted">S/N: {unit.serial_number}</p>
				{/if}
				<div class="badge-row no-print">
					<span class="status-badge status-{unit.status}">{unit.status}</span>
					<button type="button" class="btn btn-secondary btn-sm" onclick={() => window.print()}>
						Print Label
					</button>
				</div>
			</div>
		</div>

		{#if feedbackMessage}
			<div class="alert alert-success no-print">{feedbackMessage}</div>
		{/if}
		{#if errorMessage}
			<div class="alert alert-danger no-print">{errorMessage}</div>
		{/if}

		<section class="card no-print">
			<h2>Quick Status</h2>
			<div class="status-grid">
				{#each UNIT_STATUSES as st}
					<button
						type="button"
						class="btn status-btn status-{st}"
						class:active={unit.status === st}
						disabled={busy || unit.status === st}
						onclick={() => quickSetStatus(st)}
					>
						{st}
					</button>
				{/each}
			</div>
		</section>

		<section class="card no-print">
			<h2>Edit Unit Details</h2>
			<form onsubmit={saveUnit} class="stack">
				<div class="field">
					<label for="detail-status">Status</label>
					<select id="detail-status" bind:value={editStatus}>
						{#each UNIT_STATUSES as st}
							<option value={st}>{st}</option>
						{/each}
					</select>
				</div>
				<div class="field">
					<label for="detail-serial">Serial Number</label>
					<input id="detail-serial" placeholder="Manufacturer serial #" bind:value={editSerial} />
				</div>
				<div class="field">
					<label for="detail-issue">Problem / Issue Description</label>
					<textarea
						id="detail-issue"
						rows="3"
						placeholder="Describe damage, missing parts, or repair status…"
						bind:value={editIssue}
					></textarea>
				</div>
				<div class="field">
					<label for="detail-notes">Notes</label>
					<textarea
						id="detail-notes"
						rows="2"
						placeholder="Optional internal notes…"
						bind:value={editNotes}
					></textarea>
				</div>
				<button class="btn btn-primary" type="submit" disabled={busy}>
					{busy ? 'Saving…' : 'Save Changes'}
				</button>
			</form>
		</section>
	{/if}
</div>

<style>
	.page {
		max-width: 640px;
		margin: 0 auto;
		padding: 1.25rem 1rem 3rem;
		display: flex;
		flex-direction: column;
		gap: 1rem;
	}

	.topbar {
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 0.75rem;
	}

	.topbar-left {
		display: flex;
		align-items: center;
		gap: 0.85rem;
		flex-wrap: wrap;
	}

	.brand-link {
		display: inline-flex;
		align-items: center;
		text-decoration: none;
		flex-shrink: 0;
	}

	.brand-logo {
		height: 36px;
		width: auto;
		max-width: 100%;
		object-fit: contain;
		display: block;
		mix-blend-mode: multiply;
	}

	.back-link {
		font-weight: 600;
		font-size: 0.9rem;
		text-decoration: none;
	}

	.card {
		background: var(--surface);
		border: 1px solid var(--border);
		border-radius: var(--radius);
		box-shadow: var(--shadow);
		padding: 1.15rem;
	}

	.auth-card {
		max-width: 420px;
		margin: 2rem auto;
		width: 100%;
	}

	.label-header {
		display: flex;
		align-items: center;
		gap: 1rem;
		flex-wrap: wrap;
	}

	.qr-box {
		width: 128px;
		height: 128px;
		flex-shrink: 0;
		border: 1px solid var(--border);
		border-radius: 8px;
		padding: 0.25rem;
		background: #fff;
	}

	.qr-box :global(svg) {
		width: 100%;
		height: 100%;
		display: block;
	}

	.unit-meta {
		min-width: 0;
		flex: 1;
	}

	.eyebrow {
		margin: 0;
		font-size: 0.75rem;
		font-weight: 700;
		text-transform: uppercase;
		letter-spacing: 0.04em;
		color: var(--text-muted);
	}

	h1 {
		margin: 0.15rem 0;
		font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
		font-size: 1.5rem;
	}

	h2 {
		margin: 0 0 0.7rem;
		font-size: 1rem;
	}

	.item-title {
		margin: 0 0 0.25rem;
		font-weight: 600;
		font-size: 1rem;
	}

	.badge-row {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 0.5rem;
		margin-top: 0.5rem;
	}

	.status-badge {
		display: inline-block;
		font-size: 0.75rem;
		font-weight: 700;
		text-transform: capitalize;
		padding: 0.2rem 0.6rem;
		border-radius: 999px;
		border: 1px solid transparent;
	}

	.status-grid {
		display: grid;
		grid-template-columns: repeat(2, minmax(0, 1fr));
		gap: 0.5rem;
	}

	.status-btn {
		text-transform: capitalize;
		background: var(--surface);
		border: 1px solid var(--border);
		color: var(--text);
	}

	.status-available.active,
	.status-badge.status-available {
		background: var(--success-soft);
		color: var(--success);
		border-color: #86efac;
	}

	.status-broken.active,
	.status-badge.status-broken {
		background: var(--danger-soft);
		color: var(--danger);
		border-color: #fecaca;
	}

	.status-maintenance.active,
	.status-badge.status-maintenance {
		background: var(--warning-soft);
		color: var(--warning);
		border-color: #fde68a;
	}

	.status-retired.active,
	.status-badge.status-retired {
		background: var(--surface-muted);
		color: var(--text-muted);
		border-color: var(--border);
	}

	.stack {
		display: flex;
		flex-direction: column;
		gap: 0.75rem;
	}

	.field {
		display: flex;
		flex-direction: column;
		gap: 0.25rem;
	}

	label {
		font-size: 0.8rem;
		font-weight: 600;
		color: var(--text-muted);
	}

	input,
	select,
	textarea {
		border: 1px solid var(--border);
		border-radius: 8px;
		padding: 0.55rem 0.7rem;
		background: var(--surface);
		font-size: 0.92rem;
	}

	.btn {
		border: 1px solid transparent;
		border-radius: 8px;
		padding: 0.55rem 0.95rem;
		font-size: 0.9rem;
		font-weight: 600;
		cursor: pointer;
	}

	.btn-sm {
		padding: 0.35rem 0.7rem;
		font-size: 0.8rem;
	}

	.btn-link {
		text-decoration: none;
		display: inline-flex;
		align-items: center;
	}

	.btn-primary {
		background: var(--primary);
		color: #fff;
	}

	.btn-secondary {
		background: var(--surface);
		border-color: var(--border);
		color: var(--text);
	}

	.btn:disabled {
		opacity: 0.55;
		cursor: not-allowed;
	}

	.alert {
		border-radius: 8px;
		padding: 0.65rem 0.85rem;
		font-size: 0.86rem;
	}

	.alert-success {
		background: var(--success-soft);
		color: var(--success);
	}

	.alert-danger {
		background: var(--danger-soft);
		color: var(--danger);
	}

	.mono {
		font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
		font-size: 0.8rem;
	}

	.muted {
		color: var(--text-muted);
		font-size: 0.86rem;
		margin: 0;
	}

	.empty-state {
		text-align: center;
		color: var(--text-muted);
		padding: 2rem;
	}

	@media print {
		.no-print {
			display: none !important;
		}
		.label-header {
			box-shadow: none;
			border: 2px solid #16202a;
			max-width: 3.5in;
		}
	}
</style>
