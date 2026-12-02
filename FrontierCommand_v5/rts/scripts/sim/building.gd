extends "res://scripts/sim/entity.gd"

var tile: Vector2i = Vector2i.ZERO
var size: int = 2
var progress: float = 1.0
var complete: bool = true
## Production queue: {"kind": "unit"/"upgrade", "id", "time", "total", "started"}
var queue: Array = []
var rally: Vector2 = Vector2.INF
var rally_target: int = 0
var rally_tree: Vector2i = Vector2i(-1, -1)
## Remaining gold, for mines.
var gold: int = 0


func rect() -> Rect2:
	return Rect2(Vector2(tile), Vector2(size, size))


func edge_distance(point: Vector2) -> float:
	var r := rect()
	var nearest := point.clamp(r.position, r.end)
	return point.distance_to(nearest)
