<script lang="ts">
	import { onMount } from 'svelte';
	import { goto } from '$app/navigation';
	import type { SupabaseClient, User } from '@supabase/supabase-js';
	import { getSupabaseBrowserClient } from '$lib/supabase';
	import { sanitizeHttpUrl } from '$lib/url';
	import type { InventoryItem, PackageRecord, Profile } from '$lib/types';

	interface GalleryCard {
		key: string;
		kind: 'package' | 'item';
		name: string;
		prefix: string;
		sku: string;
		description: string | null;
		imageUrl: string | null;
	}

	const SERVICES = [
		{
			tag: 'PA & Sound',
			title: 'Live Sound & PA Systems',
			body: 'Powered tops, subwoofers, monitors, and stands sized for outdoor festivals, corporate keynotes, and private venues across the Treasure Valley.'
		},
		{
			tag: 'Control',
			title: 'Digital Mixing & Control',
			body: 'Stagebox and rack-mounted digital consoles with tablet control for fast setup, clean routing, and reliable live soundchecks.'
		},
		{
			tag: 'Bundles',
			title: 'Event Packages & Turnkey Setup',
			body: 'Pre-configured rental bundles that combine matched speakers, mixers, and stands with straightforward bundle pricing.'
		},
		{
			tag: 'Logistics',
			title: 'Fast Quoting & Delivery/Pickup',
			body: 'Check live date availability, build an itemized quote online in minutes, and coordinate local Boise pickup or scheduled delivery.'
		}
	];

	const PREFIX_LABELS: Record<string, string> = {
		PKG: 'Package',
		AUD: 'Audio',
		LGT: 'Lighting',
		VID: 'Video',
		PWR: 'Power',
		STG: 'Staging',
		MIC: 'Microphones',
		CAB: 'Cables',
		GEN: 'General'
	};

	let supabase = $state<SupabaseClient | null>(null);
	let envError = $state('');

	// Auth state
	let sessionUser = $state<User | null>(null);
	let profile = $state<Profile | null>(null);
	let showAuthModal = $state(false);
	let authMode = $state<'signin' | 'signup'>('signin');
	let authEmail = $state('');
	let authPassword = $state('');
	let authFullName = $state('');
	let authLoading = $state(false);
	let authError = $state('');

	// Gallery state
	let catalogLoading = $state(true);
	let catalogError = $state('');
	let items = $state<InventoryItem[]>([]);
	let packages = $state<PackageRecord[]>([]);
	let brokenImages = $state<Record<string, boolean>>({});

	let isStaffOrAdmin = $derived.by(
		() => profile?.role === 'admin' || profile?.role === 'staff'
	);

	function getSkuPrefix(sku: string | null | undefined, fallback = 'GEN'): string {
		const cleaned = (sku ?? '').trim().toUpperCase().replace(/[^A-Z0-9]/g, '');
		if (cleaned.length >= 3) return cleaned.slice(0, 3);
		if (cleaned.length > 0) return cleaned;
		return fallback;
	}

	function getPrefixLabel(prefix: string): string {
		return PREFIX_LABELS[prefix] ?? prefix;
	}

	function markImageBroken(key: string) {
		if (!brokenImages[key]) {
			brokenImages = { ...brokenImages, [key]: true };
		}
	}

	let galleryCards = $derived.by<GalleryCard[]>(() => {
		const pkgCards: GalleryCard[] = packages.map((pkg) => {
			const prefix = pkg.sku ? getSkuPrefix(pkg.sku, 'PKG') : 'PKG';
			return {
				key: `pkg:${pkg.id}`,
				kind: 'package',
				name: pkg.name,
				prefix,
				sku: pkg.sku ?? 'PKG',
				description: pkg.description,
				imageUrl: sanitizeHttpUrl(pkg.image_url)
			};
		});

		const itemCards: GalleryCard[] = items.map((item) => {
			const prefix = getSkuPrefix(item.sku, 'GEN');
			return {
				key: `item:${item.id}`,
				kind: 'item',
				name: item.name,
				prefix,
				sku: item.sku,
				description: item.description,
				imageUrl: sanitizeHttpUrl(item.image_url)
			};
		});

		return [...pkgCards, ...itemCards];
	});

	function openAuth(mode: 'signin' | 'signup') {
		authError = '';
		authMode = mode;
		showAuthModal = true;
	}

	async function loadProfile(userId: string) {
		if (!supabase) return;
		const { data } = await supabase
			.from('profiles')
			.select('id, email, full_name, role, pricing_tier_id')
			.eq('id', userId)
			.maybeSingle();

		profile = (data as Profile | null) ?? null;
	}

	async function loadGallery() {
		if (!supabase) {
			catalogLoading = false;
			return;
		}

		catalogLoading = true;
		catalogError = '';

		try {
			const [pkgRes, itemRes] = await Promise.all([
				supabase
					.from('packages')
					.select('id, sku, name, description, fixed_price, discount_pct, active, image_url')
					.eq('active', true)
					.order('name', { ascending: true }),
				supabase
					.from('inventory_items')
					.select('id, sku, name, description, total_qty, unit_price, active, image_url')
					.eq('active', true)
					.order('sku', { ascending: true })
			]);

			if (pkgRes.error) throw pkgRes.error;
			if (itemRes.error) throw itemRes.error;

			packages = (pkgRes.data ?? []) as unknown as PackageRecord[];
			items = (itemRes.data ?? []) as unknown as InventoryItem[];
		} catch (err) {
			catalogError = err instanceof Error ? err.message : 'Unable to load equipment gallery.';
		} finally {
			catalogLoading = false;
		}
	}

	async function handleAuthSubmit(event: SubmitEvent) {
		event.preventDefault();
		if (!supabase) return;

		authLoading = true;
		authError = '';

		try {
			if (authMode === 'signin') {
				const { error } = await supabase.auth.signInWithPassword({
					email: authEmail.trim(),
					password: authPassword
				});
				if (error) throw error;
				showAuthModal = false;
				authPassword = '';
				await goto('/bookings');
			} else {
				const { data, error } = await supabase.auth.signUp({
					email: authEmail.trim(),
					password: authPassword,
					options: {
						data: {
							full_name: authFullName.trim() || authEmail.trim()
						}
					}
				});
				if (error) throw error;
				showAuthModal = false;
				authPassword = '';
				if (data.session) {
					await goto('/bookings');
				} else {
					authError = '';
					await goto('/bookings');
				}
			}
		} catch (err) {
			authError = err instanceof Error ? err.message : 'Authentication failed.';
		} finally {
			authLoading = false;
		}
	}

	async function handleSignOut() {
		if (!supabase) return;
		await supabase.auth.signOut();
		sessionUser = null;
		profile = null;
	}

	onMount(() => {
		let unsubscribe: (() => void) | undefined;

		try {
			const client = getSupabaseBrowserClient();
			supabase = client;

			void client.auth.getSession().then(async ({ data }) => {
				sessionUser = data.session?.user ?? null;
				if (sessionUser) {
					await loadProfile(sessionUser.id);
				}
			});

			const { data: listener } = client.auth.onAuthStateChange((_event, session) => {
				sessionUser = session?.user ?? null;
				if (sessionUser) {
					void loadProfile(sessionUser.id);
				} else {
					profile = null;
				}
			});

			unsubscribe = () => listener.subscription.unsubscribe();
			void loadGallery();
		} catch (err) {
			envError = err instanceof Error ? err.message : 'Supabase is not configured.';
			catalogLoading = false;
		}

		return () => {
			unsubscribe?.();
		};
	});
