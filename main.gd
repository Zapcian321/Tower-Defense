extends Node
# Outland Zone - retro-PS1 open-world wave defense. Everything procedural.
# Builds the world, runs the wave director, pickups, scoring, audio, smoke test.

const WORLD_SIZE := 400.0
const TERRAIN_N := 96
const TERRAIN_AMP := 16.0

const ENEMY_TYPES := {
	"grunt": {"kind": "grunt", "hp": 50, "speed": 4.2, "dmg": 10.0, "score": 100, "scale": 1.0, "ranged": false, "color": Color(0.55, 0.25, 0.15), "eye": Color(1.0, 0.3, 0.1)},
	"shooter": {"kind": "shooter", "hp": 60, "speed": 3.4, "dmg": 8.0, "score": 150, "scale": 1.0, "ranged": true, "color": Color(0.50, 0.50, 0.42), "eye": Color(0.4, 1.0, 0.4)},
	"heavy": {"kind": "heavy", "hp": 300, "speed": 2.3, "dmg": 25.0, "score": 500, "scale": 2.1, "ranged": false, "color": Color(0.28, 0.13, 0.12), "eye": Color(1.0, 0.15, 0.1)},
}

var psx: PSX
var player: KinematicBody
var ui: CanvasLayer
var rng := RandomNumberGenerator.new()

var enemies := []
var spawn_queue := []          # enemy type names for current wave
var spawn_timer := 0.0
var wave := 0
var wave_state := "idle"       # idle -> intermission -> active
var wave_t := 0.0
var score := 0
var started := false
var game_over := false
var paused := false
var warn_on := false

var spawn_points := []
var pickup_points := []
var pickups := []
var sounds := {}
var audio_pool := []
var audio_idx := 0

var smoke := false
var smoke_shots := false
var smoke_frame := 0
var smoke_step := 0
var smoke_shots_dir := "/home/z/my-project/scripts/shots"

func _ready() -> void:
	rng.seed = OS.get_unix_time()
	psx = PSX.new()
	smoke = OS.get_environment("SMOKE_TEST") == "1"
	smoke_shots = OS.get_environment("SMOKE_SHOTS") == "1"
	if get_tree().root.has_meta("smoke_done"):
		smoke = false
		smoke_shots = false
	_build_environment()
	_build_world()
	_build_player()
	_build_ui()
	_build_audio()
	if smoke:
		get_tree().root.set_meta("smoke_done", true)
		print("SMOKE: world built, spawn_points=", spawn_points.size(), " pickup_points=", pickup_points.size())

# ------------------------------------------------------------- environment

func _build_environment() -> void:
	var sky := ProceduralSky.new()
	sky.sky_top_color = Color(0.07, 0.06, 0.16)
	sky.sky_horizon_color = Color(0.45, 0.35, 0.55)
	sky.sky_curve = 0.12
	sky.ground_horizon_color = Color(0.45, 0.35, 0.55)
	sky.ground_bottom_color = Color(0.12, 0.09, 0.15)
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.background_sky = sky
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

# ------------------------------------------------------------- world

func _build_world() -> void:
	var noise := OpenSimplexNoise.new()
	noise.seed = 1234
	noise.octaves = 4
	noise.period = 140.0
	noise.persistence = 0.5
	noise.lacunarity = 2.0

	var world := Spatial.new()
	world.name = "World"
	add_child(world)

	# terrain mesh + trimesh collider
	var t: Dictionary = psx.terrain(noise, WORLD_SIZE, TERRAIN_N, TERRAIN_AMP)
	var tm := MeshInstance.new()
	tm.mesh = t["mesh"]
	world.add_child(tm)
	var sb := StaticBody.new()
	sb.collision_layer = 1
	sb.collision_mask = 0
	var cs := CollisionShape.new()
	var shape := ConcavePolygonShape.new()
	shape.set_faces(t["faces"])
	cs.shape = shape
	sb.add_child(cs)
	world.add_child(sb)

	_build_landmarks(world)
	_scatter_trees(world, noise)
	_scatter_rocks(world, noise)
	# ring spawn points around the plaza
	for i in range(8):
		var a := TAU * float(i) / 8.0 + rand_range(-0.2, 0.2)
		var r := rand_range(60.0, 120.0)
		spawn_points.append(Vector3(cos(a) * r, 2.0, sin(a) * r))
	# scattered pickup spots
	for i in range(8):
		var a2 := TAU * float(i) / 8.0 + 0.4
		var r2 := rand_range(35.0, 100.0)
		pickup_points.append(Vector3(cos(a2) * r2, 2.0, sin(a2) * r2))

