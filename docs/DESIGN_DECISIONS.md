# Design decisions

Notes from the design session of 2026-12-30. Nothing here is implemented yet.

## Home

### 1. Heart card follows the appearance
- **Decision:** in light mode the top (heart) card has a white background. Today it is dark in both modes.
- **Code:** `Vita/Views/Today/HeartCard.swift` hardcodes white text, grid lines and scrub marks; `Palette.hero` in `Shared/Palette.swift` is dark in light and dark. Both need light values.
- **Check when building:** the selected day and the connector that join the card to the week strip, the sleep-night shading, the band status, and `RecoveryCard` if it uses the same fill.
- **Open:** should the page behind the cards also turn white (it is light grey now)?

## Stats
Parked. To discuss after Home.