</script>

<div class="page">
	<header class="topbar">
		<div class="brand">
			<a class="brand-link" href="/" aria-label="Company A home">
				<img class="brand-logo" src="/companya.png" alt="Company A, LLC" />
			</a>
			<span class="brand-divider" aria-hidden="true"></span>
			<p class="subtitle">Live Audio &amp; Event Production</p>
		</div>

		<nav class="nav-actions" aria-label="Primary navigation">
			<a class="btn btn-secondary btn-link" href="/bookings">Bookings &amp; Quotes</a>
			{#if sessionUser}
				{#if isStaffOrAdmin}
					<a class="btn btn-secondary btn-link" href="/admin/calendar">Calendar</a>
					<a class="btn btn-secondary btn-link" href="/admin">Admin</a>
				{/if}
				<button type="button" class="btn btn-secondary" onclick={handleSignOut}>Sign out</button>
			{:else}
				<button type="button" class="btn btn-accent" onclick={() => openAuth('signin')}>
					Sign In / Sign Up
				</button>
			{/if}
		</nav>
	</header>

	{#if envError}
		<div class="alert alert-warning">{envError}</div>
	{/if}

	<main>
		<section class="hero card" aria-labelledby="hero-title">
			<div class="hero-copy">
				<span class="eyebrow">Boise &amp; Treasure Valley</span>
				<h1 id="hero-title">Pro-grade live audio &amp; event production rentals.</h1>
				<p class="hero-lead">
					Company A, LLC supplies dependable PA systems, digital mixing consoles, and turnkey event
					packages—ready to quote online with live date availability.
				</p>
				<div class="hero-cta">
					{#if sessionUser}
						<a class="btn btn-accent btn-link" href="/bookings">Go to Bookings</a>
						<a class="btn btn-secondary btn-link" href="#gear-gallery">Browse Gear</a>
					{:else}
						<button type="button" class="btn btn-accent" onclick={() => openAuth('signin')}>
							Sign In / Sign Up
						</button>
						<a class="btn btn-secondary btn-link" href="/bookings">Browse Bookings</a>
					{/if}
				</div>
			</div>
			<div class="hero-mark-panel" aria-hidden="true">
				<div class="hero-ring">
					<img class="hero-logo" src="/companya.png" alt="" />
				</div>
				<div class="hero-meta">
					<span>Live Availability</span>
					<span>•</span>
					<span>Turnkey Bundles</span>
					<span>•</span>
					<span>Local Pickup &amp; Delivery</span>
				</div>
			</div>
		</section>

		<section class="section" aria-labelledby="services-heading">
			<div class="section-head">
				<h2 id="services-heading">What We Do</h2>
				<p class="section-sub">Focused production essentials built for smooth load-ins and clean sound.</p>
			</div>
			<div class="services-grid">
				{#each SERVICES as service (service.title)}
					<article class="card service-card">
						<span class="service-tag">{service.tag}</span>
						<h3>{service.title}</h3>
						<p>{service.body}</p>
					</article>
				{/each}
			</div>
		</section>

		<section id="gear-gallery" class="section" aria-labelledby="gallery-heading">
			<div class="section-head row-head">
				<div>
					<h2 id="gallery-heading">Gear &amp; Event Packages</h2>
					<p class="section-sub">
						Active rental packages and individual equipment from our Boise inventory.
					</p>
				</div>
				<a class="btn btn-secondary btn-link" href="/bookings">Check Dates &amp; Pricing →</a>
			</div>

			{#if catalogLoading}
				<div class="card empty-state">Loading active gear and packages…</div>
			{:else if catalogError}
				<div class="alert alert-danger">{catalogError}</div>
			{:else if galleryCards.length === 0}
				<div class="card empty-state">
					No active gear or event packages are listed yet. Visit the bookings page to check back soon.
				</div>
			{:else}
				<div class="gallery-grid">
					{#each galleryCards as card (card.key)}
						<article class="card gallery-card">
							<div class="gallery-media">
								{#if card.imageUrl && !brokenImages[card.key]}
									<img
										src={card.imageUrl}
										alt={card.name}
										loading="lazy"
										onerror={() => markImageBroken(card.key)}
									/>
								{:else}
									<div class="media-fallback" aria-label={`${card.prefix} placeholder`}>
										<span class="fallback-prefix">{card.prefix}</span>
										<span class="fallback-label">{getPrefixLabel(card.prefix)}</span>
									</div>
								{/if}
							</div>
							<div class="gallery-body">
								<div class="gallery-meta">
									<span class="type-pill" class:is-pkg={card.kind === 'package'}>
										{card.kind === 'package' ? 'Package' : getPrefixLabel(card.prefix)}
									</span>
									<span class="sku-label">{card.sku}</span>
								</div>
								<h3>{card.name}</h3>
								{#if card.description}
									<p class="gallery-desc">{card.description}</p>
								{/if}
							</div>
						</article>
					{/each}
				</div>
			{/if}
		</section>

		<section class="card cta-banner" aria-label="Get started">
			<div>
				<h2>Ready to lock in your dates?</h2>
				<p>Select your event window to view real-time availability and tier-adjusted quotes.</p>
			</div>
			<div class="hero-cta">
				{#if sessionUser}
					<a class="btn btn-accent btn-link" href="/bookings">Open Quote Builder</a>
				{:else}
					<button type="button" class="btn btn-accent" onclick={() => openAuth('signup')}>
						Create Account
					</button>
					<a class="btn btn-secondary btn-link" href="/bookings">Go to Bookings</a>
				{/if}
			</div>
		</section>
	</main>

	<footer class="footer">
		<span>© {new Date().getFullYear()} Company A, LLC · Boise, Idaho</span>
		<div class="footer-links">
			<a href="/bookings">Bookings</a>
			{#if !sessionUser}
				<button type="button" class="link-btn" onclick={() => openAuth('signin')}>Sign In</button>
			{/if}
		</div>
	</footer>
</div>

{#if showAuthModal}
	<div
		class="modal-backdrop"
		role="dialog"
		aria-modal="true"
		aria-labelledby="auth-modal-title"
	>
		<div class="modal card">
			<div class="modal-head">
				<h2 id="auth-modal-title">
					{authMode === 'signin' ? 'Sign in to Company A' : 'Create Customer Account'}
				</h2>
				<button
					type="button"
					class="close-btn"
					onclick={() => (showAuthModal = false)}
					aria-label="Close"
				>
					×
				</button>
			</div>

			{#if authError}
				<div class="alert alert-danger">{authError}</div>
			{/if}

			<form onsubmit={handleAuthSubmit}>
				{#if authMode === 'signup'}
					<div class="field">
						<label for="landing-auth-name">Full Name</label>
						<input
							id="landing-auth-name"
							type="text"
							autocomplete="name"
							placeholder="Your name or organization"
							bind:value={authFullName}
						/>
					</div>
				{/if}
				<div class="field">
					<label for="landing-auth-email">Email</label>
					<input
						id="landing-auth-email"
						type="email"
						required
						autocomplete="email"
						bind:value={authEmail}
					/>
				</div>
				<div class="field">
					<label for="landing-auth-password">Password</label>
					<input
						id="landing-auth-password"
						type="password"
						required
						minlength="6"
						autocomplete={authMode === 'signin' ? 'current-password' : 'new-password'}
						bind:value={authPassword}
					/>
				</div>

				<button type="submit" class="btn btn-accent btn-block" disabled={authLoading}>
					{#if authLoading}
						Please wait…
					{:else if authMode === 'signin'}
						Sign In &amp; Go to Bookings
					{:else}
						Create Account
					{/if}
				</button>
			</form>

			<p class="auth-switch">
				{#if authMode === 'signin'}
					New customer?
					<button type="button" class="link-btn" onclick={() => { authError = ''; authMode = 'signup'; }}>
						Create an account
					</button>
				{:else}
					Already have an account?
					<button type="button" class="link-btn" onclick={() => { authError = ''; authMode = 'signin'; }}>
						Sign in
					</button>
				{/if}
			</p>
		</div>
	</div>
{/if}

<style>
	:global(:root) {
		--accent-orange: #ea580c;
		--accent-orange-hover: #c2410c;
		--accent-orange-soft: #fff7ed;
		--accent-orange-border: #fdba74;
	}

	.page {
		max-width: 1200px;
		margin: 0 auto;
		padding: 1.25rem 1rem 3rem;
		display: flex;
		flex-direction: column;
		gap: 1.75rem;
	}

	.topbar {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		justify-content: space-between;
		gap: 1rem;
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
		height: 44px;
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
		font-size: 0.9rem;
		color: var(--text-muted);
		font-weight: 500;
	}

	.nav-actions {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 0.6rem;
	}

	.card {
		background: var(--surface);
		border: 1px solid var(--border);
		border-radius: var(--radius);
		box-shadow: var(--shadow);
	}

	.hero {
		display: grid;
		grid-template-columns: minmax(0, 1.25fr) minmax(240px, 0.75fr);
		gap: 2rem;
		padding: 2.25rem;
		align-items: center;
		background: linear-gradient(135deg, #ffffff 0%, #fff7ed 100%);
		border-color: var(--accent-orange-border);
	}

	.eyebrow {
		display: inline-block;
		font-size: 0.78rem;
		font-weight: 700;
		letter-spacing: 0.06em;
		text-transform: uppercase;
		color: var(--accent-orange);
		background: var(--accent-orange-soft);
		border: 1px solid var(--accent-orange-border);
		padding: 0.25rem 0.65rem;
		border-radius: 999px;
		margin-bottom: 0.85rem;
	}

	.hero h1 {
		margin: 0 0 0.75rem;
		font-size: clamp(1.75rem, 3.2vw, 2.5rem);
		line-height: 1.15;
		letter-spacing: -0.02em;
	}

	.hero-lead {
		margin: 0 0 1.35rem;
		font-size: 1.02rem;
		color: var(--text-muted);
		max-width: 56ch;
	}

	.hero-cta {
		display: flex;
		flex-wrap: wrap;
		gap: 0.65rem;
		align-items: center;
	}

	.hero-mark-panel {
		display: flex;
		flex-direction: column;
		align-items: center;
		gap: 0.9rem;
		text-align: center;
	}

	.hero-ring {
		width: 190px;
		height: 190px;
		border-radius: 999px;
		background: #ffffff;
		border: 3px solid var(--accent-orange);
		box-shadow: 0 12px 28px rgba(234, 88, 12, 0.14);
		display: grid;
		place-items: center;
		padding: 1.5rem;
	}

	.hero-logo {
		width: 100%;
		height: auto;
		max-height: 110px;
		object-fit: contain;
		mix-blend-mode: multiply;
		display: block;
	}

	.hero-meta {
		display: flex;
		flex-wrap: wrap;
		justify-content: center;
		gap: 0.45rem;
		font-size: 0.78rem;
		font-weight: 600;
		color: var(--text-muted);
	}

	.section {
		margin-top: 2rem;
	}

	.section-head {
		margin-bottom: 1rem;
	}

	.row-head {
		display: flex;
		flex-wrap: wrap;
		align-items: flex-end;
		justify-content: space-between;
		gap: 1rem;
	}

	.section-head h2 {
		margin: 0 0 0.25rem;
		font-size: 1.35rem;
		letter-spacing: -0.01em;
	}

	.section-sub {
		margin: 0;
		font-size: 0.92rem;
		color: var(--text-muted);
	}

	.services-grid {
		display: grid;
		grid-template-columns: repeat(auto-fit, minmax(230px, 1fr));
		gap: 1rem;
	}

	.service-card {
		padding: 1.25rem;
		display: flex;
		flex-direction: column;
		gap: 0.5rem;
		border-top: 3px solid var(--accent-orange);
	}

	.service-tag {
		font-size: 0.72rem;
		font-weight: 700;
		text-transform: uppercase;
		letter-spacing: 0.05em;
		color: var(--accent-orange);
	}

	.service-card h3 {
		margin: 0;
		font-size: 1.02rem;
	}

	.service-card p {
		margin: 0;
		font-size: 0.89rem;
		color: var(--text-muted);
	}

	.gallery-grid {
		display: grid;
		grid-template-columns: repeat(auto-fill, minmax(250px, 1fr));
		gap: 1rem;
	}

	.gallery-card {
		overflow: hidden;
		display: flex;
		flex-direction: column;
	}

	.gallery-media {
		aspect-ratio: 16 / 10;
		background: var(--surface-muted);
		border-bottom: 1px solid var(--border);
		overflow: hidden;
		display: flex;
		align-items: center;
		justify-content: center;
	}

	.gallery-media img {
		width: 100%;
		height: 100%;
		object-fit: cover;
		display: block;
	}

	.media-fallback {
		width: 100%;
		height: 100%;
		display: flex;
		flex-direction: column;
		align-items: center;
		justify-content: center;
		gap: 0.25rem;
		background: linear-gradient(145deg, #f8fafc 0%, #eef1f5 100%);
		color: var(--text-muted);
	}

	.fallback-prefix {
		font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
		font-size: 1.35rem;
		font-weight: 800;
		letter-spacing: 0.08em;
		color: var(--text);
	}

	.fallback-label {
		font-size: 0.72rem;
		font-weight: 600;
		text-transform: uppercase;
		letter-spacing: 0.05em;
	}

	.gallery-body {
		padding: 0.95rem 1rem 1.05rem;
		display: flex;
		flex-direction: column;
		gap: 0.35rem;
	}

	.gallery-meta {
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 0.5rem;
	}

	.type-pill {
		font-size: 0.7rem;
		font-weight: 700;
		padding: 0.15rem 0.5rem;
		border-radius: 999px;
		background: var(--surface-muted);
		color: var(--text-muted);
	}

	.type-pill.is-pkg {
		background: var(--accent-orange-soft);
		color: var(--accent-orange);
	}

	.sku-label {
		font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
		font-size: 0.72rem;
		color: var(--text-muted);
	}

	.gallery-body h3 {
		margin: 0.1rem 0 0;
		font-size: 0.98rem;
		line-height: 1.3;
	}

	.gallery-desc {
		margin: 0;
		font-size: 0.84rem;
		color: var(--text-muted);
		display: -webkit-box;
		-webkit-line-clamp: 3;
		-webkit-box-orient: vertical;
		overflow: hidden;
	}

	.cta-banner {
		margin-top: 2rem;
		padding: 1.5rem 1.75rem;
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		justify-content: space-between;
		gap: 1.25rem;
		border-left: 4px solid var(--accent-orange);
	}

	.cta-banner h2 {
		margin: 0 0 0.25rem;
		font-size: 1.2rem;
	}

	.cta-banner p {
		margin: 0;
		color: var(--text-muted);
		font-size: 0.92rem;
	}

	.footer {
		border-top: 1px solid var(--border);
		padding-top: 1rem;
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		justify-content: space-between;
		gap: 0.75rem;
		font-size: 0.84rem;
		color: var(--text-muted);
	}

	.footer-links {
		display: flex;
		align-items: center;
		gap: 1rem;
	}

	.btn {
		border: 1px solid transparent;
		border-radius: 8px;
		padding: 0.55rem 1rem;
		font-size: 0.9rem;
		font-weight: 600;
		cursor: pointer;
		transition: background 0.15s ease, border-color 0.15s ease;
	}

	.btn:disabled {
		opacity: 0.55;
		cursor: not-allowed;
	}

	.btn-link {
		text-decoration: none;
		display: inline-flex;
		align-items: center;
	}

	.btn-accent {
		background: var(--accent-orange);
		color: #ffffff;
	}

	.btn-accent:hover:not(:disabled) {
		background: var(--accent-orange-hover);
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

	.link-btn {
		border: 0;
		background: transparent;
		color: var(--accent-orange);
		font-weight: 600;
		cursor: pointer;
		padding: 0;
		font-size: inherit;
	}

	.alert {
		border-radius: 8px;
		padding: 0.65rem 0.85rem;
		font-size: 0.88rem;
		margin-bottom: 0.85rem;
	}

	.alert-warning {
		background: var(--warning-soft);
		color: var(--warning);
	}

	.alert-danger {
		background: var(--danger-soft);
		color: var(--danger);
	}

	.empty-state {
		text-align: center;
		color: var(--text-muted);
		padding: 2rem;
	}

	.modal-backdrop {
		position: fixed;
		inset: 0;
		background: rgba(15, 23, 42, 0.45);
		display: grid;
		place-items: center;
		padding: 1rem;
		z-index: 50;
	}

	.modal {
		width: 100%;
		max-width: 420px;
		padding: 1.35rem;
	}

	.modal-head {
		display: flex;
		align-items: center;
		justify-content: space-between;
		margin-bottom: 0.85rem;
	}

	.modal-head h2 {
		margin: 0;
		font-size: 1.1rem;
	}

	.close-btn {
		border: 0;
		background: transparent;
		font-size: 1.5rem;
		line-height: 1;
		cursor: pointer;
		color: var(--text-muted);
	}

	.field {
		display: flex;
		flex-direction: column;
		gap: 0.3rem;
		margin-bottom: 0.8rem;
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
		outline: 2px solid var(--accent-orange-soft);
		border-color: var(--accent-orange);
	}

	.auth-switch {
		margin: 0.9rem 0 0;
		text-align: center;
		font-size: 0.85rem;
		color: var(--text-muted);
	}

	@media (max-width: 820px) {
		.hero {
			grid-template-columns: 1fr;
			padding: 1.5rem;
		}
		.hero-mark-panel {
			order: -1;
		}
		.hero-ring {
			width: 140px;
			height: 140px;
		}
	}
</style>
