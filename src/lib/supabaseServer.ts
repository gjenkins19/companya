import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { env as publicEnv } from '$env/dynamic/public';
import { env as privateEnv } from '$env/dynamic/private';

function getPublicCredentials(): { url: string; anonKey: string } {
	const url = publicEnv.PUBLIC_SUPABASE_URL;
	const anonKey = publicEnv.PUBLIC_SUPABASE_ANON_KEY;

	if (!url || !anonKey) {
		throw new Error('Missing PUBLIC_SUPABASE_URL or PUBLIC_SUPABASE_ANON_KEY environment variables.');
	}

	return { url, anonKey };
}

/**
 * Creates a server-side Supabase client scoped to an optional user access token.
 * RLS policies apply automatically using the caller's JWT.
 */
export function createSupabaseServerClient(accessToken?: string | null): SupabaseClient {
	const { url, anonKey } = getPublicCredentials();

	const headers: Record<string, string> = {};
	if (accessToken) {
		headers.Authorization = `Bearer ${accessToken}`;
	}

	return createClient(url, anonKey, {
		global: { headers },
		auth: {
			persistSession: false,
			autoRefreshToken: false
		}
	});
}

/**
 * Optional admin client using SUPABASE_SERVICE_ROLE_KEY (server-only).
 * Returns null if the service role key is not configured.
 */
export function createSupabaseAdminClient(): SupabaseClient | null {
	const serviceRoleKey = privateEnv.SUPABASE_SERVICE_ROLE_KEY;
	if (!serviceRoleKey) return null;

	const { url } = getPublicCredentials();

	return createClient(url, serviceRoleKey, {
		auth: {
			persistSession: false,
			autoRefreshToken: false
		}
	});
}

export function extractBearerToken(request: Request): string | null {
	const header = request.headers.get('authorization');
	if (!header) return null;
	const [scheme, token] = header.split(' ');
	if (scheme?.toLowerCase() !== 'bearer' || !token) return null;
	return token.trim();
}
