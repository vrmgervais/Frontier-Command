extends Node3D
## Visual for one unit or building. Reads simulation state, never changes it.

var entity
var model: Node3D
var _arm: Node3D
var _legs_l: Array = []
var _legs_r: Array = []
var _carry_gold: Node3D
var _carry_wood: Node3D
var _anim_player: AnimationPlayer
var _anims: Dictionary = {}
var _anim_state := ""
var _stages: Array = []
var _scaffold: Node3D
var _phase := 0.0
var _yaw := 0.0
var _heights
## Team discs and hero rings, tilted to lie on slopes.
var _marks: Array = []
## Warm light shown after dark (buildings and heroes).
var lamp: OmniLight3D


func setup(e, factory) -> void:
	entity = e
	model = factory.create(e.def, e.team)
	add_child(model)
	_heights = factory.heights
	_marks = model.get_children().filter(func(c): return c.is_in_group("ground_mark"))
	if e.team != 0 or e.def.has("gold"):
		if e.is_building or e.is_hero():
			lamp = OmniLight3D.new()
			lamp.light_color = Color(1.0, 0.68, 0.34)
			lamp.omni_range = e.size * 1.5 + 1.5 if e.is_building else 4.0
			lamp.omni_attenuation = 1.3
			lamp.position = Vector3(0, 1.2, e.size * 0.55) if e.is_building else Vector3(0.0, 1.5, 0.35)
			lamp.visible = false
			add_child(lamp)
	_arm = model.find_child("Arm", true, false)
	_legs_l = model.find_children("LegL*", "Node3D", true, false)
	_legs_r = model.find_children("LegR*", "Node3D", true, false)
	# Knights have two legs per side; Godot renames duplicates.
	for leg in model.find_children("*", "Node3D", true, false):
		if leg.is_in_group("leg") and not (leg in _legs_l or leg in _legs_r):
			(_legs_l if _legs_l.size() <= _legs_r.size() else _legs_r).append(leg)
	_carry_gold = model.find_child("CarryGold", true, false)
	_carry_wood = model.find_child("CarryWood", true, false)
	var players := model.find_children("*", "AnimationPlayer", true, false)
	if not players.is_empty():
		_anim_player = players[0]
	_anims = model.get_meta("animations", {"idle": "idle", "walk": "walk", "attack": "attack", "work": "attack"})
	_phase = e.id * 1.7
	if e.is_building:
		position = _heights.on_ground(e.pos)
		if not e.complete:
			_stages = factory.create_construction(e.def, e.team)
			for stage in _stages:
				add_child(stage)
		if not e.complete and _stages.is_empty():
			_scaffold = Node3D.new()
			add_child(_scaffold)
			var h := float(e.def.height) * 0.8
			var half: float = e.size * 0.5 - 0.15
			for x in [-half, half]:
				for z in [-half, half]:
					factory.box(_scaffold, Vector3(0.1, h, 0.1), factory.WOOD, Vector3(x, h * 0.5, z))
			factory.box(_scaffold, Vector3(e.size - 0.1, 0.06, e.size - 0.1), factory.DARK_WOOD, Vector3(0, 0.03, 0))
	else:
		_yaw = atan2(e.facing.x, e.facing.y)
	refresh(0.0, 1.0)


func refresh(delta: float, alpha: float) -> void:
	if entity.is_building:
		position.y = _heights.stand(entity.pos)
		if not _stages.is_empty():
			var index := mini(int(entity.progress * _stages.size()), _stages.size() - 1)
			for i in _stages.size():
				_stages[i].visible = not entity.complete and i == index
			model.visible = entity.complete
		elif entity.complete:
			model.scale.y = 1.0
			if _scaffold:
				_scaffold.queue_free()
				_scaffold = null
		else:
			model.scale.y = 0.12 + 0.88 * entity.progress
		return
	var p: Vector2 = entity.prev_pos.lerp(entity.pos, alpha)
	position = _heights.on_ground(p)
	_yaw = lerp_angle(_yaw, atan2(entity.facing.x, entity.facing.y), minf(1.0, delta * 14.0))
	rotation.y = _yaw
	var slope: Vector3 = _heights.normal(p.x, p.y).rotated(Vector3.UP, -_yaw)
	var tilt := Basis(Quaternion(Vector3.UP, slope))
	for mark: Node3D in _marks:
		mark.basis = tilt
	if _carry_gold:
		_carry_gold.visible = entity.carry > 0 and entity.carry_kind == "gold"
		_carry_wood.visible = entity.carry > 0 and entity.carry_kind == "wood"
	var anim: String = entity.anim
	if _anim_player:
		if anim != _anim_state:
			_anim_state = anim
			_play(anim)
		return
	_phase += delta * (11.0 if anim == "walk" else 9.0)
	var swing := sin(_phase) * 0.7 if anim == "walk" else 0.0
	for leg in _legs_l:
		leg.rotation.x = swing
	for leg in _legs_r:
		leg.rotation.x = -swing
	model.position.y = absf(sin(_phase)) * 0.05 if anim == "walk" else 0.0
	if _arm:
		if anim == "attack" or anim == "work":
			_arm.rotation.x = -1.4 * maxf(0.0, sin(_phase))
		else:
			_arm.rotation.x = -swing * 0.5


func _play(state: String) -> void:
	var clip: String = _anims.get(state, "")
	if not _anim_player.has_animation(clip):
		return
	var animation := _anim_player.get_animation(clip)
	animation.loop_mode = Animation.LOOP_LINEAR
	var speed := 1.0
	if state == "attack":
		# One swing per attack.
		speed = animation.length / maxf(0.1, float(entity.def.cooldown))
	elif state == "ability":
		speed = maxf(1.0, animation.length / 0.8)
	_anim_player.play(clip, 0.15, speed)


## Fades the lamp in as night falls. Unfinished buildings stay dark.
func set_night(night: float) -> void:
	if lamp == null:
		return
	lamp.visible = night > 0.05 and (not entity.is_building or entity.complete)
	lamp.light_energy = night * (1.9 if entity.is_building else 1.1)


## Plays the model's death animation. False if it has none.
func play_death() -> bool:
	var clip: String = _anims.get("death", "")
	if _anim_player == null or not _anim_player.has_animation(clip):
		return false
	_anim_player.get_animation(clip).loop_mode = Animation.LOOP_NONE
	_anim_player.play(clip, 0.1)
	return true
