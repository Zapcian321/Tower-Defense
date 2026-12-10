extends Reference
class_name PSX
# Shared helpers: PS1-style materials, procedural meshes, terrain generation
# and tiny synthesized sound effects. All geometry is code-generated so the
# exported build stays minimal (no imported assets).

const MIX_RATE := 22050

const C_GRASS_A := Color(0.29, 0.45, 0.23)
const C_GRASS_B := Color(0.19, 0.35, 0.17)
const C_DIRT := Color(0.50, 0.39, 0.25)
const C_ROCK := Color(0.55, 0.53, 0.60)

var shader_res: Shader
var _mat_cache := {}

func _init() -> void:
	shader_res = load("res://psx.shader")

# Material factory (cached per color + flash tolerance).
func mat(color: Color) -> ShaderMaterial:
	var key := str(color)
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := ShaderMaterial.new()
	m.shader = shader_res
	m.set_shader_param("albedo", color)
	_mat_cache[key] = m
	return m

# Own material copy for things that flash when hit (enemies).
func mat_flash(color: Color) -> ShaderMaterial:
	var m: ShaderMaterial = mat(color).duplicate()
	return m

# ------------------------------------------------------------- mesh helpers

func box_mesh(size: Vector3, color: Color) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := size * 0.5
	# 6 faces of a box, flat normals, one material color.
	var faces := [
		# normal, four corners (CCW seen from outside; Godot front faces are
		# CLOCKWISE, so the emit order below reverses every triangle)
		[Vector3(0, 0, 1), Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)],
		[Vector3(0, 0, -1), Vector3(h.x, -h.y, -h.z), Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z)],
		[Vector3(1, 0, 0), Vector3(h.x, -h.y, h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z)],
		[Vector3(-1, 0, 0), Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, -h.y, h.z), Vector3(-h.x, h.y, h.z), Vector3(-h.x, h.y, -h.z)],
		[Vector3(0, 1, 0), Vector3(-h.x, h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z)],
		[Vector3(0, -1, 0), Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z)],
	]
	for f in faces:
		var n: Vector3 = f[0]
		# Reversed quad index order -> clockwise triangles from outside = front.
		for i in [0, 2, 1, 0, 3, 2]:
			st.add_normal(n)
			st.add_color(color)
			st.add_vertex(f[i + 1])
	return st.commit()

func quad_mesh(size: Vector2, color: Color) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := size * 0.5
	# Corners are CCW from +Z; emit reversed so the front faces +Z.
	for i in [0, 2, 1, 0, 3, 2]:
		st.add_normal(Vector3(0, 0, 1))
		st.add_color(color)
		st.add_vertex([Vector3(-h.x, -h.y, 0), Vector3(h.x, -h.y, 0), Vector3(h.x, h.y, 0), Vector3(-h.x, h.y, 0)][i])
	return st.commit()

# Chunky sphere used for rocks (radial_segments/rings kept tiny on purpose).
func rock_mesh(color: Color, segments := 6, rings := 3) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ring_pts := []
	for r in range(rings + 1):
		var phi := PI * float(r) / float(rings)
		var y := cos(phi)
		var rr := sin(phi)
		var row := []
		for s in range(segments + 1):
			var th := TAU * float(s) / float(segments)
			row.append(Vector3(cos(th) * rr, y, sin(th) * rr))
		ring_pts.append(row)
	for r in range(rings):
		for s in range(segments):
			var a: Vector3 = ring_pts[r][s]
			var b: Vector3 = ring_pts[r][s + 1]
			var c: Vector3 = ring_pts[r + 1][s]
			var d: Vector3 = ring_pts[r + 1][s + 1]
			var n := (a + b + c + d) * 0.25
			# Godot front faces are CLOCKWISE seen from outside. All triangles
			# below are emitted so their right-hand normal points inward,
			# which makes the outward side clockwise = front.
			if r == 0:
				tri(st, n, a, c, d, color)
			elif r == rings - 1:
				tri(st, n, a, c, b, color)
			else:
				tri(st, n, a, c, d, color)
				tri(st, n, a, d, b, color)
	return st.commit()