func _ground_y(v: Vector3) -> Vector3:
	# sample terrain height via physics ray
	var space: PhysicsDirectSpaceState = get_tree().root.get_world().direct_space_state
	var res := space.intersect_ray(Vector3(v.x, 60.0, v.z), Vector3(v.x, -20.0, v.z), [], 1)
	if res.has("position"):
		return res["position"]
	return Vector3(v.x, 0.6, v.z)

func _scatter_trees(parent: Node, noise: OpenSimplexNoise) -> void:
	var trunk_mesh := psx.box_mesh(Vector3(0.55, 2.4, 0.55), Color(0.36, 0.27, 0.18))
	var canopy_a := psx.box_mesh(Vector3(1.6, 2.6, 1.6), Color(0.16, 0.38, 0.20))
	var canopy_b := psx.box_mesh(Vector3(1.2, 2.0, 1.2), Color(0.22, 0.44, 0.22))
	var xf_t := []
	var xf_a := []
	var xf_b := []
	var count := 0
	for i in range(700):
		if count >= 90:
			break
		var a := rand_range(0.0, TAU)
		var r := sqrt(rand_range(0.0, 1.0)) * 185.0
		var pos := Vector3(cos(a) * r, 0, sin(a) * r)
		if Vector2(pos.x, pos.z).length() < 32.0:
			continue
		var near_landmark := false
		for lm in spawn_points:
			if Vector3(pos.x - lm.x, 0, pos.z - lm.z).length() < 10.0:
				near_landmark = true
				break
		if near_landmark:
			continue
		var g := _ground_y(pos)
		var basis := Basis(Vector3.UP, rand_range(0.0, TAU))
		xf_t.append(Transform(basis, g))
		xf_a.append(Transform(basis, g + Vector3(0, 3.4, 0)))
		if count % 2 == 0:
			xf_b.append(Transform(basis, g + Vector3(0.4, 5.0, 0)))
		# collider
		var sb := StaticBody.new()
		sb.collision_layer = 1
		sb.collision_mask = 0
		var cs := CollisionShape.new()
		var cyl := CylinderShape.new()
		cyl.radius = 0.45
		cyl.height = 3.0
		cs.shape = cyl
		cs.translation = g + Vector3(0, 1.5, 0)
		sb.add_child(cs)
		parent.add_child(sb)
		count += 1
	var mm_t := _fill_multimesh(trunk_mesh, xf_t)
	var mm_a := _fill_multimesh(canopy_a, xf_a)
	var mm_b := _fill_multimesh(canopy_b, xf_b)
	var mi_t := MultiMeshInstance.new()
	mi_t.multimesh = mm_t
	parent.add_child(mi_t)
	var mi_a := MultiMeshInstance.new()
	mi_a.multimesh = mm_a
	parent.add_child(mi_a)
	var mi_b := MultiMeshInstance.new()
	mi_b.multimesh = mm_b
	parent.add_child(mi_b)

func _fill_multimesh(mesh: Mesh, xforms: Array) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()   # must precede set_instance_transform
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
	return mm

func _scatter_rocks(parent: Node, noise: OpenSimplexNoise) -> void:
	for i in range(22):
		var a := rand_range(0.0, TAU)
		var r := sqrt(rand_range(0.0, 1.0)) * 180.0
		var pos := Vector3(cos(a) * r, 0, sin(a) * r)
		if Vector2(pos.x, pos.z).length() < 28.0:
			continue
		var g := _ground_y(pos)
		var s := rand_range(0.8, 3.2)
		var mi := MeshInstance.new()
		mi.mesh = psx.rock_mesh(Color(0.55, 0.53, 0.60))
		mi.material_override = psx.mat(Color(0.55, 0.53, 0.60))
		mi.scale = Vector3(s, s * rand_range(0.6, 1.0), s)
		mi.translation = g + Vector3(0, s * 0.35, 0)
		mi.rotation_degrees = Vector3(rand_range(-8, 8), rand_range(0, 360), rand_range(-8, 8))
		parent.add_child(mi)
		if i % 2 == 0:
			var sb := StaticBody.new()
			sb.collision_layer = 1
			sb.collision_mask = 0
			var cs := CollisionShape.new()
			var sph := SphereShape.new()
			sph.radius = s * 0.8
			cs.shape = sph
			cs.translation = mi.translation
			sb.add_child(cs)
			parent.add_child(sb)

