# Supabase setup for IPL Fantasy League

This folder contains the first shared-backend foundation for the GitHub Pages app.

## 1. Configure Auth redirect URLs

In Supabase, open **Authentication → URL Configuration**.

Set the Site URL to:

`https://vineetuser.github.io/ipl-fantasy-league/`

Add the same URL under Redirect URLs. Email authentication must be enabled under **Authentication → Sign In / Providers → Email**.

## 2. Create the database

Open **SQL Editor → New query** and run:

1. `supabase/schema.sql`
2. `supabase/seed_players.sql`

The schema creates profiles, tournaments, memberships, fantasy teams, player pool, auction lots, bid history, squads and match-performance tables. It also creates secure RPC functions for creating/joining tournaments and running the auction. Row Level Security is enabled; clients cannot directly insert bids or alter purse / sale results.

## 3. Test login

Open the GitHub Pages site and click **Supabase sign in**. Enter your email and open the sign-in link on the same device.

The header deliberately continues to say **LOCAL DATA**: authentication is connected, but the existing UI still uses browser localStorage. The next frontend migration must replace its local tournament/team/auction writes with the RPCs and subscribe to the Realtime tables. Do not run a real auction until that migration is complete.

## Security notes

- The project URL and `sb_publishable_...` key are public browser configuration. This file is intentionally client-side.
- Never add a Supabase secret key, legacy `service_role` key, database password or access token to GitHub.
- The SQL grants authenticated users read access only to tournaments they belong to. Bid placement, lot nomination, closing and purchase accounting are server-side RPC transactions.


## No-domain development login

If you do not own a sending domain, test with email + password instead of sending a magic link:

1. In Supabase, open **Authentication → Sign In / Providers → Email**.
2. Temporarily turn **Confirm email** OFF for a private development test.
3. Invite only trusted testers and share invite codes privately.
4. On the phone/browser that already has the magic-link session, open the app, choose **Account**, enter a password of at least 8 characters and select **Set / update password on this device**.
5. On desktop, enter the same email/password and choose **Sign in with password**.

Important: turning Confirm email off means Supabase does not prove that new users control the email address they enter. Use this only for a private test. Turn Confirm email back ON before a public rollout, and set up custom SMTP / a verified sender domain before inviting wider groups. The magic-link button remains available but is subject to Supabase's built-in 2 emails-per-hour limit.


## Google sign-in (required one-time dashboard setup)

The website now uses Supabase OAuth with Google as the primary sign-in option. A first-time Google user is registered automatically; returning users are signed in.

1. In Supabase, open **Authentication → Sign In / Providers → Google** and enable Google. Copy the callback URL shown by Supabase.
2. In Google Cloud Console, create/select a project. Configure the OAuth consent screen (External audience; add the organiser's Google account as a test user while the app is in Testing).
3. Create an OAuth Client ID with application type **Web application**.
4. Add this **Authorized JavaScript origin**: `https://vineetuser.github.io`
5. Add the exact callback URI copied from the Supabase Google provider page under **Authorized redirect URIs** (normally `https://mjorqmxmdhhjjgqpthiq.supabase.co/auth/v1/callback`).
6. Copy the Google Client ID and Client Secret into the Supabase Google provider settings and save.
7. In Supabase **Authentication → URL Configuration**, set Site URL and add Redirect URL: `https://vineetuser.github.io/ipl-fantasy-league/`

The Close button is a normal button that directly closes the dialog. It no longer submits a form or triggers required-field validation. The dialog also closes when clicking its backdrop and supports Escape.

Google credentials are configured in Supabase; do not commit the Google Client Secret to GitHub. The browser app only calls `supabase.auth.signInWithOAuth({ provider: 'google' })`.


## Switch authentication to Clerk (native Supabase third-party auth)

Clerk user IDs are text strings, not Supabase Auth UUIDs. Do not use the old Clerk JWT template.

1. In Clerk Dashboard, open **Integrations → Supabase** (or search "Supabase" in Integrations), choose the Dugout IPL Fantasy League development instance, and select **Activate Supabase integration**. Copy the Clerk domain shown.
2. In Supabase Dashboard, open **Authentication → Sign In / Providers → Third-party Auth**, choose **Clerk**, and paste that exact Clerk domain.
3. Run `supabase/migrate_to_clerk.sql` in the Supabase SQL Editor. This is an additive migration: existing Supabase Auth columns and records are retained, while Clerk string IDs are stored in dedicated columns/tables.
4. Provide the Clerk **Publishable Key** (starts with `pk_test_`) so it can be added to the public frontend config. Never share the Clerk Secret Key.

The website code is not switched to Clerk yet. The remaining frontend change will load ClerkJS, render its prebuilt sign-in/sign-up component, and pass the current Clerk session token to Supabase using the `accessToken` option. Google sign-up/sign-in is automatic for first-time and returning users when Google is enabled in Clerk.

References:
- Supabase: https://supabase.com/docs/guides/auth/third-party/clerk
- Clerk: https://clerk.com/docs/guides/development/integrations/databases/supabase


## Current Clerk app configuration
- Clerk frontend API domain: `willing-llama-9784.clerk.accounts.dev`.
- The frontend loads ClerkJS 6 and Clerk UI 1 dynamically from this domain.
- Supabase JS uses the current Clerk session's `getToken()` as its `accessToken` callback.
- For Clerk-authenticated tournament functions, run `migrate_to_clerk.sql` if it has not already been run.
- The tournament UI remains localStorage-backed until the data migration is completed; authentication does not automatically synchronize the auction yet.
