<script lang="ts">
	import { onMount } from 'svelte';
	import type { SupabaseClient, User } from '@supabase/supabase-js';
	import { getSupabaseBrowserClient } from '$lib/supabase';
	import { computePackageUnitPrice, formatCurrency, getRentableQty } from '$lib/pricing';
	import { sanitizeHttpUrl } from '$lib/url';
	import type {
		BookingStatus,
		BookingSummary,
		InventoryItem,
		PackageRecord,
		PricingTier,
		Profile,
		SkuCategory,
		SkuSubcategory,
		UserRole
	} from '$lib/types';

	type AdminTab = 'inventory' | 'packages' | 'tiers' | 'bookings' | 'customers';

	interface AdminBookingRow extends BookingSummary {
		user_id: string;
	}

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

	// UI state
	let activeTab = $state<AdminTab>('inventory');
	let loadingData = $state(false);
	let busy = $state(false);
	let uploadingField = $state<string | null>(null);
	let feedbackMessage = $state('');
	let errorMessage = $state('');

	// Data tables
	let inventoryItems = $state<InventoryItem[]>([]);
	let packages = $state<PackageRecord[]>([]);
	let pricingTiers = $state<PricingTier[]>([]);
	let bookings = $state<AdminBookingRow[]>([]);
	let profiles = $state<Profile[]>([]);
	let skuCategories = $state<SkuCategory[]>([]);
	let skuSubcategories = $state<SkuSubcategory[]>([]);

	// Inventory form
	let editingItemId = $state<string | null>(null);
	let itemSku = $state('');
	let itemSkuCategory = $state('');
	let itemSkuSubcategory = $state('');
	let itemSkuSuffix = $state('');
	let itemSkuLegacy = $state(false);
	let itemName = $state('');
	let itemDescription = $state('');
	let itemRetailPrice = $state('');
	let itemUnitPrice = $state('0');
	let unitPriceManualOverride = $state(false);
	let itemTotalQty = $state('1');
	let itemBrokenQty = $state('0');
	let itemIssueDescription = $state('');
	let itemImageUrl = $state('');
	let itemInfoUrl = $state('');
	let itemActive = $state(true);

	// Package form
	let editingPackageId = $state<string | null>(null);
	let pkgSku = $state('');
	let pkgName = $state('');
	let pkgDescription = $state('');
	let pkgPricingMode = $state<'discount' | 'fixed'>('discount');
	let pkgFixedPrice = $state('');
	let pkgDiscountPct = $state('10');
	let pkgImageUrl = $state('');
	let pkgInfoUrl = $state('');
	let pkgActive = $state(true);
	let pkgContents = $state<Array<{ inventory_item_id: string; qty: number }>>([]);
	let addComponentItemId = $state('');
	let addComponentQty = $state('1');

	// Pricing tier form
	let editingTierId = $state<string | null>(null);
	let tierName = $state('');
	let tierDiscountPct = $state('0');
	let tierDescription = $state('');

	// Per-row customer edits
	let profileDrafts = $state<Record<string, { role: UserRole; pricing_tier_id: string }>>({});

	const BOOKING_STATUSES: BookingStatus[] = ['pending', 'confirmed', 'cancelled', 'completed'];
	const USER_ROLES: UserRole[] = ['customer', 'staff', 'admin'];

	let itemIsBroken = $derived.by(() => Number(itemBrokenQty || 0) > 0);
	let itemSubcategories = $derived.by(() =>
		skuSubcategories.filter((subcategory) => subcategory.category_code === itemSkuCategory)
	);
	let inventoryCategoryFilter = $state('');
	let inventorySubcategoryFilter = $state('');
	let inventoryFilterSubcategories = $derived.by(() =>
		skuSubcategories.filter(
			(subcategory) => subcategory.category_code === inventoryCategoryFilter
		)
	);

	let isStaffOrAdmin = $derived.by(
		() => profile?.role === 'admin' || profile?.role === 'staff'
	);

	let itemsById = $derived.by(
		() => new Map(inventoryItems.map((item) => [item.id, item]))
	);

	let profilesById = $derived.by(
		() => new Map(profiles.map((p) => [p.id, p]))
	);

	let sortedInventoryItems = $derived.by(() =>
		[...inventoryItems].sort((a, b) => {
			const skuA = a.sku.toUpperCase().replace(/[^A-Z0-9]/g, '');
			const skuB = b.sku.toUpperCase().replace(/[^A-Z0-9]/g, '');
			return (
				skuA.slice(0, 3).localeCompare(skuB.slice(0, 3)) ||
				skuA.slice(3, 6).localeCompare(skuB.slice(3, 6)) ||
				a.sku.localeCompare(b.sku, undefined, { sensitivity: 'base' })
			);
		})
	);

	let filteredInventoryItems = $derived.by(() =>
		sortedInventoryItems.filter((item) => {
			const normalizedSku = item.sku.toUpperCase().replace(/[^A-Z0-9]/g, '');
			return (
				(!inventoryCategoryFilter || normalizedSku.slice(0, 3) === inventoryCategoryFilter) &&
				(!inventorySubcategoryFilter ||
					normalizedSku.slice(3, 6) === inventorySubcategoryFilter)
			);
		})
	);

	let pkgContentsSum = $derived.by(() =>
		pkgContents.reduce((sum, ref) => {
			const item = itemsById.get(ref.inventory_item_id);
			return sum + (item ? Number(item.unit_price) * ref.qty : 0);
		}, 0)
	);

	let pkgPreviewRate = $derived.by(() => {
		const trimmedFixed = String(pkgFixedPrice ?? '').trim();
		if (pkgPricingMode === 'fixed' && trimmedFixed !== '' && Number(trimmedFixed) > 0) {
			return Number(trimmedFixed);
		}
		const disc = Math.min(100, Math.max(0, Number(String(pkgDiscountPct ?? '').trim() || 0)));
		return Math.round(pkgContentsSum * (1 - disc / 100) * 100) / 100;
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


	type MediaFolder = 'items/images' | 'items/docs' | 'packages/images' | 'packages/docs';
	type MediaTarget = 'itemImage' | 'itemInfo' | 'pkgImage' | 'pkgInfo';

	async function uploadCatalogFile(
		event: Event,
		folder: MediaFolder,
		target: MediaTarget
	) {
		const input = event.currentTarget as HTMLInputElement;
		const file = input.files?.[0];
		if (!file || !supabase) return;

		uploadingField = target;
		clearAlerts();
		try {
			const cleanName = file.name
				.toLowerCase()
				.replace(/[^a-z0-9._-]+/g, '-')
				.replace(/-+/g, '-')
				.replace(/^-|-$/g, '') || 'file';
			const prefix =
				typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function'
					? crypto.randomUUID()
					: `${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
			const storagePath = `${folder}/${prefix}-${cleanName}`;

			const { error } = await supabase.storage
				.from('catalog-media')
				.upload(storagePath, file, { cacheControl: '3600', upsert: false });
			if (error) throw error;

			const { data } = supabase.storage
				.from('catalog-media')
				.getPublicUrl(storagePath);

			if (!data?.publicUrl) {
				throw new Error('Could not generate public URL for uploaded file.');
			}

			if (target === 'itemImage') itemImageUrl = data.publicUrl;
			else if (target === 'itemInfo') itemInfoUrl = data.publicUrl;
			else if (target === 'pkgImage') pkgImageUrl = data.publicUrl;
			else if (target === 'pkgInfo') pkgInfoUrl = data.publicUrl;

			setSuccess(`Uploaded "${file.name}". Save the form to apply it.`);
		} catch (err) {
			setError(err, 'File upload failed.');
		} finally {
			uploadingField = null;
			input.value = '';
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

	function getPackagePriceLabel(pkg: PackageRecord): string {
		const pricing = computePackageUnitPrice(pkg, itemsById);
		if (pricing.mode === 'fixed_price') {
			return `${formatCurrency(pricing.unitPrice)}/day (flat)`;
		}
		return `${formatCurrency(pricing.unitPrice)}/day (${pkg.discount_pct}% off sum)`;
	}

	function getPackageItemsSummary(pkg: PackageRecord): string {
		const refs = pkg.package_items ?? [];
		if (refs.length === 0) return 'No items assigned';
		return refs
			.map((ref) => `${ref.qty}× ${ref.inventory_item?.name ?? itemsById.get(ref.inventory_item_id)?.name ?? 'Item'}`)
			.join(', ');
	}

	function getComponentName(itemId: string): string {
		return itemsById.get(itemId)?.name ?? 'Inventory item';
	}

	function getCustomerLabel(userId: string): string {
		const p = profilesById.get(userId);
		if (!p) return userId.slice(0, 8);
		return p.email ?? p.full_name ?? userId.slice(0, 8);
	}

	function getBookingItemsSummary(booking: AdminBookingRow): string {
		const items = booking.booking_items ?? [];
		if (items.length === 0) return '—';
		return items.map((bi) => `${bi.qty}× ${bi.item_name_snapshot}`).join(', ');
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

	async function loadAllAdminData() {
		if (!supabase || !isStaffOrAdmin) return;
		loadingData = true;
		clearAlerts();
		try {
			const [
				itemsRes,
				pkgRes,
				tiersRes,
				bookingsRes,
				profilesRes,
				skuCategoriesRes,
				skuSubcategoriesRes
			] = await Promise.all([
				supabase
					.from('inventory_items')
					.select('id, sku, name, description, total_qty, broken_qty, issue_description, retail_price, unit_price, image_url, info_url, active')
					.order('name'),
				supabase
					.from('packages')
					.select(
						'id, sku, name, description, fixed_price, discount_pct, image_url, info_url, active, package_items(inventory_item_id, qty, inventory_item:inventory_items(id, sku, name, unit_price, total_qty))'
					)
					.order('name'),
				supabase
					.from('pricing_tiers')
					.select('id, name, discount_pct, description')
					.order('discount_pct'),
				supabase
					.from('bookings')
					.select(
						'id, user_id, start_at, end_at, status, pricing_tier_snapshot, discount_pct_snapshot, subtotal, discount_amount, total_price, notes, created_at, booking_items(id, inventory_item_id, package_id, item_name_snapshot, qty, unit_price_snapshot, line_total)'
					)
					.order('created_at', { ascending: false })
					.limit(50),
				supabase
					.from('profiles')
					.select('id, email, full_name, role, pricing_tier_id')
					.order('email'),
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

			if (itemsRes.error) throw itemsRes.error;
			if (pkgRes.error) throw pkgRes.error;
			if (tiersRes.error) throw tiersRes.error;
			if (bookingsRes.error) throw bookingsRes.error;
			if (profilesRes.error) throw profilesRes.error;
			if (skuCategoriesRes.error) throw skuCategoriesRes.error;
			if (skuSubcategoriesRes.error) throw skuSubcategoriesRes.error;

			inventoryItems = (itemsRes.data ?? []) as InventoryItem[];
			packages = (pkgRes.data ?? []) as unknown as PackageRecord[];
			pricingTiers = (tiersRes.data ?? []) as PricingTier[];
			bookings = (bookingsRes.data ?? []) as AdminBookingRow[];
			profiles = (profilesRes.data ?? []) as Profile[];
			skuCategories = (skuCategoriesRes.data ?? []) as SkuCategory[];
			skuSubcategories = (skuSubcategoriesRes.data ?? []) as SkuSubcategory[];

			if (!editingItemId && !itemSkuCategory && skuCategories.length > 0) {
				const defaultCategory = skuCategories[0];
				itemSkuCategory = defaultCategory.code;
				itemSkuSubcategory =
					skuSubcategories.find((subcategory) => subcategory.category_code === defaultCategory.code)
						?.code ?? '';
			}

			const nextDrafts: Record<string, { role: UserRole; pricing_tier_id: string }> = {};
			for (const p of profiles) {
				nextDrafts[p.id] = {
					role: p.role,
					pricing_tier_id: p.pricing_tier_id ?? ''
				};
			}
			profileDrafts = nextDrafts;

			if (!addComponentItemId && inventoryItems.length > 0) {
				addComponentItemId = inventoryItems[0].id;
			}
		} catch (err) {
			setError(err, 'Failed to load admin data.');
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
		await supabase.auth.signOut();
		sessionUser = null;
		profile = null;
		inventoryItems = [];
		packages = [];
		pricingTiers = [];
		bookings = [];
		profiles = [];
		skuCategories = [];
		skuSubcategories = [];
	}

	// ---------------- Inventory CRUD ----------------
	function normalizeSkuSuffix(value: string): string {
		return value
			.trim()
			.toUpperCase()
			.replace(/[^A-Z0-9]+/g, '-')
			.replace(/^-|-$/g, '');
	}

	function refreshItemSkuPreview() {
		if (itemSkuLegacy) return;
		const suffix = normalizeSkuSuffix(itemSkuSuffix);
		itemSkuSuffix = suffix;
		itemSku =
			itemSkuCategory && itemSkuSubcategory && suffix
				? `${itemSkuCategory}-${itemSkuSubcategory}-${suffix}`
				: '';
	}

	function handleItemSkuCategoryChange(categoryCode: string) {
		itemSkuCategory = categoryCode;
		itemSkuSubcategory =
			skuSubcategories.find((subcategory) => subcategory.category_code === categoryCode)?.code ?? '';
		itemSkuLegacy = false;
		refreshItemSkuPreview();
	}

	function handleItemSkuSubcategoryChange(subcategoryCode: string) {
		itemSkuSubcategory = subcategoryCode;
		itemSkuLegacy = false;
		refreshItemSkuPreview();
	}

	function handleItemSkuSuffixInput(suffix: string) {
		itemSkuSuffix = suffix;
		itemSkuLegacy = false;
		refreshItemSkuPreview();
	}

	function resetItemForm() {
		editingItemId = null;
		itemSku = '';
		itemSkuCategory = skuCategories[0]?.code ?? '';
		itemSkuSubcategory =
			skuSubcategories.find((subcategory) => subcategory.category_code === itemSkuCategory)?.code ??
			'';
		itemSkuSuffix = '';
		itemSkuLegacy = false;
		itemName = '';
		itemDescription = '';
		itemRetailPrice = '';
		itemUnitPrice = '0';
		unitPriceManualOverride = false;
		itemTotalQty = '1';
		itemBrokenQty = '0';
		itemIssueDescription = '';
		itemImageUrl = '';
		itemInfoUrl = '';
		itemActive = true;
	}

	function editItem(item: InventoryItem) {
		editingItemId = item.id;
		const normalizedSku = item.sku.toUpperCase().replace(/[^A-Z0-9]/g, '');
		const categoryCode = normalizedSku.slice(0, 3);
		const subcategoryCode = normalizedSku.slice(3, 6);
		const skuSegments = item.sku.toUpperCase().split(/[^A-Z0-9]+/).filter(Boolean);
		const suffix =
			skuSegments[0] === categoryCode && skuSegments[1] === subcategoryCode
				? skuSegments.slice(2).join('-')
				: normalizedSku.slice(6);
		const hasCategory = skuCategories.some((category) => category.code === categoryCode);
		const hasSubcategory = skuSubcategories.some(
			(subcategory) =>
				subcategory.category_code === categoryCode && subcategory.code === subcategoryCode
		);
		if (hasCategory && hasSubcategory && suffix) {
			itemSkuCategory = categoryCode;
			itemSkuSubcategory = subcategoryCode;
			itemSkuSuffix = normalizeSkuSuffix(suffix);
			itemSkuLegacy = false;
			refreshItemSkuPreview();
		} else {
			itemSku = item.sku;
			itemSkuCategory = '';
			itemSkuSubcategory = '';
			itemSkuSuffix = '';
			itemSkuLegacy = true;
		}
		itemName = item.name;
		itemDescription = item.description ?? '';
		itemRetailPrice = item.retail_price !== null && item.retail_price !== undefined ? String(item.retail_price) : '';
		itemUnitPrice = String(item.unit_price);
		unitPriceManualOverride = Number(item.unit_price || 0) > 0;
		itemTotalQty = String(item.total_qty);
		itemBrokenQty = String(item.broken_qty ?? 0);
		itemIssueDescription = item.issue_description ?? '';
		itemImageUrl = item.image_url ?? '';
		itemInfoUrl = item.info_url ?? '';
		itemActive = item.active;
		clearAlerts();
	}

	function computeFivePctRental(rawRetail: string | number | null | undefined): string | null {
		const trimmed = String(rawRetail ?? '').trim();
		if (!trimmed) return null;
		const retail = Number(trimmed);
		if (!Number.isFinite(retail) || retail < 0) return null;
		return (Math.round(retail * 0.05 * 100) / 100).toFixed(2);
	}

	function handleRetailPriceInput(event: Event) {
		const raw = (event.currentTarget as HTMLInputElement).value;
		itemRetailPrice = raw;
		if (unitPriceManualOverride) return;
		const suggested = computeFivePctRental(raw);
		if (suggested !== null) {
			itemUnitPrice = suggested;
		}
	}

	function handleUnitPriceInput() {
		unitPriceManualOverride = true;
	}

	function applyFivePctDefault() {
		const suggested = computeFivePctRental(itemRetailPrice);
		if (suggested === null) return;
		itemUnitPrice = suggested;
		unitPriceManualOverride = false;
	}

	function handleMarkBrokenToggle(checked: boolean) {
		if (checked) {
			const maxQty = Math.max(0, Math.floor(Number(itemTotalQty || 0)));
			if (Number(itemBrokenQty || 0) === 0 && maxQty > 0) {
				itemBrokenQty = '1';
			}
		} else {
			itemBrokenQty = '0';
		}
	}

	async function saveItem(event: SubmitEvent) {
		event.preventDefault();
		if (!supabase) return;
		busy = true;
		try {
			const parsedTotalQty = Math.max(0, Math.floor(Number(itemTotalQty)));
			const trimmedRetail = String(itemRetailPrice ?? '').trim();
			let parsedRetailPrice: number | null = null;
			if (trimmedRetail !== '') {
				const num = Number(trimmedRetail);
				if (!Number.isFinite(num) || num < 0) {
					throw new Error('Retail price must be a valid non-negative number.');
				}
				parsedRetailPrice = Math.round(num * 100) / 100;
			}
			const parsedBrokenQty = Math.max(0, Math.floor(Number(itemBrokenQty || 0)));
			if (parsedBrokenQty > parsedTotalQty) {
				throw new Error('Broken qty cannot exceed Total Qty.');
			}
			if (
				!itemSkuLegacy &&
				(!skuCategories.some((category) => category.code === itemSkuCategory) ||
					!skuSubcategories.some(
						(subcategory) =>
							subcategory.category_code === itemSkuCategory &&
							subcategory.code === itemSkuSubcategory
					) ||
					!itemSkuSuffix)
			) {
				throw new Error('Choose a category, sub-category, and valid item suffix.');
			}

			const cleanItemImage = itemImageUrl.trim() ? sanitizeHttpUrl(itemImageUrl) : null;
			const cleanItemInfo = itemInfoUrl.trim() ? sanitizeHttpUrl(itemInfoUrl) : null;
			if (itemImageUrl.trim() && !cleanItemImage) {
				throw new Error('Image URL must start with http:// or https://');
			}
			if (itemInfoUrl.trim() && !cleanItemInfo) {
				throw new Error('Info / Data Sheet URL must start with http:// or https://');
			}

			const payload = {
				sku: itemSku.trim(),
				name: itemName.trim(),
				description: itemDescription.trim() || null,
				retail_price: parsedRetailPrice,
				unit_price: Math.max(0, Number(itemUnitPrice)),
				total_qty: parsedTotalQty,
				broken_qty: parsedBrokenQty,
				issue_description: itemIssueDescription.trim() || null,
				image_url: cleanItemImage,
				info_url: cleanItemInfo,
				active: itemActive
			};

			if (!payload.sku || !payload.name) {
				throw new Error('SKU and Name are required.');
			}

			if (editingItemId) {
				const { error } = await supabase
					.from('inventory_items')
					.update(payload)
					.eq('id', editingItemId);
				if (error) throw error;
				setSuccess(`Updated inventory item "${payload.name}".`);
			} else {
				const { error } = await supabase.from('inventory_items').insert(payload);
				if (error) throw error;
				setSuccess(`Created inventory item "${payload.name}".`);
			}

			resetItemForm();
			await loadAllAdminData();
		} catch (err) {
			setError(err, 'Could not save inventory item.');
		} finally {
			busy = false;
		}
	}

	async function toggleItemActive(item: InventoryItem) {
		if (!supabase) return;
		busy = true;
		try {
			const { error } = await supabase
				.from('inventory_items')
				.update({ active: !item.active })
				.eq('id', item.id);
			if (error) throw error;
			setSuccess(`${item.name} marked ${!item.active ? 'active' : 'inactive'}.`);
			await loadAllAdminData();
		} catch (err) {
			setError(err, 'Could not update item status.');
		} finally {
			busy = false;
		}
	}

	async function deleteItem(item: InventoryItem) {
		if (!supabase) return;
		if (!confirm(`Delete "${item.name}"? This will fail if referenced by a package or booking.`)) {
			return;
		}
		busy = true;
		try {
			const { error } = await supabase.from('inventory_items').delete().eq('id', item.id);
			if (error) throw error;
			if (editingItemId === item.id) resetItemForm();
			setSuccess(`Deleted "${item.name}".`);
			await loadAllAdminData();
		} catch {
			errorMessage = `Cannot delete "${item.name}" because it is referenced by a package or booking. Toggle it inactive instead.`;
		} finally {
			busy = false;
		}
	}

	// ---------------- Package CRUD ----------------
	function resetPackageForm() {
		editingPackageId = null;
		pkgSku = '';
		pkgName = '';
		pkgDescription = '';
		pkgPricingMode = 'discount';
		pkgFixedPrice = '';
		pkgDiscountPct = '10';
		pkgImageUrl = '';
		pkgInfoUrl = '';
		pkgActive = true;
		pkgContents = [];
		addComponentQty = '1';
	}

	function editPackage(pkg: PackageRecord) {
		editingPackageId = pkg.id;
		pkgSku = pkg.sku ?? '';
		pkgName = pkg.name;
		pkgDescription = pkg.description ?? '';
		if (pkg.fixed_price !== null && pkg.fixed_price !== undefined && Number(pkg.fixed_price) > 0) {
			pkgPricingMode = 'fixed';
			pkgFixedPrice = String(pkg.fixed_price);
			pkgDiscountPct = '0';
		} else {
			pkgPricingMode = 'discount';
			pkgFixedPrice = '';
			pkgDiscountPct = String(pkg.discount_pct ?? 0);
		}
		pkgImageUrl = pkg.image_url ?? '';
		pkgInfoUrl = pkg.info_url ?? '';
		pkgActive = pkg.active;
		pkgContents = (pkg.package_items ?? []).map((ref) => ({
			inventory_item_id: ref.inventory_item_id,
			qty: ref.qty
		}));
		clearAlerts();
	}

	function addPackageComponent() {
		if (!addComponentItemId) return;
		const qty = Math.max(1, Math.floor(Number(addComponentQty) || 1));
		const existing = pkgContents.find((c) => c.inventory_item_id === addComponentItemId);
		if (existing) {
			pkgContents = pkgContents.map((c) =>
				c.inventory_item_id === addComponentItemId ? { ...c, qty: c.qty + qty } : c
			);
		} else {
			pkgContents = [...pkgContents, { inventory_item_id: addComponentItemId, qty }];
		}
		addComponentQty = '1';
	}

	function updatePackageComponentQty(itemId: string, rawValue: string) {
		const qty = Math.max(1, Math.floor(Number(rawValue) || 1));
		pkgContents = pkgContents.map((c) =>
			c.inventory_item_id === itemId ? { ...c, qty } : c
		);
	}

	function removePackageComponent(itemId: string) {
		pkgContents = pkgContents.filter((c) => c.inventory_item_id !== itemId);
	}

	async function savePackage(event: SubmitEvent) {
		event.preventDefault();
		if (!supabase) return;
		busy = true;
		try {
			const cleanPkgImage = pkgImageUrl.trim() ? sanitizeHttpUrl(pkgImageUrl) : null;
			const cleanPkgInfo = pkgInfoUrl.trim() ? sanitizeHttpUrl(pkgInfoUrl) : null;
			if (pkgImageUrl.trim() && !cleanPkgImage) {
				throw new Error('Image URL must start with http:// or https://');
			}
			if (pkgInfoUrl.trim() && !cleanPkgInfo) {
				throw new Error('Info / Data Sheet URL must start with http:// or https://');
			}

			const trimmedFixed = String(pkgFixedPrice ?? '').trim();
			const parsedFixed = trimmedFixed !== '' && Number(trimmedFixed) > 0
				? Math.round(Number(trimmedFixed) * 100) / 100
				: null;
			const trimmedDiscount = String(pkgDiscountPct ?? '').trim();
			const parsedDiscount = trimmedDiscount !== ''
				? Math.min(100, Math.max(0, Number(trimmedDiscount)))
				: 0;

			const payload = {
				sku: pkgSku.trim() || null,
				name: pkgName.trim(),
				description: pkgDescription.trim() || null,
				fixed_price: pkgPricingMode === 'fixed' ? parsedFixed : null,
				discount_pct: pkgPricingMode === 'discount' ? parsedDiscount : 0,
				image_url: cleanPkgImage,
				info_url: cleanPkgInfo,
				active: pkgActive
			};

			if (!payload.name) throw new Error('Package name is required.');

			let targetId = editingPackageId;
			if (targetId) {
				const { error } = await supabase.from('packages').update(payload).eq('id', targetId);
				if (error) throw error;
			} else {
				const { data, error } = await supabase
					.from('packages')
					.insert(payload)
					.select('id')
					.single();
				if (error) throw error;
				targetId = data.id as string;
			}

			// Replace package contents atomically-ish: clear then insert current rows
			const { error: delError } = await supabase
				.from('package_items')
				.delete()
				.eq('package_id', targetId);
			if (delError) throw delError;

			if (pkgContents.length > 0) {
				const rows = pkgContents.map((c) => ({
					package_id: targetId,
					inventory_item_id: c.inventory_item_id,
					qty: Math.max(1, Math.floor(c.qty))
				}));
				const { error: insError } = await supabase.from('package_items').insert(rows);
				if (insError) throw insError;
			}

			setSuccess(
				`${editingPackageId ? 'Updated' : 'Created'} package "${payload.name}".`
			);
			resetPackageForm();
			await loadAllAdminData();
		} catch (err) {
			setError(err, 'Could not save package.');
		} finally {
			busy = false;
		}
	}

	async function togglePackageActive(pkg: PackageRecord) {
		if (!supabase) return;
		busy = true;
		try {
			const { error } = await supabase
				.from('packages')
				.update({ active: !pkg.active })
				.eq('id', pkg.id);
			if (error) throw error;
			setSuccess(`${pkg.name} marked ${!pkg.active ? 'active' : 'inactive'}.`);
			await loadAllAdminData();
		} catch (err) {
			setError(err, 'Could not update package status.');
		} finally {
			busy = false;
		}
	}

	async function deletePackage(pkg: PackageRecord) {
		if (!supabase) return;
		if (!confirm(`Delete package "${pkg.name}"? This will fail if referenced by a booking.`)) {
			return;
		}
		busy = true;
		try {
			const { error } = await supabase.from('packages').delete().eq('id', pkg.id);
			if (error) throw error;
			if (editingPackageId === pkg.id) resetPackageForm();
			setSuccess(`Deleted package "${pkg.name}".`);
			await loadAllAdminData();
		} catch {
			errorMessage = `Cannot delete "${pkg.name}" because it is referenced by a booking. Toggle it inactive instead.`;
		} finally {
			busy = false;
		}
	}

	// ---------------- Pricing Tiers CRUD ----------------
	function resetTierForm() {
		editingTierId = null;
		tierName = '';
		tierDiscountPct = '0';
		tierDescription = '';
	}

	function editTier(tier: PricingTier) {
		editingTierId = tier.id;
		tierName = tier.name;
		tierDiscountPct = String(tier.discount_pct);
		tierDescription = tier.description ?? '';
		clearAlerts();
	}

	async function saveTier(event: SubmitEvent) {
		event.preventDefault();
		if (!supabase) return;
		busy = true;
		try {
			const payload = {
				name: tierName.trim(),
				discount_pct: Math.min(100, Math.max(0, Number(tierDiscountPct || 0))),
				description: tierDescription.trim() || null
			};

			if (!payload.name) throw new Error('Tier name is required.');

			if (editingTierId) {
				const { error } = await supabase
					.from('pricing_tiers')
					.update(payload)
					.eq('id', editingTierId);
				if (error) throw error;
				setSuccess(`Updated pricing tier "${payload.name}".`);
			} else {
				const { error } = await supabase.from('pricing_tiers').insert(payload);
				if (error) throw error;
				setSuccess(`Created pricing tier "${payload.name}".`);
			}

			resetTierForm();
			await loadAllAdminData();
		} catch (err) {
			setError(err, 'Could not save pricing tier.');
		} finally {
			busy = false;
		}
	}

	async function deleteTier(tier: PricingTier) {
		if (!supabase) return;
		if (!confirm(`Delete pricing tier "${tier.name}"? Customers on this tier will have it cleared.`)) {
			return;
		}
		busy = true;
		try {
			const { error } = await supabase.from('pricing_tiers').delete().eq('id', tier.id);
			if (error) throw error;
			if (editingTierId === tier.id) resetTierForm();
			setSuccess(`Deleted pricing tier "${tier.name}".`);
			await loadAllAdminData();
		} catch (err) {
			setError(err, 'Could not delete pricing tier.');
		} finally {
			busy = false;
		}
	}

	// ---------------- Bookings Status ----------------
	async function verifyBookingAvailability(booking: AdminBookingRow): Promise<string | null> {
		if (!supabase) return null;
		const { data, error } = await supabase.rpc('get_availability', {
			p_start_at: booking.start_at,
			p_end_at: booking.end_at,
			p_exclude_booking_id: booking.id
		});
		if (error || !Array.isArray(data)) return null;

		const availById = new Map<string, { name: string; available_qty: number }>();
		for (const row of data as Array<{ inventory_item_id: string; name: string; available_qty: number }>) {
			availById.set(row.inventory_item_id, { name: row.name, available_qty: Number(row.available_qty) });
		}

		const pkgsById = new Map(packages.map((p) => [p.id, p]));
		const demand = new Map<string, number>();
		for (const bi of booking.booking_items ?? []) {
			const qty = Math.max(0, Number(bi.qty) || 0);
			if (qty === 0) continue;
			if (bi.inventory_item_id) {
				demand.set(bi.inventory_item_id, (demand.get(bi.inventory_item_id) ?? 0) + qty);
			} else if (bi.package_id) {
				const pkg = pkgsById.get(bi.package_id);
				for (const ref of pkg?.package_items ?? []) {
					demand.set(ref.inventory_item_id, (demand.get(ref.inventory_item_id) ?? 0) + qty * Number(ref.qty || 0));
				}
			}
		}

		const shortages: string[] = [];
		for (const [itemId, reqQty] of demand.entries()) {
			const info = availById.get(itemId);
			if (!info) {
				shortages.push(`Item ${itemId.slice(0, 8)} unavailable (requested ${reqQty})`);
			} else if (reqQty > info.available_qty) {
				shortages.push(`${info.name}: needs ${reqQty}, only ${info.available_qty} available`);
			}
		}
		return shortages.length > 0 ? `Cannot confirm — already confirmed bookings leave insufficient stock (${shortages.join('; ')}).` : null;
	}

	async function updateBookingStatus(bookingId: string, status: BookingStatus) {
		if (!supabase) return;
		busy = true;
		clearAlerts();
		try {
			if (status === 'confirmed') {
				const { error: rpcErr } = await supabase.rpc('confirm_booking_atomic', {
					p_booking_id: bookingId
				});
				if (!rpcErr) {
					bookings = bookings.map((b) => (b.id === bookingId ? { ...b, status } : b));
					setSuccess(`Confirmed booking #${bookingId.slice(0, 8)}.`);
					return;
				}
				const msg = rpcErr.message?.toLowerCase() ?? '';
				const isMissingRpc =
					rpcErr.code === 'PGRST202' || msg.includes('confirm_booking_atomic') || msg.includes('schema cache');
				if (!isMissingRpc) {
					throw rpcErr;
				}
				const target = bookings.find((b) => b.id === bookingId);
				if (target) {
					const shortageMsg = await verifyBookingAvailability(target);
					if (shortageMsg) throw new Error(shortageMsg);
				}
			}

			const { error } = await supabase
				.from('bookings')
				.update({ status })
				.eq('id', bookingId);
			if (error) throw error;
			bookings = bookings.map((b) => (b.id === bookingId ? { ...b, status } : b));
			setSuccess(`Updated booking #${bookingId.slice(0, 8)} status to ${status}.`);
		} catch (err) {
			setError(err, 'Could not update booking status.');
		} finally {
			busy = false;
		}
	}

	// ---------------- Customer Profiles ----------------
	function updateDraftRole(profileId: string, role: UserRole) {
		const current = profileDrafts[profileId] ?? { role: 'customer', pricing_tier_id: '' };
		profileDrafts = { ...profileDrafts, [profileId]: { ...current, role } };
	}

	function updateDraftTier(profileId: string, pricing_tier_id: string) {
		const current = profileDrafts[profileId] ?? { role: 'customer', pricing_tier_id: '' };
		profileDrafts = { ...profileDrafts, [profileId]: { ...current, pricing_tier_id } };
	}

	async function saveProfile(target: Profile) {
		if (!supabase) return;
		const draft = profileDrafts[target.id];
		if (!draft) return;
		busy = true;
		try {
			const { error } = await supabase
				.from('profiles')
				.update({
					role: draft.role,
					pricing_tier_id: draft.pricing_tier_id || null
				})
				.eq('id', target.id);
			if (error) throw error;
			setSuccess(`Saved changes for ${target.email ?? target.full_name ?? 'user'}.`);
			if (target.id === sessionUser?.id) {
				await loadProfile(target.id);
			}
			await loadAllAdminData();
		} catch (err) {
			setError(err, 'Could not update customer profile.');
		} finally {
			busy = false;
		}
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
						await loadAllAdminData();
					}
				}
				authReady = true;
			});

			const { data: listener } = client.auth.onAuthStateChange((_event, session) => {
				sessionUser = session?.user ?? null;
				if (session?.user) {
					void loadProfile(session.user.id).then(() => {
						if (profile?.role === 'admin' || profile?.role === 'staff') {
							void loadAllAdminData();
						}
					});
				} else {
					profile = null;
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
	<header class="topbar">
		<div class="brand">
			<a class="brand-link" href="/" aria-label="Company A home">
				<img class="brand-logo" src="/companya.png" alt="Company A" />
			</a>
			<span class="brand-divider" aria-hidden="true"></span>
			<p class="subtitle">Admin Console</p>
		</div>

		<div class="actions">
			<a class="btn btn-secondary btn-link" href="/admin/units">Units / QR</a>
			<a class="btn btn-secondary btn-link" href="/admin/calendar">Calendar</a>
			<a class="btn btn-secondary btn-link" href="/admin/skus">SKUs</a>
			<a class="btn btn-secondary btn-link" href="/bookings">← Back to Booking</a>
			{#if sessionUser}
				<span class="role-badge">{profile?.role ?? 'customer'}</span>
				<span class="user-email">{sessionUser.email}</span>
				<button class="btn btn-secondary" onclick={handleSignOut}>Sign out</button>
			{/if}
		</div>
	</header>

	{#if envError}
		<div class="alert alert-danger">{envError}</div>
	{:else if !authReady}
		<div class="card empty-state">Checking session…</div>
	{:else if !sessionUser}
		<div class="card auth-card">
			<h2>Admin / Staff Sign In</h2>
			<p class="muted">Sign in with an account assigned the <code>admin</code> or <code>staff</code> role.</p>

			{#if authError}
				<div class="alert alert-danger">{authError}</div>
			{/if}

			<form onsubmit={handleSignIn} class="stack">
				<div class="field">
					<label for="admin-email">Email</label>
					<input id="admin-email" type="email" required bind:value={authEmail} />
				</div>
				<div class="field">
					<label for="admin-password">Password</label>
					<input id="admin-password" type="password" required bind:value={authPassword} />
				</div>
				<button class="btn btn-primary" type="submit" disabled={authLoading}>
					{authLoading ? 'Signing in…' : 'Sign in'}
				</button>
			</form>
		</div>
	{:else if !isStaffOrAdmin}
		<div class="card auth-card">
			<h2>Access Restricted</h2>
			<p class="muted">
				Signed in as <strong>{sessionUser.email}</strong> (role: <code>{profile?.role ?? 'customer'}</code>).
				Admin or staff permissions are required to view and edit catalog or booking records.
			</p>
			<div class="row-gap">
				<a class="btn btn-primary btn-link" href="/bookings">Return to Booking Page</a>
				<button class="btn btn-secondary" onclick={handleSignOut}>Sign out</button>
			</div>
		</div>
	{:else}
		<nav class="tabs" aria-label="Admin Sections">
			<button class="tab" class:active={activeTab === 'inventory'} onclick={() => { activeTab = 'inventory'; clearAlerts(); }}>
				Inventory ({inventoryItems.length})
			</button>
			<button class="tab" class:active={activeTab === 'packages'} onclick={() => { activeTab = 'packages'; clearAlerts(); }}>
				Packages ({packages.length})
			</button>
			<button class="tab" class:active={activeTab === 'tiers'} onclick={() => { activeTab = 'tiers'; clearAlerts(); }}>
				Pricing Tiers ({pricingTiers.length})
			</button>
			<button class="tab" class:active={activeTab === 'bookings'} onclick={() => { activeTab = 'bookings'; clearAlerts(); }}>
				Bookings ({bookings.length})
			</button>
			<button class="tab" class:active={activeTab === 'customers'} onclick={() => { activeTab = 'customers'; clearAlerts(); }}>
				Customers ({profiles.length})
			</button>
			<button class="btn btn-secondary refresh-btn" onclick={loadAllAdminData} disabled={loadingData || busy}>
				{loadingData ? 'Refreshing…' : 'Refresh'}
			</button>
		</nav>

		{#if feedbackMessage}
			<div class="alert alert-success">{feedbackMessage}</div>
		{/if}
		{#if errorMessage}
			<div class="alert alert-danger">{errorMessage}</div>
		{/if}

		{#if activeTab === 'inventory'}
			<div class="split">
				<section class="card">
					<h2>{editingItemId ? 'Edit Inventory Item' : 'Add Inventory Item'}</h2>
					<form onsubmit={saveItem} class="stack">
						<div class="two-col">
							<div class="field">
								<label for="item-sku-category">Category</label>
								<select
									id="item-sku-category"
									value={itemSkuCategory}
									required={!itemSkuLegacy}
									disabled={busy || skuCategories.length === 0}
									onchange={(event) =>
										handleItemSkuCategoryChange(event.currentTarget.value)}
								>
									<option value="">Select category</option>
									{#each skuCategories as category (category.code)}
										<option value={category.code}>{category.code} — {category.label}</option>
									{/each}
								</select>
							</div>
							<div class="field">
								<label for="item-sku-subcategory">Sub-category</label>
								<select
									id="item-sku-subcategory"
									value={itemSkuSubcategory}
									required={!itemSkuLegacy}
									disabled={busy || itemSubcategories.length === 0}
									onchange={(event) =>
										handleItemSkuSubcategoryChange(event.currentTarget.value)}
								>
									<option value="">Select sub-category</option>
									{#each itemSubcategories as subcategory (subcategory.code)}
										<option value={subcategory.code}>
											{subcategory.code} — {subcategory.label}
										</option>
									{/each}
								</select>
							</div>
						</div>
						<div class="field">
							<label for="item-sku-suffix">Item Suffix / Model</label>
							<input
								id="item-sku-suffix"
								type="text"
								placeholder="e.g. CP12"
								pattern="[A-Za-z0-9]+(-[A-Za-z0-9]+)*"
								required={!itemSkuLegacy}
								value={itemSkuSuffix}
								oninput={(event) => handleItemSkuSuffixInput(event.currentTarget.value)}
							/>
							<small class="muted">Use letters and numbers; hyphens are allowed between parts.</small>
						</div>
						<div class="sku-preview" aria-live="polite">
							<strong>SKU Preview:</strong>
							<code>{itemSku || 'Choose a category, sub-category, and suffix.'}</code>
						</div>
						{#if itemSkuLegacy}
							<p class="muted">
								This legacy SKU does not match the current category format. It will be preserved
								unless you choose taxonomy values to convert it.
							</p>
						{/if}
						<div class="field">
							<label for="item-name">Name</label>
							<input id="item-name" required placeholder="4K Laser Projector" bind:value={itemName} />
						</div>
						<div class="field">
							<label for="item-desc">Description</label>
							<textarea id="item-desc" rows="2" bind:value={itemDescription}></textarea>
						</div>
						<div class="two-col">
							<div class="field">
								<label for="item-retail-price">Retail Price ($ — admin only)</label>
								<input id="item-retail-price" type="number" step="0.01" min="0" placeholder="e.g. 2000.00" value={itemRetailPrice} oninput={handleRetailPriceInput} />
							</div>
							<div class="field">
								<label for="item-qty">Total Qty</label>
								<input id="item-qty" type="number" step="1" min="0" required bind:value={itemTotalQty} />
							</div>
						</div>
						<div class="field">
							<label for="item-price">Unit / Rental Price ($/day — defaults to 5% of retail)</label>
							<div class="url-input-row">
								<input id="item-price" type="number" step="0.01" min="0" required value={itemUnitPrice} oninput={(e) => { itemUnitPrice = (e.currentTarget as HTMLInputElement).value; handleUnitPriceInput(); }} />
								<button type="button" class="btn btn-secondary btn-sm" disabled={computeFivePctRental(itemRetailPrice) === null} onclick={applyFivePctDefault}>Set to 5%</button>
							</div>
						</div>
						<div class="sub-box stack-sm">
							<h3>Broken / Issue Tracking</h3>
							<label class="checkbox-label">
								<input
									type="checkbox"
									checked={itemIsBroken}
									onchange={(e) => handleMarkBrokenToggle((e.currentTarget as HTMLInputElement).checked)}
								/>
								Mark broken / out of service
							</label>
							<div class="field">
								<label for="item-broken-qty">Broken Qty (0–{Math.max(0, Math.floor(Number(itemTotalQty || 0)))})</label>
								<input
									id="item-broken-qty"
									type="number"
									step="1"
									min="0"
									max={Math.max(0, Math.floor(Number(itemTotalQty || 0)))}
									bind:value={itemBrokenQty}
								/>
							</div>
							<div class="field">
								<label for="item-issue-desc">Problem / Issue Description</label>
								<textarea
									id="item-issue-desc"
									rows="2"
									placeholder="Describe the damage, missing parts, or repair needed…"
									bind:value={itemIssueDescription}
								></textarea>
							</div>
						</div>
						<div class="field">
							<label for="item-image-url">Image URL (optional)</label>
							<div class="url-input-row">
								<input id="item-image-url" type="url" placeholder="https://example.com/photo.jpg" bind:value={itemImageUrl} />
								<label class="btn btn-secondary btn-sm upload-btn" class:disabled={uploadingField !== null}>
									{uploadingField === 'itemImage' ? 'Uploading…' : 'Upload'}
									<input type="file" accept="image/*" hidden disabled={uploadingField !== null} onchange={(e) => uploadCatalogFile(e, 'items/images', 'itemImage')} />
								</label>
								{#if itemImageUrl}
									<button type="button" class="btn btn-secondary btn-sm" onclick={() => (itemImageUrl = '')}>Clear</button>
								{/if}
							</div>
						</div>
						<div class="field">
							<label for="item-info-url">Info / Data Sheet URL (optional)</label>
							<div class="url-input-row">
								<input id="item-info-url" type="url" placeholder="https://example.com/spec-sheet.pdf" bind:value={itemInfoUrl} />
								<label class="btn btn-secondary btn-sm upload-btn" class:disabled={uploadingField !== null}>
									{uploadingField === 'itemInfo' ? 'Uploading…' : 'Upload'}
									<input type="file" accept="application/pdf,.pdf,image/*" hidden disabled={uploadingField !== null} onchange={(e) => uploadCatalogFile(e, 'items/docs', 'itemInfo')} />
								</label>
								{#if itemInfoUrl}
									<button type="button" class="btn btn-secondary btn-sm" onclick={() => (itemInfoUrl = '')}>Clear</button>
								{/if}
							</div>
						</div>
						<label class="checkbox-label">
							<input type="checkbox" bind:checked={itemActive} />
							Active (visible for customer booking)
						</label>
						<div class="row-gap">
							<button class="btn btn-primary" type="submit" disabled={busy}>
								{editingItemId ? 'Update Item' : 'Create Item'}
							</button>
							{#if editingItemId}
								<button class="btn btn-secondary" type="button" onclick={resetItemForm}>Cancel</button>
							{/if}
						</div>
					</form>
				</section>

				<section class="card table-card">
					<h2>Inventory Items</h2>
					<div class="inventory-filters">
						<div class="field">
							<label for="inventory-category-filter">Category</label>
							<select
								id="inventory-category-filter"
								value={inventoryCategoryFilter}
								onchange={(event) => {
									inventoryCategoryFilter = event.currentTarget.value;
									inventorySubcategoryFilter = '';
								}}
							>
								<option value="">All Categories</option>
								{#each skuCategories as category (category.code)}
									<option value={category.code}>{category.code} — {category.label}</option>
								{/each}
							</select>
						</div>
						<div class="field">
							<label for="inventory-subcategory-filter">Subcategory</label>
							<select
								id="inventory-subcategory-filter"
								bind:value={inventorySubcategoryFilter}
								disabled={!inventoryCategoryFilter || inventoryFilterSubcategories.length === 0}
							>
								<option value="">All Subcategories</option>
								{#each inventoryFilterSubcategories as subcategory (subcategory.code)}
									<option value={subcategory.code}>{subcategory.code} — {subcategory.label}</option>
								{/each}
							</select>
						</div>
						<button
							class="btn btn-secondary"
							type="button"
							disabled={!inventoryCategoryFilter && !inventorySubcategoryFilter}
							onclick={() => {
								inventoryCategoryFilter = '';
								inventorySubcategoryFilter = '';
							}}
						>
							Clear Filters
						</button>
					</div>
					<div class="table-wrap">
						<table>
							<thead>
								<tr>
									<th>SKU</th>
									<th>Name</th>
									<th class="num">Price/Day</th>
									<th class="num">Qty</th>
									<th>Status</th>
									<th>Actions</th>
								</tr>
							</thead>
							<tbody>
								{#if filteredInventoryItems.length === 0}
									<tr>
										<td colspan="6" class="muted">No inventory items match these filters.</td>
									</tr>
								{:else}
									{#each filteredInventoryItems as item (item.id)}
										<tr>
											<td class="mono">{item.sku}</td>
											<td>
												<div class="name-with-thumb">
													{#if sanitizeHttpUrl(item.image_url)}
														<img class="admin-thumb" src={sanitizeHttpUrl(item.image_url)} alt={item.name} loading="lazy" />
													{/if}
													<div>
														<strong>{item.name}</strong>
														{#if item.description}
															<small class="cell-sub">{item.description}</small>
														{/if}
														{#if sanitizeHttpUrl(item.info_url)}
															<a class="spec-link" href={sanitizeHttpUrl(item.info_url)} target="_blank" rel="noopener noreferrer">Spec Sheet ↗</a>
														{/if}
													</div>
												</div>
												{#if item.broken_qty > 0 || item.issue_description}
													<small class="cell-issue">
														<strong>Issue:</strong>
														{item.issue_description ?? 'No problem description provided.'}
													</small>
												{/if}
											</td>
											<td class="num">
												{formatCurrency(Number(item.unit_price))}
												{#if item.retail_price !== null && item.retail_price !== undefined}
													<small class="cell-sub">Retail: {formatCurrency(Number(item.retail_price))}</small>
												{/if}
											</td>
											<td class="num">
												{item.total_qty}
												{#if item.broken_qty > 0}
													<small class="cell-sub">{getRentableQty(item)} rentable</small>
												{/if}
											</td>
											<td>
												<div class="badge-stack">
													<span class="pill" class:pill-active={item.active} class:pill-inactive={!item.active}>
														{item.active ? 'Active' : 'Inactive'}
													</span>
													{#if item.broken_qty > 0 || item.issue_description}
														<span class="pill" class:pill-broken={item.broken_qty > 0} class:pill-warning={item.broken_qty === 0}>
															{#if item.broken_qty > 0}
																Broken ({item.broken_qty})
															{:else}
																Issue Logged
															{/if}
														</span>
													{/if}
												</div>
											</td>
											<td class="actions-cell">
												<a class="link-btn" href="/admin/units?item={item.id}">Units / QR</a>
												<button class="link-btn" onclick={() => editItem(item)}>Edit</button>
												<button class="link-btn" onclick={() => toggleItemActive(item)} disabled={busy}>
													{item.active ? 'Disable' : 'Enable'}
												</button>
												<button class="link-btn danger" onclick={() => deleteItem(item)} disabled={busy}>
													Delete
												</button>
											</td>
										</tr>
									{/each}
								{/if}
							</tbody>
						</table>
					</div>
				</section>
			</div>
		{:else if activeTab === 'packages'}
			<div class="split">
				<section class="card">
					<h2>{editingPackageId ? 'Edit Package' : 'Create Package'}</h2>
					<form onsubmit={savePackage} class="stack">
						<div class="field">
							<label for="pkg-sku">SKU (optional)</label>
							<input id="pkg-sku" placeholder="PKG-CONF-01" bind:value={pkgSku} />
						</div>
						<div class="field">
							<label for="pkg-name">Package Name</label>
							<input id="pkg-name" required placeholder="Conference Room Starter" bind:value={pkgName} />
						</div>
						<div class="field">
							<label for="pkg-desc">Description</label>
							<textarea id="pkg-desc" rows="2" bind:value={pkgDescription}></textarea>
						</div>
						<div class="two-col">
							<div class="field">
								<label for="pkg-mode">Pricing Mode</label>
								<select id="pkg-mode" bind:value={pkgPricingMode}>
									<option value="discount">Discount % off sum</option>
									<option value="fixed">Flat daily rate</option>
								</select>
							</div>
							{#if pkgPricingMode === 'fixed'}
								<div class="field">
									<label for="pkg-fixed">Fixed Price ($/day — blank uses sum)</label>
									<input
										id="pkg-fixed"
										type="number"
										step="0.01"
										min="0"
										placeholder="Auto (sum of items)"
										value={pkgFixedPrice}
										oninput={(e) => { pkgFixedPrice = (e.currentTarget as HTMLInputElement).value; }}
									/>
								</div>
							{:else}
								<div class="field">
									<label for="pkg-discount">Bundle Discount (%)</label>
									<input
										id="pkg-discount"
										type="number"
										step="0.01"
										min="0"
										max="100"
										value={pkgDiscountPct}
										oninput={(e) => { pkgDiscountPct = (e.currentTarget as HTMLInputElement).value; }}
									/>
								</div>
							{/if}
						</div>

						<div class="sub-box">
							<h3>Included Inventory Items</h3>
							{#if pkgContents.length === 0}
								<p class="muted small">No items added to this package yet.</p>
							{:else}
								<ul class="contents-list">
									{#each pkgContents as ref (ref.inventory_item_id)}
										<li>
											<span>{getComponentName(ref.inventory_item_id)}</span>
											<div class="contents-controls">
												<input
													type="number"
													min="1"
													class="qty-input"
													value={ref.qty}
													onchange={(e) =>
														updatePackageComponentQty(
															ref.inventory_item_id,
															(e.currentTarget as HTMLInputElement).value
														)}
												/>
												<button
													type="button"
													class="link-btn danger"
													onclick={() => removePackageComponent(ref.inventory_item_id)}
												>
													Remove
												</button>
											</div>
										</li>
									{/each}
								</ul>
							{/if}

							{#if pkgContents.length > 0}
								<p class="muted small" style="margin: 0.25rem 0 0.5rem;">
									Items sum: <strong>{formatCurrency(pkgContentsSum)}/day</strong> ·
									Effective rate: <strong>{formatCurrency(pkgPreviewRate)}/day</strong>
								</p>
							{/if}

							<div class="add-component">
								<select bind:value={addComponentItemId}>
									{#each inventoryItems as item (item.id)}
										<option value={item.id}>{item.name} ({item.sku})</option>
									{/each}
								</select>
								<input type="number" min="1" class="qty-input" bind:value={addComponentQty} />
								<button type="button" class="btn btn-secondary" onclick={addPackageComponent}>
									Add
								</button>
							</div>
						</div>

						<div class="field">
							<label for="pkg-image-url">Image URL (optional)</label>
							<div class="url-input-row">
								<input id="pkg-image-url" type="url" placeholder="https://example.com/bundle.jpg" bind:value={pkgImageUrl} />
								<label class="btn btn-secondary btn-sm upload-btn" class:disabled={uploadingField !== null}>
									{uploadingField === 'pkgImage' ? 'Uploading…' : 'Upload'}
									<input type="file" accept="image/*" hidden disabled={uploadingField !== null} onchange={(e) => uploadCatalogFile(e, 'packages/images', 'pkgImage')} />
								</label>
								{#if pkgImageUrl}
									<button type="button" class="btn btn-secondary btn-sm" onclick={() => (pkgImageUrl = '')}>Clear</button>
								{/if}
							</div>
						</div>
						<div class="field">
							<label for="pkg-info-url">Info / Data Sheet URL (optional)</label>
							<div class="url-input-row">
								<input id="pkg-info-url" type="url" placeholder="https://example.com/bundle-sheet.pdf" bind:value={pkgInfoUrl} />
								<label class="btn btn-secondary btn-sm upload-btn" class:disabled={uploadingField !== null}>
									{uploadingField === 'pkgInfo' ? 'Uploading…' : 'Upload'}
									<input type="file" accept="application/pdf,.pdf,image/*" hidden disabled={uploadingField !== null} onchange={(e) => uploadCatalogFile(e, 'packages/docs', 'pkgInfo')} />
								</label>
								{#if pkgInfoUrl}
									<button type="button" class="btn btn-secondary btn-sm" onclick={() => (pkgInfoUrl = '')}>Clear</button>
								{/if}
							</div>
						</div>
						<label class="checkbox-label">
							<input type="checkbox" bind:checked={pkgActive} />
							Active (visible for customer booking)
						</label>

						<div class="row-gap">
							<button class="btn btn-primary" type="submit" disabled={busy}>
								{editingPackageId ? 'Update Package' : 'Create Package'}
							</button>
							{#if editingPackageId}
								<button class="btn btn-secondary" type="button" onclick={resetPackageForm}>Cancel</button>
							{/if}
						</div>
					</form>
				</section>

				<section class="card table-card">
					<h2>Configured Packages</h2>
					<div class="table-wrap">
						<table>
							<thead>
								<tr>
									<th>SKU</th>
									<th>Name</th>
									<th>Daily Rate</th>
									<th>Included Items</th>
									<th>Status</th>
									<th>Actions</th>
								</tr>
							</thead>
							<tbody>
								{#each packages as pkg (pkg.id)}
									<tr>
										<td class="mono">{pkg.sku ?? '—'}</td>
										<td>
											<div class="name-with-thumb">
												{#if sanitizeHttpUrl(pkg.image_url)}
													<img class="admin-thumb" src={sanitizeHttpUrl(pkg.image_url)} alt={pkg.name} loading="lazy" />
												{/if}
												<div>
													<strong>{pkg.name}</strong>
													{#if pkg.description}
														<small class="cell-sub">{pkg.description}</small>
													{/if}
													{#if sanitizeHttpUrl(pkg.info_url)}
														<a class="spec-link" href={sanitizeHttpUrl(pkg.info_url)} target="_blank" rel="noopener noreferrer">Spec Sheet ↗</a>
													{/if}
												</div>
											</div>
										</td>
										<td>{getPackagePriceLabel(pkg)}</td>
										<td class="cell-sub">{getPackageItemsSummary(pkg)}</td>
										<td>
											<span class="pill" class:pill-active={pkg.active} class:pill-inactive={!pkg.active}>
												{pkg.active ? 'Active' : 'Inactive'}
											</span>
										</td>
										<td class="actions-cell">
											<button class="link-btn" onclick={() => editPackage(pkg)}>Edit</button>
											<button class="link-btn" onclick={() => togglePackageActive(pkg)} disabled={busy}>
												{pkg.active ? 'Disable' : 'Enable'}
											</button>
											<button class="link-btn danger" onclick={() => deletePackage(pkg)} disabled={busy}>
												Delete
											</button>
										</td>
									</tr>
								{/each}
							</tbody>
						</table>
					</div>
				</section>
			</div>
		{:else if activeTab === 'tiers'}
			<div class="split">
				<section class="card">
					<h2>{editingTierId ? 'Edit Pricing Tier' : 'Create Pricing Tier'}</h2>
					<form onsubmit={saveTier} class="stack">
						<div class="field">
							<label for="tier-name">Tier Name</label>
							<input id="tier-name" required placeholder="Partner" bind:value={tierName} />
						</div>
						<div class="field">
							<label for="tier-discount">Discount (%)</label>
							<input
								id="tier-discount"
								type="number"
								step="0.01"
								min="0"
								max="100"
								required
								bind:value={tierDiscountPct}
							/>
						</div>
						<div class="field">
							<label for="tier-desc">Description</label>
							<textarea id="tier-desc" rows="2" bind:value={tierDescription}></textarea>
						</div>
						<div class="row-gap">
							<button class="btn btn-primary" type="submit" disabled={busy}>
								{editingTierId ? 'Update Tier' : 'Create Tier'}
							</button>
							{#if editingTierId}
								<button class="btn btn-secondary" type="button" onclick={resetTierForm}>Cancel</button>
							{/if}
						</div>
					</form>
				</section>

				<section class="card table-card">
					<h2>Pricing Tiers</h2>
					<div class="table-wrap">
						<table>
							<thead>
								<tr>
									<th>Name</th>
									<th class="num">Discount</th>
									<th>Description</th>
									<th>Actions</th>
								</tr>
							</thead>
							<tbody>
								{#each pricingTiers as tier (tier.id)}
									<tr>
										<td><strong>{tier.name}</strong></td>
										<td class="num">{tier.discount_pct}%</td>
										<td class="cell-sub">{tier.description ?? '—'}</td>
										<td class="actions-cell">
											<button class="link-btn" onclick={() => editTier(tier)}>Edit</button>
											<button class="link-btn danger" onclick={() => deleteTier(tier)} disabled={busy}>
												Delete
											</button>
										</td>
									</tr>
								{/each}
							</tbody>
						</table>
					</div>
				</section>
			</div>
		{:else if activeTab === 'bookings'}
			<section class="card table-card">
				<h2>Recent Bookings</h2>
				{#if bookings.length === 0}
					<p class="muted">No bookings found.</p>
				{:else}
					<div class="table-wrap">
						<table>
							<thead>
								<tr>
									<th>Booking</th>
									<th>Customer</th>
									<th>Dates</th>
									<th>Items / Packages</th>
									<th class="num">Total</th>
									<th>Status</th>
								</tr>
							</thead>
							<tbody>
								{#each bookings as booking (booking.id)}
									<tr>
										<td class="mono">#{booking.id.slice(0, 8)}</td>
										<td>
											{getCustomerLabel(booking.user_id)}
											<small class="cell-sub">{booking.pricing_tier_snapshot} ({booking.discount_pct_snapshot}%)</small>
										</td>
										<td class="cell-sub">{formatDateRange(booking.start_at, booking.end_at)}</td>
										<td class="cell-sub">
											{getBookingItemsSummary(booking)}
											{#if booking.notes}
												<small class="cell-sub"><em>Note: {booking.notes}</em></small>
											{/if}
										</td>
										<td class="num"><strong>{formatCurrency(Number(booking.total_price))}</strong></td>
										<td>
											<div class="booking-status-actions">
												{#if booking.status === 'pending'}
													<button
														type="button"
														class="btn btn-primary btn-sm"
														disabled={busy}
														onclick={() => updateBookingStatus(booking.id, 'confirmed')}
													>
														Confirm
													</button>
												{/if}
												<select
													class="status-select"
													value={booking.status}
													disabled={busy}
													onchange={(e) =>
														updateBookingStatus(
															booking.id,
															(e.currentTarget as HTMLSelectElement).value as BookingStatus
														)}
												>
													{#each BOOKING_STATUSES as statusOption}
														<option value={statusOption}>{statusOption}</option>
													{/each}
												</select>
											</div>
										</td>
									</tr>
								{/each}
							</tbody>
						</table>
					</div>
				{/if}
			</section>
		{:else if activeTab === 'customers'}
			<section class="card table-card">
				<h2>Customers &amp; Profiles</h2>
				{#if profiles.length === 0}
					<p class="muted">No user profiles found.</p>
				{:else}
					<div class="table-wrap">
						<table>
							<thead>
								<tr>
									<th>Name</th>
									<th>Email</th>
									<th>Role</th>
									<th>Pricing Tier</th>
									<th>Action</th>
								</tr>
							</thead>
							<tbody>
								{#each profiles as p (p.id)}
									<tr>
										<td><strong>{p.full_name ?? '—'}</strong></td>
										<td>{p.email ?? '—'}</td>
										<td>
											<select
												value={profileDrafts[p.id]?.role ?? p.role}
												onchange={(e) =>
													updateDraftRole(
														p.id,
														(e.currentTarget as HTMLSelectElement).value as UserRole
													)}
											>
												{#each USER_ROLES as roleOption}
													<option value={roleOption}>{roleOption}</option>
												{/each}
											</select>
										</td>
										<td>
											<select
												value={profileDrafts[p.id]?.pricing_tier_id ?? (p.pricing_tier_id ?? '')}
												onchange={(e) =>
													updateDraftTier(
														p.id,
														(e.currentTarget as HTMLSelectElement).value
													)}
											>
												<option value="">Default (Standard)</option>
												{#each pricingTiers as tier (tier.id)}
													<option value={tier.id}>{tier.name} ({tier.discount_pct}%)</option>
												{/each}
											</select>
										</td>
										<td>
											<button class="btn btn-primary btn-sm" onclick={() => saveProfile(p)} disabled={busy}>
												Save
											</button>
										</td>
									</tr>
								{/each}
							</tbody>
						</table>
					</div>
				{/if}
			</section>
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

	.subtitle {
		margin: 0;
		font-size: 0.875rem;
		color: var(--text-muted);
	}

	.actions {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 0.65rem;
	}

	.user-email {
		font-size: 0.875rem;
		color: var(--text-muted);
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

	.auth-card h2 {
		margin: 0 0 0.4rem;
	}

	.tabs {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 0.5rem;
		margin-bottom: 1rem;
	}

	.tab {
		border: 1px solid var(--border);
		background: var(--surface);
		color: var(--text-muted);
		border-radius: 8px;
		padding: 0.5rem 0.85rem;
		font-size: 0.88rem;
		font-weight: 600;
		cursor: pointer;
	}

	.tab.active {
		background: var(--primary);
		border-color: var(--primary);
		color: #fff;
	}

	.refresh-btn {
		margin-left: auto;
	}

	.split {
		display: grid;
		grid-template-columns: 360px minmax(0, 1fr);
		gap: 1.15rem;
		align-items: start;
	}

	@media (max-width: 980px) {
		.split {
			grid-template-columns: 1fr;
		}
		.refresh-btn {
			margin-left: 0;
		}
	}

	@media (max-width: 600px) {
		.inventory-filters {
			grid-template-columns: 1fr;
		}
	}

	h2 {
		margin: 0 0 0.85rem;
		font-size: 1.05rem;
	}

	h3 {
		margin: 0 0 0.5rem;
		font-size: 0.9rem;
	}

	.stack {
		display: flex;
		flex-direction: column;
		gap: 0.75rem;
	}

	.two-col {
		display: grid;
		grid-template-columns: 1fr 1fr;
		gap: 0.65rem;
	}

	.inventory-filters {
		display: grid;
		grid-template-columns: minmax(0, 1fr) minmax(0, 1fr) auto;
		align-items: end;
		gap: 0.65rem;
		margin-bottom: 0.9rem;
	}

	.sku-preview {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 0.5rem;
		padding: 0.65rem 0.75rem;
		border: 1px solid var(--border);
		border-radius: 8px;
		background: var(--surface-muted);
	}

	.sku-preview code {
		font-weight: 700;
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

	.checkbox-label {
		display: flex;
		align-items: center;
		gap: 0.45rem;
		font-weight: 500;
		color: var(--text);
		cursor: pointer;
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

	.sub-box {
		border: 1px solid var(--border);
		border-radius: 8px;
		padding: 0.75rem;
		background: var(--bg);
	}

	.contents-list {
		list-style: none;
		margin: 0 0 0.65rem;
		padding: 0;
		display: flex;
		flex-direction: column;
		gap: 0.45rem;
	}

	.contents-list li {
		display: flex;
		justify-content: space-between;
		align-items: center;
		gap: 0.5rem;
		font-size: 0.85rem;
	}

	.contents-controls {
		display: flex;
		align-items: center;
		gap: 0.5rem;
	}

	.add-component {
		display: grid;
		grid-template-columns: minmax(0, 1fr) 64px auto;
		gap: 0.45rem;
		align-items: center;
	}

	.qty-input {
		width: 64px;
		text-align: center;
	}

	.table-card {
		overflow: hidden;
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

	th.num,
	td.num {
		text-align: right;
		white-space: nowrap;
	}

	.mono {
		font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
		font-size: 0.8rem;
		white-space: nowrap;
	}

	.cell-sub {
		display: block;
		font-size: 0.76rem;
		color: var(--text-muted);
		margin-top: 0.15rem;
	}

	.actions-cell {
		white-space: nowrap;
		display: flex;
		gap: 0.65rem;
		align-items: center;
	}

	.pill {
		display: inline-block;
		font-size: 0.72rem;
		font-weight: 700;
		padding: 0.15rem 0.5rem;
		border-radius: 999px;
	}

	.pill-active {
		background: var(--success-soft);
		color: var(--success);
	}

	.stack-sm {
		display: flex;
		flex-direction: column;
		gap: 0.55rem;
	}

	.badge-stack {
		display: flex;
		flex-direction: column;
		align-items: flex-start;
		gap: 0.25rem;
	}

	.cell-issue {
		display: block;
		font-size: 0.76rem;
		color: var(--danger);
		background: var(--danger-soft);
		padding: 0.2rem 0.45rem;
		border-radius: 6px;
		margin-top: 0.25rem;
	}

	.pill-broken {
		background: var(--danger-soft);
		color: var(--danger);
	}

	.pill-warning {
		background: var(--warning-soft);
		color: var(--warning);
	}

	.pill-inactive {
		background: var(--surface-muted);
		color: var(--text-muted);
	}

	.booking-status-actions {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 0.45rem;
	}

	.status-select {
		text-transform: capitalize;
		font-weight: 600;
		padding: 0.35rem 0.5rem;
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
		margin-bottom: 0.95rem;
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
		margin: 0 0 0.9rem;
	}

	.small {
		font-size: 0.8rem;
	}

	.empty-state {
		text-align: center;
		color: var(--text-muted);
		padding: 2rem;
	}

	.name-with-thumb {
		display: flex;
		align-items: flex-start;
		gap: 0.6rem;
	}

	.admin-thumb {
		width: 44px;
		height: 44px;
		object-fit: cover;
		border-radius: 6px;
		border: 1px solid var(--border);
		flex-shrink: 0;
		background: var(--surface-muted);
	}

	.spec-link {
		display: inline-block;
		margin-top: 0.2rem;
		font-size: 0.74rem;
		font-weight: 600;
		color: var(--primary);
		text-decoration: none;
	}

	.spec-link:hover {
		text-decoration: underline;
	}

	.url-input-row {
		display: flex;
		align-items: center;
		gap: 0.4rem;
		flex-wrap: wrap;
	}

	.url-input-row input[type='url'],
	.url-input-row input[type='number'] {
		flex: 1 1 180px;
		min-width: 0;
	}

	.upload-btn {
		display: inline-flex;
		align-items: center;
		justify-content: center;
		cursor: pointer;
		white-space: nowrap;
		color: var(--text);
		margin: 0;
	}

	.upload-btn.disabled {
		opacity: 0.55;
		pointer-events: none;
	}
</style>