func _add_box(parent: Node, pos: Vector3, size: Vector3, color: Color, collide := true, rot_y := 0.0) -> void:
	var mi := MeshInstance.new()
	mi.mesh = psx.box_mesh(size, color)
	mi.material_override = psx.mat(color)
	mi.translation = pos
	mi.rotation_degrees = Vector3(0, rot_y, 0)
	parent.add_child(mi)
	if collide:
		var sb := StaticBody.new()
		sb.collision_layer = 1
		sb.collision_mask = 0
		var cs := CollisionShape.new()
		var bs := BoxShape.new()
		bs.extents = size * 0.5
		cs.shape = bs
		sb.rotation_degrees = Vector3(0, rot_y, 0)
		sb.translation = pos
		sb.add_child(cs)
		parent.add_child(sb)

# ------------------------------------------------------------- landmarks

func _build_landmarks(world: Node) -> void:
	var stone := Color(0.58, 0.55, 0.50)
	var stone_dark := Color(0.45, 0.42, 0.40)
	var metal := Color(0.35, 0.38, 0.44)
	var rust := Color(0.55, 0.30, 0.18)

	# Watchtower (SE)
	var p := Vector3(70, 0, 55)
	var g := _ground_y(p)
	_add_box(world, g + Vector3(0, 7, 0), Vector3(6, 14, 6), stone_dark)
	_add_box(world, g + Vector3(0, 14.6, 0), Vector3(9, 1.2, 9), metal)          # platform
	_add_box(world, g + Vector3(3.4, 17.0, 0), Vector3(1, 5, 1), metal, true)     # posts
	_add_box(world, g + Vector3(-3.4, 17.0, 0), Vector3(1, 5, 1), metal)
	_add_box(world, g + Vector3(0, 17.0, 3.4), Vector3(1, 5, 1), metal)
	_add_box(world, g + Vector3(0, 17.0, -3.4), Vector3(1, 5, 1), metal)
	spawn_points.append(g + Vector3(12, 2, 4))
	pickup_points.append(g + Vector3(8, 2, 0))

	# Stone arch (N)
	p = Vector3(-30, 0, -95)
	g = _ground_y(p)
	_add_box(world, g + Vector3(-4, 5, 0), Vector3(3, 10, 4), stone)
	_add_box(world, g + Vector3(4, 5, 0), Vector3(3, 10, 4), stone)
	_add_box(world, g + Vector3(0, 10.6, 0), Vector3(14, 2.5, 4), stone_dark)
	spawn_points.append(g + Vector3(0, 2, 10))
	pickup_points.append(g + Vector3(-8, 2, 4))

	# Ruined temple (NW)
	p = Vector3(-110, 0, -40)
	g = _ground_y(p)
	_add_box(world, g + Vector3(-8, 2.5, -8), Vector3(6, 5, 6), stone_dark)
	_add_box(world, g + Vector3(8, 2.5, -8), Vector3(6, 5, 6), stone_dark)
	_add_box(world, g + Vector3(-8, 2.5, 8), Vector3(6, 5, 6), stone)
	_add_box(world, g + Vector3(0, 4, 0), Vector3(10, 8, 2), stone)               # standing wall
	_add_box(world, g + Vector3(10, 1, 6), Vector3(6, 2, 2), stone_dark, true, 0.6)  # rubble
	spawn_points.append(g + Vector3(14, 2, -14))
	pickup_points.append(g + Vector3(-6, 2, 12))

	# Crash site (E)
	p = Vector3(120, 0, -20)
	g = _ground_y(p)
	_add_box(world, g + Vector3(0, 1.2, 0), Vector3(10, 2.4, 4), rust, true, 0.5)
	_add_box(world, g + Vector3(8, 2.0, -3), Vector3(5, 1.2, 3), metal, true, 0.2)
	_add_box(world, g + Vector3(-2, 0.8, 6), Vector3(3, 1.6, 8), rust, true, 1.1)
	spawn_points.append(g + Vector3(14, 2, 10))
	pickup_points.append(g + Vector3(-10, 2, -8))

	# Radio mast (W)
	p = Vector3(-80, 0, 80)
	g = _ground_y(p)
	_add_box(world, g + Vector3(0, 9, 0), Vector3(1.4, 18, 1.4), metal)
	_add_box(world, g + Vector3(0, 18.6, 0), Vector3(0.2, 1.2, 0.2), Color(1.0, 0.15, 0.1))
	spawn_points.append(g + Vector3(10, 2, 8))
	pickup_points.append(g + Vector3(-8, 2, 6))

