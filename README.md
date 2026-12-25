# Company A, LLC — Booking & Inventory Starter

Starter web application for **Company A, LLC** (`companya.net`) built with **SvelteKit (Svelte 5, TypeScript)**, `@sveltejs/adapter-node`, and **Supabase** (Auth + PostgreSQL + RLS + atomic booking RPCs).

## 1. Local Setup

```bash
npm install
cp .env.example .env
# Fill in PUBLIC_SUPABASE_URL and PUBLIC_SUPABASE_ANON_KEY in .env
npm run dev
```

Verify types and build:

```bash
npm run check
npm run build
```

## 2. Supabase Setup

1. Create a new project in [Supabase](https://supabase.com/dashboard).
2. Apply the baseline migration and seed data using the **Supabase CLI** (recommended):
   ```bash
   supabase db reset --remote
   ```
   Or manually in the Supabase **SQL Editor**, run:
   - `supabase/migrations/20261225000000_init_schema.sql`
   - `supabase/seed.sql` (populates sample pricing tiers, inventory items, packages, and serialized `inventory_units` rows)
4. In **Authentication → URL Configuration**, set your Site URL to `https://companya.net` (and add `http://localhost:5173` for local development).
5. Copy **Project URL** and **anon public key** from **Project Settings → API** into `.env` (and Render env vars).
   - Optional: add `SUPABASE_SERVICE_ROLE_KEY` only as a server-side secret on Render if you plan to add admin server scripts later. Never expose it to the client.
6. Signing up with `gary@companya.net` automatically assigns `role = 'admin'` and the `Enterprise` pricing tier (falling back to `Standard` if missing). To promote any other account to `admin` or assign a pricing tier, run in SQL Editor after signing up:
   ```sql
   update public.profiles
   set role = 'admin',
       pricing_tier_id = (select id from public.pricing_tiers where name = 'Enterprise')
   where email = 'you@example.com';
   ```

## 3. Push to GitHub (`gjenkins19/companya`)

```bash
git init
git branch -M main
git add .
git commit -m "Initial SvelteKit + Supabase starter for Company A, LLC"
git remote add origin https://github.com/gjenkins19/companya.git
git push -u origin main
```

*(Ensure `.env` is never committed — it is already listed in `.gitignore`.)*

## 4. Deploy to Render (Free Tier)

1. Push the code to `https://github.com/gjenkins19/companya`.
2. In [Render](https://dashboard.render.com), click **New → Blueprint** and connect the `gjenkins19/companya` repository (Render reads `render.yaml` automatically).
3. Enter the required environment variables when prompted:
   - `PUBLIC_SUPABASE_URL`
   - `PUBLIC_SUPABASE_ANON_KEY`
   - `ORIGIN` (`https://companya.net`)
   - `SUPABASE_SERVICE_ROLE_KEY` (optional, server-only)
4. Deploy. The app runs with `node build` (`@sveltejs/adapter-node`). Note that Render Free web services spin down after inactivity and wake on the next request.

## 5. Point `companya.net` DNS from AWS (Route 53)

1. In Render, open your service → **Settings → Custom Domains** and add:
   - `companya.net`
   - `www.companya.net`
2. Render displays the exact DNS target values to use (typically an IPv4 `A` record for the apex domain `companya.net` and a `CNAME` record pointing `www` to `<your-service>.onrender.com`).
3. In **AWS Route 53 → Hosted zones → `companya.net`**:
   - Create or update the apex **`A`** record (`companya.net`) with the IP shown by Render.
   - Create or update the **`CNAME`** record (`www.companya.net`) pointing to your Render hostname.
4. Wait for DNS propagation and verify Render issues the TLS/SSL certificate automatically.
