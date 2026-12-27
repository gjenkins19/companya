<script lang="ts">
	import { onMount } from 'svelte';
	import type { SupabaseClient, User } from '@supabase/supabase-js';
	import QRCode from 'qrcode';
	import { getSupabaseBrowserClient } from '$lib/supabase';
	import type { InventoryItem, InventoryUnit, Profile, UnitStatus } from '$lib/types';

	type StatusFilter = 'all' | UnitStatus;

	const UNIT_STATUSES: UnitStatus[] = ['available', 'broken', 'maintenance', 'retired'];
	const STATUS_FILTERS: StatusFilter[] = ['all', 'available', 'broken', 'maintenance', 'retired'];

	let supabase = $state<SupabaseClient | null>(null);
	let envError = $state('');
	let authReady = $state(false);
	let originUrl = $state('');

	// Auth state
	let sessionUser = $state<User | null>(null);
	let profile = $state<Profile | null>(null);
	let authEmail = $state('');
	let authPassword = $state('');
	let authLoading = $state(false);
	let authError = $state('');

	// Data state
	let loadingData = $state(false);
	let busy = $state(false);
	let feedbackMessage = $state('');
	let errorMessage = $state('');
	let inventoryItems = $state<InventoryItem[]>([]);
	let units = $state<InventoryUnit[]>([]);

	// Filters & view state
	let selectedItemFilter = $state('all');
	let statusFilter = $state<StatusFilter>('all');
	let printMode = $state(false);
	let qrSvgs = $state<Record<string, string>>({});

	// Add / Bulk Generate form
	let newUnitItemId = $state('');
	let newUnitCount = $state('1');
	let newUnitSerial = $state('');
	let newUnitStatus = $state<UnitStatus>('available');
	let newUnitIssue = $state('');
	let newUnitNotes = $state('');

	let isStaffOrAdmin = $derived.by(
		() => profile?.role === 'admin' || profile?.role === 'staff'
	);

	let itemsById = $derived.by(
		() => new Map(inventoryItems.map((item) => [item.id, item]))
	);

	let filteredByItem = $derived.by(() => {
		if (selectedItemFilter === 'all') return units;
		return units.filter((u) => u.inventory_item_id === selectedItemFilter);
	});

	let statusCounts = $derived.by(() => {
		const counts: Record<StatusFilter, number> = {
			all: filteredByItem.length,
			available: 0,
			broken: 0,
			maintenance: 0,
			retired: 0
		};
		for (const u of filteredByItem) {
			counts[u.status] += 1;
		}
		return counts;
	});

	let filteredUnits = $derived.by(() => {
		if (statusFilter === 'all') return filteredByItem;
		return filteredByItem.filter((u) => u.status === statusFilter);
	});

	function clearAlerts() {
		feedbackMessage = '';
		errorMessage = '';
	}

	function setSuccess(msg: string) {
		errorMessage = '';
		feedbackMessage = msg;
	}

	function setError(err: unknown, fallback: string) {
		feedbackMessage = '';
		errorMessage = err instanceof Error ? err.message : fallback;
	}

	function getUnitItemLabel(unit: InventoryUnit): string {
		const item = itemsById.get(unit.inventory_item_id);
		return item ? item.name : unit.inventory_item?.name ?? 'Inventory item';
	}

	function getUnitSku(unit: InventoryUnit): string {
		const item = itemsById.get(unit.inventory_item_id);
		return item ? item.sku : unit.inventory_item?.sku ?? 'SKU';
	}

	function getUnitScanUrl(unitId: string): string {
		const base = originUrl || (typeof window !== 'undefined' ? window.location.origin : '');
		return `${base}/admin/units/${unitId}`;
	}

	async function ensureQrCodes(targetUnits: InventoryUnit[]) {
		if (typeof window === 'undefined') return;
		const nextMap: Record<string, string> = { ...qrSvgs };
		let changed = false;

		for (const unit of targetUnits) {
			if (nextMap[unit.id]) continue;
			try {
				nextMap[unit.id] = await QRCode.toString(getUnitScanUrl(unit.id), {
					type: 'svg',
					margin: 1,
					width: 128,
					errorCorrectionLevel: 'M'
				});
				changed = true;
			} catch {
				// Ignore QR render errors for individual rows
			}
		}

		if (changed) {
			qrSvgs = nextMap;
		}
	}

	async function enterPrintMode() {
		printMode = true;
		await ensureQrCodes(filteredUnits);
	}

	async function loadProfile(userId: string) {
		if (!supabase) return;
		const { data, error } = await supabase
			.from('profiles')
			.select('id, email, full_name, role, pricing_tier_id')
			.eq('id', userId)
			.maybeSingle();

		if (error) {
			setError(error, 'Failed to load profile.');
			return;
		}
		profile = (data as Profile | null) ?? null;
	}

	async function loadData() {
		if (!supabase || !isStaffOrAdmin) return;
		loadingData = true;
		clearAlerts();
		try {
			const [itemsRes, unitsRes] = await Promise.all([
				supabase
					.from('inventory_items')
					.select('id, sku, name, description, total_qty, broken_qty, issue_description, unit_price, active')
					.order('name'),
				supabase
					.from('inventory_units')
					.select(
						'id, inventory_item_id, asset_tag, serial_number, qr_code, status, issue_description, notes, created_at, updated_at, inventory_item:inventory_items(id, sku, name, unit_price, active)'
					)
					.order('asset_tag', { ascending: true })
			]);

			if (itemsRes.error) throw itemsRes.error;
			if (unitsRes.error) throw unitsRes.error;

			inventoryItems = (itemsRes.data ?? []) as InventoryItem[];
			units = (unitsRes.data ?? []) as unknown as InventoryUnit[];

			if (!newUnitItemId && inventoryItems.length > 0) {
				newUnitItemId =
					selectedItemFilter !== 'all' ? selectedItemFilter : inventoryItems[0].id;
			}

			if (printMode) {
				await ensureQrCodes(filteredUnits);
			}
		} catch (err) {
			setError(err, 'Failed to load inventory units.');
		} finally {
			loadingData = false;
		}
	}

	function computeNextAssetTags(sku: string, count: number): string[] {
		const prefix = sku.trim().toUpperCase();
		const used = new Set(units.map((u) => u.asset_tag.toUpperCase()));
		const tags: string[] = [];
		let seq = 1;

		while (tags.length < count) {
			const candidate = `${prefix}-${String(seq).padStart(3, '0')}`;
			if (!used.has(candidate)) {
				tags.push(candidate);
				used.add(candidate);
			}
			seq += 1;
		}

		return tags;
	}

	async function handleAddUnits(event: SubmitEvent) {
		event.preventDefault();
		if (!supabase || !newUnitItemId) return;
		const parentItem = itemsById.get(newUnitItemId);
		if (!parentItem) {
			setError(new Error('Select a valid SKU first.'), 'Select a valid SKU first.');
			return;
		}

		const count = Math.min(50, Math.max(1, Math.floor(Number(newUnitCount || 1))));
		const tags = computeNextAssetTags(parentItem.sku, count);
		const rows = tags.map((tag) => ({
			inventory_item_id: parentItem.id,
			asset_tag: tag,
			qr_code: tag,
			serial_number: count === 1 ? newUnitSerial.trim() || null : null,
			status: newUnitStatus,
			issue_description: newUnitIssue.trim() || null,
			notes: newUnitNotes.trim() || null
		}));

		busy = true;
		clearAlerts();
		try {
			const { error } = await supabase.from('inventory_units').insert(rows);
			if (error) throw error;

			setSuccess(
				count === 1
					? `Created unit ${tags[0]}.`
					: `Created ${count} units (${tags[0]} – ${tags[tags.length - 1]}).`
			);
			newUnitCount = '1';
			newUnitSerial = '';
			newUnitStatus = 'available';
			newUnitIssue = '';
			newUnitNotes = '';
			await loadData();
		} catch (err) {
			setError(err, 'Could not create unit(s).');
		} finally {
			busy = false;
		}
	}

	async function updateUnitStatus(unitId: string, status: UnitStatus) {
		if (!supabase) return;
		busy = true;
		clearAlerts();
		try {
			const { error } = await supabase
				.from('inventory_units')
				.update({ status })
				.eq('id', unitId);
			if (error) throw error;
			units = units.map((u) => (u.id === unitId ? { ...u, status } : u));
			setSuccess(`Updated unit status to ${status}. Parent SKU counts synced automatically.`);
		} catch (err) {
			setError(err, 'Could not update unit status.');
		} finally {
			busy = false;
		}
	}

	async function deleteUnit(unit: InventoryUnit) {
		if (!supabase) return;
		if (!confirm(`Delete unit ${unit.asset_tag}? Parent SKU total_qty will adjust automatically.`)) {
			return;
		}
		busy = true;
		clearAlerts();
		try {
			const { error } = await supabase.from('inventory_units').delete().eq('id', unit.id);
			if (error) throw error;
			setSuccess(`Deleted unit ${unit.asset_tag}.`);
			await loadData();
		} catch (err) {
			setError(err, 'Could not delete unit.');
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
		inventoryItems = [];
		units = [];
	}

	onMount(() => {
		originUrl = window.location.origin;
		const params = new URLSearchParams(window.location.search);
		const itemParam = params.get('item');
		if (itemParam) {
			selectedItemFilter = itemParam;
			newUnitItemId = itemParam;
		}

		let unsubscribe: (() => void) | undefined;

		try {
			const client = getSupabaseBrowserClient();
			supabase = client;

			void client.auth.getSession().then(async ({ data }) => {
				if (data.session?.user) {
					sessionUser = data.session.user;
					await loadProfile(data.session.user.id);
					if (profile?.role === 'admin' || profile?.role === 'staff') {
						await loadData();
					}
				}
				authReady = true;
			});

			const { data: listener } = client.auth.onAuthStateChange((_event, session) => {
				sessionUser = session?.user ?? null;
				if (session?.user) {
					void loadProfile(session.user.id).then(() => {
						if (profile?.role === 'admin' || profile?.role === 'staff') {
							void loadData();
						}
					});
				} else {
					profile = null;
					units = [];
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
		<div class="brand">
			<a class="brand-link" href="/" aria-label="Company A home">
				<img class="brand-logo" src="/companya.png" alt="Company A" />
			</a>
			<span class="brand-divider" aria-hidden="true"></span>
			<p class="subtitle">Serialized Units &amp; QR Labels</p>
		</div>

		<div class="actions">
			<a class="btn btn-secondary btn-link" href="/admin">Admin Console</a>
			<a class="btn btn-secondary btn-link" href="/admin/calendar">Calendar</a>
			<a class="btn btn-secondary btn-link" href="/bookings">← Booking Page</a>
			{#if sessionUser}
				<span class="role-badge">{profile?.role ?? 'customer'}</span>
				<button class="btn btn-secondary" onclick={handleSignOut}>Sign out</button>
			{/if}
		</div>
	</header>

	{#if envError}
		<div class="alert alert-danger no-print">{envError}</div>
	{:else if !authReady}
		<div class="card empty-state no-print">Checking session…</div>
	{:else if !sessionUser}
		<div class="card auth-card no-print">
			<h2>Admin / Staff Sign In</h2>
			<p class="muted">
				Sign in with an account assigned the <code>admin</code> or <code>staff</code> role to manage serialized units and QR labels.
			</p>
			{#if authError}
				<div class="alert alert-danger">{authError}</div>
			{/if}
			<form onsubmit={handleSignIn} class="stack">
				<div class="field">
					<label for="units-email">Email</label>
					<input id="units-email" type="email" required bind:value={authEmail} />
				</div>
				<div class="field">
					<label for="units-password">Password</label>
					<input id="units-password" type="password" required bind:value={authPassword} />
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
				Admin or staff permissions are required to view unit asset tags and QR codes.
			</p>
			<div class="row-gap">
				<a class="btn btn-primary btn-link" href="/bookings">Return to Booking Page</a>
				<button class="btn btn-secondary" onclick={handleSignOut}>Sign out</button>
			</div>
		</div>
	{:else}
		<section class="toolbar card no-print">
			<div class="filter-controls">
				<div class="field inline-field">
					<label for="sku-filter">SKU</label>
					<select
						id="sku-filter"
						bind:value={selectedItemFilter}
						onchange={() => {
							if (selectedItemFilter !== 'all') newUnitItemId = selectedItemFilter;
							if (printMode) void ensureQrCodes(filteredUnits);
						}}
					>
						<option value="all">All SKUs ({units.length} units)</option>
						{#each inventoryItems as item (item.id)}
							<option value={item.id}>{item.name} ({item.sku})</option>
						{/each}
					</select>
				</div>
			</div>

			<div class="row-gap">
				{#if printMode}
					<button class="btn btn-secondary btn-sm" onclick={() => (printMode = false)}>
						← Back to Table
					</button>
					<button class="btn btn-primary btn-sm" onclick={() => window.print()}>
						Print Labels ({filteredUnits.length})
					</button>
				{:else}
					<button class="btn btn-primary btn-sm" onclick={enterPrintMode}>
						Print QR Labels ({filteredUnits.length})
					</button>
					<button class="btn btn-secondary btn-sm" onclick={loadData} disabled={loadingData || busy}>
						{loadingData ? 'Refreshing…' : 'Refresh'}
					</button>
				{/if}
			</div>
		</section>

		<div class="filter-bar no-print" role="group" aria-label="Filter units by status">
			{#each STATUS_FILTERS as filter}
				<button
					class="filter-pill"
					class:active={statusFilter === filter}
					onclick={() => {
						statusFilter = filter;
						if (printMode) void ensureQrCodes(filteredUnits);
					}}
				>
					<span>{filter}</span>
					<span class="filter-count">{statusCounts[filter]}</span>
				</button>
			{/each}
		</div>

		{#if feedbackMessage}
			<div class="alert alert-success no-print">{feedbackMessage}</div>
		{/if}
		{#if errorMessage}
			<div class="alert alert-danger no-print">{errorMessage}</div>
		{/if}

		{#if printMode}
			{#if filteredUnits.length === 0}
				<div class="card empty-state">No units match the current filter.</div>
			{:else}
				<div class="labels-grid">
					{#each filteredUnits as unit (unit.id)}
						<article class="label-card">
							<div class="qr-box">
								{#if qrSvgs[unit.id]}
									{@html qrSvgs[unit.id]}
								{:else}
									<span class="muted small">QR…</span>
								{/if}
							</div>
							<div class="label-meta">
								<div class="label-brand">Company A, LLC</div>
								<div class="label-tag">{unit.asset_tag}</div>
								<div class="label-name">{getUnitItemLabel(unit)}</div>
								<div class="label-sku">{getUnitSku(unit)}</div>
								{#if unit.serial_number}
									<div class="label-serial">S/N: {unit.serial_number}</div>
								{/if}
							</div>
						</article>
					{/each}
				</div>
			{/if}
		{:else}
			<div class="split">
				<section class="card no-print">
					<h2>Add / Generate Units</h2>
					<p class="muted small">
						Auto-generates unique <code>&lt;SKU&gt;-NNN</code> asset tags and syncs parent SKU quantities automatically.
					</p>
					<form onsubmit={handleAddUnits} class="stack">
						<div class="field">
							<label for="new-unit-sku">Inventory SKU</label>
							<select id="new-unit-sku" required bind:value={newUnitItemId}>
								{#each inventoryItems as item (item.id)}
									<option value={item.id}>{item.name} ({item.sku})</option>
								{/each}
							</select>
						</div>
						<div class="two-col">
							<div class="field">
								<label for="new-unit-count">How many units?</label>
								<input id="new-unit-count" type="number" min="1" max="50" required bind:value={newUnitCount} />
							</div>
							<div class="field">
								<label for="new-unit-status">Initial Status</label>
								<select id="new-unit-status" bind:value={newUnitStatus}>
									{#each UNIT_STATUSES as st}
										<option value={st}>{st}</option>
									{/each}
								</select>
							</div>
						</div>
						{#if Number(newUnitCount) === 1}
							<div class="field">
								<label for="new-unit-serial">Serial Number (optional)</label>
								<input id="new-unit-serial" placeholder="MFG-123456" bind:value={newUnitSerial} />
							</div>
						{/if}
						<div class="field">
							<label for="new-unit-issue">Issue Description (optional)</label>
							<textarea id="new-unit-issue" rows="2" bind:value={newUnitIssue}></textarea>
						</div>
						<div class="field">
							<label for="new-unit-notes">Notes (optional)</label>
							<textarea id="new-unit-notes" rows="2" bind:value={newUnitNotes}></textarea>
						</div>
						<button class="btn btn-primary" type="submit" disabled={busy || !newUnitItemId}>
							{Number(newUnitCount) > 1 ? `Generate ${newUnitCount} Units` : 'Add Unit'}
						</button>
					</form>
				</section>

				<section class="card table-card">
					<h2>Physical Units ({filteredUnits.length})</h2>
					{#if filteredUnits.length === 0}
						<p class="muted">No serialized units found for this filter.</p>
					{:else}
						<div class="table-wrap">
							<table>
								<thead>
									<tr>
										<th>Asset Tag</th>
										<th>Item / SKU</th>
										<th>Serial #</th>
										<th>Status</th>
										<th>Actions</th>
									</tr>
								</thead>
								<tbody>
									{#each filteredUnits as unit (unit.id)}
										<tr>
											<td class="mono">
												<a href={`/admin/units/${unit.id}`}>{unit.asset_tag}</a>
											</td>
											<td>
												<strong>{getUnitItemLabel(unit)}</strong>
												<small class="cell-sub mono">{getUnitSku(unit)}</small>
												{#if unit.issue_description}
													<small class="cell-issue">
														<strong>Issue:</strong> {unit.issue_description}
													</small>
												{/if}
											</td>
											<td class="mono">{unit.serial_number ?? '—'}</td>
											<td>
												<select
													class="status-select status-{unit.status}"
													value={unit.status}
													disabled={busy}
													onchange={(e) =>
														updateUnitStatus(
															unit.id,
															(e.currentTarget as HTMLSelectElement).value as UnitStatus
														)}
												>
													{#each UNIT_STATUSES as st}
														<option value={st}>{st}</option>
													{/each}
												</select>
											</td>
											<td class="actions-cell">
												<a class="link-btn" href={`/admin/units/${unit.id}`}>Edit / QR</a>
												<button class="link-btn danger" onclick={() => deleteUnit(unit)} disabled={busy}>
													Delete
												</button>
											</td>
										</tr>
									{/each}
								</tbody>
							</table>
						</div>
					{/if}
				</section>
			</div>
		{/if}
	{/if}
</div>

<style>
	.page {
		max-width: 1320px;
		margin: 0 auto;
		padding: 1.5rem 1rem 3rem;
	}

	.topbar {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		justify-content: space-between;
		gap: 1rem;
		margin-bottom: 1.25rem;
	}

	.brand {
		display: flex;
		align-items: center;
		gap: 0.75rem;
	}

	.brand-link {
		display: inline-flex;
		align-items: center;
		text-decoration: none;
		flex-shrink: 0;
	}

	.brand-logo {
		height: 42px;
		width: auto;
		max-width: 100%;
		object-fit: contain;
		display: block;
		mix-blend-mode: multiply;
	}

	.brand-divider {
		width: 1px;
		height: 24px;
		background: var(--border);
		flex-shrink: 0;
	}

	.subtitle {
		margin: 0;
		font-size: 0.875rem;
		color: var(--text-muted);
	}

	.actions {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 0.6rem;
	}

	.role-badge {
		text-transform: capitalize;
		background: var(--primary-soft);
		color: var(--primary);
		font-size: 0.78rem;
		font-weight: 700;
		padding: 0.25rem 0.65rem;
		border-radius: 999px;
	}

	.card {
		background: var(--surface);
		border: 1px solid var(--border);
		border-radius: var(--radius);
		box-shadow: var(--shadow);
		padding: 1.15rem;
	}

	.auth-card {
		max-width: 440px;
		margin: 3rem auto;
	}

	.toolbar {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		justify-content: space-between;
		gap: 0.75rem;
		padding: 0.85rem 1rem;
		margin-bottom: 0.75rem;
	}

	.inline-field {
		flex-direction: row !important;
		align-items: center;
		gap: 0.5rem;
	}

	.filter-bar {
		display: flex;
		flex-wrap: wrap;
		gap: 0.45rem;
		margin-bottom: 0.9rem;
	}

	.filter-pill {
		display: inline-flex;
		align-items: center;
		gap: 0.4rem;
		border: 1px solid var(--border);
		background: var(--surface);
		color: var(--text);
		border-radius: 999px;
		padding: 0.32rem 0.75rem;
		font-size: 0.8rem;
		font-weight: 600;
		cursor: pointer;
		text-transform: capitalize;
	}

	.filter-pill.active {
		border-color: var(--primary);
		background: var(--primary-soft);
		color: var(--primary);
	}

	.filter-count {
		font-size: 0.74rem;
		opacity: 0.75;
	}

	.split {
		display: grid;
		grid-template-columns: 340px minmax(0, 1fr);
		gap: 1.15rem;
		align-items: start;
	}

	@media (max-width: 980px) {
		.split {
			grid-template-columns: 1fr;
		}
	}

	h2 {
		margin: 0 0 0.75rem;
		font-size: 1.05rem;
	}

	.stack {
		display: flex;
		flex-direction: column;
		gap: 0.75rem;
	}

	.two-col {
		display: grid;
		grid-template-columns: 1fr 1fr;
		gap: 0.6rem;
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
		padding: 0.5rem 0.65rem;
		background: var(--surface);
		font-size: 0.88rem;
	}

	.table-wrap {
		overflow-x: auto;
	}

	table {
		width: 100%;
		border-collapse: collapse;
		font-size: 0.86rem;
	}

	th,
	td {
		text-align: left;
		padding: 0.6rem 0.55rem;
		border-bottom: 1px solid var(--surface-muted);
		vertical-align: top;
	}

	th {
		font-size: 0.76rem;
		text-transform: uppercase;
		letter-spacing: 0.03em;
		color: var(--text-muted);
		border-bottom-color: var(--border);
	}

	.mono {
		font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
		font-size: 0.8rem;
		white-space: nowrap;
	}

	.cell-sub {
		display: block;
		font-size: 0.75rem;
		color: var(--text-muted);
	}

	.cell-issue {
		display: block;
		font-size: 0.75rem;
		color: var(--danger);
		background: var(--danger-soft);
		padding: 0.18rem 0.45rem;
		border-radius: 6px;
		margin-top: 0.25rem;
	}

	.status-select {
		text-transform: capitalize;
		font-weight: 600;
		padding: 0.3rem 0.45rem;
	}

	.status-available {
		color: var(--success);
	}

	.status-broken {
		color: var(--danger);
	}

	.status-maintenance {
		color: var(--warning);
	}

	.status-retired {
		color: var(--text-muted);
	}

	.actions-cell {
		white-space: nowrap;
		display: flex;
		gap: 0.65rem;
		align-items: center;
	}

	/* Printable QR Label Grid */
	.labels-grid {
		display: grid;
		grid-template-columns: repeat(auto-fill, minmax(260px, 1fr));
		gap: 0.9rem;
	}

	.label-card {
		background: #fff;
		border: 1.5px solid #16202a;
		border-radius: 8px;
		padding: 0.75rem;
		display: flex;
		align-items: center;
		gap: 0.75rem;
		break-inside: avoid;
		page-break-inside: avoid;
	}

	.qr-box {
		width: 96px;
		height: 96px;
		flex-shrink: 0;
		display: grid;
		place-items: center;
	}

	.qr-box :global(svg) {
		width: 100%;
		height: 100%;
		display: block;
	}

	.label-meta {
		min-width: 0;
	}

	.label-brand {
		font-size: 0.66rem;
		font-weight: 700;
		text-transform: uppercase;
		letter-spacing: 0.05em;
		color: #52606d;
	}

	.label-tag {
		font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
		font-size: 1.05rem;
		font-weight: 800;
		color: #16202a;
		margin: 0.1rem 0;
	}

	.label-name {
		font-size: 0.82rem;
		font-weight: 600;
		color: #16202a;
		line-height: 1.25;
	}

	.label-sku,
	.label-serial {
		font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
		font-size: 0.7rem;
		color: #52606d;
		margin-top: 0.15rem;
	}

	@media print {
		.no-print {
			display: none !important;
		}
		.page {
			max-width: none;
			padding: 0;
			margin: 0;
		}
		.labels-grid {
			grid-template-columns: repeat(3, 1fr);
			gap: 0.35in;
		}
		.label-card {
			box-shadow: none;
			border-radius: 4px;
		}
	}

	.btn {
		border: 1px solid transparent;
		border-radius: 8px;
		padding: 0.5rem 0.9rem;
		font-size: 0.88rem;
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

	.link-btn {
		border: 0;
		background: transparent;
		color: var(--primary);
		font-weight: 600;
		font-size: 0.82rem;
		cursor: pointer;
		padding: 0;
		text-decoration: none;
	}

	.link-btn.danger {
		color: var(--danger);
	}

	.row-gap {
		display: flex;
		flex-wrap: wrap;
		gap: 0.5rem;
	}

	.alert {
		border-radius: 8px;
		padding: 0.65rem 0.85rem;
		font-size: 0.86rem;
		margin-bottom: 0.9rem;
	}

	.alert-success {
		background: var(--success-soft);
		color: var(--success);
	}

	.alert-danger {
		background: var(--danger-soft);
		color: var(--danger);
	}

	.muted {
		color: var(--text-muted);
		font-size: 0.88rem;
		margin: 0 0 0.7rem;
	}

	.small {
		font-size: 0.78rem;
	}

	.empty-state {
		text-align: center;
		color: var(--text-muted);
		padding: 2rem;
	}
</style>
