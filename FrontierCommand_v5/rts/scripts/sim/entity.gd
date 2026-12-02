extends RefCounted
## Base class for anything with a position and health. Positions are in tiles.

var id: int = 0
var type_id: String = ""
var def: Dictionary = {}
var team: int = 0
var pos: Vector2 = Vector2.ZERO
var hp: float = 1.0
var max_hp: float = 1.0
var cooldown: float = 0.0
var dead: bool = false
var is_building: bool = false


## Distance from a point to the edge of this entity.
func edge_distance(point: Vector2) -> float:
	return maxf(0.0, pos.distance_to(point) - float(def.get("radius", 0.3)))