func _build_player() -> void:
	player = KinematicBody.new()
	player.set_script(load("res://player.gd"))
	player.main = self          # before add_child so _ready can use it
	add_child(player)
	player.global_transform.origin = Vector3(0, _ground_y(Vector3.ZERO).y + 1.0, 6)

func _build_ui() -> void:
	ui = CanvasLayer.new()
	ui.set_script(load("res://ui.gd"))
	ui.main = self
	add_child(ui)
	player.ui = ui
	ui.update_hp(player.hp, 100)
	ui.update_ammo(player.ammo, player.reserve, false)
	ui.update_score(0)
	ui.update_wave(0, 0)

func _build_audio() -> void:
	sounds = {
		"shot": psx.snd_shot(), "hit": psx.snd_hit(), "kill": psx.snd_kill(),
		"pickup": psx.snd_pickup(), "hurt": psx.snd_hurt(), "wave": psx.snd_wave(),
		"boom": psx.snd_boom(), "empty": psx.snd_empty(), "reload": psx.snd_reload(),
	}
	for i in range(8):
		var p := AudioStreamPlayer.new()
		add_child(p)
		audio_pool.append(p)

func play_sound(name: String, pitch := 1.0, db := 0.0) -> void:
	if not sounds.has(name):
		return
	var p: AudioStreamPlayer = audio_pool[audio_idx]
	audio_idx = (audio_idx + 1) % audio_pool.size()
	p.stream = sounds[name]
	p.pitch_scale = max(0.1, pitch)
	p.volume_db = db
	p.play()

# ------------------------------------------------------------- game flow

func start_game() -> void:
	if started or game_over:
		return
	started = true
	ui.hide_start()
	player.fire_cd = 0.35   # so the deploy click doesn't fire a round
	if OS.has_feature("web"):
		pass  # pointer lock attempt happens in player.try_lock on click
	else:
		player.try_lock()
	wave_state = "intermission"
	wave_t = 3.0
	ui.show_banner("DEFEND THE ZONE", 2.0)
	play_sound("wave", 1.0, -6.0)

func restart() -> void:
	get_tree().reload_current_scene()

func on_lock_lost() -> void:
	ui.set_drag_hint(false)
	ui.show_toast("CLICK TO RE-LOCK MOUSE")

func _process(dt: float) -> void:
	if smoke:
		_smoke_step()
	# crosshair spread follows ADS
	ui.crosshair_spread(4.0 + 4.0 * (1.0 - player.ads_t))
	# boundary warning
	var far := Vector2(player.global_transform.origin.x, player.global_transform.origin.z).length() > 175.0
	if far != warn_on:
		warn_on = far
		ui.warn(far)
	# wave director
	if not started or game_over:
		return
	if wave_state == "intermission":
		wave_t -= dt
		if wave_t <= 0.0:
			_start_wave()
	elif wave_state == "active":
		if spawn_queue.size() > 0:
			spawn_timer -= dt
			if spawn_timer <= 0.0:
				spawn_timer = 0.7
				_spawn_enemy(spawn_queue.pop_front())

func _start_wave() -> void:
	wave += 1
	wave_state = "active"
	spawn_timer = 0.3
	var grunts := min(4 + wave * 2, 14)
	var shooters := 0
	if wave >= 2:
		shooters = min(1 + (wave - 2) / 2, 6)
	var heavies := 0
	if wave >= 4:
		heavies = min(1 + (wave - 4) / 3, 3)
	spawn_queue.clear()
	for i in range(grunts): spawn_queue.append("grunt")
	for i in range(shooters): spawn_queue.append("shooter")
	for i in range(heavies): spawn_queue.append("heavy")
	spawn_queue.shuffle()
	ui.show_banner("WAVE " + str(wave) + " - " + str(spawn_queue.size()) + " HOSTILES", 2.5)
	ui.update_wave(wave, spawn_queue.size())
	play_sound("wave", 1.0 + float(wave) * 0.02, -6.0)
	_top_up_pickups()

