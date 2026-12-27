export type UserRole = 'admin' | 'staff' | 'customer';

export type BookingStatus = 'pending' | 'confirmed' | 'cancelled' | 'completed';

export type UnitStatus = 'available' | 'broken' | 'maintenance' | 'retired';

export interface PricingTier {
	id: string;
	name: string;
	discount_pct: number;
	description: string | null;
}

export interface SkuCategory {
	code: string;
	label: string;
	sort_order: number;
	created_at: string;
}

export interface SkuSubcategory {
	category_code: string;
	code: string;
	label: string;
	sort_order: number;
	created_at: string;
}

export interface Profile {
	id: string;
	email: string | null;
	full_name: string | null;
	role: UserRole;
	pricing_tier_id: string | null;
	pricing_tier?: PricingTier | null;
}

export interface InventoryItem {
	id: string;
	sku: string;
	name: string;
	description: string | null;
	total_qty: number;
	broken_qty: number;
	issue_description: string | null;
	retail_price?: number | null;
	unit_price: number;
	image_url?: string | null;
	info_url?: string | null;
	active: boolean;
}

export interface InventoryUnit {
	id: string;
	inventory_item_id: string;
	asset_tag: string;
	serial_number: string | null;
	qr_code: string;
	status: UnitStatus;
	issue_description: string | null;
	notes: string | null;
	created_at: string;
	updated_at: string;
	inventory_item?: Pick<InventoryItem, 'id' | 'sku' | 'name' | 'unit_price' | 'active'>;
}

export interface PackageItemRef {
	inventory_item_id: string;
	qty: number;
	inventory_item?: Pick<InventoryItem, 'id' | 'sku' | 'name' | 'unit_price' | 'total_qty'>;
}

export interface PackageRecord {
	id: string;
	sku?: string | null;
	name: string;
	description: string | null;
	fixed_price: number | null;
	discount_pct: number;
	image_url?: string | null;
	info_url?: string | null;
	active: boolean;
	package_items?: PackageItemRef[];
}

export interface AvailabilityRow {
	inventory_item_id: string;
	sku: string;
	name: string;
	total_qty: number;
	reserved_qty: number;
	available_qty: number;
}

export interface RequestedLineItem {
	type: 'item' | 'package';
	id: string;
	qty: number;
}

export interface QuoteLineItem {
	type: 'item' | 'package';
	id: string;
	name: string;
	sku?: string;
	qty: number;
	days: number;
	unit_price: number;
	pricing_mode?: 'fixed_price' | 'discounted_sum';
	line_total: number;
}

export interface InventoryDemandRow {
	inventory_item_id: string;
	sku?: string;
	name: string;
	from_packages_qty: number;
	standalone_qty: number;
	total_requested_qty: number;
	available_qty: number;
}

export interface AvailabilityShortage {
	inventory_item_id: string;
	sku?: string;
	name: string;
	requested_qty: number;
	available_qty: number;
}

export interface QuoteResponse {
	start_at: string;
	end_at: string;
	days: number;
	pricing_tier: string;
	discount_pct: number;
	subtotal: number;
	discount_amount: number;
	total_price: number;
	line_items: QuoteLineItem[];
	inventory_demand?: InventoryDemandRow[];
	availability_ok: boolean;
	shortages: AvailabilityShortage[];
}

export interface BookingSummary {
	id: string;
	start_at: string;
	end_at: string;
	status: BookingStatus;
	pricing_tier_snapshot: string;
	discount_pct_snapshot: number;
	subtotal: number;
	discount_amount: number;
	total_price: number;
	notes: string | null;
	created_at: string;
	booking_items?: Array<{
		id: string;
		inventory_item_id?: string | null;
		package_id?: string | null;
		item_name_snapshot: string;
		qty: number;
		unit_price_snapshot: number;
		line_total: number;
	}>;
}
