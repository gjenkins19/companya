<script lang="ts">
	import { onMount } from 'svelte';
	import type { SupabaseClient, User } from '@supabase/supabase-js';
	import { getSupabaseBrowserClient } from '$lib/supabase';
	import type { InventoryItem, Profile, SkuCategory, SkuSubcategory } from '$lib/types';

	let supabase = $state<SupabaseClient | null>(null);
	let sessionUser = $state<User | null>(null);
	let profile = $state<Profile | null>(null);
	let authReady = $state(false);
	let authLoading = $state(false);
	let authEmail = $state('');
	let authPassword = $state('');
	let authError = $state('');
	let envError = $state('');

	let loadingData = $state(true);
	let busy = $state(false);
	let errorMessage = $state('');
	let feedbackMessage = $state('');
	let categories = $state<SkuCategory[]>([]);
	let subcategories = $state<SkuSubcategory[]>([]);
	let inventoryItems = $state<Pick<InventoryItem, 'sku'>[]>([]);

	let editingCategoryCode = $state<string | null>(null);
	let categoryCode = $state('');
	let categoryLabel = $state('');
	let categorySortOrder = $state('100');

	let subcategoryCategoryCode = $state<string | null>(null);
	let editingSubcategoryCode = $state<string | null>(null);
	let subcategoryCode = $state('');
	let subcategoryLabel = $state('');
	let subcategorySortOrder = $state('100');

	let isAdmin = $derived.by(() => profile?.role === 'admin');

	function clearAlerts() {
		errorMessage = '';
		feedbackMessage = '';
	}

	function setError(err: unknown, fallback: string) {
		feedbackMessage = '';
		errorMessage = err instanceof Error ? err.message : fallback;
	}

	function clearData() {
		categories = [];
		subcategories = [];
		inventoryItems = [];
	}

	function cleanSku(sku: string): string {
		return sku.toUpperCase().replace(/[^A-Z0-9]/g, '');
	}

	function countCategoryItems(code: string): number {
		return inventoryItems.filter((item) => cleanSku(item.sku).slice(0, 3) === code).length;
	}

	function countSubcategoryItems(category: string, code: string): number {
		return inventoryItems.filter((item) => {
			const sku = cleanSku(item.sku);
			return sku.slice(0, 3) === category && sku.slice(3, 6) === code;
		}).length;
	}

	function getSubcategories(categoryCodeValue: string): SkuSubcategory[] {
		return subcategories.filter((subcategory) => subcategory.category_code === categoryCodeValue);
	}

	function resetCategoryForm() {
		editingCategoryCode = null;
		categoryCode = '';
		categoryLabel = '';
		categorySortOrder = '100';
	}

	function editCategory(category: SkuCategory) {
		editingCategoryCode = category.code;
		categoryCode = category.code;
		categoryLabel = category.label;
		categorySortOrder = String(category.sort_order);
		clearAlerts();
	}

	function startAddSubcategory(categoryCodeValue: string) {
		subcategoryCategoryCode = categoryCodeValue;
		editingSubcategoryCode = null;
		subcategoryCode = '';
		subcategoryLabel = '';
		subcategorySortOrder = '100';
		clearAlerts();
	}

	function editSubcategory(categoryCodeValue: string, subcategory: SkuSubcategory) {
		subcategoryCategoryCode = categoryCodeValue;
		editingSubcategoryCode = subcategory.code;
		subcategoryCode = subcategory.code;
		subcategoryLabel = subcategory.label;
		subcategorySortOrder = String(subcategory.sort_order);
		clearAlerts();
	}

	function resetSubcategoryForm() {
		subcategoryCategoryCode = null;
		editingSubcategoryCode = null;
		subcategoryCode = '';
		subcategoryLabel = '';
		subcategorySortOrder = '100';
	}

	function sanitizeCode(value: string): string {
		return value.toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 3);
	}

	function getSortOrder(value: string): number {
		const parsed = Number(value);
		if (!Number.isInteger(parsed)) {
			throw new Error('Sort order must be a whole number.');
		}
		return parsed;
	}

	async function loadProfile(userId: string) {
		if (!supabase) return;
		const { data, error } = await supabase
			.from('profiles')
			.select('id, email, full_name, role, pricing_tier_id')
			.eq('id', userId)
			.maybeSingle();
		if (error) throw error;
		profile = (data as Profile | null) ?? null;
	}

	async function loadSkuData() {
		if (!supabase || profile?.role !== 'admin') return;
		loadingData = true;
		try {
			const [categoriesRes, subcategoriesRes, inventoryRes] = await Promise.all([
				supabase
					.from('sku_categories')
					.select('code, label, sort_order, created_at')
					.order('sort_order')
					.order('code'),
				supabase
					.from('sku_subcategories')
					.select('category_code, code, label, sort_order, created_at')
					.order('category_code')
					.order('sort_order')
					.order('code'),
				supabase.from('inventory_items').select('sku')
			]);

			if (categoriesRes.error) throw categoriesRes.error;
			if (subcategoriesRes.error) throw subcategoriesRes.error;
			if (inventoryRes.error) throw inventoryRes.error;

			categories = (categoriesRes.data ?? []) as SkuCategory[];
			subcategories = (subcategoriesRes.data ?? []) as SkuSubcategory[];
			inventoryItems = (inventoryRes.data ?? []) as Pick<InventoryItem, 'sku'>[];
		} catch (err) {
			setError(err, 'Failed to load SKU taxonomy.');
		} finally {
			loadingData = false;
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
		const { error } = await supabase.auth.signOut();
		if (error) {
			setError(error, 'Sign-out failed.');
			return;
		}
		sessionUser = null;
		profile = null;
		clearData();
	}

	async function saveCategory(event: SubmitEvent) {
		event.preventDefault();
		if (!supabase || !isAdmin) return;
		busy = true;
		clearAlerts();
		try {
			const code = sanitizeCode(categoryCode);
			if (!/^[A-Z0-9]{3}$/.test(code)) {
				throw new Error('Category code must be exactly 3 uppercase letters or digits.');
			}
			const payload = {
				code,
				label: categoryLabel.trim(),
				sort_order: getSortOrder(categorySortOrder)
			};
			if (!payload.label) throw new Error('Category label is required.');

			if (editingCategoryCode && code !== editingCategoryCode) {
				const matchingItems = countCategoryItems(editingCategoryCode);
				if (
					matchingItems > 0 &&
					!confirm(
						`Change ${editingCategoryCode} to ${code}? ${matchingItems} inventory SKU(s) still use ${editingCategoryCode}; their SKUs will not be changed.`
					)
				) {
					return;
				}
			}

			if (editingCategoryCode) {
				const { error } = await supabase
					.from('sku_categories')
					.update(payload)
					.eq('code', editingCategoryCode);
				if (error) throw error;
				feedbackMessage = `Updated category ${payload.code}.`;
			} else {
				const { error } = await supabase.from('sku_categories').insert(payload);
				if (error) throw error;
				feedbackMessage = `Created category ${payload.code}.`;
			}
			resetCategoryForm();
			await loadSkuData();
		} catch (err) {
			setError(err, 'Could not save SKU category.');
		} finally {
			busy = false;
		}
	}

	async function deleteCategory(category: SkuCategory) {
		if (!supabase || !isAdmin) return;
		const matchingItems = countCategoryItems(category.code);
		const matchingSubcategories = getSubcategories(category.code).length;
		const warning =
			matchingItems > 0
				? ` ${matchingItems} inventory SKU(s) use this category and will remain unchanged.`
				: '';
		const cascadeWarning =
			matchingSubcategories > 0
				? ` Its ${matchingSubcategories} sub-categories will also be deleted.`
				: '';
		if (!confirm(`Delete ${category.code} — ${category.label}?${warning}${cascadeWarning}`)) return;

		busy = true;
		clearAlerts();
		try {
			const { error } = await supabase
				.from('sku_categories')
				.delete()
				.eq('code', category.code);
			if (error) throw error;
			if (editingCategoryCode === category.code) resetCategoryForm();
			if (subcategoryCategoryCode === category.code) resetSubcategoryForm();
			feedbackMessage = `Deleted category ${category.code}.`;
			await loadSkuData();
		} catch (err) {
			setError(err, 'Could not delete SKU category.');
		} finally {
			busy = false;
		}
	}

	async function saveSubcategory(event: SubmitEvent) {
		event.preventDefault();
		if (!supabase || !isAdmin || !subcategoryCategoryCode) return;
		busy = true;
		clearAlerts();
		try {
			const code = sanitizeCode(subcategoryCode);
			if (!/^[A-Z0-9]{3}$/.test(code)) {
				throw new Error('Sub-category code must be exactly 3 uppercase letters or digits.');
			}
			const payload = {
				category_code: subcategoryCategoryCode,
				code,
				label: subcategoryLabel.trim(),
				sort_order: getSortOrder(subcategorySortOrder)
			};
			if (!payload.label) throw new Error('Sub-category label is required.');

			if (editingSubcategoryCode && code !== editingSubcategoryCode) {
				const matchingItems = countSubcategoryItems(
					subcategoryCategoryCode,
					editingSubcategoryCode
				);
				if (
					matchingItems > 0 &&
					!confirm(
						`Change ${editingSubcategoryCode} to ${code}? ${matchingItems} inventory SKU(s) still use ${editingSubcategoryCode}; their SKUs will not be changed.`
					)
				) {
					return;
				}
			}

			if (editingSubcategoryCode) {
				const { error } = await supabase
					.from('sku_subcategories')
					.update(payload)
					.eq('category_code', subcategoryCategoryCode)
					.eq('code', editingSubcategoryCode);
				if (error) throw error;
				feedbackMessage = `Updated sub-category ${payload.code}.`;
			} else {
				const { error } = await supabase.from('sku_subcategories').insert(payload);
				if (error) throw error;
				feedbackMessage = `Created sub-category ${payload.code}.`;
			}
			resetSubcategoryForm();
			await loadSkuData();
		} catch (err) {
			setError(err, 'Could not save SKU sub-category.');
		} finally {
			busy = false;
		}
	}

	async function deleteSubcategory(subcategory: SkuSubcategory) {
		if (!supabase || !isAdmin) return;
		const matchingItems = countSubcategoryItems(subcategory.category_code, subcategory.code);
		const warning =
			matchingItems > 0
				? ` ${matchingItems} inventory SKU(s) use this sub-category and will remain unchanged.`
				: '';
		if (!confirm(`Delete ${subcategory.code} — ${subcategory.label}?${warning}`)) return;

		busy = true;
		clearAlerts();
		try {
			const { error } = await supabase
				.from('sku_subcategories')
				.delete()
				.eq('category_code', subcategory.category_code)
				.eq('code', subcategory.code);
			if (error) throw error;
			if (
				subcategoryCategoryCode === subcategory.category_code &&
				editingSubcategoryCode === subcategory.code
			) {
				resetSubcategoryForm();
			}
			feedbackMessage = `Deleted sub-category ${subcategory.code}.`;
			await loadSkuData();
		} catch (err) {
			setError(err, 'Could not delete SKU sub-category.');
		} finally {
			busy = false;
		}
	}

	onMount(() => {
		let unsubscribe: (() => void) | undefined;
		try {
			const client = getSupabaseBrowserClient();
			supabase = client;

			void client.auth.getSession().then(async ({ data, error }) => {
				if (error) throw error;
				if (data.session?.user) {
					sessionUser = data.session.user;
					await loadProfile(data.session.user.id);
					if (profile?.role === 'admin') await loadSkuData();
				}
			}).catch((err) => {
				setError(err, 'Failed to initialize SKU management.');
			}).finally(() => {
				authReady = true;
			});

			const { data: listener } = client.auth.onAuthStateChange((_event, session) => {
				sessionUser = session?.user ?? null;
				authReady = false;
				if (!session?.user) {
					profile = null;
					clearData();
					authReady = true;
					return;
				}
				void loadProfile(session.user.id)
					.then(async () => {
						if (profile?.role === 'admin') {
							await loadSkuData();
						} else {
							clearData();
						}
					})
					.catch((err) => {
						setError(err, 'Failed to load your admin profile.');
					})
					.finally(() => {
						authReady = true;
					});
			});
			unsubscribe = () => listener.subscription.unsubscribe();
		} catch (err) {
			envError = err instanceof Error ? err.message : 'Supabase is not configured.';
			authReady = true;
			loadingData = false;
		}

		return () => unsubscribe?.();
	});
</script>

<div class="page">
	<header class="topbar">
		<div class="brand">
			<a class="brand-link" href="/" aria-label="Company A home">
				<img class="brand-logo" src="/companya.png" alt="Company A" />
			</a>
			<span class="brand-divider" aria-hidden="true"></span>
			<p class="subtitle">SKU Category Management</p>
		</div>
		<div class="actions">
			<a class="btn btn-secondary btn-link" href="/admin">Admin</a>
			<a class="btn btn-secondary btn-link" href="/admin/calendar">Calendar</a>
			<a class="btn btn-secondary btn-link" href="/admin/units">Units / QR</a>
			<a class="btn btn-secondary btn-link" href="/bookings">Bookings</a>
			{#if sessionUser}
				<span class="role-badge">{profile?.role ?? 'customer'}</span>
				<span class="user-email">{sessionUser.email}</span>
				<button class="btn btn-secondary" onclick={handleSignOut}>Sign out</button>
			{/if}
		</div>
	</header>

	{#if errorMessage}
		<div class="alert alert-danger">{errorMessage}</div>
	{/if}

	{#if envError}
		<div class="alert alert-danger">{envError}</div>
	{:else if !authReady}
		<div class="card empty-state">Checking session…</div>
	{:else if !sessionUser}
		<div class="card auth-card">
			<h2>Admin Sign In</h2>
			<p class="muted">Sign in with an account assigned the <code>admin</code> role.</p>
			{#if authError}
				<div class="alert alert-danger">{authError}</div>
			{/if}
			<form onsubmit={handleSignIn} class="stack">
				<div class="field">
					<label for="sku-admin-email">Email</label>
					<input id="sku-admin-email" type="email" required bind:value={authEmail} />
				</div>
				<div class="field">
					<label for="sku-admin-password">Password</label>
					<input id="sku-admin-password" type="password" required bind:value={authPassword} />
				</div>
				<button class="btn btn-primary" type="submit" disabled={authLoading}>
					{authLoading ? 'Signing in…' : 'Sign in'}
				</button>
			</form>
		</div>
	{:else if !isAdmin}
		<div class="card auth-card">
			<h2>Access Restricted</h2>
			<p class="muted">
				Signed in as <strong>{sessionUser.email}</strong> (role: <code>{profile?.role ?? 'customer'}</code>).
				Admin permissions are required to manage SKU categories.
			</p>
			<a class="btn btn-primary btn-link" href="/bookings">Return to Bookings</a>
		</div>
	{:else}
		{#if feedbackMessage}
			<div class="alert alert-success">{feedbackMessage}</div>
		{/if}

		{#if loadingData}
			<div class="card empty-state">Loading SKU categories…</div>
		{:else}
			<div class="layout">
				<section class="card form-card">
					<h2>{editingCategoryCode ? 'Edit Category' : 'Add Category'}</h2>
					<form class="stack" onsubmit={saveCategory}>
						<div class="field">
							<label for="sku-category-code">Category Code</label>
							<input
								id="sku-category-code"
								value={categoryCode}
								maxlength="3"
								pattern="[A-Za-z0-9]{3}"
								placeholder="AUD"
								required
								disabled={busy}
								oninput={(event) => (categoryCode = sanitizeCode(event.currentTarget.value))}
							/>
						</div>
						<div class="field">
							<label for="sku-category-label">Label</label>
							<input id="sku-category-label" required bind:value={categoryLabel} disabled={busy} />
						</div>
						<div class="field">
							<label for="sku-category-sort">Sort Order</label>
							<input
								id="sku-category-sort"
								type="number"
								step="1"
								required
								bind:value={categorySortOrder}
								disabled={busy}
							/>
						</div>
						<div class="row-gap">
							<button class="btn btn-primary" type="submit" disabled={busy}>
								{editingCategoryCode ? 'Update Category' : 'Create Category'}
							</button>
							{#if editingCategoryCode}
								<button class="btn btn-secondary" type="button" onclick={resetCategoryForm}>
									Cancel
								</button>
							{/if}
						</div>
					</form>
				</section>

				<section class="card categories-card">
					<div class="section-heading">
						<div>
							<h2>SKU Categories</h2>
							<p class="muted">Categories and sub-categories are sorted by their configured order.</p>
						</div>
						<button class="btn btn-secondary btn-sm" onclick={loadSkuData} disabled={busy || loadingData}>
							Refresh
						</button>
					</div>
					{#if categories.length === 0}
						<div class="empty-state">No categories configured.</div>
					{:else}
						<div class="category-list">
							{#each categories as category (category.code)}
								<article class="category-card">
									<div class="category-header">
										<div>
											<div class="category-title">
												<code class="code-badge">{category.code}</code>
												<strong>{category.label}</strong>
											</div>
											<small class="muted">
												Sort {category.sort_order} · {getSubcategories(category.code).length}
												sub-categories · {countCategoryItems(category.code)} matching inventory SKU(s)
											</small>
										</div>
										<div class="row-gap compact-actions">
											<button
												class="btn btn-secondary btn-sm"
												onclick={() => startAddSubcategory(category.code)}
												disabled={busy}
											>
												Add Sub-category
											</button>
											<button
												class="btn btn-secondary btn-sm"
												onclick={() => editCategory(category)}
												disabled={busy}
											>
												Edit
											</button>
											<button
												class="btn btn-secondary btn-sm danger-btn"
												onclick={() => deleteCategory(category)}
												disabled={busy}
											>
												Delete
											</button>
										</div>
									</div>

									<div class="subcategory-list">
										{#each getSubcategories(category.code) as subcategory (subcategory.code)}
											<div class="subcategory-row">
												<div class="subcategory-name">
													<code class="code-badge">{subcategory.code}</code>
													<span>{subcategory.label}</span>
													<small class="muted">
														Sort {subcategory.sort_order} ·
														{countSubcategoryItems(category.code, subcategory.code)} matching SKU(s)
													</small>
												</div>
												<div class="row-gap compact-actions">
													<button
														class="btn btn-secondary btn-sm"
														onclick={() => editSubcategory(category.code, subcategory)}
														disabled={busy}
													>
														Edit
													</button>
													<button
														class="btn btn-secondary btn-sm danger-btn"
														onclick={() => deleteSubcategory(subcategory)}
														disabled={busy}
													>
														Delete
													</button>
												</div>
											</div>
										{:else}
											<p class="muted empty-subcategories">No sub-categories configured.</p>
										{/each}
									</div>

									{#if subcategoryCategoryCode === category.code}
										<form class="subcategory-form stack" onsubmit={saveSubcategory}>
											<h3>
												{editingSubcategoryCode ? 'Edit' : 'Add'} sub-category for
												{category.code}
											</h3>
											<div class="three-col">
												<div class="field">
													<label for={`subcategory-code-${category.code}`}>Code</label>
													<input
														id={`subcategory-code-${category.code}`}
														value={subcategoryCode}
														maxlength="3"
														pattern="[A-Za-z0-9]{3}"
														placeholder="SPK"
														required
														disabled={busy}
														oninput={(event) =>
															(subcategoryCode = sanitizeCode(event.currentTarget.value))}
													/>
												</div>
												<div class="field">
													<label for={`subcategory-label-${category.code}`}>Label</label>
													<input
														id={`subcategory-label-${category.code}`}
														required
														bind:value={subcategoryLabel}
														disabled={busy}
													/>
												</div>
												<div class="field">
													<label for={`subcategory-sort-${category.code}`}>Sort Order</label>
													<input
														id={`subcategory-sort-${category.code}`}
														type="number"
														step="1"
														required
														bind:value={subcategorySortOrder}
														disabled={busy}
													/>
												</div>
											</div>
											<div class="row-gap">
												<button class="btn btn-primary" type="submit" disabled={busy}>
													{editingSubcategoryCode ? 'Update Sub-category' : 'Create Sub-category'}
												</button>
												<button
													class="btn btn-secondary"
													type="button"
													onclick={resetSubcategoryForm}
												>
													Cancel
												</button>
											</div>
										</form>
									{/if}
								</article>
							{/each}
						</div>
					{/if}
				</section>
			</div>
		{/if}
	{/if}
</div>

<style>
	.page {
		max-width: 1280px;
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

	.subtitle,
	.muted {
		color: var(--text-muted);
	}

	.subtitle {
		margin: 0;
		font-size: 0.875rem;
	}

	.actions,
	.row-gap {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 0.65rem;
	}

	.user-email {
		font-size: 0.875rem;
		color: var(--text-muted);
	}

	.role-badge,
	.code-badge {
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

	.auth-card h2,
	.form-card h2,
	.categories-card h2 {
		margin: 0 0 0.5rem;
	}

	.auth-card .muted {
		margin: 0 0 1rem;
	}

	.layout {
		display: grid;
		grid-template-columns: minmax(260px, 0.75fr) minmax(0, 1.75fr);
		align-items: start;
		gap: 1rem;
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

	input {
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

	.code-badge {
		display: inline-flex;
		align-items: center;
		border-radius: 6px;
		font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
		letter-spacing: 0.04em;
	}

	.role-badge {
		text-transform: capitalize;
		border-radius: 999px;
	}

	.danger-btn {
		color: var(--danger);
	}

	.danger-btn:hover {
		background: var(--danger-soft);
	}

	.section-heading,
	.category-header,
	.subcategory-row,
	.category-title,
	.subcategory-name {
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 0.75rem;
	}

	.section-heading {
		margin-bottom: 1rem;
	}

	.section-heading .muted {
		margin: 0;
		font-size: 0.85rem;
	}

	.category-list {
		display: flex;
		flex-direction: column;
		gap: 0.75rem;
	}

	.category-card {
		border: 1px solid var(--border);
		border-radius: 10px;
		padding: 1rem;
	}

	.category-title,
	.subcategory-name {
		justify-content: flex-start;
	}

	.category-title {
		margin-bottom: 0.35rem;
	}

	.category-header small,
	.subcategory-name small {
		font-size: 0.78rem;
	}

	.subcategory-list {
		margin-top: 0.75rem;
		border-top: 1px solid var(--border);
	}

	.subcategory-row {
		padding: 0.65rem 0;
		border-bottom: 1px solid var(--border);
	}

	.empty-subcategories {
		margin: 0;
		padding: 0.75rem 0;
		font-size: 0.85rem;
	}

	.subcategory-form {
		margin-top: 0.85rem;
		padding: 0.9rem;
		border-radius: 8px;
		background: var(--surface-muted);
	}

	.subcategory-form h3 {
		margin: 0;
		font-size: 0.95rem;
	}

	.three-col {
		display: grid;
		grid-template-columns: repeat(3, minmax(0, 1fr));
		gap: 0.75rem;
	}

	.compact-actions {
		gap: 0.4rem;
	}

	.empty-state {
		text-align: center;
		color: var(--text-muted);
		padding: 2rem;
	}

	.alert {
		border-radius: 8px;
		padding: 0.65rem 0.85rem;
		font-size: 0.86rem;
		margin-bottom: 0.85rem;
	}

	.alert-success {
		background: var(--success-soft);
		color: var(--success);
	}

	.alert-danger {
		background: var(--danger-soft);
		color: var(--danger);
	}

	@media (max-width: 900px) {
		.layout {
			grid-template-columns: 1fr;
		}
	}

	@media (max-width: 680px) {
		.three-col {
			grid-template-columns: 1fr;
		}

		.category-header,
		.subcategory-row {
			align-items: flex-start;
			flex-direction: column;
		}

		.subcategory-name {
			flex-wrap: wrap;
		}

		.section-heading {
			align-items: flex-start;
		}
	}
</style>
