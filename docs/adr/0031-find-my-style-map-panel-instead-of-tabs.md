# 31. A Find My style panel over the map instead of a tab bar

## Status

Accepted

## Context

The app had a native tab bar with Map, Pets, and Settings. Finding a pet
meant switching between the Map tab (where it is) and the Pets tab (who
it is, what it's doing), and tapping a pin on the map jumped over to the
Pets tab altogether. The pets grid and the map's own cards for pets out
on a walk showed much the same thing twice.

Apple's Find My, the app people already know for finding things on a
map, keeps the map full screen and puts everything else in a floating
Liquid Glass panel over it, with its tab bar inside the panel at the
bottom.

## Decision

- The map is the authenticated app's only screen (`MainView`). A
  floating glass panel (`MapPanel`) sits over it, inset from the screen
  edges, with a grabber on top and a tab bar (Pets, Settings) at its
  bottom. It's either collapsed to its tab bar or expanded, and expanded
  only rises as far as what it shows needs (`PanelPage` reports its
  content's height), up to just below the status bar. It's dragged
  between the two by the grabber, the tab bar, or a page's header.
- The Pets tab lists every pet as a row: photo, name, what it's doing
  (out on a walk, in its route's color, online, or last seen), distance
  from the user, and battery. Tapping a row or a pin on the map focuses
  that pet: the map moves to it (its route so far, while it's out) and
  the panel shows its detail in the list's place.
- That detail is the former Pet Detail screen, cut down to what the map
  doesn't already show: photo (tap to center the map on it again, edit
  when allowed), name, battery, what it's doing, where it is, Find and
  Directions as tiles, then Trail, Excursions, Statistics, Homes and
  Share as rows. Those push full screen over the map and the panel,
  with a regular back button: inside the panel, Trail's own map read as
  a map on the map, framed by the panel. The separate "Find" button, "Navigate to", "View on Map"
  and the speed/last update tiles are gone, the map right behind it and
  the tiles cover them.
- A focused pet is centered in the part of the map the panel leaves
  visible, MapLibre's ornaments sit just above the collapsed panel, and
  the locate button moved to the top right, where Find My keeps its own
  map controls.
- Liquid Glass (`glassEffect`) on iOS 26 and later, a material before
  that, the deployment target stays iOS 17.
- The Pets grid and the map's walk cards are gone, their content lives
  in the panel's rows and its pet detail. `AppTabNavigation` became
  `AppNavigation`.

## Consequences

- Who and where are on one screen, a pet is one tap away from both its
  place on the map and its details.
- The panel is custom rather than a system sheet: a sheet can't float
  with margins, can't hold its own tab bar below its content, and blocks
  every other presentation from the map while it's up.
- The panel ignores the keyboard, nothing in it takes text input, the
  screens that do (Share, a home's name) are pushed full screen.
- Settings is built from plain grouped cards instead of a `Form`, a
  `Form` has no height of its own to report and forced the panel all the
  way up, leaving a strip of map above it that read as a frame.
- Dragging works from the grabber, the tab bar, and the headers, not
  from anywhere in a scrolling list, where it would fight the scroll.
- A focused pet stays centered between the status bar and the panel,
  re-centered whenever the panel's height changes, without one every
  pet is fitted above it again.
