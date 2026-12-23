import type { InventoryItem, PackageRecord, QuoteLineItem, RequestedLineItem } from './types';

export function roundCurrency(value: number): number {
	return Math.round((value + Number.EPSILON) * 100) / 100;
}

export function calculateRentalDays(startAt: string, endAt: string): number {
	const startMs = Date.parse(startAt);
	const endMs = Date.parse(endAt);

	if (Number.isNaN(startMs) || Number.isNaN(endMs) || endMs <= startMs) {
		throw new Error('Invalid date range: end_at must be after start_at.');
	}

	const diffDays = (endMs - startMs) / (1000 * 60 * 60 * 24);
	return Math.max(1, Math.ceil(diffDays));
}

export function computePackageUnitPrice(
	pkg: PackageRecord,
	itemsById: Map<string, InventoryItem>
): { unitPrice: number; mode: 'fixed_price' | 'discounted_sum' } {
	if (pkg.fixed_price !== null && pkg.fixed_price !== undefined) {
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

export function formatCurrency(amount: number): string {
	return new Intl.NumberFormat('en-US', {
		style: 'currency',
		currency: 'USD'
	}).format(Number.isFinite(amount) ? amount : 0);
}
