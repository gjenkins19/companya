<script lang="ts">
	import { onMount } from 'svelte';
	import type { SupabaseClient, User } from '@supabase/supabase-js';
	import { getSupabaseBrowserClient } from '$lib/supabase';
	import { sanitizeHttpUrl } from '$lib/url';
	import {
		calculatePackageAvailability,
		computeCartAllocation,
		computePackageUnitPrice,
		computeRemainingByItemId,
		formatCurrency,
		getRentableQty
	} from '$lib/pricing';
	import type {
		AvailabilityRow,
		BookingSummary,
		InventoryItem,
		PackageRecord,
		Profile,
		QuoteResponse,
		RequestedLineItem
	} from '$lib/types';

	// Start and end dates begin blank until the customer chooses them.

	let supabase = $state<SupabaseClient | null>(null);
	let envError = $state('');

	// Auth state
	let sessionUser = $state<User | null>(null);
	let accessToken = $state('');
	let profile = $state<Profile | null>(null);
	let showAuthModal = $state(false);
	let authMode = $state<'signin' | 'signup'>('signin');
	let authEmail = $state('');
	let authPassword = $state('');
	let authLoading = $state(false);
	let authError = $state('');
	let authMessage = $state('');

	// Catalog & availability state
	let catalogLoading = $state(true);
	let catalogError = $state('');
	let inventoryItems = $state<InventoryItem[]>([]);
	let packages = $state<PackageRecord[]>([]);
	let availabilityRows = $state<AvailabilityRow[]>([]);
	let bookings = $state<BookingSummary[]>([]);

	// Booking form state
	let startAtLocal = $state('');
	let endAtLocal = $state('');
	let notes = $state('');
	let itemQuantities = $state<Record<string, number>>({});
	let packageQuantities = $state<Record<string, number>>({});
	let expandedCards = $state<Record<string, boolean>>({});

	function isCardExpanded(key: string): boolean {
		return Boolean(expandedCards[key]);
	}

	function toggleCard(key: string) {
		expandedCards = { ...expandedCards, [key]: !expandedCards[key] };
	}

	function handleCardKeydown(event: KeyboardEvent, key: string) {
		if (event.target === event.currentTarget && (event.key === 'Enter' || event.key === ' ')) {
			event.preventDefault();
			toggleCard(key);
		}
	}

	// Quote & submission state
	let quote = $state<QuoteResponse | null>(null);
	let quoteLoading = $state(false);
	let quoteError = $state('');
	let bookingLoading = $state(false);
	let bookingError = $state('');
	let bookingSuccess = $state('');
	let loadedBookingId = $state<string | null>(null);
	let loadedBookingNotice = $state('');
	let confirmingCancelBooking = $state(false);
	let quoteCardEl = $state<HTMLDivElement | null>(null);

	let quoteTimer: ReturnType<typeof setTimeout> | null = null;

	let itemsById = $derived(new Map(inventoryItems.map((item) => [item.id, item])));

	// Baseline available quantities from the server RPC (before current cart selection)
	let availableByItemId = $derived(
		availabilityRows.length > 0
			? new Map(availabilityRows.map((row) => [row.inventory_item_id, row.available_qty]))
			: new Map(inventoryItems.map((item) => [item.id, getRentableQty(item)]))
	);

	let requestedLineItems: RequestedLineItem[] = $derived([
		...Object.entries(packageQuantities)
			.filter(([, qty]) => qty > 0)
			.map(([id, qty]) => ({ type: 'package' as const, id, qty })),
		...Object.entries(itemQuantities)
			.filter(([, qty]) => qty > 0)
			.map(([id, qty]) => ({ type: 'item' as const, id, qty }))
	]);

	// Combined underlying inventory allocation across ALL selected packages + standalone items
	let cartAllocation = $derived(computeCartAllocation(requestedLineItems, packages));

	// Remaining unallocated inventory available to add to the current cart
	let remainingByItemId = $derived(
		computeRemainingByItemId(availableByItemId, cartAllocation.total)
	);

	let selectedPackageCount = $derived(
		Object.values(packageQuantities).reduce((sum, qty) => sum + (qty > 0 ? qty : 0), 0)
	);

	let selectedItemCount = $derived(
		Object.values(itemQuantities).reduce((sum, qty) => sum + (qty > 0 ? qty : 0), 0)
	);

	let totalSelectedCount = $derived(selectedPackageCount + selectedItemCount);
	let hasDateRange = $derived(getIsoRange() !== null);
	let loadedBooking = $derived(
		loadedBookingId ? (bookings.find((b) => b.id === loadedBookingId) ?? null) : null
	);
	let isEditingActiveBooking = $derived(
		loadedBooking !== null &&
		loadedBooking.status !== 'cancelled' &&
		loadedBooking.status !== 'completed'
	);

	let visiblePackages = $derived(
		hasDateRange
			? packages.filter(
					(pkg) =>
						calculatePackageAvailability(pkg, availableByItemId) > 0 ||
						(packageQuantities[pkg.id] ?? 0) > 0
				)
			: packages
	);

	let visibleItems = $derived(
		hasDateRange
			? inventoryItems.filter(
					(item) =>
						(availableByItemId.get(item.id) ?? getRentableQty(item)) > 0 ||
						(itemQuantities[item.id] ?? 0) > 0
				)
			: inventoryItems
	);

	let currentTierName = $derived.by(() => profile?.pricing_tier?.name ?? 'Standard');
	let currentTierDiscount = $derived.by(() => Number(profile?.pricing_tier?.discount_pct ?? 0));
	let isStaffOrAdmin = $derived.by(
		() => profile?.role === 'admin' || profile?.role === 'staff'
	);

	function getIsoRange(): { startIso: string; endIso: string } | null {
		if (!startAtLocal || !endAtLocal) return null;
		const startMs = Date.parse(startAtLocal);
		const endMs = Date.parse(endAtLocal);
		if (Number.isNaN(startMs) || Number.isNaN(endMs) || endMs < startMs) return null;
		return {
			startIso: new Date(startMs).toISOString(),
			endIso: new Date(endMs).toISOString()
		};
	}

	function handleStartAtChange() {
		if (startAtLocal && (!endAtLocal || Date.parse(endAtLocal) < Date.parse(startAtLocal))) {
			endAtLocal = startAtLocal;
		}
		scheduleQuoteRefresh();
	}

	function handleEndAtChange() {
		if (endAtLocal && !startAtLocal) {
			startAtLocal = endAtLocal;
		} else if (
			startAtLocal &&
			endAtLocal &&
			Date.parse(endAtLocal) < Date.parse(startAtLocal)
		) {
			endAtLocal = startAtLocal;
		}
		scheduleQuoteRefresh();
	}

	async function loadCatalog() {
		if (!supabase) return;
		catalogLoading = true;
		catalogError = '';
		try {
			const [itemsRes, packagesRes] = await Promise.all([
				supabase
					.from('inventory_items')
					.select('id, sku, name, description, total_qty, broken_qty, unit_price, image_url, info_url, active')
					.eq('active', true)
					.order('name'),
				supabase
					.from('packages')
					.select(
						'id, sku, name, description, fixed_price, discount_pct, image_url, info_url, active, package_items(inventory_item_id, qty, inventory_item:inventory_items(id, sku, name, unit_price, total_qty))'
					)
					.eq('active', true)
					.order('name')
			]);

			if (itemsRes.error) throw itemsRes.error;
			if (packagesRes.error) throw packagesRes.error;

			inventoryItems = (itemsRes.data ?? []) as InventoryItem[];
			packages = (packagesRes.data ?? []) as unknown as PackageRecord[];

			await refreshAvailability();
		} catch (err) {
			catalogError = err instanceof Error ? err.message : 'Failed to load catalog.';
		} finally {
			catalogLoading = false;
		}
	}

	function addBackBookingQuantities(
		rows: AvailabilityRow[],
		bookingId: string | null
	): AvailabilityRow[] {
		if (!bookingId) return rows;
		const booking = bookings.find((b) => b.id === bookingId);
		if (!booking || booking.status !== 'confirmed') {
			return rows;
		}

		const restoredByItemId = new Map<string, number>();
		const pkgsById = new Map(packages.map((pkg) => [pkg.id, pkg]));

		for (const bi of booking.booking_items ?? []) {
			const qty = Math.max(0, Number(bi.qty) || 0);
			if (qty === 0) continue;

			if (bi.inventory_item_id) {
				restoredByItemId.set(
					bi.inventory_item_id,
					(restoredByItemId.get(bi.inventory_item_id) ?? 0) + qty
				);
			} else if (bi.package_id) {
				const pkg = pkgsById.get(bi.package_id);
				for (const ref of pkg?.package_items ?? []) {
					const compQty = qty * Math.max(0, Number(ref.qty) || 0);
					if (compQty > 0) {
						restoredByItemId.set(
							ref.inventory_item_id,
							(restoredByItemId.get(ref.inventory_item_id) ?? 0) + compQty
						);
					}
				}
			}
		}

		if (restoredByItemId.size === 0) return rows;

		return rows.map((row) => {
			const addBack = restoredByItemId.get(row.inventory_item_id) ?? 0;
			if (addBack <= 0) return row;
			const item = itemsById.get(row.inventory_item_id);
			const maxRentable = item ? getRentableQty(item) : row.total_qty;
			const nextReserved = Math.max(0, row.reserved_qty - addBack);
			const nextAvailable = Math.min(maxRentable, row.available_qty + addBack);
			return {
				...row,
				reserved_qty: nextReserved,
				available_qty: nextAvailable
			};
		});
	}

	async function refreshAvailability() {
		if (!supabase) return;
		const range = getIsoRange();
		if (!range) {
			availabilityRows = [];
			return;
		}

		const excludeId = loadedBookingId;
		if (excludeId) {
			const { data, error } = await supabase.rpc('get_availability', {
				p_start_at: range.startIso,
				p_end_at: range.endIso,
				p_exclude_booking_id: excludeId
			});

			if (!error && Array.isArray(data)) {
				availabilityRows = data as AvailabilityRow[];
				return;
			}

			const errMsg = error?.message?.toLowerCase() ?? '';
			const isSignatureMismatch =
				error?.code === 'PGRST202' ||
				errMsg.includes('p_exclude_booking_id') ||
				errMsg.includes('schema cache') ||
				errMsg.includes('function');

			if (!isSignatureMismatch) return;
		}

		const { data, error } = await supabase.rpc('get_availability', {
			p_start_at: range.startIso,
			p_end_at: range.endIso
		});

		if (!error && Array.isArray(data)) {
			availabilityRows = excludeId
				? addBackBookingQuantities(data as AvailabilityRow[], excludeId)
				: (data as AvailabilityRow[]);
		}
	}

	async function loadProfileAndBookings(userId: string, token: string) {
		if (!supabase) return;
		const { data: profileData } = await supabase
			.from('profiles')
			.select('id, email, full_name, role, pricing_tier_id, pricing_tier:pricing_tiers(id, name, discount_pct, description)')
			.eq('id', userId)
			.maybeSingle();

		if (profileData) {
			profile = profileData as unknown as Profile;
		}

		try {
			const res = await fetch('/api/bookings', {
				headers: { Authorization: `Bearer ${token}` }
			});
			if (res.ok) {
				const payload = await res.json();
				bookings = payload.bookings ?? [];
			}
		} catch {
			// Non-fatal on initial load
		}
	}

	async function fetchQuote() {
		quoteError = '';
		if (!startAtLocal || !endAtLocal) {
			quote = null;
			return;
		}
		const range = getIsoRange();
		if (!range) {
			quote = null;
			quoteError = 'End date/time must be on or after start date/time.';
			return;
		}

		if (requestedLineItems.length === 0) {
			quote = null;
			return;
		}

		quoteLoading = true;
		try {
			const headers: Record<string, string> = { 'Content-Type': 'application/json' };
			if (accessToken) headers.Authorization = `Bearer ${accessToken}`;

			const res = await fetch('/api/quote', {
				method: 'POST',
				headers,
				body: JSON.stringify({
					start_at: range.startIso,
					end_at: range.endIso,
					items: requestedLineItems
				})
			});

			const payload = await res.json();
			if (!res.ok) {
				quote = null;
				quoteError = payload.error ?? 'Could not calculate quote.';
				return;
			}

			quote = payload as QuoteResponse;
		} catch (err) {
			quote = null;
			quoteError =
				err instanceof TypeError
					? 'Could not reach the quote service. Please check your connection and try again.'
					: err instanceof Error
						? err.message
						: 'Network error calculating quote.';
		} finally {
			quoteLoading = false;
		}
	}

	function scheduleQuoteRefresh() {
		bookingSuccess = '';
		bookingError = '';
		if (quoteTimer) clearTimeout(quoteTimer);
		quoteTimer = setTimeout(() => {
			void refreshAvailability();
			void fetchQuote();
		}, 180);
	}

	function adjustItemQty(id: string, delta: number) {
		const next = Math.max(0, (itemQuantities[id] ?? 0) + delta);
		itemQuantities = { ...itemQuantities, [id]: next };
		scheduleQuoteRefresh();
	}

	function adjustPackageQty(id: string, delta: number) {
		const next = Math.max(0, (packageQuantities[id] ?? 0) + delta);
		packageQuantities = { ...packageQuantities, [id]: next };
		scheduleQuoteRefresh();
	}

	function removeLineItem(type: 'item' | 'package', id: string) {
		if (type === 'package') {
			packageQuantities = { ...packageQuantities, [id]: 0 };
		} else {
			itemQuantities = { ...itemQuantities, [id]: 0 };
		}
		scheduleQuoteRefresh();
	}

	function toLocalDateTimeInput(iso: string): string {
		const d = new Date(iso);
		if (Number.isNaN(d.getTime())) return '';
		const pad = (n: number) => String(n).padStart(2, '0');
		return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
	}

	async function loadBookingIntoQuote(booking: BookingSummary) {
		bookingError = '';
		bookingSuccess = '';
		quoteError = '';
		loadedBookingNotice = '';
		confirmingCancelBooking = false;

		startAtLocal = toLocalDateTimeInput(booking.start_at);
		endAtLocal = toLocalDateTimeInput(booking.end_at);
		notes = booking.notes ?? '';

		const nextPackageQuantities: Record<string, number> = {};
		const nextItemQuantities: Record<string, number> = {};
		const missingNames: string[] = [];

		const activePackagesById = new Map(packages.map((pkg) => [pkg.id, pkg]));
		const activePackagesByName = new Map(packages.map((pkg) => [pkg.name.toLowerCase(), pkg]));
		const activeItemsById = new Map(inventoryItems.map((item) => [item.id, item]));
		const activeItemsByName = new Map(inventoryItems.map((item) => [item.name.toLowerCase(), item]));

		for (const bi of booking.booking_items ?? []) {
			const qty = Math.max(0, Number(bi.qty) || 0);
			if (qty === 0) continue;
			const nameKey = bi.item_name_snapshot.trim().toLowerCase();

			if (bi.package_id) {
				if (activePackagesById.has(bi.package_id)) {
					nextPackageQuantities[bi.package_id] = (nextPackageQuantities[bi.package_id] ?? 0) + qty;
				} else {
					missingNames.push(bi.item_name_snapshot);
				}
			} else if (bi.inventory_item_id) {
				if (activeItemsById.has(bi.inventory_item_id)) {
					nextItemQuantities[bi.inventory_item_id] =
						(nextItemQuantities[bi.inventory_item_id] ?? 0) + qty;
				} else {
					missingNames.push(bi.item_name_snapshot);
				}
			} else {
				const matchedPkg = activePackagesByName.get(nameKey);
				const matchedItem = activeItemsByName.get(nameKey);
				if (matchedPkg) {
					nextPackageQuantities[matchedPkg.id] =
						(nextPackageQuantities[matchedPkg.id] ?? 0) + qty;
				} else if (matchedItem) {
					nextItemQuantities[matchedItem.id] = (nextItemQuantities[matchedItem.id] ?? 0) + qty;
				} else {
					missingNames.push(bi.item_name_snapshot);
				}
			}
		}

		packageQuantities = nextPackageQuantities;
		itemQuantities = nextItemQuantities;
		loadedBookingId = booking.id;

		await refreshAvailability();

		if (missingNames.length > 0) {
			loadedBookingNotice = `Loaded booking dates and active items. Skipped inactive or removed items: ${missingNames.join(', ')}.`;
		} else if ((booking.booking_items ?? []).length === 0) {
			loadedBookingNotice = 'Loaded booking dates. No line items were attached to this booking.';
		} else {
			loadedBookingNotice = `Loaded booking #${booking.id.slice(0, 8)} (${booking.status}). Edit dates/items to update, or cancel it below.`;
		}

		void fetchQuote();
		quoteCardEl?.scrollIntoView({ behavior: 'smooth', block: 'start' });
	}

	function clearSelection() {
		itemQuantities = {};
		packageQuantities = {};
		quote = null;
		quoteError = '';
		bookingError = '';
		loadedBookingId = null;
		loadedBookingNotice = '';
		confirmingCancelBooking = false;
		if (hasDateRange) {
			void refreshAvailability();
		}
	}

	async function handleAuthSubmit(event: SubmitEvent) {
		event.preventDefault();
		if (!supabase) return;

		authLoading = true;
		authError = '';
		authMessage = '';
		try {
			if (authMode === 'signin') {
				const { error } = await supabase.auth.signInWithPassword({
					email: authEmail.trim(),
					password: authPassword
				});
				if (error) throw error;
				showAuthModal = false;
				authPassword = '';
			} else {
				const { error } = await supabase.auth.signUp({
					email: authEmail.trim(),
					password: authPassword
				});
				if (error) throw error;
				authMessage = 'Account created. Check your email if confirmation is enabled, then sign in.';
				authMode = 'signin';
				authPassword = '';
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
		accessToken = '';
		profile = null;
		bookings = [];
		loadedBookingId = null;
		loadedBookingNotice = '';
		confirmingCancelBooking = false;
		scheduleQuoteRefresh();
	}

	async function submitBooking() {
		bookingError = '';
		bookingSuccess = '';

		if (!sessionUser || !accessToken) {
			showAuthModal = true;
			authMode = 'signin';
			authError = 'Sign in to complete your booking.';
			return;
		}

		const range = getIsoRange();
		if (!range || requestedLineItems.length === 0) {
			bookingError = 'Choose valid dates and at least one item or package.';
			return;
		}

		bookingLoading = true;
		try {
			const res = await fetch('/api/bookings', {
				method: 'POST',
				headers: {
					'Content-Type': 'application/json',
					Authorization: `Bearer ${accessToken}`
				},
				body: JSON.stringify({
					start_at: range.startIso,
					end_at: range.endIso,
					items: requestedLineItems,
					notes: notes.trim() || null
				})
			});

			const payload = await res.json();
			if (!res.ok) {
				bookingError = payload.error ?? 'Booking failed.';
				return;
			}

			bookingSuccess = `Booking request submitted (#${String(payload.id).slice(0, 8)}) — pending admin confirmation. Total: ${formatCurrency(
				payload.quote?.total_price ?? quote?.total_price ?? 0
			)}.`;
			itemQuantities = {};
			packageQuantities = {};
			notes = '';
			quote = null;
			loadedBookingId = null;
			loadedBookingNotice = '';

			await Promise.all([refreshAvailability(), loadProfileAndBookings(sessionUser.id, accessToken)]);
		} catch (err) {
			bookingError = err instanceof Error ? err.message : 'Network error submitting booking.';
		} finally {
			bookingLoading = false;
		}
	}

	async function updateBooking() {
		bookingError = '';
		bookingSuccess = '';
		confirmingCancelBooking = false;

		if (!sessionUser || !accessToken || !loadedBookingId) {
			bookingError = 'Sign in and load a booking to update it.';
			return;
		}

		const range = getIsoRange();
		if (!range || requestedLineItems.length === 0) {
			bookingError = 'Choose valid dates and at least one item or package.';
			return;
		}

		bookingLoading = true;
		try {
			const targetId = loadedBookingId;
			const res = await fetch(`/api/bookings/${targetId}`, {
				method: 'PATCH',
				headers: {
					'Content-Type': 'application/json',
					Authorization: `Bearer ${accessToken}`
				},
				body: JSON.stringify({
					start_at: range.startIso,
					end_at: range.endIso,
					items: requestedLineItems,
					notes: notes.trim() || null
				})
			});

			const payload = await res.json();
			if (!res.ok) {
				bookingError = payload.error ?? 'Could not update booking.';
				return;
			}

			bookingSuccess = `Booking updated (#${targetId.slice(0, 8)}) and moved to pending admin confirmation. Total: ${formatCurrency(
				payload.quote?.total_price ?? quote?.total_price ?? 0
			)}.`;
			loadedBookingNotice = '';
			loadedBookingId = null;
			itemQuantities = {};
			packageQuantities = {};
			notes = '';
			quote = null;

			await Promise.all([refreshAvailability(), loadProfileAndBookings(sessionUser.id, accessToken)]);
		} catch (err) {
			bookingError = err instanceof Error ? err.message : 'Network error updating booking.';
		} finally {
			bookingLoading = false;
		}
	}

	async function cancelLoadedBooking() {
		bookingError = '';
		bookingSuccess = '';

		if (!sessionUser || !accessToken || !loadedBookingId) {
			bookingError = 'Sign in and load a booking to cancel it.';
			return;
		}

		bookingLoading = true;
		try {
			const targetId = loadedBookingId;
			const res = await fetch(`/api/bookings/${targetId}`, {
				method: 'DELETE',
				headers: {
					Authorization: `Bearer ${accessToken}`
				}
			});

			const payload = await res.json();
			if (!res.ok) {
				bookingError = payload.error ?? 'Could not cancel booking.';
				return;
			}

			bookingSuccess = `Booking #${targetId.slice(0, 8)} cancelled.`;
			loadedBookingId = null;
			loadedBookingNotice = '';
			confirmingCancelBooking = false;
			itemQuantities = {};
			packageQuantities = {};
			notes = '';
			quote = null;

			await Promise.all([refreshAvailability(), loadProfileAndBookings(sessionUser.id, accessToken)]);
		} catch (err) {
			bookingError = err instanceof Error ? err.message : 'Network error cancelling booking.';
		} finally {
			bookingLoading = false;
		}
	}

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

	onMount(() => {
		let unsubscribe: (() => void) | undefined;

		try {
			const client = getSupabaseBrowserClient();
			supabase = client;

			void client.auth.getSession().then(({ data }) => {
				if (data.session) {
					sessionUser = data.session.user;
					accessToken = data.session.access_token;
					void loadProfileAndBookings(data.session.user.id, data.session.access_token);
				}
			});

			const { data: listener } = client.auth.onAuthStateChange((_event, session) => {
				sessionUser = session?.user ?? null;
				accessToken = session?.access_token ?? '';
				if (session?.user) {
					void loadProfileAndBookings(session.user.id, session.access_token);
				} else {
					profile = null;
					bookings = [];
				}
				if (requestedLineItems.length > 0) {
					void fetchQuote();
				}
			});
			unsubscribe = () => listener.subscription.unsubscribe();

			void loadCatalog();
		} catch (err) {
			envError = err instanceof Error ? err.message : 'Supabase is not configured.';
			catalogLoading = false;
		}

		return () => {
			unsubscribe?.();
			if (quoteTimer) clearTimeout(quoteTimer);
		};
	});
</script>

<div class="page">
	<header class="topbar">
		<div class="brand">
			<a class="brand-link" href="/" aria-label="Company A home">
				<img class="brand-logo" src="/companya.png" alt="Company A" />
			</a>
			<span class="brand-divider" aria-hidden="true"></span>
			<p class="subtitle">Equipment &amp; Package Reservations</p>
		</div>

		<div class="auth-actions">
			{#if sessionUser}
				<span class="tier-badge" title="Active Pricing Tier">
					{currentTierName}
					{#if currentTierDiscount > 0}
						({currentTierDiscount}% off)
					{/if}
				</span>
				<span class="user-email">{sessionUser.email}</span>
				{#if isStaffOrAdmin}
					<a class="btn btn-secondary btn-link" href="/admin/calendar">Calendar</a>
					<a class="btn btn-secondary btn-link" href="/admin">Admin</a>
				{/if}
				<button class="btn btn-secondary" onclick={handleSignOut}>Sign out</button>
			{:else}
				<span class="tier-badge">Standard Pricing</span>
				<button
					class="btn btn-primary"
					onclick={() => {
						authError = '';
						authMessage = '';
						showAuthModal = true;
					}}
				>
					Sign in
				</button>
			{/if}
		</div>
	</header>

	{#if envError}
		<div class="alert alert-warning">
			<strong>Configuration needed:</strong> {envError}
		</div>
	{/if}

	<section class="card date-bar" aria-label="Booking Dates">
		<div class="field">
			<label for="start-at">Start Date &amp; Time</label>
			<input
				id="start-at"
				type="datetime-local"
				bind:value={startAtLocal}
				onchange={handleStartAtChange}
			/>
		</div>
		<div class="field">
			<label for="end-at">End Date &amp; Time</label>
			<input
				id="end-at"
				type="datetime-local"
				min={startAtLocal || undefined}
				bind:value={endAtLocal}
				onchange={handleEndAtChange}
			/>
		</div>
		<div class="date-bar-action">
			<button class="btn btn-secondary" onclick={scheduleQuoteRefresh} disabled={catalogLoading}>
				Refresh Availability
			</button>
		</div>
	</section>

	<main class="layout">
		<div class="catalog">
			{#if catalogLoading}
				<div class="card empty-state">Loading live inventory and packages…</div>
			{:else if catalogError}
				<div class="alert alert-danger">{catalogError}</div>
			{:else}
				<section class="section">
					<div class="section-head">
						<h2>Configured Packages</h2>
						<span class="section-hint">Select one or more packages and combine with individual items below.</span>
					</div>
					{#if visiblePackages.length === 0}
						<div class="card empty-state">
							{hasDateRange
								? 'No packages available for the selected dates.'
								: 'No active packages configured yet.'}
						</div>
					{:else}
						<div class="grid">
							{#each visiblePackages as pkg (pkg.id)}
								{@const pricing = computePackageUnitPrice(pkg, itemsById)}
								{@const totalAvailable = calculatePackageAvailability(pkg, availableByItemId)}
								{@const additionalAvailable = calculatePackageAvailability(pkg, remainingByItemId)}
								{@const qty = packageQuantities[pkg.id] ?? 0}
								{@const cardKey = `pkg:${pkg.id}`}
								{@const expanded = isCardExpanded(cardKey)}
								<article
									class="card item-card"
									class:selected={qty > 0}
									class:collapsed={!expanded}
									role="button"
									tabindex="0"
									aria-expanded={expanded}
									onclick={() => toggleCard(cardKey)}
									onkeydown={(event) => handleCardKeydown(event, cardKey)}
								>
									{#if expanded && sanitizeHttpUrl(pkg.image_url)}
										<div class="card-media">
											<img src={sanitizeHttpUrl(pkg.image_url)} alt={pkg.name} loading="lazy" />
										</div>
									{/if}
									<div class="item-head">
										<div class="item-title-col">
											<h3 class="item-title">
												<span class="chevron" aria-hidden="true">{expanded ? '▾' : '▸'}</span>
												<span>{pkg.name}</span>
											</h3>
											{#if expanded}
												{#if pkg.sku}
													<span class="sku">{pkg.sku}</span>
												{/if}
												<span class="pill">
													{pricing.mode === 'fixed_price'
														? 'Flat Package Rate'
														: `${pkg.discount_pct}% Bundle Discount`}
												</span>
											{/if}
										</div>
										<div class="price">
											<strong>{formatCurrency(pricing.unitPrice)}</strong>
											<span>/ day</span>
										</div>
									</div>

									{#if expanded}
										{#if pkg.description}
											<p class="desc">{pkg.description}</p>
										{/if}
										{#if sanitizeHttpUrl(pkg.info_url)}
											<a
												class="info-link"
												href={sanitizeHttpUrl(pkg.info_url)}
												target="_blank"
												rel="noopener noreferrer"
												onclick={(event) => event.stopPropagation()}
											>
												Info / Data Sheet ↗
											</a>
										{/if}

										{#if pkg.package_items && pkg.package_items.length > 0}
											<ul class="bundle-list">
												{#each pkg.package_items as ref}
													<li>
														{ref.qty}× {ref.inventory_item?.name ?? 'Inventory item'}
													</li>
												{/each}
											</ul>
										{/if}
									{/if}

									<div class="item-foot">
										<span
											class="avail"
											class:avail-ok={additionalAvailable > 0 || qty > 0}
											class:avail-out={additionalAvailable === 0 && qty === 0}
										>
											{#if totalAvailable === 0}
												Unavailable for dates
											{:else if qty > 0 && additionalAvailable === 0}
												Max selected ({qty})
											{:else if totalSelectedCount > 0}
												{additionalAvailable} more available
											{:else}
												{totalAvailable} available
											{/if}
										</span>
										<div class="stepper" role="presentation" aria-label={`Quantity for ${pkg.name}`} onclick={(event) => event.stopPropagation()} onkeydown={(event) => event.stopPropagation()}>
											<button
												type="button"
												onclick={(event) => {
													event.stopPropagation();
													adjustPackageQty(pkg.id, -1);
												}}
												disabled={qty <= 0}
												aria-label={`Remove one ${pkg.name}`}
											>
												−
											</button>
											<span>{qty}</span>
											<button
												type="button"
												onclick={(event) => {
													event.stopPropagation();
													adjustPackageQty(pkg.id, 1);
												}}
												disabled={additionalAvailable <= 0}
												aria-label={`Add one ${pkg.name}`}
											>
												+
											</button>
										</div>
									</div>
								</article>
							{/each}
						</div>
					{/if}
				</section>

				<section class="section">
					<div class="section-head">
						<h2>Individual Inventory Items</h2>
						<span class="section-hint">Remaining counts reflect units already reserved by selected packages.</span>
					</div>
					{#if visibleItems.length === 0}
						<div class="card empty-state">
							{hasDateRange
								? 'No inventory items available for the selected dates.'
								: 'No active inventory items found.'}
						</div>
					{:else}
						<div class="grid">
							{#each visibleItems as item (item.id)}
								{@const baselineAvail = availableByItemId.get(item.id) ?? getRentableQty(item)}
								{@const fromPkgs = cartAllocation.fromPackages.get(item.id) ?? 0}
								{@const remaining = remainingByItemId.get(item.id) ?? baselineAvail}
								{@const qty = itemQuantities[item.id] ?? 0}
								{@const cardKey = `item:${item.id}`}
								{@const expanded = isCardExpanded(cardKey)}
								<article
									class="card item-card"
									class:selected={qty > 0}
									class:collapsed={!expanded}
									role="button"
									tabindex="0"
									aria-expanded={expanded}
									onclick={() => toggleCard(cardKey)}
									onkeydown={(event) => handleCardKeydown(event, cardKey)}
								>
									{#if expanded && sanitizeHttpUrl(item.image_url)}
										<div class="card-media">
											<img src={sanitizeHttpUrl(item.image_url)} alt={item.name} loading="lazy" />
										</div>
									{/if}
									<div class="item-head">
										<div class="item-title-col">
											<h3 class="item-title">
												<span class="chevron" aria-hidden="true">{expanded ? '▾' : '▸'}</span>
												<span>{item.name}</span>
											</h3>
											{#if expanded}
												<span class="sku">{item.sku}</span>
											{/if}
										</div>
										<div class="price">
											<strong>{formatCurrency(Number(item.unit_price))}</strong>
											<span>/ day</span>
										</div>
									</div>

									{#if expanded}
										{#if item.description}
											<p class="desc">{item.description}</p>
										{/if}
										{#if sanitizeHttpUrl(item.info_url)}
											<a
												class="info-link"
												href={sanitizeHttpUrl(item.info_url)}
												target="_blank"
												rel="noopener noreferrer"
												onclick={(event) => event.stopPropagation()}
											>
												Info / Data Sheet ↗
											</a>
										{/if}
									{/if}

									<div class="item-foot">
										<div class="avail-wrap">
											<span
												class="avail"
												class:avail-ok={remaining > 0 || qty > 0}
												class:avail-out={remaining === 0 && qty === 0}
											>
												{#if baselineAvail === 0}
													Unavailable for dates
												{:else}
													{remaining} of {baselineAvail} left
												{/if}
											</span>
											{#if expanded && fromPkgs > 0}
												<small class="alloc-note">{fromPkgs} in packages</small>
											{/if}
										</div>
										<div class="stepper" role="presentation" aria-label={`Quantity for ${item.name}`} onclick={(event) => event.stopPropagation()} onkeydown={(event) => event.stopPropagation()}>
											<button
												type="button"
												onclick={(event) => {
													event.stopPropagation();
													adjustItemQty(item.id, -1);
												}}
												disabled={qty <= 0}
												aria-label={`Remove one ${item.name}`}
											>
												−
											</button>
											<span>{qty}</span>
											<button
												type="button"
												onclick={(event) => {
													event.stopPropagation();
													adjustItemQty(item.id, 1);
												}}
												disabled={remaining <= 0}
												aria-label={`Add one ${item.name}`}
											>
												+
											</button>
										</div>
									</div>
								</article>
							{/each}
						</div>
					{/if}
				</section>
			{/if}
		</div>

		<aside class="sidebar">
			<div class="card quote-card" bind:this={quoteCardEl}>
				<div class="quote-head">
					<h2>Quote Summary</h2>
					{#if totalSelectedCount > 0}
						<button type="button" class="link-btn subtle-link" onclick={clearSelection}>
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
						Select one or more packages and/or individual items to preview combined live
						availability and your tier-adjusted quote.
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
										{formatCurrency(line.unit_price)}/day × {line.days} day{line.days === 1
											? ''
											: 's'}
									</small>
								</div>
								<div class="quote-line-right">
									<span>{formatCurrency(line.line_total)}</span>
									<button
										type="button"
										class="remove-btn"
										onclick={() => removeLineItem(line.type, line.id)}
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
								onclick={updateBooking}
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
											onclick={cancelLoadedBooking}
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
								class="link-btn subtle-link"
								style="align-self: center; margin-top: 0.15rem;"
								onclick={clearSelection}
							>
								Start New Booking
							</button>
						</div>
					{:else}
						<button
							class="btn btn-primary btn-block"
							onclick={submitBooking}
							disabled={bookingLoading || !quote.availability_ok}
						>
							{#if bookingLoading}
								Submitting Booking…
							{:else if sessionUser}
								Submit Booking Request
							{:else}
								Sign In to Book
							{/if}
						</button>
					{/if}
				{/if}
			</div>

			{#if sessionUser}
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
										onclick={() => loadBookingIntoQuote(booking)}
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
			{/if}
		</aside>
	</main>
</div>

{#if showAuthModal}
	<div class="modal-backdrop" role="presentation" onclick={() => (showAuthModal = false)}>
		<div
			class="modal card"
			role="dialog"
			aria-modal="true"
			aria-labelledby="auth-modal-title"
			onclick={(event) => event.stopPropagation()}
			onkeydown={(event) => {
				if (event.key === 'Escape') showAuthModal = false;
			}}
			tabindex="-1"
		>
			<div class="modal-head">
				<h2 id="auth-modal-title">
					{authMode === 'signin' ? 'Sign in to Company A' : 'Create Customer Account'}
				</h2>
				<button class="close-btn" onclick={() => (showAuthModal = false)} aria-label="Close">
					×
				</button>
			</div>

			{#if authError}
				<div class="alert alert-danger">{authError}</div>
			{/if}
			{#if authMessage}
				<div class="alert alert-success">{authMessage}</div>
			{/if}

			<form onsubmit={handleAuthSubmit} class="auth-form">
				<div class="field">
					<label for="auth-email">Email</label>
					<input id="auth-email" type="email" required bind:value={authEmail} />
				</div>
				<div class="field">
					<label for="auth-password">Password</label>
					<input
						id="auth-password"
						type="password"
						required
						minlength="6"
						bind:value={authPassword}
					/>
				</div>
				<button class="btn btn-primary btn-block" type="submit" disabled={authLoading}>
					{authLoading
						? 'Please wait…'
						: authMode === 'signin'
							? 'Sign in'
							: 'Create Account'}
				</button>
			</form>

			<p class="auth-switch">
				{#if authMode === 'signin'}
					New customer?
					<button class="link-btn" onclick={() => (authMode = 'signup')}>Create an account</button>
				{:else}
					Already have an account?
					<button class="link-btn" onclick={() => (authMode = 'signin')}>Sign in</button>
				{/if}
			</p>
		</div>
	</div>
{/if}

<style>
	.page {
		max-width: 1200px;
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

	.auth-actions {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 0.65rem;
	}

	.user-email {
		font-size: 0.875rem;
		color: var(--text-muted);
	}

	.tier-badge {
		background: var(--primary-soft);
		color: var(--primary);
		font-size: 0.8rem;
		font-weight: 600;
		padding: 0.3rem 0.65rem;
		border-radius: 999px;
	}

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

	.date-bar-action {
		display: flex;
		justify-content: flex-start;
	}

	.layout {
		display: grid;
		grid-template-columns: minmax(0, 1fr) 370px;
		gap: 1.25rem;
		align-items: start;
	}

	@media (max-width: 960px) {
		.layout {
			grid-template-columns: 1fr;
		}
	}

	.section {
		margin-bottom: 1.5rem;
	}

	.section-head {
		display: flex;
		flex-wrap: wrap;
		align-items: baseline;
		justify-content: space-between;
		gap: 0.35rem 1rem;
		margin-bottom: 0.75rem;
	}

	.section h2 {
		font-size: 1.1rem;
		margin: 0;
	}

	.section-hint {
		font-size: 0.8rem;
		color: var(--text-muted);
	}

	.grid {
		display: grid;
		grid-template-columns: repeat(auto-fill, minmax(270px, 1fr));
		gap: 0.9rem;
		align-items: start;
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

	.sidebar {
		display: flex;
		flex-direction: column;
		gap: 1rem;
		position: sticky;
		top: 1rem;
	}

	.quote-head {
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 0.5rem;
		margin-bottom: 0.35rem;
	}

	.quote-card h2,
	.bookings-card h3 {
		margin: 0;
		font-size: 1.05rem;
	}

	.bookings-card h3 {
		margin-bottom: 0.75rem;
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

	.date-bar .field {
		margin-bottom: 0;
	}

	label {
		font-size: 0.82rem;
		font-weight: 600;
		color: var(--text-muted);
	}

	input,
	textarea {
		border: 1px solid var(--border);
		border-radius: 8px;
		padding: 0.55rem 0.7rem;
		background: var(--surface);
		font-size: 0.9rem;
	}

	input:focus,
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

	.btn-link {
		text-decoration: none;
		display: inline-flex;
		align-items: center;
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

	.alert-warning {
		background: var(--warning-soft);
		color: var(--warning);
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

	.empty-state {
		text-align: center;
		color: var(--text-muted);
		padding: 2rem;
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
		max-width: 400px;
		padding: 1.3rem;
	}

	.modal-head {
		display: flex;
		justify-content: space-between;
		align-items: center;
		margin-bottom: 0.9rem;
	}

	.modal-head h2 {
		margin: 0;
		font-size: 1.1rem;
	}

	.close-btn {
		border: 0;
		background: transparent;
		font-size: 1.4rem;
		line-height: 1;
		cursor: pointer;
		color: var(--text-muted);
	}

	.auth-switch {
		margin: 0.9rem 0 0;
		font-size: 0.85rem;
		text-align: center;
		color: var(--text-muted);
	}

	.link-btn {
		border: 0;
		background: transparent;
		color: var(--primary);
		font-weight: 600;
		cursor: pointer;
		padding: 0;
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
