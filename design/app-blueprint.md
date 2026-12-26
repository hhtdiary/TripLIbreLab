# App blueprint: a travel diary in a notebook

**Status:** being built. **Picture of the target:** `prototype/`. **Ideas behind it:** issues #5 and #6.

TripLibreLab opens a TripLibre export and gives it back as a notebook: what was recorded on one side, what you
want to remember on the other. This document records the decisions the app is built on. It extends
`first-step.md` (replay) with the diary and with iPad; sharing a day as a picture is still planned there.

## Decisions

| Topic | Decision |
| --- | --- |
| Devices | One app for iPhone and iPad. iPad in landscape shows an open spread; everything narrower shows one page. |
| Back end | None. No account, no server, and Lab sends no diary data. Showing a map asks Apple for the area on screen, and opening a photo may let iOS fetch it from your own iCloud Photos. |
| Travel data | The chosen `travel.sqlite` is copied into the app and opened read-only. Lab never writes to it. |
| Diary text | Stored on the device in Lab's own SQLite database, `diary.sqlite`. |
| Photos | Linked, not copied. Lab asks for photo access, then finds the photos taken that day by itself. |
| Map | Recorded routes in ink on a muted Apple map (MapKit). Without a connection the map is blank and the ink remains. |
| What if? | Optional. A hypothetical answer in hindsight, always marked as such, never a prediction. |

## The day page

- **Left page (record):** route, replay, and the day's trips. Recorded GPS, recorded shape, schematic lines and
  recording gaps are told apart exactly as `docs/sqlite-data-contract.md` §6 requires.
- **Right page (yours):** a name for the day, free text, the day's photos, and one line for every stop. Each line sits
  across from the trip that led to that stop.
- On iPhone the same parts follow each other down one page.

## Keeping words attached when the record changes

TripLibre may rebuild trips and visits the user has not confirmed, so a record's ID can change between exports. Every
note about a stop therefore stores the ID **and** the stop's time span, place and coordinates:

1. Same ID: attached, even if the record has moved to another day. The rules below apply only when the ID is gone.
2. Otherwise the stop that overlaps at least half of the shorter time span, and is the same place or within 300 m.
3. Otherwise the note stays on its day, in a "Loose notes" list. It is never deleted.

## How photos find their place

1. Take the photos of that day from the photo library, leaving out screenshots.
2. Match each by time: taken during a stop, it belongs to the stop; taken during a trip, to the trip.
3. If the photo has a location and it is far from there (over 500 m from the stop, or 1 km from the route), it is
   shown with the day but not tied to a stop.
4. Any photo can be hidden from the diary. That never touches the photo itself.

A linked photo that is deleted from the photo library also disappears from the diary.

## Why there is a map after all

The first version drew routes on blank paper. With a real export that was too abstract: a line without streets does not
say where it is. The map is kept quiet, without points of interest, so the recorded route stays the main thing.

## Not lost by accident

Words are saved as they are typed. They live in one file on one device, so deleting the app deletes them; Contents
offers a copy to keep. The sample day has its own separate diary.

## Order of work

1. Import, day page, diary, photo linking, What if? (this version)
2. A page per place, collecting every visit's words and photos
3. Same trip, Seasons
4. Share a day as a picture, with the privacy review in `first-step.md`

## Open

- Sync between iPhone and iPad. Without a server the candidates are iCloud or passing an export file by hand.
- Bringing the data contract up to TripLibre's current schema (v10). Until then Lab imports newer files when the
  columns it needs are present, and says so.
