extends KinematicBody
# Enemy: grunt (melee rusher), shooter (ranged), heavy (big tanky bruiser).
# Simple state machine: spawn-in -> chase -> attack -> die (sink and free).

const GRAVITY := 14.0

var main: Node
var kind := "grunt"
var hp := 50
var speed := 4.2
var melee_dmg := 10.0
var score := 100
var body_color := Color(0.55, 0.25, 0.15)
var eye_color := Color(1.0, 0.3, 0.1)
var scale_f := 1.0
var ranged := false

var alive := true
var state := "spawn"
var state_t := 0.6
var attack_cd := 0.0
var fire_cd := 0.0
var vel := Vector3.ZERO
var flash_t := 0.0
var sink_t := 0.0
var target: KinematicBody

var mat_own: ShaderMaterial
var torso: MeshInstance
var head: MeshInstance
var eye: MeshInstance

func setup(cfg: Dictionary, m: Node) -> void:
	main = m
	kind = cfg["kind"]
	hp = cfg["hp"]
	speed = cfg["speed"]
	melee_dmg = cfg["dmg"]
	score = cfg["score"]
	body_color = cfg["color"]
	eye_color = cfg["eye"]
	scale_f = cfg["scale"]
	ranged = cfg["ranged"]

func _ready() -> void:
	add_to_group("enemies")
	collision_layer = 4
	collision_mask = 1 | 2 | 4
	var psx: Reference = main.psx
	mat_own = psx.mat_flash(body_color)

	var cs := CollisionShape.new()
	var cap := CapsuleShape.new()
	cap.radius = 0.42 * scale_f
	cap.height = 1.5 * scale_f
	cs.shape = cap
	cs.translation = Vector3(0, 0.75 * scale_f, 0)
	add_child(cs)

	torso = MeshInstance.new()
	torso.mesh = psx.box_mesh(Vector3(0.8, 0.9, 0.5) * scale_f, body_color)
	torso.material_override = mat_own
	torso.translation = Vector3(0, 0.95 * scale_f, 0)
	add_child(torso)

	head = MeshInstance.new()
	head.mesh = psx.box_mesh(Vector3(0.45, 0.4, 0.45) * scale_f, body_color)
	head.material_override = mat_own
	head.translation = Vector3(0, 1.62 * scale_f, 0)
	add_child(head)

	eye = MeshInstance.new()
	eye.mesh = psx.box_mesh(Vector3(0.38, 0.09, 0.05) * scale_f, eye_color)
	eye.material_override = psx.mat(eye_color)
	eye.translation = Vector3(0, 1.62 * scale_f, -0.26 * scale_f)
	add_child(eye)

	# arms
	var arm_l := MeshInstance.new()
	arm_l.mesh = psx.box_mesh(Vector3(0.16, 0.7, 0.16) * scale_f, body_color)
	arm_l.material_override = mat_own
	arm_l.translation = Vector3(-0.5 * scale_f, 1.05 * scale_f, 0)
	add_child(arm_l)
	var arm_r := MeshInstance.new()
	arm_r.mesh = psx.box_mesh(Vector3(0.16, 0.7, 0.16) * scale_f, body_color)
	arm_r.material_override = mat_own
	arm_r.translation = Vector3(0.5 * scale_f, 1.05 * scale_f, 0)
	add_child(arm_r)
	if ranged or kind == "heavy":
		var gun := MeshInstance.new()
		gun.mesh = psx.box_mesh(Vector3(0.12, 0.12, 0.5) * scale_f, Color(0.2, 0.2, 0.22))
		gun.material_override = psx.mat(Color(0.2, 0.2, 0.22))
		gun.translation = Vector3(0.5 * scale_f, 1.1 * scale_f, -0.3 * scale_f)
		add_child(gun)

	# spawn-in effect
	scale = Vector3(0.1, 0.1, 0.1)
	target = main.player

