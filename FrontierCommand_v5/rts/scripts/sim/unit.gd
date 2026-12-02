extends "res://scripts/sim/entity.gd"

var prev_pos: Vector2 = Vector2.ZERO
var facing: Vector2 = Vector2(0, 1)
var anim: String = "idle"

## Current order, e.g. {"type": "move", "pos": Vector2}. Empty means idle.
var order: Dictionary = {}
var queue: Array = []
var target_id: int = 0

var path: PackedVector2Array = PackedVector2Array()
var path_i: int = 0
var path_goal: Vector2 = Vector2.INF
var repath_timer: float = 0.0
var stuck_timer: float = 0.0
var best_dist: float = INF
var scan_timer: float = 0.0

var carry_kind: String = ""
var carry: int = 0
var work_timer: float = 0.0
## Hero ability: seconds until ready, and time left in the cast animation.
var ability_cd: float = 0.0
var cast_time: float = 0.0
var last_hit: float = -100.0
## True while inside a gold mine.
var hidden: bool = false


func order_type() -> String:
	return order.get("type", "idle")


func is_hero() -> bool:
	return def.get("hero", false)


func is_worker() -> bool:
	return def.get("worker", false)
