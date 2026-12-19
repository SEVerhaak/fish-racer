@tool
class_name FishSpecies
extends Resource
## Everything that makes one kind of fish: its shape, its color forms and how
## it behaves. Add a species by making a new .tres file in res://data/species/
## and listing it in res://data/catalog.tres.
##
## Sizes are in tank units (1 unit = 10 cm), speeds in units per second.

enum TailShape { FORKED, FAN }
## Where the species is listed in the catalog.
enum Group { SCHOOLING, LIVEBEARER, BOTTOM, CENTERPIECE }

## Stable name used in save files. Never change it once players have saved tanks.
@export var id := ""
@export var display_name := "Fish"
@export var group := Group.SCHOOLING

@export_group("Body")
## Nose-to-tail length.
@export_range(0.1, 5.0) var length := 1.0
@export_range(0.05, 3.0) var body_height := 0.32
@export_range(0.02, 1.0) var body_width := 0.14
## Fraction of the length taken up by the tail fin.
@export_range(0.1, 0.5) var tail_size := 0.28
## FORKED is a V-shaped tail, FAN a rounded one like a guppy's or a platy's.
@export var tail_shape := TailShape.FORKED
## How far the tail fin spreads up and down, relative to the body height.
@export_range(0.3, 2.5) var tail_spread := 1.0
## A swordtail's sword: how far the lower edge of the tail reaches back.
@export_range(0.0, 1.0) var sword_length := 0.0
## Dorsal fin height, relative to the body height. 0 means no dorsal fin.
@export_range(0.0, 1.5) var dorsal_size := 0.45
## Where along the body (0 = nose, 1 = tail root) the dorsal fin starts and ends.
@export_range(0.0, 1.0) var dorsal_start := 0.34
@export_range(0.0, 1.0) var dorsal_end := 0.68
## 0 = a triangle swept back. Towards 1 the front gets as tall as the back,
## like a molly's sail.
@export_range(0.0, 1.0) var dorsal_sail := 0.0
## Anal fin depth under the belly, relative to the body height.
@export_range(0.0, 1.5) var anal_size := 0.3
@export_range(0.0, 1.0) var anal_start := 0.55
@export_range(0.0, 1.0) var anal_end := 0.88
@export_range(0.0, 1.0) var anal_sail := 0.0
## Long thread-like fins under the chest, like a gourami's feelers.
@export_range(0.0, 2.0) var feeler_length := 0.0
## Each fish is scaled randomly by up to this much, bigger or smaller.
@export_range(0.0, 0.4) var size_variation := 0.12
## How much individual fish differ in build: a bit taller, slimmer or longer.
@export_range(0.0, 0.2) var shape_variation := 0.05

@export_group("Colors")
## The species' color forms. Each fish picks one by weight, unless the
## player picks one when placing it. The first is used for the catalog icon.
@export var patterns: Array[FishPattern] = []
## How much individual fish differ in hue and brightness.
@export_range(0.0, 1.0) var color_variation := 0.5

@export_group("Movement")
@export_range(0.1, 10.0) var cruise_speed := 1.4
@export_range(0.1, 20.0) var max_speed := 4.0
@export_range(0.1, 20.0) var acceleration := 3.0
## Radians per second.
@export_range(0.2, 10.0) var turn_rate := 2.2
## Steepest climb or dive, in degrees. Most fish swim fairly level.
@export_range(5.0, 80.0) var max_pitch_deg := 35.0
## 0 = calm, mostly hovering. 1 = always on the move, with frequent darts.
@export_range(0.0, 1.0) var activity := 0.7
## Where in the water column it likes to be: 0 = on the sand, 1 = at the surface.
@export_range(0.0, 1.0) var preferred_depth_min := 0.35
@export_range(0.0, 1.0) var preferred_depth_max := 0.85
## 0 = keeps to itself. 1 = swims in a tight school with its own kind.
@export_range(0.0, 1.0) var schooling := 0.5
## 0 = bold. 1 = often hides in plants, wood or pots, and dives for cover when scared.
@export_range(0.0, 1.0) var shyness := 0.2

@export_group("Swimming animation")
## Side-to-side sway at the tail tip, as a fraction of the body length.
@export_range(0.0, 0.3) var swim_amplitude := 0.08
## Tail beats per second when cruising.
@export_range(0.1, 10.0) var tail_beat_rate := 2.2
## Number of body waves from nose to tail. Eels and loaches have more.
@export_range(0.3, 3.0) var wave_count := 0.9


func get_depth_range() -> Vector2:
	return Vector2(minf(preferred_depth_min, preferred_depth_max), maxf(preferred_depth_min, preferred_depth_max))


## The color form at `index`, or a plain grey one if the species has none.
func get_pattern(index: int) -> FishPattern:
	if patterns.is_empty():
		return FishPattern.new()
	return patterns[clampi(index, 0, patterns.size() - 1)]


## A random color form, picked by weight.
func pick_morph(rng: RandomNumberGenerator) -> int:
	var total := 0.0
	for p in patterns:
		total += p.weight
	if total <= 0.0:
		return 0
	var roll := rng.randf() * total
	for i in patterns.size():
		roll -= patterns[i].weight
		if roll <= 0.0:
			return i
	return patterns.size() - 1
