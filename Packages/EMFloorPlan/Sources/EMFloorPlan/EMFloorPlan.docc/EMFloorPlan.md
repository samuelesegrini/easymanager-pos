# ``EMFloorPlan``

Model rooms and live table occupancy without choosing a database or UI.

## Overview

`EMFloorPlan` owns the room and table vocabulary used by a restaurant floor
map. ``FloorPlanData`` is the narrow persistence seam and ``FloorPlanModel``
projects its snapshots for consumers. The SwiftUI implementation is distributed
separately as `EMFloorPlanUI`; deterministic data is available from
`EMFloorPlanTesting`.

```swift
let room = Room(id: UUID(), name: "Dining room", sort: 0)
let snapshot = FloorPlanSnapshot(rooms: [room], tables: [])
```

## Topics

### Domain

- ``Room``
- ``FloorTable``
- ``FloorPlanSnapshot``

### Engine boundary

- ``FloorPlanData``
- ``FloorPlanDataFailure``
- ``FloorPlanModel``
