extends KinematicBody
# First-person player: WASD + mouse look (pointer lock when available, drag
# fallback inside Google Sites iframes), hitscan rifle, ADS, recoil, health.

const GRAVITY := 15.0
const JUMP_VEL := 5.6
const WALK_SPEED := 7.0
const SPRINT_SPEED := 10.5
const MOUSE_SENS := 0.0022
const FOV_HIP := 62.0
const FOV_ADS := 36.0
const FIRE_INTERVAL := 0.13
const MAG_SIZE := 30
const RELOAD_TIME := 1.6
const DAMAGE := 25.0
const MAX_HP := 100

var main: Node
var ui: CanvasLayer

var yaw := 0.0
var pitch := 0.0
var vel := Vector3.ZERO
var hp := MAX_HP
var ammo := MAG_SIZE
var reserve := 120
var reloading := false
var reload_left := 0.0
var fire_cd := 0.0
var firing := false
var ads := false
var ads_t := 0.0
var recoil := 0.0
var shake := 0.0
var alive := true
var drag_mode := false        # pointer lock unavailable (iframe) -> hold LMB to look
var lock_pending := false
var was_locked := false
var mouse_held := false
var streak := 0
var streak_t := 0.0

var cam: Camera
var gun_root: Spatial
var gun_body: MeshInstance
var flash_quad: MeshInstance
var flash_t := 0.0

func _ready() -> void:
	add_to_group("player")
	collision_layer = 2
	collision_mask = 1 | 4
	var cs := CollisionShape.new()
	var cap := CapsuleShape.new()
	cap.radius = 0.4
	cap.height = 1.7
	cs.shape = cap
	cs.translation = Vector3(0, 0.85, 0)
	add_child(cs)

	cam = Camera.new()
	cam.current = true
	cam.fov = FOV_HIP
	cam.translation = Vector3(0, 1.62, 0)
	add_child(cam)

	# Blocky PS1 viewmodel: receiver, barrel, grip, all one material each.
	gun_root = Spatial.new()
	cam.add_child(gun_root)
	var psx: Reference = main.psx
	gun_body = MeshInstance.new()
	gun_body.mesh = psx.box_mesh(Vector3(0.09, 0.13, 0.42), Color(0.30, 0.32, 0.38))
	gun_body.material_override = psx.mat(Color(0.30, 0.32, 0.38))
	gun_root.add_child(gun_body)
	var barrel := MeshInstance.new()
	barrel.mesh = psx.box_mesh(Vector3(0.05, 0.05, 0.34), Color(0.22, 0.24, 0.28))
	barrel.material_override = psx.mat(Color(0.22, 0.24, 0.28))
	barrel.translation = Vector3(0, 0.03, -0.36)
	gun_root.add_child(barrel)
	var grip := MeshInstance.new()
	grip.mesh = psx.box_mesh(Vector3(0.07, 0.16, 0.09), Color(0.20, 0.18, 0.15))
	grip.material_override = psx.mat(Color(0.20, 0.18, 0.15))
	grip.translation = Vector3(0, -0.14, 0.12)
	grip.rotation_degrees.x = 12
	gun_root.add_child(grip)

	flash_quad = MeshInstance.new()
	flash_quad.mesh = psx.quad_mesh(Vector2(0.22, 0.22), Color(1.0, 0.9, 0.5))
	flash_quad.material_override = psx.mat(Color(1.0, 0.9, 0.5))
	flash_quad.translation = Vector3(0, 0.03, -0.58)
	flash_quad.visible = false
	gun_root.add_child(flash_quad)

	# PS1 viewmodels sat small in the lower-right corner.
	gun_root.scale = Vector3(0.55, 0.55, 0.55)
	gun_root.translation = Vector3(0.19, -0.16, -0.42)

func _unhandled_input(event: InputEvent) -> void:
	if not alive or main.paused:
		return
	if event is InputEventMouseButton:
		if event.button_index == BUTTON_LEFT:
			mouse_held = event.pressed
			if event.pressed and not main.game_over and not main.started:
				main.start_game()
			elif event.pressed and main.game_over:
				main.restart()
			elif event.pressed and not main.game_over:
				try_lock()
		elif event.button_index == BUTTON_RIGHT:
			ads = event.pressed
	elif event is InputEventMouseMotion:
		var locked := Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED
		var do_look := locked or (drag_mode and mouse_held)
		if do_look:
			var s := MOUSE_SENS * (0.6 if ads else 1.0)
			yaw -= event.relative.x * s
			pitch -= event.relative.y * s
			pitch = clamp(pitch, -1.35, 1.35)

# Click-to-play: ask for pointer lock; if the browser (iframe) refuses, fall
# back to hold-left-button drag look.
func try_lock() -> void:
	if drag_mode or lock_pending or main.game_over or not main.started:
		return
	if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		return
	lock_pending = true
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	yield(main.get_tree().create_timer(0.25), "timeout")
	lock_pending = false
	if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		was_locked = true
		ui.set_drag_hint(false)
	else:
		drag_mode = true
		ui.set_drag_hint(true)

