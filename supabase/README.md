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
