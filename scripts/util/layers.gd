@tool
class_name Layers
## Physics layer bits. The names match Project Settings > Layer Names > 3D Physics.

const GLASS := 1 << 0
const SUBSTRATE := 1 << 1
## Solid decor: rocks, wood, ornaments.
const DECOR := 1 << 2
const FISH := 1 << 3
const ROOM := 1 << 4
## Plants and other decor that fish and the player can pass through.
const PLANTS := 1 << 5
