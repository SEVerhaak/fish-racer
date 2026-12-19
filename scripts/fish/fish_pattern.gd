@tool
class_name FishPattern
extends Resource
## The colors and markings of one color form (morph) of a species: a red
## guppy, a leopard guppy, a panda corydoras. Drawn by fish_swim.gdshader,
## so markings are smooth and sharp however low-poly the body is.
##
## Positions on the body: `u` runs from the nose (0) to the root of the tail
## (1); `v` from the belly (-1) to the back (+1). A layer whose color has
## alpha 0 is off; the alpha is how strongly it's painted on.
##
## Every property except morph_name and weight is passed to the shader as a
## uniform of the same name, so a new layer only needs a property here and a
## uniform there.

@export var morph_name := "Classic"
## How often this form turns up when a fish is added at random.
@export_range(0.0, 10.0) var weight := 1.0

@export_group("Base colors")
@export var back_color := Color(0.35, 0.4, 0.45)
@export var side_color := Color(0.7, 0.72, 0.74)
@export var belly_color := Color(0.9, 0.9, 0.88)
## Where the back color starts and the belly color ends, in v.
@export_range(-1.0, 1.0) var back_line := 0.35
@export_range(-1.0, 1.0) var belly_line := -0.3
## How soft those changes are.
@export_range(0.01, 1.0) var softness := 0.25
## Tints the head up to `head_end`, like a rummy-nose's red nose.
@export var head_color := Color(0, 0, 0, 0)
@export_range(0.0, 1.0) var head_end := 0.22
## Tints the body from `rear_start` back, like a sunset platy.
@export var rear_color := Color(0, 0, 0, 0)
@export_range(0.0, 1.0) var rear_start := 0.6

@export_group("Stripes")
## A line along the body.
@export var stripe_color := Color(0, 0, 0, 0)
@export_range(-1.0, 1.0) var stripe_v := 0.0
## Half its height, in v.
@export_range(0.0, 1.0) var stripe_width := 0.12
@export_range(0.0, 1.2) var stripe_start := 0.1
@export_range(0.0, 1.2) var stripe_end := 0.95
## Makes it shine, like a neon's blue line.
@export_range(0.0, 2.0) var stripe_glow := 0.0
## Zig-zags it, like a pearl gourami's dark line.
@export_range(0.0, 1.0) var stripe_wobble := 0.0
@export var stripe2_color := Color(0, 0, 0, 0)
@export_range(-1.0, 1.0) var stripe2_v := -0.3
@export_range(0.0, 1.0) var stripe2_width := 0.12
@export_range(0.0, 1.2) var stripe2_start := 0.4
@export_range(0.0, 1.2) var stripe2_end := 0.95
@export_range(0.0, 2.0) var stripe2_glow := 0.0
@export_range(0.0, 1.0) var stripe2_wobble := 0.0

@export_group("Bands")
## Repeating bands: upright bars (tiger barb, kuhli loach) or lengthwise
## lines (zebra danio).
@export var band_color := Color(0, 0, 0, 0)
@export_range(1, 20) var band_count := 4
## How much of each repeat the band fills.
@export_range(0.0, 1.0) var band_width := 0.4
@export_range(0.0, 1.2) var band_start := 0.15
@export_range(0.0, 1.2) var band_end := 0.95
@export var band_horizontal := false
## Makes bands uneven and wavy.
@export_range(0.0, 1.0) var band_wobble := 0.0
## Carries lengthwise lines on into the tail fin.
@export var band_on_tail := false

@export_group("Patches")
## A blob of color. With taper it narrows towards the front into a wedge,
## like a harlequin rasbora's black triangle.
@export var patch_color := Color(0, 0, 0, 0)
@export var patch_center := Vector2(0.5, 0.0)
@export var patch_size := Vector2(0.15, 0.3)
@export_range(0.0, 1.0) var patch_taper := 0.0
@export var patch2_color := Color(0, 0, 0, 0)
@export var patch2_center := Vector2(0.2, 0.0)
@export var patch2_size := Vector2(0.1, 0.3)
@export_range(0.0, 1.0) var patch2_taper := 0.0

@export_group("Spots")
@export var spot_color := Color(0, 0, 0, 0)
## Spots per tank unit (10 cm). Small fish need a high number.
@export_range(1.0, 80.0) var spot_density := 12.0
## Spot size, as a share of the space between spots.
@export_range(0.05, 0.9) var spot_size := 0.3
@export_range(-1.5, 1.5) var spot_v_min := -0.7
@export_range(-1.5, 1.5) var spot_v_max := 1.2
@export_range(0.0, 1.2) var spot_start := 0.0
@export_range(0.0, 1.2) var spot_end := 1.0
@export var spots_on_body := true
## How strongly the spots carry onto the fins. 0 = body only.
@export_range(0.0, 1.0) var spots_on_fins := 0.0

@export_group("Mottling")
## Irregular blotches, like a dalmatian molly or a koi angelfish.
@export var mottle_color := Color(0, 0, 0, 0)
@export_range(0.5, 40.0) var mottle_scale := 8.0
## How much of the body the blotches cover.
@export_range(0.0, 1.0) var mottle_amount := 0.4

@export_group("Fins")
@export var fin_color := Color(0.85, 0.85, 0.82)
## Color towards the fin edges, from `fin_edge_start` (0 = root, 1 = edge).
@export var fin_edge_color := Color(0, 0, 0, 0)
@export_range(0.0, 1.0) var fin_edge_start := 0.6
## The tail fin's own color, if it differs from the other fins.
@export var tail_color := Color(0, 0, 0, 0)
## Rings across the fins, parallel to their edge.
@export var fin_band_color := Color(0, 0, 0, 0)
@export_range(1, 8) var fin_band_count := 3
## Only on the tail, running lengthwise, like a rummy-nose's tail stripes.
@export var fin_band_tail_only := false
## A swordtail's sword. Alpha 0 uses the tail color.
@export var sword_color := Color(0, 0, 0, 0)
@export var eye_color := Color(0.04, 0.04, 0.05)

@export_group("Finish")
## Shininess of the scales.
@export_range(0.0, 1.0) var sheen := 0.4
@export_range(0.0, 1.0) var roughness := 0.5


## Every shader uniform this pattern sets, as name -> value.
func get_uniforms() -> Dictionary:
	var result := {}
	for prop in get_property_list():
		if prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and prop.name != "morph_name" and prop.name != "weight":
			result[prop.name] = get(prop.name)
	return result
