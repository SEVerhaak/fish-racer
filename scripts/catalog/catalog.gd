@tool
class_name Catalog
extends Resource
## Everything the player can put in a tank. The build UI is generated from
## this, so adding a species or decoration means adding it here.

@export var fish: Array[FishSpecies] = []
@export var decor: Array[DecorItem] = []


func get_decor(category: DecorItem.Category) -> Array[DecorItem]:
	var result: Array[DecorItem] = []
	for item in decor:
		if item and item.category == category:
			result.append(item)
	return result
