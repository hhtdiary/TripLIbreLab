# Notebook prototype (blueprint)

The clickable prototype the app is built from, saved on 2026-12-25. `screens/` holds a picture of each screen;
the `.dc.html` files are the source of the design canvas (they run in that editor, not as plain web pages).

| Screen | Source | Picture |
| --- | --- | --- |
| Day and diary | `Main.dc.html`, `PadDay.dc.html` | `screens/iphone.png`, `screens/ipad-day.png` |
| What if? (optional page) | `Revisit.dc.html` | `screens/iphone.png`, `screens/ipad-what-if.png` |
| Same trip, many times | `SameTrip.dc.html`, `PadSameTrip.dc.html` | `screens/iphone.png`, `screens/ipad-same-trip.png` |
| Seasons | `Seasons.dc.html`, `PadSeasons.dc.html` | `screens/iphone.png`, `screens/ipad-seasons.png` |

Everything shown is synthetic: the day comes from `fixtures/travel-sample.sqlite`, and the repeated trips, the
season and the diary text are made up. What the app does with this design is in `../app-blueprint.md`.