func _spawn_enemy(kind: String) -> void:
	var pt := _pick_spawn_point()
	var e := KinematicBody.new()
	e.set_script(load("res://enemy.gd"))
	e.setup(ENEMY_TYPES[kind], self)
	add_child(e)
	e.global_transform.origin = pt
	enemies.append(e)
	ui.update_wave(wave, alive_count() + spawn_queue.size())

func _pick_spawn_point() -> Vector3:
	var best: Vector3 = spawn_points[0]
	var tries := 0
	while tries < 12:
		var c: Vector3 = spawn_points[rng.randi() % spawn_points.size()]
		var d: float = Vector3(c.x - player.global_transform.origin.x, 0, c.z - player.global_transform.origin.z).length()
		if d > 20.0 and d < 75.0:
			return c
		tries += 1
	return best

func alive_count() -> int:
	var n := 0
	for e in enemies:
		if is_instance_valid(e) and e.state != "dead":
			n += 1
	return n

func on_enemy_killed(e) -> void:
	# clean dead refs
	var keep := []
	for x in enemies:
		if is_instance_valid(x) and x != e:
			keep.append(x)
	enemies = keep

	player.streak += 1
	player.streak_t = 4.0
	var mult := max(1, player.streak)
	var pts: int = e.score * mult
	score += pts
	ui.update_score(score)
	var label: String = e.kind.to_upper() + " DOWN +" + str(pts)
	var col := Color(1.0, 0.85, 0.4)
	if mult >= 3:
		label = "STREAK x" + str(mult) + "!  " + label
		col = Color(1.0, 0.5, 0.2)
		ui.show_streak("STREAK x" + str(mult))
	ui.feed_line(label, col)
	play_sound("kill", rand_range(0.95, 1.05), -8.0)
	if e.kind == "heavy":
		play_sound("boom", 1.0, -4.0)
		ui.feed_line("HEAVY DROPPED LOOT", Color(0.5, 1.0, 0.5))
		_spawn_pickup("health", e.global_transform.origin + Vector3(1.5, 1.0, 0))
		_spawn_pickup("ammo", e.global_transform.origin + Vector3(-1.5, 1.0, 0))
	var remaining := alive_count() + spawn_queue.size()
	ui.update_wave(wave, remaining)
	if wave_state == "active" and remaining == 0:
		score += 250
		ui.update_score(score)
		ui.feed_line("WAVE CLEAR +250", Color(0.5, 1.0, 0.5))
		player.heal(15)
		wave_state = "intermission"
		wave_t = 6.0
		ui.show_banner("WAVE CLEAR - NEXT IN 6s", 2.5)

# ------------------------------------------------------------- pickups

func _top_up_pickups() -> void:
	var hp_n := 0
	var am_n := 0
	for pk in pickups:
		if is_instance_valid(pk) and pk.kind == "health": hp_n += 1
		elif is_instance_valid(pk): am_n += 1
	while hp_n < 3:
		var pt: Vector3 = pickup_points[rng.randi() % pickup_points.size()]
		_spawn_pickup("health", pt + Vector3(rand_range(-3, 3), 1.0, rand_range(-3, 3)))
		hp_n += 1
	while am_n < 3:
		var pt2: Vector3 = pickup_points[rng.randi() % pickup_points.size()]
		_spawn_pickup("ammo", pt2 + Vector3(rand_range(-3, 3), 1.0, rand_range(-3, 3)))
		am_n += 1

func _spawn_pickup(kind: String, pos: Vector3) -> void:
	var area := Area.new()
	area.collision_layer = 0
	area.collision_mask = 2
	area.set_script(load("res://pickup.gd"))
	var cs := CollisionShape.new()
	var s := SphereShape.new()
	s.radius = 0.9
	cs.shape = s
	area.add_child(cs)
	var color := Color(0.2, 0.9, 0.3) if kind == "health" else Color(0.95, 0.8, 0.2)
	var mi := MeshInstance.new()
	mi.mesh = psx.box_mesh(Vector3(0.55, 0.55, 0.55), color)
	mi.material_override = psx.mat(color)
	area.add_child(mi)
	var beam := MeshInstance.new()
	beam.mesh = psx.box_mesh(Vector3(0.08, 2.0, 0.08), color)
	beam.material_override = psx.mat(color)
	beam.translation = Vector3(0, 0.9, 0)
	area.add_child(beam)
	area.kind = kind
	add_child(area)
	area.global_transform.origin = pos + Vector3(0, 1.0, 0)
	pickups.append(area)

# ------------------------------------------------------------- fx

