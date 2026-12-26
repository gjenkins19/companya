<script lang="ts">
	import { onMount } from 'svelte';
	import type { SupabaseClient, User } from '@supabase/supabase-js';
	import { getSupabaseBrowserClient } from '$lib/supabase';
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
	import BookingDateRange from '$lib/components/booking/BookingDateRange.svelte';
	import CatalogCard from '$lib/components/booking/CatalogCard.svelte';
	import QuoteSummary from '$lib/components/booking/QuoteSummary.svelte';
	import RecentBookings from '$lib/components/booking/RecentBookings.svelte';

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

	function handleClearDates() {
		startAtLocal = '';
		endAtLocal = '';
		availabilityRows = [];
		quote = null;
		quoteError = '';
		bookingError = '';
		bookingSuccess = '';
	}

	function getPackageAvailabilityLabel(
		totalAvailable: number,
		additionalAvailable: number,
		qty: number
	): string {
		if (totalAvailable === 0) return 'Unavailable for dates';
		if (qty > 0 && additionalAvailable === 0) return `Max selected (${qty})`;
		if (totalSelectedCount > 0) return `${additionalAvailable} more available`;
		return `${totalAvailable} available`;
	}

	function getItemAvailabilityLabel(baselineAvail: number, remaining: number): string {
		if (baselineAvail === 0) return 'Unavailable for dates';
		return `${remaining} of ${baselineAvail} left`;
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
					items: requestedLineItems,
					exclude_booking_id: loadedBookingId ?? undefined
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
				<button type="button" class="btn btn-secondary" onclick={handleSignOut}>Sign out</button>
			{:else}
				<span class="tier-badge">Standard Pricing</span>
				<button
					type="button"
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

	<BookingDateRange
		bind:startAtLocal
		bind:endAtLocal
		disabled={catalogLoading}
		onStartChange={handleStartAtChange}
		onEndChange={handleEndAtChange}
		onRefresh={scheduleQuoteRefresh}
		onClear={handleClearDates}
	/>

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
								<CatalogCard
									name={pkg.name}
									sku={pkg.sku}
									badge={pricing.mode === 'fixed_price'
										? 'Flat Package Rate'
										: `${pkg.discount_pct}% Bundle Discount`}
									description={pkg.description}
									imageUrl={pkg.image_url}
									infoUrl={pkg.info_url}
									unitPrice={pricing.unitPrice}
									includedItems={(pkg.package_items ?? []).map((ref) => ({
										name: ref.inventory_item?.name ?? 'Inventory item',
										qty: ref.qty
									}))}
									{qty}
									expanded={isCardExpanded(cardKey)}
									availabilityLabel={getPackageAvailabilityLabel(totalAvailable, additionalAvailable, qty)}
									availabilityOk={additionalAvailable > 0 || qty > 0}
									canIncrement={additionalAvailable > 0}
									onToggle={() => toggleCard(cardKey)}
									onAdjust={(delta) => adjustPackageQty(pkg.id, delta)}
								/>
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
								<CatalogCard
									name={item.name}
									sku={item.sku}
									description={item.description}
									imageUrl={item.image_url}
									infoUrl={item.info_url}
									unitPrice={Number(item.unit_price)}
									{qty}
									expanded={isCardExpanded(cardKey)}
									availabilityLabel={getItemAvailabilityLabel(baselineAvail, remaining)}
									availabilityOk={remaining > 0 || qty > 0}
									allocationNote={fromPkgs > 0 ? `${fromPkgs} in packages` : null}
									canIncrement={remaining > 0}
									onToggle={() => toggleCard(cardKey)}
									onAdjust={(delta) => adjustItemQty(item.id, delta)}
								/>
							{/each}
						</div>
					{/if}
				</section>
			{/if}
		</div>

		<aside class="sidebar">
			<QuoteSummary
				{totalSelectedCount}
				{selectedPackageCount}
				{selectedItemCount}
				{hasDateRange}
				{quote}
				{quoteLoading}
				{quoteError}
				{loadedBookingNotice}
				{loadedBookingId}
				{bookingSuccess}
				{bookingError}
				{bookingLoading}
				{isEditingActiveBooking}
				bind:confirmingCancelBooking
				bind:notes
				sessionUserExists={Boolean(sessionUser)}
				bind:cardEl={quoteCardEl}
				onClearSelection={clearSelection}
				onRemoveLineItem={removeLineItem}
				onSubmitBooking={submitBooking}
				onUpdateBooking={updateBooking}
				onCancelBooking={cancelLoadedBooking}
			/>

			{#if sessionUser}
				<RecentBookings
					{bookings}
					{loadedBookingId}
					onSelectBooking={loadBookingIntoQuote}
				/>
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
				<button type="button" class="close-btn" onclick={() => (showAuthModal = false)} aria-label="Close">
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
					<button type="button" class="link-btn" onclick={() => (authMode = 'signup')}>Create an account</button>
				{:else}
					Already have an account?
					<button type="button" class="link-btn" onclick={() => (authMode = 'signin')}>Sign in</button>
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

	.sidebar {
		display: flex;
		flex-direction: column;
		gap: 1rem;
		position: sticky;
		top: 1rem;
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

	.alert {
		border-radius: 8px;
		padding: 0.65rem 0.8rem;
		font-size: 0.85rem;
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

	.alert-warning {
		background: var(--warning-soft);
		color: var(--warning);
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
</style>
