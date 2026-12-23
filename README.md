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