func spawn_tracer(a: Vector3, b: Vector3) -> void:
	var mid := (a + b) * 0.5
	var length := max(0.1, a.distance_to(b))
	var t := MeshInstance.new()
	t.mesh = psx.box_mesh(Vector3(0.04, 0.04, 1.0), Color(1.0, 0.9, 0.5))
	t.material_override = psx.mat(Color(1.0, 0.9, 0.5))
	add_child(t)
	t.global_transform.origin = mid
	if length > 0.5:
		t.look_at(b, Vector3.UP)
	t.scale = Vector3(1, 1, length)
	get_tree().create_timer(0.07).connect("timeout", t, "queue_free")

# ------------------------------------------------------------- smoke test

func _smoke_step() -> void:
	smoke_frame += 1
	if smoke_step == 0 and smoke_frame >= 5:
		smoke_step = 1
		print("SMOKE: frame ", smoke_frame, " start overlay shown")
		_smoke_shot("a_start")
	if smoke_step == 1 and smoke_frame >= 10:
		smoke_step = 2
		start_game()
		wave_t = 0.6
		player.pitch = -0.22
		player.yaw = 0.0
		print("SMOKE: started, player at ", player.global_transform.origin)
	if smoke_step == 2 and smoke_frame >= 30:
		smoke_step = 3
		for i in range(3):
			var e := KinematicBody.new()
			e.set_script(load("res://enemy.gd"))
			e.setup(ENEMY_TYPES["grunt"], self)
			add_child(e)
			e.global_transform.origin = player.global_transform.origin + Vector3(rand_range(-4, 4), 1.0, -9.0)
			enemies.append(e)
		var h := KinematicBody.new()
		h.set_script(load("res://enemy.gd"))
		h.setup(ENEMY_TYPES["heavy"], self)
		add_child(h)
		h.global_transform.origin = player.global_transform.origin + Vector3(6, 1.0, -14.0)
		enemies.append(h)
		# one grunt dead ahead so the test shots connect
		var t0 := KinematicBody.new()
		t0.set_script(load("res://enemy.gd"))
		t0.setup(ENEMY_TYPES["grunt"], self)
		add_child(t0)
		t0.global_transform.origin = player.global_transform.origin + Vector3(0, 0.2, -8.0)
		enemies.append(t0)
		# player ammo top-up so the test can fire freely
		player.ammo = 30
		player.reserve = 240
		print("SMOKE: spawned ", enemies.size(), " enemies")
	if smoke_step == 3 and smoke_frame >= 60:
		smoke_step = 4
		player.yaw = 0.0
		player.pitch = -0.22
		for i in range(12):
			player.shoot()
		# deterministic kill path check
		for e in enemies:
			if is_instance_valid(e) and e.state != "dead":
				e.take_damage(60.0, Vector3.FORWARD)
				break
		print("SMOKE: fired 12 shots, enemies alive=", alive_count(), " score=", score, " wave=", wave)
	if smoke_step == 4 and smoke_frame >= 64:
		smoke_step = 5
		_smoke_shot("b_combat")
		# feed + streak + pickups + player damage
		ui.feed_line("GRUNT DOWN +100", Color(1.0, 0.85, 0.4))
		ui.show_streak("STREAK x3")
		ui.show_toast("+35 HEALTH")
		_spawn_pickup("health", player.global_transform.origin + Vector3(2, 1, -3))
		_spawn_pickup("ammo", player.global_transform.origin + Vector3(-2, 1, -3))
		player.take_damage(30)
	if smoke_step == 5 and smoke_frame >= 240:
		smoke_step = 6
		_smoke_shot("c_hud")
		player.take_damage(999)
		print("SMOKE: death triggered, game_over=", game_over)
	if smoke_step == 6 and smoke_frame >= 248:
		smoke_step = 7
		_smoke_shot("d_death")
	if smoke_step == 7 and smoke_frame >= 256:
		print("SMOKE_OK score=", score, " wave=", wave, " game_over=", game_over, " pickups=", pickups.size())
		get_tree().quit(0)

func _smoke_shot(name: String) -> void:
	if not smoke_shots:
		return
	var img := get_viewport().get_texture().get_data()
	if img == null or img.is_empty():
		print("SMOKE: shot ", name, " empty")
		return
	img.flip_y()
	var dir := Directory.new()
	dir.make_dir_recursive(smoke_shots_dir)
	img.save_png(smoke_shots_dir + "/" + name + ".png")
	print("SMOKE: saved ", name)

