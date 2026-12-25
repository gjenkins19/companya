/**
 * Returns a trimmed http:// or https:// URL string if valid, otherwise null.
 * Prevents javascript:, data:, or malformed URLs from being rendered in href/src attributes.
 */
export function sanitizeHttpUrl(raw: string | null | undefined): string | null {
	if (!raw) return null;
	const trimmed = raw.trim();
	if (!trimmed) return null;
	try {
		const parsed = new URL(trimmed);
		if (parsed.protocol === 'http:' || parsed.protocol === 'https:') {
			return parsed.href;
		}
		return null;
	} catch {
		return null;
	}
}
