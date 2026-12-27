<script lang="ts">
	import { onMount } from 'svelte';
	import type { SupabaseClient, User } from '@supabase/supabase-js';
	import { getSupabaseBrowserClient } from '$lib/supabase';
	import {
		calculatePackageAvailability,
		computeCartAllocation,
		computePackageUnitPrice,
		computeRemainingByItemId,
		formatCurrency
	} from '$lib/pricing';
	import type {
		AvailabilityRow,
		BookingSummary,
		InventoryItem,
		PackageRecord,
		Profile,
		QuoteResponse,
		RequestedLineItem,
		SkuCategory,
		SkuSubcategory
	} from '$lib/types';
	import BookingDateRange from '$lib/components/booking/BookingDateRange.svelte';
	import CatalogCard from '$lib/components/booking/CatalogCard.svelte';
	import QuoteSummary from '$lib/components/booking/QuoteSummary.svelte';
	import RecentBookings from '$lib/components/booking/RecentBookings.svelte';

	interface ItemSubcategory {
		prefix: string;
		label: string;
		items: InventoryItem[];
		totalAvailable: number;
		hasCartItem: boolean;
	}

	interface ItemGroup {
		prefix: string;
		label: string;
		subcategories: ItemSubcategory[];
		itemCount: number;
		totalAvailable: number;
		hasCartItem: boolean;
	}

	const SKU_GROUP_LABELS: Record<string, string> = {
		AUD: 'Audio',
		LGT: 'Lighting',
		VID: 'Video',
		PWR: 'Power',
		STG: 'Staging',
		MIC: 'Microphones',
		CAB: 'Cables',
		GEN: 'General'
	};

	const SUB_PREFIX_LABELS: Record<string, string> = {
		SPK: 'Speakers',
		MIX: 'Mixers',
		STN: 'Stands',
		MIC: 'Microphones',
		CAB: 'Cables',
		SUB: 'Subwoofers',
		MON: 'Monitors',
		LGT: 'Lighting',
		PWR: 'Power',
		AMP: 'Amplifiers',
		ACC: 'Accessories',
		CON: 'Consoles',
		DIA: 'Direct Boxes',
		DSP: 'Processors',
		MNT: 'Mounts',
		RCK: 'Racks',
		VID: 'Video',
		STG: 'Staging'
	};

	const SKU_GROUP_ORDER = ['AUD', 'MIC', 'LGT', 'VID', 'PWR', 'STG', 'CAB', 'GEN'];

	function getSkuPrefixes(sku: string | null | undefined): {
		categoryPrefix: string;
		subcategoryPrefix: string;
	} {
		const cleaned = (sku ?? '').trim().toUpperCase().replace(/[^A-Z0-9]/g, '');
		return {
			categoryPrefix: cleaned.slice(0, 3) || 'GEN',
			subcategoryPrefix: cleaned.slice(3, 6) || 'GEN'
		};
	}

	function getSkuGroupLabel(prefix: string): string {
		return skuCategoryLabelsByCode.get(prefix) ?? SKU_GROUP_LABELS[prefix] ?? prefix;
	}

	function getSubcategoryLabel(categoryPrefix: string, prefix: string): string {
		return (
			skuSubcategoryLabelsByCode.get(`${categoryPrefix}:${prefix}`) ??
			SUB_PREFIX_LABELS[prefix] ??
			(prefix === 'GEN' ? 'General' : prefix)
		);
	}

	function toLocalDateTimeInput(iso: string): string {
		const date = new Date(iso);
		if (Number.isNaN(date.getTime())) return '';
		const pad = (n: number) => String(n).padStart(2, '0');
		return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(
			date.getHours()
		)}:${pad(date.getMinutes())}`;
	}

	let supabase = $state<SupabaseClient | null>(null);
	let envError = $state('');

	// Start and end dates begin blank until the customer chooses them.
	let startAtLocal = $state('');
	let endAtLocal = $state('');

	// Auth state
	let sessionUser = $state<User | null>(null);
	let accessToken = $state<string | null>(null);
	let profile = $state<Profile | null>(null);
	let showAuthModal = $state(false);
	let authMode = $state<'signin' | 'signup'>('signin');
	let authEmail = $state('');
	let authPassword = $state('');
	let authFullName = $state('');
	let authLoading = $state(false);
	let authError = $state('');

	// Catalog & availability state
	let catalogLoading = $state(true);
	let catalogError = $state('');
	let items = $state<InventoryItem[]>([]);
	let packages = $state<PackageRecord[]>([]);
	let skuCategories = $state<SkuCategory[]>([]);
	let skuSubcategories = $state<SkuSubcategory[]>([]);
	let availabilityRows = $state<AvailabilityRow[]>([]);
	let bookings = $state<BookingSummary[]>([]);
	let skuCategoryLabelsByCode = $derived.by(
		() => new Map(skuCategories.map((category) => [category.code, category.label]))
	);
	let skuSubcategoryLabelsByCode = $derived.by(
		() =>
			new Map(
				skuSubcategories.map((subcategory) => [
					`${subcategory.category_code}:${subcategory.code}`,
					subcategory.label
				])
			)
	);

	// Multi-select cart state
	let itemQuantities = $state<Record<string, number>>({});
	let packageQuantities = $state<Record<string, number>>({});

	// Card expansion state (2-line redux collapsed by default)
	let expandedCards = $state<Record<string, boolean>>({});
	// Package, category, and subcategory groups start collapsed by default.
	let expandedGroups = $state<Record<string, boolean>>({});
	let expandedCategory = $state<string | null>(null);
	let expandedSubcategory = $state<string | null>(null);

	function isCardExpanded(key: string): boolean {
		return Boolean(expandedCards[key]);
	}

	function toggleCard(key: string) {
		expandedCards = { ...expandedCards, [key]: !expandedCards[key] };
	}

	function isGroupExpanded(key: string): boolean {
		return Boolean(expandedGroups[key]);
	}

	function toggleGroup(key: string) {
		const shouldExpand = !expandedGroups[key];
		expandedGroups = { ...expandedGroups, [key]: shouldExpand };
		if (key === 'PKG' && shouldExpand) {
			expandedCategory = null;
			expandedSubcategory = null;
		}
	}

	function ensureGroupExpanded(key: string) {
		if (key === 'PKG') {
			expandedCategory = null;
			expandedSubcategory = null;
		}
		if (!expandedGroups[key]) {
			expandedGroups = { ...expandedGroups, [key]: true };
		}
	}

	function closePackageGroup() {
		if (expandedGroups.PKG) {
			expandedGroups = { ...expandedGroups, PKG: false };
		}
	}

	function isCategoryExpanded(prefix: string): boolean {
		return expandedCategory === prefix;
	}

	function toggleCategory(prefix: string) {
		if (expandedCategory === prefix) {
			expandedCategory = null;
			expandedSubcategory = null;
		} else {
			expandedCategory = prefix;
			expandedSubcategory = null;
			closePackageGroup();
		}
	}

	function isSubcategoryExpanded(categoryPrefix: string, subcategoryPrefix: string): boolean {
		return (
			expandedCategory === categoryPrefix &&
			expandedSubcategory === `${categoryPrefix}:${subcategoryPrefix}`
		);
	}

	function toggleSubcategory(categoryPrefix: string, subcategoryPrefix: string) {
		const key = `${categoryPrefix}:${subcategoryPrefix}`;
		if (expandedSubcategory === key && expandedCategory === categoryPrefix) {
			expandedSubcategory = null;
		} else {
			expandedCategory = categoryPrefix;
			expandedSubcategory = key;
			closePackageGroup();
		}
	}

	function ensureItemGroupsExpanded(sku: string | null | undefined) {
		const { categoryPrefix, subcategoryPrefix } = getSkuPrefixes(sku);
		expandedCategory = categoryPrefix;
		expandedSubcategory = `${categoryPrefix}:${subcategoryPrefix}`;
		closePackageGroup();
	}

	// Quote & submission state
	let quote = $state<QuoteResponse | null>(null);
	let quoteLoading = $state(false);
	let quoteError = $state('');
	let notes = $state('');
	let bookingLoading = $state(false);
	let bookingError = $state('');
	let bookingSuccess = $state('');
	let loadedBookingId = $state<string | null>(null);
	let loadedBookingNotice = $state('');
	let confirmingCancelBooking = $state(false);
	let quoteCardEl = $state<HTMLDivElement | null>(null);

	let quoteTimer: ReturnType<typeof setTimeout> | null = null;

	let isStaffOrAdmin = $derived.by(
		() => profile?.role === 'admin' || profile?.role === 'staff'
	);

	let itemsById = $derived.by(() => new Map(items.map((item) => [item.id, item])));

	let baselineAvailableByItemId = $derived.by(() => {
		const map = new Map<string, number>();
		if (availabilityRows.length > 0) {
			for (const row of availabilityRows) {
				map.set(row.inventory_item_id, Math.max(0, Number(row.available_qty)));
			}
		} else {
			for (const item of items) {
				map.set(item.id, Math.max(0, Number(item.total_qty)));
			}
		}
		return map;
	});

	let requestedLineItems = $derived.by<RequestedLineItem[]>(() => {
		const list: RequestedLineItem[] = [];
		for (const [id, qty] of Object.entries(packageQuantities)) {
			if (qty > 0) list.push({ type: 'package', id, qty });
		}
		for (const [id, qty] of Object.entries(itemQuantities)) {
			if (qty > 0) list.push({ type: 'item', id, qty });
		}
		return list;
	});

	let allocation = $derived.by(() => computeCartAllocation(requestedLineItems, packages));

	let remainingByItemId = $derived.by(() =>
		computeRemainingByItemId(baselineAvailableByItemId, allocation.total)
	);
	let packageDemandByItemId = $derived.by(() => allocation.fromPackages);

	let selectedPackageCount = $derived.by(() =>
		Object.values(packageQuantities).reduce((sum, q) => sum + (q > 0 ? q : 0), 0)
	);
	let selectedItemCount = $derived.by(() =>
		Object.values(itemQuantities).reduce((sum, q) => sum + (q > 0 ? q : 0), 0)
	);
	let totalSelectedCount = $derived(selectedPackageCount + selectedItemCount);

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

	let hasDateRange = $derived(getIsoRange() !== null);

	let loadedBooking = $derived.by(() =>
		loadedBookingId ? (bookings.find((b) => b.id === loadedBookingId) ?? null) : null
	);

	let isEditingActiveBooking = $derived.by(
		() =>
			loadedBooking !== null &&
			loadedBooking.status !== 'cancelled' &&
			loadedBooking.status !== 'completed'
	);

	let visiblePackages = $derived.by(() =>
		hasDateRange
			? packages.filter(
					(pkg) =>
						calculatePackageAvailability(pkg, baselineAvailableByItemId) > 0 ||
						(packageQuantities[pkg.id] ?? 0) > 0
				)
			: packages
	);

	let packageGroupTotalAvailable = $derived.by(() =>
		visiblePackages.reduce(
			(sum, pkg) => sum + calculatePackageAvailability(pkg, baselineAvailableByItemId),
			0
		)
	);

	let packageGroupHasCartItem = $derived.by(() =>
		visiblePackages.some((pkg) => (packageQuantities[pkg.id] ?? 0) > 0)
	);

	let showPackageGroup = $derived.by(
		() => visiblePackages.length > 0 || (!hasDateRange && packages.length > 0)
	);

	let visibleItems = $derived.by(() =>
		hasDateRange
			? items.filter(
					(item) =>
						(baselineAvailableByItemId.get(item.id) ?? 0) > 0 ||
						(itemQuantities[item.id] ?? 0) > 0
				)
			: items
	);

	let itemGroups = $derived.by<ItemGroup[]>(() => {
		const map = new Map<string, Map<string, InventoryItem[]>>();
		for (const item of visibleItems) {
			const { categoryPrefix, subcategoryPrefix } = getSkuPrefixes(item.sku);
			let subcategoryMap = map.get(categoryPrefix);
			if (!subcategoryMap) {
				subcategoryMap = new Map<string, InventoryItem[]>();
				map.set(categoryPrefix, subcategoryMap);
			}

			const list = subcategoryMap.get(subcategoryPrefix);
			if (list) {
				list.push(item);
			} else {
				subcategoryMap.set(subcategoryPrefix, [item]);
			}
		}

		const groups = Array.from(map, ([prefix, subcategoryMap]) => {
			const subcategories = Array.from(subcategoryMap, ([subcategoryPrefix, subItems]) => {
				const hasCartItem = subItems.some((item) => (itemQuantities[item.id] ?? 0) > 0);
				return {
					prefix: subcategoryPrefix,
					label: getSubcategoryLabel(prefix, subcategoryPrefix),
					items: subItems,
					totalAvailable: subItems.reduce(
						(sum, item) => sum + (baselineAvailableByItemId.get(item.id) ?? 0),
						0
					),
					hasCartItem
				};
			}).sort((a, b) => a.prefix.localeCompare(b.prefix));

			return {
				prefix,
				label: getSkuGroupLabel(prefix),
				subcategories,
				itemCount: subcategories.reduce((sum, subcategory) => sum + subcategory.items.length, 0),
				totalAvailable: subcategories.reduce(
					(sum, subcategory) => sum + subcategory.totalAvailable,
					0
				),
				hasCartItem: subcategories.some((subcategory) => subcategory.hasCartItem)
			};
		});

		groups.sort((a, b) => {
			const idxA = SKU_GROUP_ORDER.indexOf(a.prefix);
			const idxB = SKU_GROUP_ORDER.indexOf(b.prefix);
			if (idxA !== -1 && idxB !== -1) return idxA - idxB;
			if (idxA !== -1) return -1;
			if (idxB !== -1) return 1;
			return a.prefix.localeCompare(b.prefix);
		});

		return groups;
	});

	function handleStartAtChange() {
		if (!startAtLocal) {
			endAtLocal = '';
		} else if (!endAtLocal || Date.parse(endAtLocal) < Date.parse(startAtLocal)) {
			endAtLocal = startAtLocal;
		}
		scheduleQuoteRefresh();
	}

	function handleEndAtChange() {
		if (endAtLocal && (!startAtLocal || Date.parse(startAtLocal) > Date.parse(endAtLocal))) {
			startAtLocal = endAtLocal;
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

	function applyClientExclusionFallback(
		rows: AvailabilityRow[],
		bookingId: string | null
	): AvailabilityRow[] {
		if (!bookingId) return rows;
		const booking = bookings.find((b) => b.id === bookingId);
		if (!booking || booking.status !== 'confirmed') {
			return rows;
		}

		const releasedByItemId = new Map<string, number>();
		for (const line of booking.booking_items ?? []) {
			if (line.inventory_item_id) {
				releasedByItemId.set(
					line.inventory_item_id,
					(releasedByItemId.get(line.inventory_item_id) ?? 0) + Number(line.qty)
				);
			}
		}

		if (releasedByItemId.size === 0) return rows;

		return rows.map((row) => {
			const released = releasedByItemId.get(row.inventory_item_id) ?? 0;
			if (released <= 0) return row;
			const nextReserved = Math.max(0, Number(row.reserved_qty) - released);
			const nextAvailable = Math.min(Number(row.total_qty), Number(row.available_qty) + released);
			return {
				...row,
				reserved_qty: nextReserved,
				available_qty: nextAvailable
			};
		});
	}

	async function loadCatalog() {
		if (!supabase) return;
		catalogLoading = true;
		catalogError = '';
		try {
			const [itemRes, pkgRes, categoriesRes, subcategoriesRes] = await Promise.all([
				supabase
					.from('inventory_items')
					.select('id, sku, name, description, total_qty, unit_price, active, image_url, info_url')
					.eq('active', true)
					.order('sku', { ascending: true }),
				supabase
					.from('packages')
					.select(
						'id, sku, name, description, fixed_price, discount_pct, active, image_url, info_url, package_items(inventory_item_id, qty, inventory_item:inventory_items(id, sku, name, unit_price, total_qty))'
					)
					.eq('active', true)
					.order('name', { ascending: true }),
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
					.order('code')
			]);

			if (itemRes.error) throw itemRes.error;
			if (pkgRes.error) throw pkgRes.error;
			if (categoriesRes.error) throw categoriesRes.error;
			if (subcategoriesRes.error) throw subcategoriesRes.error;

			items = (itemRes.data ?? []) as unknown as InventoryItem[];
			packages = (pkgRes.data ?? []) as unknown as PackageRecord[];
			skuCategories = (categoriesRes.data ?? []) as SkuCategory[];
			skuSubcategories = (subcategoriesRes.data ?? []) as SkuSubcategory[];
		} catch (err) {
			catalogError = err instanceof Error ? err.message : 'Could not load catalog.';
		} finally {
			catalogLoading = false;
		}
	}

	async function refreshAvailability() {
		if (!supabase) return;
		const range = getIsoRange();
		if (!range) {
			availabilityRows = [];
			return;
		}

		try {
			if (loadedBookingId) {
				const res3 = await supabase.rpc('get_item_availability', {
					p_start_at: range.startIso,
					p_end_at: range.endIso,
					p_exclude_booking_id: loadedBookingId
				});

				if (!res3.error && Array.isArray(res3.data)) {
					availabilityRows = res3.data as AvailabilityRow[];
					return;
				}
			}

			const res2 = await supabase.rpc('get_item_availability', {
				p_start_at: range.startIso,
				p_end_at: range.endIso
			});

			if (res2.error) throw res2.error;
			const rawRows = (res2.data ?? []) as AvailabilityRow[];
			availabilityRows = applyClientExclusionFallback(rawRows, loadedBookingId);
		} catch (err) {
			quoteError = err instanceof Error ? err.message : 'Unable to refresh availability.';
		}
	}

	async function loadProfileAndBookings(userId: string, token: string | null) {
		if (!supabase) return;
		const { data: profileData } = await supabase
			.from('profiles')
			.select('id, email, full_name, role, pricing_tier_id, pricing_tier:pricing_tiers(id, name, discount_pct, description)')
			.eq('id', userId)
			.maybeSingle();

		profile = (profileData as unknown as Profile | null) ?? null;

		try {
			if (token) {
				const res = await fetch('/api/bookings', {
					headers: { Authorization: `Bearer ${token}` }
				});
				if (res.ok) {
					const payload = await res.json();
					if (Array.isArray(payload.bookings)) {
						bookings = payload.bookings as BookingSummary[];
						return;
					}
				}
			}
		} catch {
			// Fallback to direct Supabase query below
		}

		const { data: bookingData } = await supabase
			.from('bookings')
			.select(
				'id, start_at, end_at, status, pricing_tier_snapshot, discount_pct_snapshot, subtotal, discount_amount, total_price, notes, created_at, booking_items(id, inventory_item_id, package_id, item_name_snapshot, qty, unit_price_snapshot, line_total)'
			)
			.eq('user_id', userId)
			.order('created_at', { ascending: false })
			.limit(10);

		bookings = (bookingData ?? []) as unknown as BookingSummary[];
	}

	async function fetchQuote() {
		quoteError = '';
		const range = getIsoRange();
		if (!range || requestedLineItems.length === 0) {
			quote = null;
			return;
		}

		quoteLoading = true;
		try {
			const headers: Record<string, string> = { 'Content-Type': 'application/json' };
			if (accessToken) {
				headers.Authorization = `Bearer ${accessToken}`;
			}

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
			quoteError = err instanceof Error ? err.message : 'Network error calculating quote.';
		} finally {
			quoteLoading = false;
		}
	}

	function scheduleQuoteRefresh() {
		if (quoteTimer) clearTimeout(quoteTimer);
		quoteTimer = setTimeout(() => {
			void (async () => {
				await refreshAvailability();
				await fetchQuote();
			})();
		}, 180);
	}

	function adjustItemQty(itemId: string, delta: number) {
		bookingSuccess = '';
		bookingError = '';
		const current = itemQuantities[itemId] ?? 0;
		const next = Math.max(0, current + delta);
		if (next === 0) {
			const updated = { ...itemQuantities };
			delete updated[itemId];
			itemQuantities = updated;
		} else {
			itemQuantities = { ...itemQuantities, [itemId]: next };
			const item = itemsById.get(itemId);
			if (item) {
				ensureItemGroupsExpanded(item.sku);
			}
		}
		scheduleQuoteRefresh();
	}

	function adjustPackageQty(pkgId: string, delta: number) {
		bookingSuccess = '';
		bookingError = '';
		const current = packageQuantities[pkgId] ?? 0;
		const next = Math.max(0, current + delta);
		if (next === 0) {
			const updated = { ...packageQuantities };
			delete updated[pkgId];
			packageQuantities = updated;
		} else {
			packageQuantities = { ...packageQuantities, [pkgId]: next };
			ensureGroupExpanded('PKG');
		}
		scheduleQuoteRefresh();
	}

	function removeLineItem(type: 'item' | 'package', id: string) {
		if (type === 'item') {
			const updated = { ...itemQuantities };
			delete updated[id];
			itemQuantities = updated;
		} else {
			const updated = { ...packageQuantities };
			delete updated[id];
			packageQuantities = updated;
		}
		scheduleQuoteRefresh();
	}

	function clearSelection() {
		itemQuantities = {};
		packageQuantities = {};
		notes = '';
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

	function loadBookingIntoQuote(booking: BookingSummary) {
		bookingError = '';
		bookingSuccess = '';
		quoteError = '';
		loadedBookingNotice = '';
		confirmingCancelBooking = false;

		startAtLocal = toLocalDateTimeInput(booking.start_at);
		endAtLocal = toLocalDateTimeInput(booking.end_at);
		notes = booking.notes ?? '';
		loadedBookingId = booking.id;

		const nextItemQty: Record<string, number> = {};
		const nextPkgQty: Record<string, number> = {};
		let missingCount = 0;

		for (const line of booking.booking_items ?? []) {
			if (line.package_id) {
				const exists = packages.some((p) => p.id === line.package_id);
				if (exists) {
					nextPkgQty[line.package_id] = (nextPkgQty[line.package_id] ?? 0) + Number(line.qty);
					ensureGroupExpanded('PKG');
				} else {
					missingCount += 1;
				}
			} else if (line.inventory_item_id) {
				const matchedItem = itemsById.get(line.inventory_item_id);
				if (matchedItem) {
					nextItemQty[line.inventory_item_id] =
						(nextItemQty[line.inventory_item_id] ?? 0) + Number(line.qty);
					ensureItemGroupsExpanded(matchedItem.sku);
				} else {
					missingCount += 1;
				}
			} else {
				missingCount += 1;
			}
		}

		packageQuantities = nextPkgQty;
		itemQuantities = nextItemQty;

		if (missingCount > 0) {
			loadedBookingNotice = `Loaded booking #${booking.id.slice(0, 8)} (${missingCount} archived or unmapped line item(s) could not be matched).`;
		} else if ((booking.booking_items ?? []).length === 0) {
			loadedBookingNotice = 'Loaded booking dates. No line items were attached to this booking.';
		} else {
			loadedBookingNotice = `Loaded booking #${booking.id.slice(0, 8)} (${booking.status}). Edit dates/items to update, or cancel it below.`;
		}

		void (async () => {
			await refreshAvailability();
			await fetchQuote();
		})();

		if (quoteCardEl && typeof window !== 'undefined' && window.innerWidth < 980) {
			quoteCardEl.scrollIntoView({ behavior: 'smooth', block: 'start' });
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
			} else {
				const { error } = await supabase.auth.signUp({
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
		accessToken = null;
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
			authError = '';
			authMode = 'signin';
			showAuthModal = true;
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
				bookingError = payload.error ?? 'Could not submit booking.';
				return;
			}

			const newId = typeof payload.booking?.id === 'string' ? payload.booking.id.slice(0, 8) : '';
			bookingSuccess = `Booking request submitted${newId ? ` (#${newId})` : ''}! Total: ${formatCurrency(
				payload.quote?.total_price ?? quote?.total_price ?? 0
			)}.`;
			itemQuantities = {};
			packageQuantities = {};
			notes = '';
			quote = null;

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

			void client.auth.getSession().then(async ({ data }) => {
				sessionUser = data.session?.user ?? null;
				accessToken = data.session?.access_token ?? null;
				if (sessionUser) {
					await loadProfileAndBookings(sessionUser.id, accessToken);
				}
			});

			const { data: listener } = client.auth.onAuthStateChange((_event, session) => {
				sessionUser = session?.user ?? null;
				accessToken = session?.access_token ?? null;
				if (sessionUser) {
					void loadProfileAndBookings(sessionUser.id, accessToken);
				} else {
					profile = null;
					bookings = [];
				}
				scheduleQuoteRefresh();
			});

			unsubscribe = () => listener.subscription.unsubscribe();
			void loadCatalog();
		} catch (err) {
			envError = err instanceof Error ? err.message : 'Supabase is not configured.';
			catalogLoading = false;
		}

		return () => {
			if (quoteTimer) clearTimeout(quoteTimer);
			unsubscribe?.();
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
				<span class="tier-badge">
					{profile?.pricing_tier?.name ?? 'Standard'} Pricing
				</span>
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
						authMode = 'signin';
						showAuthModal = true;
					}}
				>
					Sign in / Register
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
				<div class="card empty-state">Loading catalog…</div>
			{:else if catalogError}
				<div class="alert alert-danger">{catalogError}</div>
			{:else}
				<div class="groups-stack">
					{#if showPackageGroup}
						{@const pkgExpanded = isGroupExpanded('PKG')}
						<section class="card group-card" class:has-cart={packageGroupHasCartItem}>
							<button
								type="button"
								class="group-toggle"
								aria-expanded={pkgExpanded}
								onclick={() => toggleGroup('PKG')}
							>
								<span class="group-title-wrap">
									<span class="group-chevron" aria-hidden="true">{pkgExpanded ? '▾' : '▸'}</span>
									<span class="group-prefix pkg-prefix">PKG</span>
									<span class="group-name">Packages</span>
								</span>
								<span class="group-stats">
									<span class="group-stat">
										{visiblePackages.length} item{visiblePackages.length === 1 ? '' : 's'}
									</span>
									<span class="group-stat avail-stat">
										{packageGroupTotalAvailable} available
									</span>
									{#if packageGroupHasCartItem}
										<span class="group-cart-dot" aria-label="Contains selected items">In cart</span>
									{/if}
								</span>
							</button>

							{#if pkgExpanded}
								<div class="group-body">
									<div class="grid">
										{#each visiblePackages as pkg (pkg.id)}
											{@const pricing = computePackageUnitPrice(pkg, itemsById)}
											{@const totalAvailable = calculatePackageAvailability(
												pkg,
												baselineAvailableByItemId
											)}
											{@const additionalAvailable = calculatePackageAvailability(
												pkg,
												remainingByItemId
											)}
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
												availabilityLabel={getPackageAvailabilityLabel(
													totalAvailable,
													additionalAvailable,
													qty
												)}
												availabilityOk={additionalAvailable > 0 || qty > 0}
												canIncrement={additionalAvailable > 0}
												onToggle={() => toggleCard(cardKey)}
												onAdjust={(delta) => adjustPackageQty(pkg.id, delta)}
											/>
										{/each}
									</div>
								</div>
							{/if}
						</section>
					{/if}

					{#each itemGroups as group (group.prefix)}
						{@const categoryExpanded = isCategoryExpanded(group.prefix)}
						<section class="card group-card" class:has-cart={group.hasCartItem}>
							<button
								type="button"
								class="group-toggle"
								aria-expanded={categoryExpanded}
								onclick={() => toggleCategory(group.prefix)}
							>
								<span class="group-title-wrap">
									<span class="group-chevron" aria-hidden="true">
										{categoryExpanded ? '▾' : '▸'}
									</span>
									<span class="group-prefix">{group.prefix}</span>
									<span class="group-name">{group.label}</span>
								</span>
								<span class="group-stats">
									<span class="group-stat">
										{group.itemCount} item{group.itemCount === 1 ? '' : 's'}
									</span>
									<span class="group-stat avail-stat">
										{group.totalAvailable} available
									</span>
									{#if group.hasCartItem}
										<span class="group-cart-dot" aria-label="Contains selected items">In cart</span>
									{/if}
								</span>
							</button>

							{#if categoryExpanded}
								<div class="group-body">
									<div class="subcategory-stack">
										{#each group.subcategories as subcategory (`${group.prefix}:${subcategory.prefix}`)}
											{@const subcategoryExpanded = isSubcategoryExpanded(
												group.prefix,
												subcategory.prefix
											)}
											<section
												class="card group-card subcategory-card"
												class:has-cart={subcategory.hasCartItem}
												class:expanded={subcategoryExpanded}
											>
												<button
													type="button"
													class="group-toggle subcategory-toggle"
													aria-expanded={subcategoryExpanded}
													onclick={() =>
														toggleSubcategory(group.prefix, subcategory.prefix)}
												>
													<span class="group-title-wrap">
														<span class="group-chevron" aria-hidden="true">
															{subcategoryExpanded ? '▾' : '▸'}
														</span>
														<span class="group-prefix">{subcategory.prefix}</span>
														<span class="group-name">{subcategory.label}</span>
													</span>
													<span class="group-stats">
														<span class="group-stat">
															{subcategory.items.length} item{subcategory.items.length === 1
																? ''
																: 's'}
														</span>
														<span class="group-stat avail-stat">
															{subcategory.totalAvailable} available
														</span>
														{#if subcategory.hasCartItem}
															<span class="group-cart-dot" aria-label="Contains selected items">
																In cart
															</span>
														{/if}
													</span>
												</button>

												{#if subcategoryExpanded}
													<div class="group-body">
														<div class="grid">
															{#each subcategory.items as item (item.id)}
																{@const baselineAvail =
																	baselineAvailableByItemId.get(item.id) ?? 0}
																{@const fromPkgs =
																	packageDemandByItemId.get(item.id) ?? 0}
																{@const remaining =
																	remainingByItemId.get(item.id) ?? baselineAvail}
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
																	availabilityLabel={getItemAvailabilityLabel(
																		baselineAvail,
																		remaining
																	)}
																	availabilityOk={remaining > 0 || qty > 0}
																	allocationNote={fromPkgs > 0 ? `${fromPkgs} in packages` : null}
																	canIncrement={remaining > 0}
																	onToggle={() => toggleCard(cardKey)}
																	onAdjust={(delta) => adjustItemQty(item.id, delta)}
																/>
															{/each}
														</div>
													</div>
												{/if}
											</section>
										{/each}
									</div>
								</div>
							{/if}
						</section>
					{/each}

					{#if !showPackageGroup && itemGroups.length === 0}
						<div class="card empty-state">
							{hasDateRange
								? 'No packages or items are available for the selected dates.'
								: 'No active inventory or packages are available right now.'}
						</div>
					{/if}
				</div>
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
	<div class="modal-backdrop" role="dialog" aria-modal="true" aria-labelledby="auth-modal-title">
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
						<label for="auth-name">Full Name</label>
						<input id="auth-name" type="text" autocomplete="name" bind:value={authFullName} />
					</div>
				{/if}
				<div class="field">
					<label for="auth-email">Email</label>
					<input id="auth-email" type="email" required autocomplete="email" bind:value={authEmail} />
				</div>
				<div class="field">
					<label for="auth-password">Password</label>
					<input
						id="auth-password"
						type="password"
						required
						minlength="6"
						autocomplete={authMode === 'signin' ? 'current-password' : 'new-password'}
						bind:value={authPassword}
					/>
				</div>

				<button type="submit" class="btn btn-primary btn-block" disabled={authLoading}>
					{#if authLoading}
						Please wait…
					{:else if authMode === 'signin'}
						Sign In
					{:else}
						Create Account
					{/if}
				</button>
			</form>

			<p class="auth-switch">
				{#if authMode === 'signin'}
					New customer?
					<button type="button" class="link-btn" onclick={() => (authMode = 'signup')}>
						Create an account
					</button>
				{:else}
					Already have an account?
					<button type="button" class="link-btn" onclick={() => (authMode = 'signin')}>
						Sign in
					</button>
				{/if}
			</p>
		</div>
	</div>
{/if}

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

	.subtitle {
		margin: 0;
		font-size: 0.875rem;
		color: var(--text-muted);
	}

	.auth-actions {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 0.6rem;
	}

	.tier-badge {
		background: var(--primary-soft);
		color: var(--primary);
		font-size: 0.78rem;
		font-weight: 700;
		padding: 0.28rem 0.65rem;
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

	@media (max-width: 980px) {
		.layout {
			grid-template-columns: 1fr;
		}
	}

	.groups-stack {
		display: flex;
		flex-direction: column;
		gap: 0.85rem;
	}

	.group-card {
		padding: 0;
		overflow: hidden;
	}

	.group-card.has-cart {
		border-color: var(--primary);
	}

	.subcategory-stack {
		display: flex;
		flex-direction: column;
		gap: 0.75rem;
		margin-left: 0.75rem;
	}

	.subcategory-card {
		background: var(--surface-muted);
		border-color: #cbd5e1;
		border-left: 3px solid #cbd5e1;
		box-shadow: none;
	}

	.subcategory-card.expanded {
		border-left-color: var(--accent-orange);
	}

	.subcategory-card.has-cart {
		border-color: #cbd5e1;
		border-left-color: var(--primary);
	}

	.group-toggle {
		width: 100%;
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		justify-content: space-between;
		gap: 0.75rem;
		padding: 0.95rem 1.15rem;
		border: 0;
		background: var(--surface);
		cursor: pointer;
		text-align: left;
		transition: background 0.15s ease;
	}

	.group-toggle.subcategory-toggle {
		padding: 0.7rem 1rem;
		background: transparent;
	}

	.subcategory-toggle .group-name {
		font-size: 0.93rem;
	}

	.subcategory-toggle .group-stats {
		font-size: 0.74rem;
	}

	.group-toggle:hover {
		background: var(--surface-muted);
	}

	.group-toggle:focus-visible {
		outline: 2px solid var(--primary);
		outline-offset: -2px;
	}

	.group-title-wrap {
		display: inline-flex;
		align-items: center;
		gap: 0.55rem;
		min-width: 0;
	}

	.group-chevron {
		color: var(--text-muted);
		font-size: 0.95rem;
		width: 1rem;
		display: inline-block;
		text-align: center;
	}

	.group-prefix {
		font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
		font-size: 0.74rem;
		font-weight: 700;
		letter-spacing: 0.04em;
		padding: 0.18rem 0.48rem;
		border-radius: 6px;
		background: var(--surface-muted);
		color: var(--text);
		border: 1px solid var(--border);
	}

	.group-prefix.pkg-prefix {
		background: #fff7ed;
		color: #ea580c;
		border-color: #fdba74;
	}

	.group-name {
		font-size: 1rem;
		font-weight: 700;
		color: var(--text);
	}

	.group-stats {
		display: inline-flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 0.5rem;
		font-size: 0.8rem;
	}

	.group-stat {
		color: var(--text-muted);
		font-weight: 600;
		padding: 0.15rem 0.5rem;
		border-radius: 999px;
		background: var(--surface-muted);
	}

	.group-stat.avail-stat {
		color: var(--success);
		background: var(--success-soft);
	}

	.group-cart-dot {
		font-size: 0.72rem;
		font-weight: 700;
		padding: 0.15rem 0.5rem;
		border-radius: 999px;
		background: var(--primary-soft);
		color: var(--primary);
	}

	.group-body {
		border-top: 1px solid var(--border);
		padding: 1rem;
		background: var(--bg);
	}

	.subcategory-card .group-body {
		border-top-color: #e2e8f0;
		background: var(--surface);
	}

	.grid {
		display: grid;
		grid-template-columns: repeat(auto-fill, minmax(260px, 1fr));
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

	.btn-link {
		text-decoration: none;
		display: inline-flex;
		align-items: center;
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
		max-width: 420px;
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

	.auth-switch {
		margin: 0.9rem 0 0;
		text-align: center;
		font-size: 0.85rem;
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