func tri(st: SurfaceTool, n: Vector3, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	st.add_normal(n.normalized())
	st.add_color(color)
	st.add_vertex(a)
	st.add_normal(n.normalized())
	st.add_color(color)
	st.add_vertex(b)
	st.add_normal(n.normalized())
	st.add_color(color)
	st.add_vertex(c)

# ------------------------------------------------------------- terrain

# Generates a flat-shaded heightfield mesh over size x size with n quads.
# Returns {mesh: ArrayMesh, faces: PoolVector3Array} (faces -> trimesh collision).
func terrain(noise: OpenSimplexNoise, size: float, n: int, amp: float) -> Dictionary:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var face_list := []   # regular Array passes by reference into emit_face
	var step := size / float(n)
	var half := size * 0.5
	for iz in range(n):
		for ix in range(n):
			var x0 := -half + ix * step
			var z0 := -half + iz * step
			var x1 := x0 + step
			var z1 := z0 + step
			var p00 := Vector3(x0, height_at(noise, x0, z0, amp, size), z0)
			var p10 := Vector3(x1, height_at(noise, x1, z0, amp, size), z0)
			var p01 := Vector3(x0, height_at(noise, x0, z1, amp, size), z1)
			var p11 := Vector3(x1, height_at(noise, x1, z1, amp, size), z1)
			# Two triangles per quad, alternating the split for a diamond pattern.
			if (ix + iz) % 2 == 0:
				emit_face(st, face_list, p00, p01, p11, noise, amp)
				emit_face(st, face_list, p00, p11, p10, noise, amp)
			else:
				emit_face(st, face_list, p00, p01, p10, noise, amp)
				emit_face(st, face_list, p10, p01, p11, noise, amp)
	var faces := PoolVector3Array()
	for v in face_list:
		faces.append(v)
	return {"mesh": st.commit(), "faces": faces}

func emit_face(st: SurfaceTool, face_list: Array, a: Vector3, b: Vector3, c: Vector3, noise: OpenSimplexNoise, amp: float) -> void:
	face_list.append(a); face_list.append(b); face_list.append(c)
	var n := (b - a).cross(c - a)
	if n.length() < 0.0001:
		n = Vector3(0, 1, 0)
	n = n.normalized()
	var center := (a + b + c) / 3.0
	var color := Color(0.2, 0.35, 0.18)
	var slope := 1.0 - n.y
	var hmix := clamp((center.y + 2.0) / (amp * 0.9 + 2.0), 0.0, 1.0)
	var patch := 0.5 + 0.5 * noise.get_noise_2d(center.x * 0.13 + 500.0, center.z * 0.13 - 500.0)
	color = C_GRASS_A.linear_interpolate(C_GRASS_B, patch)
	if hmix > 0.62:
		color = color.linear_interpolate(C_ROCK, clamp((hmix - 0.62) / 0.3, 0.0, 1.0))
	if slope > 0.24:
		color = color.linear_interpolate(C_ROCK, clamp((slope - 0.24) / 0.4, 0.0, 1.0))
	var dist_center := Vector2(center.x, center.z).length()
	if dist_center < 26.0:
		color = color.linear_interpolate(C_DIRT, clamp((26.0 - dist_center) / 14.0, 0.0, 1.0))
	# Godot front faces are CLOCKWISE seen from outside, so ground triangles
	# are emitted in reversed order; the stored normal still points up for
	# lighting (slope/rock blending below relies on n.y).
	for v in [a, c, b]:
		st.add_normal(n)
		st.add_color(color)
		st.add_vertex(v)

func height_at(noise: OpenSimplexNoise, x: float, z: float, amp: float, size: float) -> float:
	var h := noise.get_noise_2d(x, z) * amp
	h += noise.get_noise_2d(x * 0.31 + 900.0, z * 0.31 - 900.0) * amp * 0.35
	# Rolling rim so the far edge rises and hides the world border.
	var d := Vector2(x, z).length() / (size * 0.5)
	if d > 0.72:
		h += (d - 0.72) * 60.0
	# Flatten the central spawn plaza.
	var r := Vector2(x, z).length()
	if r < 30.0:
		var t := clamp(r / 30.0, 0.0, 1.0)
		var flat := 0.6
		h = lerp(flat, h, t * t)
	return h

# ------------------------------------------------------------- tiny sound synth

func _render(dur: float, fn: FuncRef, fade_power := 2.0) -> AudioStreamSample:
	var cnt := int(dur * MIX_RATE)
	var buf := PoolRealArray()
	buf.resize(cnt)
	for i in range(cnt):
		var t := float(i) / MIX_RATE
		var env := pow(1.0 - float(i) / cnt, fade_power)
		var val: float = fn.call_funcv([t, env])
		buf[i] = clamp(val, -1.0, 1.0)
	return to_wav(buf)

func to_wav(buf: PoolRealArray) -> AudioStreamSample:
	var wav := AudioStreamSample.new()
	wav.format = AudioStreamSample.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	var bytes := PoolByteArray()
	bytes.resize(buf.size() * 2)
	for i in range(buf.size()):
		var v := int(clamp(buf[i], -1.0, 1.0) * 32767.0)
		bytes[i * 2] = v & 0xFF
		bytes[i * 2 + 1] = (v >> 8) & 0xFF
	wav.data = bytes
	return wav

func snd_shot() -> AudioStreamSample:
	var cnt := int(0.11 * MIX_RATE)
	var buf := PoolRealArray()
	buf.resize(cnt)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in range(cnt):
		var t := float(i) / MIX_RATE
		var env := pow(1.0 - float(i) / cnt, 3.0)
		var noise := rng.randf_range(-1.0, 1.0) * 0.9
		var thump := sin(TAU * 90.0 * t * (1.0 - t * 3.0)) * 0.7
		buf[i] = (noise * 0.8 + thump) * env
	return to_wav(buf)

func snd_hit() -> AudioStreamSample:
	return _render(0.05, funcref(self, "_hit_wave"), 1.2)

func _hit_wave(t: float, env: float) -> float:
	return signf(sin(TAU * 880.0 * t)) * 0.5 * env

func snd_kill() -> AudioStreamSample:
	var cnt := int(0.18 * MIX_RATE)
	var buf := PoolRealArray()
	buf.resize(cnt)
	for i in range(cnt):
		var t := float(i) / MIX_RATE
		var f := 660.0 if t < 0.09 else 990.0
		buf[i] = sin(TAU * f * t) * 0.5 * pow(1.0 - t / 0.18, 1.5)
	return to_wav(buf)

func snd_pickup() -> AudioStreamSample:
	var cnt := int(0.28 * MIX_RATE)
	var buf := PoolRealArray()
	buf.resize(cnt)
	for i in range(cnt):
		var t := float(i) / MIX_RATE
		var f := 440.0 if t < 0.14 else 880.0
		buf[i] = sin(TAU * f * t) * 0.4 * (1.0 - t / 0.28)
	return to_wav(buf)

func snd_hurt() -> AudioStreamSample:
	return _render(0.16, funcref(self, "_hurt_wave"), 1.4)

func _hurt_wave(t: float, env: float) -> float:
	return (fmod(t * 110.0, 1.0) * 2.0 - 1.0) * 0.6 * env

func snd_wave() -> AudioStreamSample:
	var cnt := int(0.55 * MIX_RATE)
	var buf := PoolRealArray()
	buf.resize(cnt)
	for i in range(cnt):
		var t := float(i) / MIX_RATE
		var f := 392.0
		if t > 0.36: f = 587.0
		elif t > 0.18: f = 494.0
		buf[i] = sin(TAU * f * t) * 0.4 * (1.0 - t / 0.55)
	return to_wav(buf)

func snd_boom() -> AudioStreamSample:
	var cnt := int(0.5 * MIX_RATE)
	var buf := PoolRealArray()
	buf.resize(cnt)
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for i in range(cnt):
		var t := float(i) / MIX_RATE
		var env := pow(1.0 - t / 0.5, 2.0)
		buf[i] = (rng.randf_range(-1.0, 1.0) * 0.5 + sin(TAU * 55.0 * t) * 0.7) * env
	return to_wav(buf)

func snd_empty() -> AudioStreamSample:
	var cnt := int(0.04 * MIX_RATE)
	var buf := PoolRealArray()
	buf.resize(cnt)
	for i in range(cnt):
		var t := float(i) / MIX_RATE
		buf[i] = signf(sin(TAU * 1200.0 * t)) * 0.3 * (1.0 - t / 0.04)
	return to_wav(buf)

func snd_reload() -> AudioStreamSample:
	var cnt := int(0.3 * MIX_RATE)
	var buf := PoolRealArray()
	buf.resize(cnt)
	for i in range(cnt):
		var t := float(i) / MIX_RATE
		var s := 0.0
		if t < 0.08 or (t > 0.18 and t < 0.26):
			s = signf(sin(TAU * 500.0 * t)) * 0.4
		buf[i] = s * (1.0 - t / 0.3)
	return to_wav(buf)

static func signf(v: float) -> float:
	if v >= 0.0:
		return 1.0
	return -1.0
