<script lang="ts">
	import { onMount } from 'svelte';
	import type { SupabaseClient, User } from '@supabase/supabase-js';
	import { getSupabaseBrowserClient } from '$lib/supabase';
	import { formatCurrency } from '$lib/pricing';
	import type { BookingStatus, Profile } from '$lib/types';

	type StatusFilter = 'all' | BookingStatus;
	type CalendarViewMode = 'month' | 'list';

	interface CalendarBookingItem {
		id: string;
		inventory_item_id: string | null;
		package_id: string | null;
		item_name_snapshot: string;
		qty: number;
		unit_price_snapshot: number;
		line_total: number;
		package?: { name: string } | null;
		inventory_item?: { name: string; sku: string } | null;
	}

	interface CalendarBooking {
		id: string;
		user_id: string;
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
		booking_items?: CalendarBookingItem[];
	}

	interface DayBookingPill {
		booking: CalendarBooking;
		customerLabel: string;
		isStart: boolean;
		isEnd: boolean;
		isSingleDay: boolean;
	}

	interface CalendarDayCell {
		date: Date;
		dateKey: string;
		dayNumber: number;
		isCurrentMonth: boolean;
		isToday: boolean;
		pills: DayBookingPill[];
		visiblePills: DayBookingPill[];
		overflowCount: number;
	}

	const WEEKDAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
	const STATUS_FILTERS: StatusFilter[] = ['all', 'pending', 'confirmed', 'completed', 'cancelled'];
	const BOOKING_STATUSES: BookingStatus[] = ['pending', 'confirmed', 'cancelled', 'completed'];
	const MAX_PILLS_PER_DAY = 4;

	function toDateKey(date: Date): string {
		const y = date.getFullYear();
		const m = String(date.getMonth() + 1).padStart(2, '0');
		const d = String(date.getDate()).padStart(2, '0');
		return `${y}-${m}-${d}`;
	}

	function startOfLocalDay(date: Date): Date {
		return new Date(date.getFullYear(), date.getMonth(), date.getDate());
	}

	function parseBookingDayBounds(booking: CalendarBooking): { startKey: string; endKey: string } {
		const startDate = startOfLocalDay(new Date(booking.start_at));
		const rawEnd = new Date(booking.end_at);
		// If end is strictly at local midnight and after start day, treat as exclusive end
		let endDay = startOfLocalDay(rawEnd);
		if (
			endDay.getTime() > startDate.getTime() &&
			rawEnd.getHours() === 0 &&
			rawEnd.getMinutes() === 0 &&
			rawEnd.getSeconds() === 0
		) {
			endDay = new Date(endDay.getFullYear(), endDay.getMonth(), endDay.getDate() - 1);
		}
		return {
			startKey: toDateKey(startDate),
			endKey: toDateKey(endDay)
		};
	}

	function formatMonthYear(year: number, monthIndex: number): string {
		return new Date(year, monthIndex, 1).toLocaleString('en-US', {
			month: 'long',
			year: 'numeric'
		});
	}

	function formatShortDate(dateKey: string): string {
		const [y, m, d] = dateKey.split('-').map(Number);
		return new Date(y, m - 1, d).toLocaleDateString('en-US', {
			weekday: 'short',
			month: 'short',
			day: 'numeric',
			year: 'numeric'
		});
	}

	function formatDateTimeRange(start: string, end: string): string {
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

	function formatCompactDateRange(start: string, end: string): string {
		const opts: Intl.DateTimeFormatOptions = {
			month: 'short',
			day: 'numeric'
		};
		const startLabel = new Date(start).toLocaleDateString('en-US', opts);
		const endLabel = new Date(end).toLocaleDateString('en-US', opts);
		return startLabel === endLabel ? startLabel : `${startLabel} – ${endLabel}`;
	}

	function getLineItemLabel(item: CalendarBookingItem): string {
		if (item.package_id) {
			return item.item_name_snapshot || item.package?.name || 'Package';
		}
		return item.item_name_snapshot || item.inventory_item?.name || 'Item';
	}

	function getLineItemKind(item: CalendarBookingItem): 'Package' | 'Item' {
		return item.package_id ? 'Package' : 'Item';
	}

	const now = new Date();
	const todayKey = toDateKey(now);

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

	// Data state
	let loadingData = $state(false);
	let busy = $state(false);
	let feedbackMessage = $state('');
	let errorMessage = $state('');
	let bookings = $state<CalendarBooking[]>([]);
	let profiles = $state<Profile[]>([]);

	// Calendar UI state
	let viewYear = $state(now.getFullYear());
	let viewMonth = $state(now.getMonth()); // 0-11
	let statusFilter = $state<StatusFilter>('all');
	let viewMode = $state<CalendarViewMode>('month');
	let selectedBookingId = $state<string | null>(null);
	let selectedDayKey = $state<string | null>(null);

	let isAdmin = $derived.by(() => profile?.role === 'admin');

	let profilesById = $derived.by(
		() => new Map(profiles.map((p) => [p.id, p]))
	);

	let monthHeading = $derived.by(() => formatMonthYear(viewYear, viewMonth));

	let statusCounts = $derived.by(() => {
		const counts: Record<StatusFilter, number> = {
			all: bookings.length,
			pending: 0,
			confirmed: 0,
			completed: 0,
			cancelled: 0
		};
		for (const b of bookings) {
			counts[b.status] += 1;
		}
		return counts;
	});

	let filteredBookings = $derived.by(() => {
		if (statusFilter === 'all') return bookings;
		return bookings.filter((b) => b.status === statusFilter);
	});

	let monthStartKey = $derived.by(() => toDateKey(new Date(viewYear, viewMonth, 1)));
	let monthEndKey = $derived.by(() => toDateKey(new Date(viewYear, viewMonth + 1, 0)));

	let monthListBookings = $derived.by(() => {
		return filteredBookings.filter((booking) => {
			const bounds = parseBookingDayBounds(booking);
			return bounds.endKey >= monthStartKey && bounds.startKey <= monthEndKey;
		});
	});

	let calendarDays = $derived.by<CalendarDayCell[]>(() => {
		const firstOfMonth = new Date(viewYear, viewMonth, 1);
		const lastOfMonth = new Date(viewYear, viewMonth + 1, 0);
		const startOffset = firstOfMonth.getDay();
		const totalCells = Math.ceil((startOffset + lastOfMonth.getDate()) / 7) * 7;

		// Precompute booking bounds once per render
		const indexed = filteredBookings.map((booking) => ({
			booking,
			bounds: parseBookingDayBounds(booking),
			customerLabel: getCustomerDisplay(booking.user_id)
		}));

		const cells: CalendarDayCell[] = [];
		for (let i = 0; i < totalCells; i += 1) {
			const cellDate = new Date(viewYear, viewMonth, 1 - startOffset + i);
			const dateKey = toDateKey(cellDate);
			const pills: DayBookingPill[] = [];

			for (const entry of indexed) {
				if (dateKey >= entry.bounds.startKey && dateKey <= entry.bounds.endKey) {
					pills.push({
						booking: entry.booking,
						customerLabel: entry.customerLabel,
						isStart: dateKey === entry.bounds.startKey,
						isEnd: dateKey === entry.bounds.endKey,
						isSingleDay: entry.bounds.startKey === entry.bounds.endKey
					});
				}
			}

			const visiblePills = pills.slice(0, MAX_PILLS_PER_DAY);
			cells.push({
				date: cellDate,
				dateKey,
				dayNumber: cellDate.getDate(),
				isCurrentMonth: cellDate.getMonth() === viewMonth,
				isToday: dateKey === todayKey,
				pills,
				visiblePills,
				overflowCount: Math.max(0, pills.length - visiblePills.length)
			});
		}

		return cells;
	});

	let selectedBooking = $derived.by<CalendarBooking | null>(() => {
		if (!selectedBookingId) return null;
		return bookings.find((b) => b.id === selectedBookingId) ?? null;
	});

	let selectedBookingProfile = $derived.by<Profile | null>(() => {
		if (!selectedBooking) return null;
		return profilesById.get(selectedBooking.user_id) ?? null;
	});

	let selectedDayBookings = $derived.by<CalendarBooking[]>(() => {
		if (!selectedDayKey) return [];
		return filteredBookings.filter((booking) => {
			const bounds = parseBookingDayBounds(booking);
			return selectedDayKey! >= bounds.startKey && selectedDayKey! <= bounds.endKey;
		});
	});

	let drawerOpen = $derived.by(() => selectedBooking !== null || selectedDayKey !== null);

	function getCustomerDisplay(userId: string): string {
		const p = profilesById.get(userId);
		if (!p) return `Customer ${userId.slice(0, 6)}`;
		return p.full_name?.trim() || p.email || `Customer ${userId.slice(0, 6)}`;
	}

	function getCustomerEmail(userId: string): string {
		return profilesById.get(userId)?.email ?? '—';
	}

	function getBookingItemsSummary(booking: CalendarBooking): string {
		const items = booking.booking_items ?? [];
		if (items.length === 0) return 'No line items';
		return items.map((item) => `${item.qty}× ${getLineItemLabel(item)}`).join(', ');
	}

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

	function goPrevMonth() {
		if (viewMonth === 0) {
			viewMonth = 11;
			viewYear -= 1;
		} else {
			viewMonth -= 1;
		}
	}

	function goNextMonth() {
		if (viewMonth === 11) {
			viewMonth = 0;
			viewYear += 1;
		} else {
			viewMonth += 1;
		}
	}

	function goToday() {
		const current = new Date();
		viewYear = current.getFullYear();
		viewMonth = current.getMonth();
		selectedDayKey = toDateKey(current);
		selectedBookingId = null;
	}

	function openBookingDetail(bookingId: string) {
		selectedBookingId = bookingId;
	}

	function openDayPanel(dateKey: string) {
		selectedDayKey = dateKey;
		selectedBookingId = null;
	}

	function closeDrawer() {
		selectedBookingId = null;
		selectedDayKey = null;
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

	async function loadCalendarData() {
		if (!supabase || !isAdmin) return;
		loadingData = true;
		clearAlerts();
		try {
			const [bookingsRes, profilesRes] = await Promise.all([
				supabase
					.from('bookings')
					.select(
						'id, user_id, start_at, end_at, status, pricing_tier_snapshot, discount_pct_snapshot, subtotal, discount_amount, total_price, notes, created_at, booking_items(id, inventory_item_id, package_id, item_name_snapshot, qty, unit_price_snapshot, line_total, package:packages(name), inventory_item:inventory_items(name, sku))'
					)
					.order('start_at', { ascending: true }),
				supabase
					.from('profiles')
					.select('id, email, full_name, role, pricing_tier_id')
					.order('email')
			]);

			if (bookingsRes.error) throw bookingsRes.error;
			if (profilesRes.error) throw profilesRes.error;

			bookings = (bookingsRes.data ?? []) as unknown as CalendarBooking[];
			profiles = (profilesRes.data ?? []) as Profile[];
		} catch (err) {
			setError(err, 'Failed to load bookings calendar.');
		} finally {
			loadingData = false;
		}
	}

	async function verifyBookingAvailability(booking: CalendarBooking): Promise<string | null> {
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

		const pkgIds = Array.from(
			new Set((booking.booking_items ?? []).map((bi) => bi.package_id).filter((id): id is string => Boolean(id)))
		);
		const pkgItemsByPkgId = new Map<string, Array<{ inventory_item_id: string; qty: number }>>();
		if (pkgIds.length > 0) {
			const { data: pkgRows } = await supabase
				.from('package_items')
				.select('package_id, inventory_item_id, qty')
				.in('package_id', pkgIds);
			for (const row of (pkgRows ?? []) as Array<{ package_id: string; inventory_item_id: string; qty: number }>) {
				const list = pkgItemsByPkgId.get(row.package_id) ?? [];
				list.push({ inventory_item_id: row.inventory_item_id, qty: row.qty });
				pkgItemsByPkgId.set(row.package_id, list);
			}
		}

		const demand = new Map<string, number>();
		for (const bi of booking.booking_items ?? []) {
			const qty = Math.max(0, Number(bi.qty) || 0);
			if (qty === 0) continue;
			if (bi.inventory_item_id) {
				demand.set(bi.inventory_item_id, (demand.get(bi.inventory_item_id) ?? 0) + qty);
			} else if (bi.package_id) {
				for (const ref of pkgItemsByPkgId.get(bi.package_id) ?? []) {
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
			setSuccess(`Updated booking #${bookingId.slice(0, 8)} to ${status}.`);
		} catch (err) {
			setError(err, 'Could not update booking status.');
		} finally {
			busy = false;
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
		bookings = [];
		profiles = [];
		closeDrawer();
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
					if (profile?.role === 'admin') {
						await loadCalendarData();
					} else {
						bookings = [];
						profiles = [];
						closeDrawer();
					}
				}
				authReady = true;
			});

			const { data: listener } = client.auth.onAuthStateChange((_event, session) => {
				sessionUser = session?.user ?? null;
				if (session?.user) {
					authReady = false;
					void loadProfile(session.user.id)
						.then(() => {
							if (profile?.role === 'admin') {
								void loadCalendarData();
							} else {
								bookings = [];
								profiles = [];
								closeDrawer();
							}
						})
						.finally(() => {
							authReady = true;
						});
				} else {
					profile = null;
					bookings = [];
					profiles = [];
					closeDrawer();
					authReady = true;
				}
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
			<p class="subtitle">Bookings Calendar</p>
		</div>

		<div class="actions">
			<a class="btn btn-secondary btn-link" href="/admin">Admin Console</a>
			<a class="btn btn-secondary btn-link" href="/bookings">← Booking Page</a>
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
			<h2>Admin Sign In</h2>
			<p class="muted">
				Sign in with an account assigned the <code>admin</code> role to view the bookings calendar.
			</p>

			{#if authError}
				<div class="alert alert-danger">{authError}</div>
			{/if}

			<form onsubmit={handleSignIn} class="stack">
				<div class="field">
					<label for="calendar-admin-email">Email</label>
					<input id="calendar-admin-email" type="email" required bind:value={authEmail} />
				</div>
				<div class="field">
					<label for="calendar-admin-password">Password</label>
					<input id="calendar-admin-password" type="password" required bind:value={authPassword} />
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
				Admin permissions are required to view all customer bookings.
			</p>
			<div class="row-gap">
				<a class="btn btn-primary btn-link" href="/bookings">Return to Booking Page</a>
				<a class="btn btn-secondary btn-link" href="/admin">Admin Console</a>
				<button class="btn btn-secondary" onclick={handleSignOut}>Sign out</button>
			</div>
		</div>
	{:else}
		<section class="toolbar card">
			<div class="nav-group">
				<button class="btn btn-secondary btn-sm" onclick={goPrevMonth} aria-label="Previous month">
					← Prev
				</button>
				<button class="btn btn-secondary btn-sm" onclick={goToday}>Today</button>
				<button class="btn btn-secondary btn-sm" onclick={goNextMonth} aria-label="Next month">
					Next →
				</button>
				<h2 class="month-title">{monthHeading}</h2>
			</div>

			<div class="toolbar-right">
				<div class="view-toggle" role="group" aria-label="Calendar view mode">
					<button
						class="toggle-btn"
						class:active={viewMode === 'month'}
						onclick={() => (viewMode = 'month')}
					>
						Month Grid
					</button>
					<button
						class="toggle-btn"
						class:active={viewMode === 'list'}
						onclick={() => (viewMode = 'list')}
					>
						List View ({monthListBookings.length})
					</button>
				</div>
				<button
					class="btn btn-secondary btn-sm"
					onclick={loadCalendarData}
					disabled={loadingData || busy}
				>
					{loadingData ? 'Refreshing…' : 'Refresh'}
				</button>
			</div>
		</section>

		<div class="filter-bar" role="group" aria-label="Filter bookings by status">
			{#each STATUS_FILTERS as filter}
				<button
					class="filter-pill status-{filter}"
					class:active={statusFilter === filter}
					onclick={() => (statusFilter = filter)}
				>
					<span class="dot dot-{filter}"></span>
					<span class="filter-label">{filter}</span>
					<span class="filter-count">{statusCounts[filter]}</span>
				</button>
			{/each}
		</div>

		{#if feedbackMessage}
			<div class="alert alert-success">{feedbackMessage}</div>
		{/if}
		{#if errorMessage}
			<div class="alert alert-danger">{errorMessage}</div>
		{/if}

		<div class="workspace" class:has-drawer={drawerOpen}>
			<main class="main-panel">
				{#if loadingData && bookings.length === 0}
					<div class="card empty-state">Loading bookings…</div>
				{:else if viewMode === 'month'}
					<div class="card calendar-card">
						<div class="weekday-row">
							{#each WEEKDAYS as day}
								<div class="weekday">{day}</div>
							{/each}
						</div>

						<div class="calendar-grid">
							{#each calendarDays as cell (cell.dateKey)}
								<div
									class="day-cell"
									class:other-month={!cell.isCurrentMonth}
									class:today={cell.isToday}
									class:selected-day={selectedDayKey === cell.dateKey && !selectedBookingId}
								>
									<button
										type="button"
										class="day-header"
										onclick={() => openDayPanel(cell.dateKey)}
										aria-label={`View bookings for ${formatShortDate(cell.dateKey)}`}
									>
										<span class="day-number">{cell.dayNumber}</span>
										{#if cell.pills.length > 0}
											<span class="day-count">{cell.pills.length}</span>
										{/if}
									</button>

									<div class="day-events">
										{#each cell.visiblePills as pill (`${cell.dateKey}-${pill.booking.id}`)}
											<button
												type="button"
												class="event-pill status-{pill.booking.status}"
												class:span-start={pill.isStart && !pill.isSingleDay}
												class:span-middle={!pill.isStart && !pill.isEnd}
												class:span-end={pill.isEnd && !pill.isSingleDay}
												class:is-selected={selectedBookingId === pill.booking.id}
												onclick={() => openBookingDetail(pill.booking.id)}
												title={`${pill.customerLabel} (${pill.booking.status}) · ${formatCompactDateRange(pill.booking.start_at, pill.booking.end_at)}`}
											>
												<span class="event-text">
													{#if pill.isStart || pill.isSingleDay}
														{pill.customerLabel}
													{:else}
														↳ {pill.customerLabel}
													{/if}
												</span>
											</button>
										{/each}

										{#if cell.overflowCount > 0}
											<button
												type="button"
												class="more-btn"
												onclick={() => openDayPanel(cell.dateKey)}
											>
												+{cell.overflowCount} more
											</button>
										{/if}
									</div>
								</div>
							{/each}
						</div>
					</div>
				{:else}
					<div class="card list-card">
						<div class="list-header">
							<h3>Bookings in {monthHeading}</h3>
							<span class="muted small">{monthListBookings.length} matching</span>
						</div>

						{#if monthListBookings.length === 0}
							<div class="empty-state">No bookings match this month and filter.</div>
						{:else}
							<ul class="agenda-list">
								{#each monthListBookings as booking (booking.id)}
									<li>
										<button
											type="button"
											class="agenda-row"
											class:is-selected={selectedBookingId === booking.id}
											onclick={() => openBookingDetail(booking.id)}
										>
											<div class="agenda-date">
												<strong>{formatCompactDateRange(booking.start_at, booking.end_at)}</strong>
												<span class="muted small mono">#{booking.id.slice(0, 8)}</span>
											</div>
											<div class="agenda-main">
												<div class="agenda-title-row">
													<strong>{getCustomerDisplay(booking.user_id)}</strong>
													<span class="status-badge status-{booking.status}">{booking.status}</span>
												</div>
												<div class="muted small">{getCustomerEmail(booking.user_id)}</div>
												<div class="agenda-items">{getBookingItemsSummary(booking)}</div>
											</div>
											<div class="agenda-total">
												<strong>{formatCurrency(booking.total_price)}</strong>
												<span class="muted small">{booking.pricing_tier_snapshot}</span>
											</div>
										</button>
									</li>
								{/each}
							</ul>
						{/if}
					</div>
				{/if}
			</main>

			{#if drawerOpen}
				<aside class="card drawer" aria-label="Booking details panel">
					<div class="drawer-header">
						{#if selectedBooking}
							<div>
								<p class="drawer-eyebrow">Booking #{selectedBooking.id.slice(0, 8)}</p>
								<h2>{getCustomerDisplay(selectedBooking.user_id)}</h2>
							</div>
						{:else if selectedDayKey}
							<div>
								<p class="drawer-eyebrow">Day Schedule</p>
								<h2>{formatShortDate(selectedDayKey)}</h2>
							</div>
						{/if}
						<button type="button" class="close-btn" onclick={closeDrawer} aria-label="Close panel">
							×
						</button>
					</div>

					{#if selectedBooking}
						<div class="drawer-section">
							<div class="status-row">
								<span class="status-badge status-{selectedBooking.status}">
									{selectedBooking.status}
								</span>
								<strong class="total-amount">{formatCurrency(selectedBooking.total_price)}</strong>
							</div>
						</div>

						<div class="drawer-section">
							<h3>Quick Status Update</h3>
							{#if selectedBooking.status === 'pending'}
								<button
									type="button"
									class="btn btn-primary btn-sm"
									style="width: 100%; margin-bottom: 0.55rem;"
									disabled={busy}
									onclick={() => updateBookingStatus(selectedBooking.id, 'confirmed')}
								>
									Confirm Booking
								</button>
							{/if}
							<div class="status-btn-grid">
								{#each BOOKING_STATUSES as status}
									<button
										type="button"
										class="btn btn-sm status-action status-{status}"
										class:active={selectedBooking.status === status}
										disabled={busy || selectedBooking.status === status}
										onclick={() => updateBookingStatus(selectedBooking.id, status)}
									>
										{status}
									</button>
								{/each}
							</div>
						</div>

						<div class="drawer-section">
							<h3>Customer</h3>
							<p class="detail-line">
								<strong>{selectedBookingProfile?.full_name ?? '—'}</strong>
							</p>
							<p class="detail-line muted small">{selectedBookingProfile?.email ?? '—'}</p>
							<p class="detail-line muted small">
								Tier: {selectedBooking.pricing_tier_snapshot}
								{#if selectedBooking.discount_pct_snapshot > 0}
									({selectedBooking.discount_pct_snapshot}% off)
								{/if}
							</p>
						</div>

						<div class="drawer-section">
							<h3>Reservation Window</h3>
							<p class="detail-line small">
								{formatDateTimeRange(selectedBooking.start_at, selectedBooking.end_at)}
							</p>
						</div>

						<div class="drawer-section">
							<h3>Line Items ({selectedBooking.booking_items?.length ?? 0})</h3>
							{#if (selectedBooking.booking_items?.length ?? 0) === 0}
								<p class="muted small">No line items recorded.</p>
							{:else}
								<ul class="line-items">
									{#each selectedBooking.booking_items ?? [] as item (item.id)}
										<li>
											<div>
												<span class="kind-pill">{getLineItemKind(item)}</span>
												<span class="item-name">{item.qty}× {getLineItemLabel(item)}</span>
												<span class="cell-sub">
													{formatCurrency(item.unit_price_snapshot)} each
												</span>
											</div>
											<strong>{formatCurrency(item.line_total)}</strong>
										</li>
									{/each}
								</ul>
							{/if}

							<div class="totals-box">
								<div>
									<span>Subtotal</span>
									<span>{formatCurrency(selectedBooking.subtotal)}</span>
								</div>
								{#if Number(selectedBooking.discount_amount) > 0}
									<div>
										<span>Discount</span>
										<span>−{formatCurrency(selectedBooking.discount_amount)}</span>
									</div>
								{/if}
								<div class="grand-total">
									<span>Total</span>
									<span>{formatCurrency(selectedBooking.total_price)}</span>
								</div>
							</div>
						</div>

						{#if selectedBooking.notes}
							<div class="drawer-section">
								<h3>Notes</h3>
								<p class="notes-box">{selectedBooking.notes}</p>
							</div>
						{/if}

						{#if selectedDayKey}
							<div class="drawer-section">
								<button
									type="button"
									class="btn btn-secondary btn-sm"
									onclick={() => (selectedBookingId = null)}
								>
									← Back to {formatShortDate(selectedDayKey)}
								</button>
							</div>
						{/if}
					{:else if selectedDayKey}
						<div class="drawer-section">
							{#if selectedDayBookings.length === 0}
								<p class="muted">No bookings on this day for the current filter.</p>
							{:else}
								<ul class="day-list">
									{#each selectedDayBookings as booking (booking.id)}
										<li>
											<button
												type="button"
												class="day-list-item"
												onclick={() => openBookingDetail(booking.id)}
											>
												<div class="day-list-top">
													<strong>{getCustomerDisplay(booking.user_id)}</strong>
													<span class="status-badge status-{booking.status}">{booking.status}</span>
												</div>
												<div class="muted small">
													{formatCompactDateRange(booking.start_at, booking.end_at)} ·
													{formatCurrency(booking.total_price)}
												</div>
												<div class="muted small truncate">{getBookingItemsSummary(booking)}</div>
											</button>
										</li>
									{/each}
								</ul>
							{/if}
						</div>
					{/if}
				</aside>
			{/if}
		</div>
	{/if}
</div>

<style>
	.page {
		max-width: 1360px;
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
		gap: 0.6rem;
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
	}

	.auth-card {
		max-width: 440px;
		margin: 3rem auto;
		padding: 1.35rem;
	}

	.auth-card h2 {
		margin: 0 0 0.4rem;
		font-size: 1.15rem;
	}

	.toolbar {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		justify-content: space-between;
		gap: 0.75rem;
		padding: 0.85rem 1rem;
		margin-bottom: 0.75rem;
	}

	.nav-group {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 0.45rem;
	}

	.month-title {
		margin: 0 0 0 0.45rem;
		font-size: 1.1rem;
		font-weight: 700;
	}

	.toolbar-right {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 0.5rem;
	}

	.view-toggle {
		display: inline-flex;
		border: 1px solid var(--border);
		border-radius: 8px;
		overflow: hidden;
		background: var(--surface);
	}

	.toggle-btn {
		border: 0;
		background: transparent;
		color: var(--text-muted);
		padding: 0.38rem 0.75rem;
		font-size: 0.82rem;
		font-weight: 600;
		cursor: pointer;
	}

	.toggle-btn.active {
		background: var(--primary);
		color: #fff;
	}

	.filter-bar {
		display: flex;
		flex-wrap: wrap;
		gap: 0.45rem;
		margin-bottom: 0.9rem;
	}

	.filter-pill {
		display: inline-flex;
		align-items: center;
		gap: 0.4rem;
		border: 1px solid var(--border);
		background: var(--surface);
		color: var(--text);
		border-radius: 999px;
		padding: 0.32rem 0.75rem;
		font-size: 0.8rem;
		font-weight: 600;
		cursor: pointer;
		text-transform: capitalize;
	}

	.filter-pill.active {
		border-color: var(--primary);
		background: var(--primary-soft);
		color: var(--primary);
	}

	.filter-count {
		font-size: 0.74rem;
		opacity: 0.75;
	}

	.dot {
		width: 8px;
		height: 8px;
		border-radius: 999px;
		background: var(--text-muted);
	}

	.dot-all {
		background: var(--primary);
	}

	.dot-pending {
		background: var(--warning);
	}

	.dot-confirmed {
		background: var(--success);
	}

	.dot-completed {
		background: #4338ca;
	}

	.dot-cancelled {
		background: var(--danger);
	}

	.workspace {
		display: grid;
		grid-template-columns: minmax(0, 1fr);
		gap: 1rem;
		align-items: start;
	}

	.workspace.has-drawer {
		grid-template-columns: minmax(0, 1fr) 360px;
	}

	@media (max-width: 1024px) {
		.workspace.has-drawer {
			grid-template-columns: 1fr;
		}
	}

	.calendar-card {
		overflow: hidden;
	}

	.weekday-row {
		display: grid;
		grid-template-columns: repeat(7, minmax(0, 1fr));
		background: var(--surface-muted);
		border-bottom: 1px solid var(--border);
	}

	.weekday {
		padding: 0.5rem 0.6rem;
		font-size: 0.75rem;
		font-weight: 700;
		text-transform: uppercase;
		letter-spacing: 0.04em;
		color: var(--text-muted);
		text-align: center;
	}

	.calendar-grid {
		display: grid;
		grid-template-columns: repeat(7, minmax(0, 1fr));
	}

	.day-cell {
		min-height: 112px;
		border-right: 1px solid var(--surface-muted);
		border-bottom: 1px solid var(--surface-muted);
		padding: 0.3rem 0.25rem 0.35rem;
		display: flex;
		flex-direction: column;
		gap: 0.2rem;
		background: var(--surface);
		min-width: 0;
	}

	.day-cell:nth-child(7n) {
		border-right: 0;
	}

	.day-cell.other-month {
		background: #fafbfc;
		color: var(--text-muted);
	}

	.day-cell.today {
		background: #f3f7ff;
	}

	.day-cell.selected-day {
		box-shadow: inset 0 0 0 2px var(--primary);
	}

	.day-header {
		border: 0;
		background: transparent;
		display: flex;
		align-items: center;
		justify-content: space-between;
		padding: 0.1rem 0.25rem;
		cursor: pointer;
		border-radius: 6px;
		font-size: 0.78rem;
		font-weight: 700;
	}

	.day-header:hover {
		background: var(--surface-muted);
	}

	.day-cell.today .day-number {
		background: var(--primary);
		color: #fff;
		border-radius: 999px;
		width: 22px;
		height: 22px;
		display: inline-grid;
		place-items: center;
	}

	.day-count {
		font-size: 0.68rem;
		font-weight: 700;
		color: var(--text-muted);
	}

	.day-events {
		display: flex;
		flex-direction: column;
		gap: 0.2rem;
		min-width: 0;
	}

	.event-pill {
		width: 100%;
		border: 1px solid transparent;
		border-radius: 6px;
		padding: 0.18rem 0.38rem;
		font-size: 0.72rem;
		font-weight: 600;
		text-align: left;
		cursor: pointer;
		display: flex;
		align-items: center;
		min-width: 0;
		transition: filter 0.12s ease;
	}

	.event-pill:hover {
		filter: brightness(0.95);
	}

	.event-pill.is-selected {
		outline: 2px solid var(--primary);
		outline-offset: -1px;
	}

	.event-pill.span-start {
		border-top-right-radius: 2px;
		border-bottom-right-radius: 2px;
		margin-right: -0.25rem;
		width: calc(100% + 0.25rem);
	}

	.event-pill.span-middle {
		border-radius: 2px;
		margin-left: -0.25rem;
		margin-right: -0.25rem;
		width: calc(100% + 0.5rem);
		opacity: 0.9;
	}

	.event-pill.span-end {
		border-top-left-radius: 2px;
		border-bottom-left-radius: 2px;
		margin-left: -0.25rem;
		width: calc(100% + 0.25rem);
	}

	.event-text {
		white-space: nowrap;
		overflow: hidden;
		text-overflow: ellipsis;
	}

	.event-pill.status-pending,
	.status-badge.status-pending,
	.status-action.status-pending.active {
		background: var(--warning-soft);
		color: var(--warning);
		border-color: #fde68a;
	}

	.event-pill.status-confirmed,
	.status-badge.status-confirmed,
	.status-action.status-confirmed.active {
		background: var(--success-soft);
		color: var(--success);
		border-color: #86efac;
	}

	.event-pill.status-completed,
	.status-badge.status-completed,
	.status-action.status-completed.active {
		background: #e0e7ff;
		color: #3730a3;
		border-color: #c7d2fe;
	}

	.event-pill.status-cancelled,
	.status-badge.status-cancelled,
	.status-action.status-cancelled.active {
		background: var(--danger-soft);
		color: var(--danger);
		border-color: #fecaca;
	}

	.event-pill.status-cancelled .event-text {
		text-decoration: line-through;
	}

	.more-btn {
		border: 0;
		background: transparent;
		color: var(--primary);
		font-size: 0.7rem;
		font-weight: 700;
		padding: 0.08rem 0.25rem;
		text-align: left;
		cursor: pointer;
	}

	.list-card {
		padding: 1rem;
	}

	.list-header {
		display: flex;
		align-items: baseline;
		justify-content: space-between;
		margin-bottom: 0.75rem;
	}

	.list-header h3 {
		margin: 0;
		font-size: 1rem;
	}

	.agenda-list {
		list-style: none;
		margin: 0;
		padding: 0;
		display: flex;
		flex-direction: column;
		gap: 0.5rem;
	}

	.agenda-row {
		width: 100%;
		border: 1px solid var(--border);
		border-radius: 10px;
		background: var(--surface);
		padding: 0.75rem 0.85rem;
		display: grid;
		grid-template-columns: 140px minmax(0, 1fr) 110px;
		gap: 0.75rem;
		align-items: start;
		text-align: left;
		cursor: pointer;
	}

	.agenda-row:hover {
		background: var(--bg);
	}

	.agenda-row.is-selected {
		border-color: var(--primary);
		background: #f3f7ff;
	}

	.agenda-date {
		display: flex;
		flex-direction: column;
		gap: 0.15rem;
		font-size: 0.84rem;
	}

	.agenda-main {
		min-width: 0;
	}

	.agenda-title-row {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 0.45rem;
	}

	.agenda-items {
		font-size: 0.8rem;
		color: var(--text);
		margin-top: 0.25rem;
	}

	.agenda-total {
		display: flex;
		flex-direction: column;
		align-items: flex-end;
		gap: 0.15rem;
		font-size: 0.88rem;
		white-space: nowrap;
	}

	@media (max-width: 680px) {
		.day-cell {
			min-height: 76px;
		}
		.agenda-row {
			grid-template-columns: 1fr;
			gap: 0.35rem;
		}
		.agenda-total {
			align-items: flex-start;
		}
	}

	.drawer {
		padding: 1rem 1.1rem;
		position: sticky;
		top: 1rem;
	}

	.drawer-header {
		display: flex;
		align-items: flex-start;
		justify-content: space-between;
		gap: 0.5rem;
		padding-bottom: 0.75rem;
		border-bottom: 1px solid var(--surface-muted);
	}

	.drawer-header h2 {
		margin: 0.1rem 0 0;
		font-size: 1.05rem;
		word-break: break-word;
	}

	.drawer-eyebrow {
		margin: 0;
		font-size: 0.72rem;
		font-weight: 700;
		text-transform: uppercase;
		letter-spacing: 0.04em;
		color: var(--text-muted);
	}

	.close-btn {
		border: 0;
		background: var(--surface-muted);
		color: var(--text);
		width: 28px;
		height: 28px;
		border-radius: 999px;
		font-size: 1.15rem;
		line-height: 1;
		cursor: pointer;
		flex-shrink: 0;
	}

	.drawer-section {
		padding: 0.8rem 0;
		border-bottom: 1px solid var(--surface-muted);
	}

	.drawer-section:last-child {
		border-bottom: 0;
		padding-bottom: 0.2rem;
	}

	.drawer-section h3 {
		margin: 0 0 0.45rem;
		font-size: 0.78rem;
		text-transform: uppercase;
		letter-spacing: 0.04em;
		color: var(--text-muted);
	}

	.status-row {
		display: flex;
		align-items: center;
		justify-content: space-between;
	}

	.total-amount {
		font-size: 1.15rem;
	}

	.status-badge {
		display: inline-block;
		font-size: 0.72rem;
		font-weight: 700;
		text-transform: capitalize;
		padding: 0.2rem 0.55rem;
		border-radius: 999px;
		border: 1px solid transparent;
	}

	.status-btn-grid {
		display: grid;
		grid-template-columns: repeat(2, minmax(0, 1fr));
		gap: 0.4rem;
	}

	.status-action {
		text-transform: capitalize;
		background: var(--surface);
		border: 1px solid var(--border);
		color: var(--text);
	}

	.status-action:hover:not(:disabled) {
		background: var(--surface-muted);
	}

	.detail-line {
		margin: 0 0 0.2rem;
	}

	.line-items {
		list-style: none;
		margin: 0 0 0.65rem;
		padding: 0;
		display: flex;
		flex-direction: column;
		gap: 0.5rem;
	}

	.line-items li {
		display: flex;
		align-items: flex-start;
		justify-content: space-between;
		gap: 0.5rem;
		font-size: 0.84rem;
	}

	.kind-pill {
		display: inline-block;
		font-size: 0.66rem;
		font-weight: 700;
		text-transform: uppercase;
		background: var(--surface-muted);
		color: var(--text-muted);
		padding: 0.08rem 0.35rem;
		border-radius: 4px;
		margin-right: 0.3rem;
	}

	.item-name {
		font-weight: 600;
	}

	.cell-sub {
		display: block;
		font-size: 0.74rem;
		color: var(--text-muted);
	}

	.totals-box {
		background: var(--bg);
		border: 1px solid var(--border);
		border-radius: 8px;
		padding: 0.6rem 0.75rem;
		display: flex;
		flex-direction: column;
		gap: 0.25rem;
		font-size: 0.84rem;
	}

	.totals-box > div {
		display: flex;
		justify-content: space-between;
	}

	.grand-total {
		border-top: 1px solid var(--border);
		padding-top: 0.3rem;
		margin-top: 0.1rem;
		font-weight: 700;
	}

	.notes-box {
		margin: 0;
		background: var(--bg);
		border: 1px solid var(--border);
		border-radius: 8px;
		padding: 0.6rem 0.75rem;
		font-size: 0.84rem;
		white-space: pre-wrap;
	}

	.day-list {
		list-style: none;
		margin: 0;
		padding: 0;
		display: flex;
		flex-direction: column;
		gap: 0.45rem;
	}

	.day-list-item {
		width: 100%;
		border: 1px solid var(--border);
		border-radius: 8px;
		background: var(--surface);
		padding: 0.6rem 0.7rem;
		text-align: left;
		cursor: pointer;
	}

	.day-list-item:hover {
		background: var(--bg);
	}

	.day-list-top {
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 0.5rem;
		margin-bottom: 0.15rem;
	}

	.truncate {
		white-space: nowrap;
		overflow: hidden;
		text-overflow: ellipsis;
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
		padding: 0.5rem 0.65rem;
		background: var(--surface);
		font-size: 0.88rem;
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

	.row-gap {
		display: flex;
		flex-wrap: wrap;
		gap: 0.5rem;
	}

	.alert {
		border-radius: 8px;
		padding: 0.65rem 0.85rem;
		font-size: 0.86rem;
		margin-bottom: 0.9rem;
	}

	.alert-success {
		background: var(--success-soft);
		color: var(--success);
	}

	.alert-danger {
		background: var(--danger-soft);
		color: var(--danger);
	}

	.mono {
		font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
		font-size: 0.76rem;
	}

	.muted {
		color: var(--text-muted);
		font-size: 0.88rem;
		margin: 0 0 0.7rem;
	}

	.small {
		font-size: 0.78rem;
	}

	.empty-state {
		text-align: center;
		color: var(--text-muted);
		padding: 2rem;
	}
</style>
