<script lang="ts">
	import { onMount } from 'svelte';
	import { goto } from '$app/navigation';
	import type { SupabaseClient, User } from '@supabase/supabase-js';
	import { getSupabaseBrowserClient } from '$lib/supabase';
	import type { Profile } from '$lib/types';

	const SERVICES = [
		{
			tag: 'Live Events',
			title: 'Live Audio Production',
			body: 'Professional sound support for outdoor events, corporate gatherings, and private venues across the Treasure Valley.'
		},
		{
			tag: 'Technical Support',
			title: 'Production Planning & Coordination',
			body: 'Technical planning and on-site coordination to keep setup, transitions, and event-day operations running smoothly.'
		},
		{
			tag: 'Event Support',
			title: 'Turnkey Event Production',
			body: 'Flexible production support tailored to your event scope, timeline, and venue requirements.'
		},
		{
			tag: 'Logistics',
			title: 'Fast Quoting & Delivery/Pickup',
			body: 'Check availability for your dates, request a quote online, and coordinate local Boise pickup or scheduled delivery.'
		}
	];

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

	let isStaffOrAdmin = $derived.by(
		() => profile?.role === 'admin' || profile?.role === 'staff'
	);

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
		} catch (err) {
			envError = err instanceof Error ? err.message : 'Supabase is not configured.';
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
					Company A, LLC provides reliable event production support across Boise and the Treasure
					Valley, with straightforward online quotes and live date availability.
				</p>
				<div class="hero-cta">
					{#if sessionUser}
						<a class="btn btn-accent btn-link" href="/bookings">Go to Bookings</a>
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
					<span>Event Production</span>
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

		<section class="card cta-banner" aria-label="Get started">
			<div>
				<h2>Ready to lock in your dates?</h2>
				<p>Select your event dates to check availability and request a tailored quote.</p>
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