func _physics_process(dt: float) -> void:
	if main.game_over:
		return
	if state == "dead":
		sink_t += dt
		global_transform.origin -= Vector3(0, dt * 1.6, 0)
		if sink_t > 0.9:
			queue_free()
		return
	if state == "spawn":
		state_t -= dt
		var s := clamp(1.0 - state_t / 0.6, 0.1, 1.0)
		scale = Vector3(s, s, s)
		if state_t <= 0.0:
			state = "chase"
			scale = Vector3(1, 1, 1)
		return

	attack_cd -= dt
	flash_t -= dt
	mat_own.set_shader_param("flash", 0.9 if flash_t > 0.0 else 0.0)

	if not is_instance_valid(target) or not target.alive:
		return
	var to_p: Vector3 = target.global_transform.origin - global_transform.origin
	var dist := Vector2(to_p.x, to_p.z).length()

	# face the player
	var look := target.global_transform.origin
	look.y = global_transform.origin.y
	if look.distance_to(global_transform.origin) > 0.01:
		look_at(look, Vector3.UP)

	var move := Vector3.ZERO
	if ranged:
		if dist > 20.0:
			move = Vector3(to_p.x, 0, to_p.z).normalized() * speed
		elif dist < 12.0:
			move = Vector3(to_p.x, 0, to_p.z).normalized() * -speed * 0.8
		fire_cd -= dt
		if dist < 26.0 and fire_cd <= 0.0:
			fire_cd = rand_range(1.5, 2.2)
			shoot_at_player()
	else:
		move = Vector3(to_p.x, 0, to_p.z).normalized() * speed
		if dist < 2.0 * scale_f + 0.5 and attack_cd <= 0.0:
			attack_cd = 1.0
			state = "attack"
			state_t = 0.35

	# separation from other enemies
	for e in main.enemies:
		if e == self or not is_instance_valid(e) or e.state == "dead":
			continue
		var d: Vector3 = global_transform.origin - e.global_transform.origin
		d.y = 0
		var l := d.length()
		if l > 0.01 and l < 1.6 * scale_f:
			move += d / l * 2.4

	if state == "attack":
		state_t -= dt
		move = Vector3.ZERO
		if state_t <= 0.0:
			state = "chase"
			var d2: Vector3 = target.global_transform.origin - global_transform.origin
			d2.y = 0
			if d2.length() < 2.4 * scale_f + 0.6:
				target.take_damage(melee_dmg)
				main.play_sound("boom", rand_range(1.2, 1.4), -18.0)

	vel.y -= GRAVITY * dt
	vel.x = move.x
	vel.z = move.z
	vel = move_and_slide(vel, Vector3.UP)

func shoot_at_player() -> void:
	if not is_instance_valid(target):
		return
	var b := Area.new()
	b.collision_layer = 0
	b.collision_mask = 1 | 2
	b.set_script(load("res://bullet.gd"))
	var cs := CollisionShape.new()
	var s := SphereShape.new()
	s.radius = 0.22
	cs.shape = s
	b.add_child(cs)
	var mesh := MeshInstance.new()
	mesh.mesh = main.psx.box_mesh(Vector3(0.22, 0.22, 0.22), Color(1.0, 0.35, 0.2))
	mesh.material_override = main.psx.mat(Color(1.0, 0.35, 0.2))
	b.add_child(mesh)
	var muzzle := global_transform.origin + Vector3(0, 1.2 * scale_f, 0) - global_transform.basis.z * 0.7 * scale_f
	main.get_tree().root.add_child(b)
	b.global_transform.origin = muzzle
	var aim: Vector3 = target.global_transform.origin + Vector3(0, 1.2, 0) - muzzle
	aim = aim.normalized()
	aim += Vector3(rand_range(-0.04, 0.04), rand_range(-0.02, 0.02), rand_range(-0.04, 0.04))
	b.velocity = aim.normalized() * 17.0
	b.dmg = 8.0
	b.friendly = false
	main.play_sound("shot", 0.7, -14.0)

func take_damage(d: float, dir: Vector3) -> void:
	if state == "dead" or not alive:
		return
	hp -= d
	flash_t = 0.08
	if hp <= 0:
		die()

func die() -> void:
	alive = false
	state = "dead"
	collision_layer = 0
	collision_mask = 0
	eye.visible = false
	main.on_enemy_killed(self)
