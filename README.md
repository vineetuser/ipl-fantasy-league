# IPL Fantasy League

A browser-based IPL fantasy auction league for private groups.

## Features
- Multiple independent tournaments with configurable entry fees and team purses.
- No fixed 10-team cap; multiple friends groups can participate in each tournament.
- 45-second player auction lots with IPL-style bid increments.
- Player sets for capped and uncapped batters, wicketkeepers, spin bowlers, fast bowlers and all-rounders.
- Squad checks: 18-player minimum, 25-player maximum, at least one wicketkeeper, five bowling options and maximum eight overseas players.
- Player strategy board with base-price source labels.
- Career-stat CSV import, match-scorecard CSV import and Dream11-style T20 fantasy scoring.
- Supabase/Postgres schema and auction RPC starter for a future multi-user deployment.

## Run the demo
The browser demo is a standalone HTML application. Add the supplied `Dugout27_Auction_Demo.html` to this repository as `index.html`, then enable GitHub Pages from **Settings → Pages**, selecting **Deploy from a branch**, branch **main**, folder **/(root)**.

After GitHub Pages finishes deploying, the app will be available at:
`https://vineetuser.github.io/ipl-fantasy-league/`

## Important limitations
- The current browser demo stores data in that browser's localStorage. It is not shared live multiplayer across different devices.
- The included Supabase schema is a backend foundation; the front end still needs Supabase Auth, database/RPC and Realtime integration before friends on separate devices can share bids.
- Match scoring is CSV-import based. No Cricbuzz scraper or unauthorised live feed is included.
- Payment collection is not connected; entry fee status is managed manually in the demo.
- Player career stats need to be imported from a reliable source; blank stats are not invented.

## Source files
The standalone demo is `index.html`. The expanded source project may additionally include CSS/JS, roster data, SQL schema, seed SQL and CSV templates.


## Supabase integration (first step)

The Supabase project client and email sign-in layer are configured in `supabase-client.js`. Follow [the setup instructions](supabase/README.md): configure the GitHub Pages redirect URL, then run `supabase/schema.sql` and `supabase/seed_players.sql` in the Supabase SQL Editor.

**Current status:** Supabase email authentication is connected, and the database schema/RPC foundation is prepared. The existing auction screen still stores its working state in browser localStorage. Cross-device tournaments and live bidding become active only after the next frontend migration connects those screens to the database RPCs and Realtime subscriptions.


## Clerk authentication is wired into the browser app

The static GitHub Pages frontend now loads ClerkJS v6 and its UI bundle from the Clerk frontend API, mounts Clerk's combined sign-in/sign-up component, and passes the active Clerk session JWT to Supabase with the Supabase JS `accessToken` callback.

The app uses hash routing for the Clerk sign-in component because this is a static GitHub Pages site. The Clerk user button appears after sign-in. The header status deliberately says `DATA LOCAL`: tournament/auction screens still use browser localStorage until the separate data-sync migration is implemented.

Before expecting Supabase RPC/database requests to succeed:
- Activate Clerk's native Supabase integration in Clerk Dashboard.
- Add `willing-llama-9784.clerk.accounts.dev` under Supabase Authentication → Third-party Auth → Clerk.
- Run `supabase/migrate_to_clerk.sql` in Supabase SQL Editor.