func _physics_process(dt: float) -> void:
	if not alive:
		return
	if Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED and was_locked:
		was_locked = false
		main.on_lock_lost()

	# movement
	var input_vec := Vector2.ZERO
	if Input.is_key_pressed(KEY_W): input_vec.y += 1
	if Input.is_key_pressed(KEY_S): input_vec.y -= 1
	if Input.is_key_pressed(KEY_A): input_vec.x -= 1
	if Input.is_key_pressed(KEY_D): input_vec.x += 1
	# Arrow keys: alternative turning when the mouse cannot lock (iframes).
	if Input.is_key_pressed(KEY_LEFT): yaw += 1.8 * dt
	if Input.is_key_pressed(KEY_RIGHT): yaw -= 1.8 * dt
	if Input.is_key_pressed(KEY_UP): pitch = clamp(pitch + 1.2 * dt, -1.35, 1.35)
	if Input.is_key_pressed(KEY_DOWN): pitch = clamp(pitch - 1.2 * dt, -1.35, 1.35)

	var sprint := Input.is_key_pressed(KEY_SHIFT) and input_vec.y > 0 and not ads
	var speed := SPRINT_SPEED if sprint else WALK_SPEED
	if ads:
		speed *= 0.55
	var fwd := -transform.basis.z
	var right := transform.basis.x
	var dir := (fwd * input_vec.y + right * input_vec.x)
	dir.y = 0
	if dir.length() > 1.0:
		dir = dir.normalized()
	vel.x = dir.x * speed
	vel.z = dir.z * speed
	vel.y -= GRAVITY * dt
	if Input.is_key_pressed(KEY_SPACE) and is_on_floor():
		vel.y = JUMP_VEL
	vel = move_and_slide(vel, Vector3.UP)

	# keep inside the world
	var p := global_transform.origin
	if Vector2(p.x, p.z).length() > 188.0:
		var c := Vector2(p.x, p.z).normalized() * 188.0
		global_transform.origin = Vector3(c.x, p.y, c.y)

	# timers
	fire_cd -= dt
	streak_t -= dt
	if streak_t <= 0.0 and streak > 0:
		streak = 0
	if reloading:
		reload_left -= dt
		if reload_left <= 0.0:
			var need := MAG_SIZE - ammo
			var take := min(need, reserve)
			ammo += take
			reserve -= take
			reloading = false
			ui.update_ammo(ammo, reserve, false)

	# shooting: hold LMB (also the drag-look button) or tap
	firing = mouse_held
	if firing and fire_cd <= 0.0 and not reloading and not main.game_over and main.started:
		if ammo > 0:
			shoot()
		else:
			main.play_sound("empty", 0.0, -6.0)
			fire_cd = 0.25
			start_reload()

	# ADS blend, recoil recovery, camera shake, muzzle flash
	ads_t = clamp(ads_t + (dt * 7.0 if ads else -dt * 7.0), 0.0, 1.0)
	cam.fov = lerp(FOV_HIP, FOV_ADS, ads_t)
	recoil = lerp(recoil, 0.0, min(1.0, dt * 9.0))
	shake = lerp(shake, 0.0, min(1.0, dt * 6.0))
	var rp := clamp(pitch + recoil + rand_range(-shake, shake), -1.5, 1.5)
	cam.rotation_degrees = Vector3(rad2deg(rp), 0, 0)
	rotation_degrees.y = rad2deg(yaw)
	flash_t -= dt
	flash_quad.visible = flash_t > 0.0
	# viewmodel: hip -> ADS centering + fire kick
	var target := Vector3(0.19, -0.16, -0.42).linear_interpolate(Vector3(0.0, -0.13, -0.34), ads_t)
	if fire_cd > FIRE_INTERVAL - 0.06:
		target.z += 0.03
	gun_root.translation = gun_root.translation.linear_interpolate(target, min(1.0, dt * 14.0))

func shoot() -> void:
	ammo -= 1
	fire_cd = FIRE_INTERVAL
	recoil += 0.012
	shake = 0.004
	flash_t = 0.05
	main.play_sound("shot", rand_range(0.9, 1.1), -8.0)
	ui.update_ammo(ammo, reserve, reloading)
	ui.pulse_crosshair()

	var spread_deg := 1.2 * (1.0 - ads_t) + 0.25 * ads_t
	var origin := cam.global_transform.origin
	var dir := -cam.global_transform.basis.z
	dir = (dir + cam.global_transform.basis.x * rand_range(-spread_deg, spread_deg) * 0.017 \
			+ cam.global_transform.basis.y * rand_range(-spread_deg, spread_deg) * 0.017).normalized()
	var to := origin + dir * 120.0
	var space := get_world().direct_space_state
	var res := space.intersect_ray(origin, to, [get_rid()], 1 | 4)
	var hit_to := to
	if res.has("collider"):
		hit_to = res["position"]
		var body = res["collider"]
		if body.is_in_group("enemies") and body.has_method("take_damage"):
			body.take_damage(DAMAGE, dir)
			ui.hitmarker()
			main.play_sound("hit", rand_range(0.95, 1.05), -10.0)
	main.spawn_tracer(gun_root.global_transform.origin + Vector3(0, 0.03, 0), hit_to)
	if ammo == 0:
		start_reload()

func start_reload() -> void:
	if reloading or reserve <= 0 or ammo == MAG_SIZE:
		return
	reloading = true
	reload_left = RELOAD_TIME
	main.play_sound("reload", 1.0, -6.0)
	ui.update_ammo(ammo, reserve, true)

func take_damage(d: float) -> void:
	if not alive:
		return
	hp = max(0, hp - int(d))
	shake = 0.02
	main.play_sound("hurt", rand_range(0.9, 1.1), -6.0)
	ui.update_hp(hp, MAX_HP)
	ui.damage_flash()
	if hp <= 0:
		die()

func heal(amount: int) -> void:
	hp = min(MAX_HP, hp + amount)
	ui.update_hp(hp, MAX_HP)

func add_ammo(amount: int) -> void:
	reserve += amount
	ui.update_ammo(ammo, reserve, reloading)

func die() -> void:
	alive = false
	main.game_over = true
	if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	ui.show_death(main.wave, main.score)
