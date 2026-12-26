import type { InventoryItem, PackageRecord, QuoteLineItem, RequestedLineItem } from './types';

export function roundCurrency(value: number): number {
	return Math.round((value + Number.EPSILON) * 100) / 100;
}

export function normalizeAndMergeLineItems(raw: unknown): RequestedLineItem[] {
	if (!Array.isArray(raw)) return [];

	const merged = new Map<string, RequestedLineItem>();
	for (const entry of raw) {
		if (typeof entry !== 'object' || entry === null) continue;
		const record = entry as Record<string, unknown>;
		const type = record.type === 'package' ? ('package' as const) : ('item' as const);
		const id = typeof record.id === 'string' ? record.id.trim() : '';
		const qty = Math.floor(Number(record.qty ?? 0));

		if (!id || !Number.isFinite(qty) || qty <= 0) continue;

		const key = `${type}:${id}`;
		const existing = merged.get(key);
		if (existing) {
			existing.qty += qty;
		} else {
			merged.set(key, { type, id, qty });
		}
	}

	return Array.from(merged.values());
}

export function calculateRentalDays(startAt: string, endAt: string): number {
	const startMs = Date.parse(startAt);
	const endMs = Date.parse(endAt);

	if (Number.isNaN(startMs) || Number.isNaN(endMs) || endMs < startMs) {
		throw new Error('Invalid date range: end_at must be on or after start_at.');
	}

	const diffDays = (endMs - startMs) / (1000 * 60 * 60 * 24);
	return Math.max(1, Math.ceil(diffDays));
}

export function computePackageUnitPrice(
	pkg: PackageRecord,
	itemsById: Map<string, InventoryItem>
): { unitPrice: number; mode: 'fixed_price' | 'discounted_sum' } {
	if (pkg.fixed_price !== null && pkg.fixed_price !== undefined && Number(pkg.fixed_price) > 0) {
		return {
			unitPrice: roundCurrency(Number(pkg.fixed_price)),
			mode: 'fixed_price'
		};
	}

	const components = pkg.package_items ?? [];
	const rawSum = components.reduce((acc, ref) => {
		const item = ref.inventory_item ?? itemsById.get(ref.inventory_item_id);
		const price = item ? Number(item.unit_price) : 0;
		return acc + price * Number(ref.qty);
	}, 0);

	const discountFactor = 1 - Number(pkg.discount_pct ?? 0) / 100;
	return {
		unitPrice: roundCurrency(rawSum * discountFactor),
		mode: 'discounted_sum'
	};
}

export function calculatePackageAvailability(
	pkg: PackageRecord,
	availableByItemId: Map<string, number>
): number {
	const components = pkg.package_items ?? [];
	if (components.length === 0) return 0;

	let minPackages = Infinity;
	for (const ref of components) {
		const avail = availableByItemId.get(ref.inventory_item_id) ?? 0;
		const possible = Math.floor(avail / Math.max(1, ref.qty));
		if (possible < minPackages) minPackages = possible;
	}

	return minPackages === Infinity ? 0 : Math.max(0, minPackages);
}

/**
 * Computes how many underlying inventory units are allocated across all selected
 * packages AND standalone items in the current cart.
 */
export function computeCartAllocation(
	requests: RequestedLineItem[],
	packages: PackageRecord[]
): {
	fromPackages: Map<string, number>;
	standalone: Map<string, number>;
	total: Map<string, number>;
} {
	const packagesById = new Map(packages.map((pkg) => [pkg.id, pkg]));
	const fromPackages = new Map<string, number>();
	const standalone = new Map<string, number>();
	const total = new Map<string, number>();

	for (const req of requests) {
		if (req.qty <= 0) continue;

		if (req.type === 'item') {
			standalone.set(req.id, (standalone.get(req.id) ?? 0) + req.qty);
			total.set(req.id, (total.get(req.id) ?? 0) + req.qty);
		} else {
			const pkg = packagesById.get(req.id);
			if (!pkg) continue;
			for (const ref of pkg.package_items ?? []) {
				const units = ref.qty * req.qty;
				fromPackages.set(
					ref.inventory_item_id,
					(fromPackages.get(ref.inventory_item_id) ?? 0) + units
				);
				total.set(ref.inventory_item_id, (total.get(ref.inventory_item_id) ?? 0) + units);
			}
		}
	}

	return { fromPackages, standalone, total };
}

export function computeRemainingByItemId(
	availableByItemId: Map<string, number>,
	allocatedByItemId: Map<string, number>
): Map<string, number> {
	const remaining = new Map<string, number>();
	for (const [itemId, available] of availableByItemId.entries()) {
		const allocated = allocatedByItemId.get(itemId) ?? 0;
		remaining.set(itemId, Math.max(0, available - allocated));
	}
	return remaining;
}

export function buildLocalPreviewQuote(params: {
	startAt: string;
	endAt: string;
	requests: RequestedLineItem[];
	items: InventoryItem[];
	packages: PackageRecord[];
	tierName: string;
	tierDiscountPct: number;
}): {
	days: number;
	lineItems: QuoteLineItem[];
	subtotal: number;
	discountAmount: number;
	totalPrice: number;
} {
	const days = calculateRentalDays(params.startAt, params.endAt);
	const itemsById = new Map(params.items.map((item) => [item.id, item]));
	const packagesById = new Map(params.packages.map((pkg) => [pkg.id, pkg]));

	const lineItems: QuoteLineItem[] = [];
	let subtotal = 0;

	for (const req of params.requests) {
		if (req.qty <= 0) continue;

		if (req.type === 'item') {
			const item = itemsById.get(req.id);
			if (!item) continue;
			const unitPrice = roundCurrency(Number(item.unit_price));
			const lineTotal = roundCurrency(unitPrice * req.qty * days);
			subtotal += lineTotal;
			lineItems.push({
				type: 'item',
				id: item.id,
				name: item.name,
				sku: item.sku,
				qty: req.qty,
				days,
				unit_price: unitPrice,
				line_total: lineTotal
			});
		} else if (req.type === 'package') {
			const pkg = packagesById.get(req.id);
			if (!pkg) continue;
			const { unitPrice, mode } = computePackageUnitPrice(pkg, itemsById);
			const lineTotal = roundCurrency(unitPrice * req.qty * days);
			subtotal += lineTotal;
			lineItems.push({
				type: 'package',
				id: pkg.id,
				name: pkg.name,
				qty: req.qty,
				days,
				unit_price: unitPrice,
				pricing_mode: mode,
				line_total: lineTotal
			});
		}
	}

	const roundedSubtotal = roundCurrency(subtotal);
	const discountAmount = roundCurrency(roundedSubtotal * (params.tierDiscountPct / 100));
	const totalPrice = Math.max(0, roundCurrency(roundedSubtotal - discountAmount));

	return {
		days,
		lineItems,
		subtotal: roundedSubtotal,
		discountAmount,
		totalPrice
	};
}


export function getRentableQty(item: Pick<InventoryItem, 'total_qty' | 'broken_qty'>): number {
	const total = Math.max(0, Math.floor(Number(item.total_qty ?? 0)));
	const broken = Math.max(0, Math.floor(Number(item.broken_qty ?? 0)));
	return Math.max(0, total - broken);
}

export function formatCurrency(amount: number): string {
	return new Intl.NumberFormat('en-US', {
		style: 'currency',
		currency: 'USD'
	}).format(Number.isFinite(amount) ? amount : 0);
}
