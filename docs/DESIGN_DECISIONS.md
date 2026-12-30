# Design decisions

Notes from the design session of 2026-12-30. Nothing here is implemented yet.

## Home

### 1. Heart card follows the appearance
- **Decision:** in light mode the top (heart) card has a white background. Today it is dark in both modes.
- **Code:** `Vita/Views/Today/HeartCard.swift` hardcodes white text, grid lines and scrub marks; `Palette.hero` in `Shared/Palette.swift` is dark in light and dark. Both need light values.
- **Check when building:** the selected day and the connector that join the card to the week strip, the sleep-night shading, the band status, and `RecoveryCard` if it uses the same fill.
- **Open:** should the page behind the cards also turn white (it is light grey now)?

### 2. Heart chart shows today only, with a readable scale
- **Decision:** the chart runs from midnight to midnight of the day shown, not the past 24 hours. At 12:00 the line reaches the middle and the right half is empty.
- **Decision:** a clear heart-rate scale on the left, and hours that are easy to read along the bottom.
- **Today:** scale on the right, hour labels every 4 h, rolling 24 h window (`HeartDay.start` / `end`, `HeartCard.chart`).
- **Proposed, not decided:** label 00, 06, 12, 18, 24; the night starts at the left edge (the part before midnight is not drawn).

## Stats
Parked. To discuss after Home.
