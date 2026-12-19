@tool
class_name DecorPattern
extends Resource
## One color form of a rock, wood or plant: grey or red granite, a green or
## a red sword plant. The mesh supplies the base colors; the shaders add the
## layers below on top (see decor_pattern.gdshaderinc).
##
## Rock layers are laid out in the piece's own 3D space, so they wrap round
## it. Leaf layers follow each leaf: along it from base to tip, and across it
## from edge to edge. A layer whose color has alpha 0 is off.
##
## Colors are used as they are, like DecorItem's own colors.
##
## Every property except the first four is passed to the shader as a uniform
## of the same name.

@export var morph_name := "Classic"
## How often this form turns up when a piece is placed at random.
@export_range(0.0, 10.0) var weight := 1.0
## Replace the item's own two colors. Alpha 0 keeps the item's color.
@export var primary_color := Color(0, 0, 0, 0)
@export var secondary_color := Color(0, 0, 0, 0)

@export_group("Speckles")
## Little dots all over, like the grains in granite or the pits in lava rock.
@export var dot_color := Color(0, 0, 0, 0)
## Dots per unit. Higher is finer.
@export_range(0.5, 60.0) var dot_density := 6.0
## How much of the surface the dots cover.
@export_range(0.0, 0.7) var dot_size := 0.25
@export var dot2_color := Color(0, 0, 0, 0)
@export_range(0.5, 60.0) var dot2_density := 14.0
@export_range(0.0, 0.7) var dot2_size := 0.2

@export_group("Rock layers")
## Horizontal layers, like sandstone or slate.
@export var strata_color := Color(0, 0, 0, 0)
@export_range(0.05, 2.0) var strata_spacing := 0.3
@export_range(0.0, 1.0) var strata_width := 0.35
## How wavy the layers are.
@export_range(0.0, 2.0) var strata_warp := 0.4
## Thin winding lines, like the white veins in Seiryu stone.
@export var vein_color := Color(0, 0, 0, 0)
@export_range(0.2, 10.0) var vein_scale := 1.5
@export_range(0.005, 0.2) var vein_width := 0.04
## Soft blotches of another color.
@export var mottle_color := Color(0, 0, 0, 0)
@export_range(0.2, 20.0) var mottle_scale := 2.5
@export_range(0.0, 1.0) var mottle_amount := 0.4
## Moss or algae on the surfaces that face up.
@export var moss_color := Color(0, 0, 0, 0)
@export_range(0.0, 1.0) var moss_amount := 0.5
@export_range(0.2, 20.0) var moss_scale := 3.0

@export_group("Leaves")
## The line down the middle of each leaf.
@export var midrib_color := Color(0, 0, 0, 0)
@export_range(0.0, 0.5) var midrib_width := 0.1
## Side veins, running out from the midrib towards the tip.
@export var leaf_vein_color := Color(0, 0, 0, 0)
@export_range(1, 20) var leaf_vein_count := 6
@export_range(0.0, 0.6) var leaf_vein_width := 0.15
## Spots or blotches, like a tiger lotus's.
@export var leaf_spot_color := Color(0, 0, 0, 0)
@export_range(1.0, 30.0) var leaf_spot_density := 7.0
@export_range(0.05, 0.6) var leaf_spot_size := 0.3
## A pale rim, like a variegated leaf.
@export var leaf_edge_color := Color(0, 0, 0, 0)
@export_range(0.0, 1.0) var leaf_edge_width := 0.2
## Tints the leaf tips, from `leaf_tip_start` (0 = base, 1 = tip).
@export var leaf_tip_color := Color(0, 0, 0, 0)
@export_range(0.0, 1.0) var leaf_tip_start := 0.6

@export_group("Finish")
## Shine. Wet stone and glossy leaves are higher.
@export_range(0.0, 1.0) var sheen := 0.3


## Every shader uniform this pattern sets, as name -> value.
func get_uniforms() -> Dictionary:
	var result := {}
	for prop in get_property_list():
		if prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and not prop.name in ["morph_name", "weight", "primary_color", "secondary_color"]:
			result[prop.name] = get(prop.name)
	return result
