extends SceneTree
const World := preload("res://scripts/sim/world.gd")
const Ai := preload("res://scripts/ai/ai_player.gd")
const Defs := preload("res://scripts/core/defs.gd")
const SaveStore := preload("res://scripts/core/save_store.gd")
func _init() -> void:
	Defs.load_all()
	var fails := 0
	for map_id in Defs.maps.keys().slice(0, 3):
		var w := World.new(); w.setup(map_id, {})
		var ai := Ai.new(); ai.setup(w, 2, "normal")
		var ai1 := Ai.new(); ai1.setup(w, 1, "normal")
		for i in 3000:
			ai.step(1.0/30); ai1.step(1.0/30); w.step(1.0/30)
		var snap := w.snapshot()
		var st := {"map": map_id, "difficulty": "normal", "options": {}, "world": snap, "ai": ai.snapshot(), "sky": {}, "camera": {}}
		if not SaveStore.write("test", st, {"map": "x"}, null): print("WRITE FAIL"); fails += 1
		var back := SaveStore.read("test")
		if back.is_empty(): print("READ FAIL"); fails += 1; continue
		var w2 := World.new(); w2.setup(map_id, {})
		if not w2.restore(back.world): print("RESTORE FAIL"); fails += 1; continue
		var ai2 := Ai.new(); ai2.setup(w2, 2, "normal"); ai2.restore(back.ai)
		var ai3 := Ai.new(); ai3.setup(w2, 1, "normal"); ai3.restore(ai1.snapshot())
		var a0 := w.snapshot(); var b0 := w2.snapshot()
		var ident: bool = var_to_bytes(a0) == var_to_bytes(b0)
		print("  identical right after restore: ", ident)
		if not ident: fails += 1
		for i in 600:
			ai.step(1.0/30); ai1.step(1.0/30); w.step(1.0/30)
			ai2.step(1.0/30); ai3.step(1.0/30); w2.step(1.0/30)
		var a := w.snapshot(); var b := w2.snapshot()
		var same: bool = a.units.size() == b.units.size() and a.buildings.size() == b.buildings.size() and absf(a.time - b.time) < 0.001 and a.players == b.players
		if same:
			for k in a.units.size():
				if a.units[k].pos != b.units[k].pos or a.units[k].hp != b.units[k].hp: same = false; break
		print(map_id, " continues; units ", b.units.size())
	SaveStore.delete("test")
	print("SAVE TEST FAILURES: ", fails)
	quit()
