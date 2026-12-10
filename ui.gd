extends CanvasLayer
# All HUD/menus, built in code for the 640x360 internal resolution.

var main: Node
var font_small: DynamicFont
var font_mid: DynamicFont
var font_big: DynamicFont
var font_huge: DynamicFont

var root: Control
var cross: Control  # crosshair.gd
var hp_fill: ColorRect
var hp_label: Label
var ammo_label: Label
var score_label: Label
var wave_label: Label
var enemies_label: Label
var feed: VBoxContainer
var banner: Label
var streak_popup: Label
var vignette: ColorRect
var toast: Label
var drag_hint: Label
var warn_label: Label
var start_overlay: Control
var death_overlay: Control
var death_stats: Label
var fps_note: Label

var feed_entries := []

func _ready() -> void:
	_build_fonts()
	root = Control.new()
	root.anchor_right = 1.0
	root.anchor_bottom = 1.0
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# --- HUD ---
	cross = Control.new()
	cross.set_script(load("res://crosshair.gd"))
	cross.anchor_left = 0.5
	cross.anchor_top = 0.5
	cross.anchor_right = 0.5
	cross.anchor_bottom = 0.5
	cross.rect_min_size = Vector2(60, 60)
	cross.rect_position = Vector2(-30, -30)
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(cross)

	vignette = ColorRect.new()
	vignette.color = Color(0.8, 0.05, 0.05, 0.0)
	vignette.anchor_right = 1.0
	vignette.anchor_bottom = 1.0
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(vignette)

	var hp_bg := _bar_bg(Vector2(14, 322), Vector2(130, 14))
	hp_fill = ColorRect.new()
	hp_fill.color = Color(0.35, 0.85, 0.35)
	hp_fill.rect_position = Vector2(2, 2)
	hp_fill.rect_size = Vector2(126, 10)
	hp_bg.add_child(hp_fill)
	hp_label = _label("HP 100", font_small, Color(1, 1, 1), Vector2(14, 305))
	root.add_child(hp_label)
	root.add_child(hp_bg)

	ammo_label = _label("30 | 120", font_big, Color(1, 0.85, 0.4), Vector2(0, 300))
	ammo_label.rect_min_size = Vector2(630, 22)
	ammo_label.align = Label.ALIGN_RIGHT
	root.add_child(ammo_label)

	score_label = _label("SCORE 0", font_mid, Color(1, 0.85, 0.4), Vector2(14, 10))
	root.add_child(score_label)

	wave_label = _label("WAVE 1", font_mid, Color(1, 1, 1), Vector2(0, 10))
	wave_label.rect_min_size = Vector2(640, 20)
	wave_label.align = Label.ALIGN_CENTER
	root.add_child(wave_label)

	enemies_label = _label("HOSTILES 0", font_small, Color(1, 0.5, 0.4), Vector2(320 - 60, 32))
	enemies_label.rect_min_size = Vector2(120, 16)
	enemies_label.align = Label.ALIGN_CENTER
	root.add_child(enemies_label)

	feed = VBoxContainer.new()
	feed.rect_position = Vector2(640 - 214, 10)
	feed.rect_min_size = Vector2(200, 100)
	feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(feed)

	banner = _label("", font_huge, Color(1, 0.85, 0.4), Vector2(0, 130))
	banner.rect_min_size = Vector2(640, 40)
	banner.align = Label.ALIGN_CENTER
	banner.visible = false
	root.add_child(banner)

	streak_popup = _label("", font_big, Color(1, 0.5, 0.2), Vector2(0, 175))
	streak_popup.rect_min_size = Vector2(640, 24)
	streak_popup.align = Label.ALIGN_CENTER
	streak_popup.visible = false
	root.add_child(streak_popup)

	toast = _label("", font_small, Color(0.5, 1, 0.5), Vector2(0, 250))
	toast.rect_min_size = Vector2(640, 16)
	toast.align = Label.ALIGN_CENTER
	toast.visible = false
	root.add_child(toast)

	drag_hint = _label("", font_small, Color(1, 1, 1, 0.85), Vector2(0, 336))
	drag_hint.rect_min_size = Vector2(640, 16)
	drag_hint.align = Label.ALIGN_CENTER
	root.add_child(drag_hint)

	warn_label = _label("!! TURN BACK — LEAVING THE ZONE !!", font_mid, Color(1, 0.2, 0.15), Vector2(0, 60))
	warn_label.rect_min_size = Vector2(640, 20)
	warn_label.align = Label.ALIGN_CENTER
	warn_label.visible = false
	root.add_child(warn_label)

	fps_note = _label("POP OUT FOR FULL MOUSE-LOOK (TOP-RIGHT LINK)", font_small, Color(1, 1, 1, 0.5), Vector2(0, 344))
	fps_note.rect_min_size = Vector2(640, 12)
	fps_note.align = Label.ALIGN_CENTER
	fps_note.visible = false
	root.add_child(fps_note)

	# --- start overlay ---
	start_overlay = Control.new()
	start_overlay.anchor_right = 1.0
	start_overlay.anchor_bottom = 1.0
	start_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(start_overlay)
	var shade := ColorRect.new()
	shade.color = Color(0.03, 0.02, 0.08, 0.72)
	shade.anchor_right = 1.0
	shade.anchor_bottom = 1.0
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	start_overlay.add_child(shade)
	var title := _label("OUTLAND ZONE", font_huge, Color(1, 0.85, 0.4), Vector2(0, 92))
	title.rect_min_size = Vector2(640, 44)
	title.align = Label.ALIGN_CENTER
	start_overlay.add_child(title)
	var sub := _label("RETRO PS1 OPEN-WORLD WAVE DEFENSE", font_small, Color(0.8, 0.75, 0.9), Vector2(0, 136))
	sub.rect_min_size = Vector2(640, 14)
	sub.align = Label.ALIGN_CENTER
	start_overlay.add_child(sub)
	var how := _label("WASD MOVE   MOUSE AIM   LMB FIRE   RMB ADS   SHIFT SPRINT   SPACE JUMP   R RELOAD", font_small, Color(0.9, 0.9, 0.9), Vector2(0, 176))
	how.rect_min_size = Vector2(640, 14)
	how.align = Label.ALIGN_CENTER
	start_overlay.add_child(how)
	var how2 := _label("SURVIVE THE WAVES. LANDMARKS HOLD PICKUPS. HEAVIES DROP LOOT.", font_small, Color(0.7, 0.9, 0.7), Vector2(0, 196))
	how2.rect_min_size = Vector2(640, 14)
	how2.align = Label.ALIGN_CENTER
	start_overlay.add_child(how2)
	var click := _label("- CLICK TO DEPLOY -", font_big, Color(1, 1, 1), Vector2(0, 236))
	click.rect_min_size = Vector2(640, 26)
	click.align = Label.ALIGN_CENTER
	start_overlay.add_child(click)
	_blink_node = click

	# --- death overlay ---
	death_overlay = Control.new()
	death_overlay.anchor_right = 1.0
	death_overlay.anchor_bottom = 1.0
	death_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	death_overlay.visible = false
	root.add_child(death_overlay)
	var shade2 := ColorRect.new()
	shade2.color = Color(0.15, 0.02, 0.02, 0.8)
	shade2.anchor_right = 1.0
	shade2.anchor_bottom = 1.0
	shade2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	death_overlay.add_child(shade2)
	var dt := _label("YOU DIED", font_huge, Color(1, 0.25, 0.2), Vector2(0, 110))
	dt.rect_min_size = Vector2(640, 44)
	dt.align = Label.ALIGN_CENTER
	death_overlay.add_child(dt)
	death_stats = _label("", font_big, Color(1, 0.9, 0.7), Vector2(0, 160))
	death_stats.rect_min_size = Vector2(640, 26)
	death_stats.align = Label.ALIGN_CENTER
	death_overlay.add_child(death_stats)
	var again := _label("- CLICK TO REDEPLOY -", font_mid, Color(1, 1, 1), Vector2(0, 210))
	again.rect_min_size = Vector2(640, 20)
	again.align = Label.ALIGN_CENTER
	death_overlay.add_child(again)

func _build_fonts() -> void:
	# CanvasLayer has no theme; borrow the default font from a throwaway Control.
	var probe := Control.new()
	var base := probe.get_font("font") as DynamicFont
	var data: DynamicFontData = null
	if base != null:
		data = base.font_data
	font_small = _mk_font(data, 8)
	font_mid = _mk_font(data, 11)
	font_big = _mk_font(data, 15)
	font_huge = _mk_font(data, 24)

func _mk_font(data: DynamicFontData, size: int) -> DynamicFont:
	if data == null:
		return null
	var f := DynamicFont.new()
	f.font_data = data
	f.size = size
	f.use_filter = false
	f.outline_size = 1
	f.outline_color = Color(0, 0, 0, 0.85)
	return f

var _blink_node: Label
var _blink_t := 0.0

func _process(dt: float) -> void:
	_blink_t += dt
	if is_instance_valid(_blink_node):
		_blink_node.visible = fmod(_blink_t, 1.0) < 0.65
	if vignette.color.a > 0.0:
		vignette.color.a = max(0.0, vignette.color.a - dt * 0.8)

# ------------------------------------------------------------- helpers

func _label(text: String, font: DynamicFont, color: Color, pos: Vector2) -> Label:
	var l := Label.new()
	if font != null:
		l.add_font_override("font", font)
	l.add_color_override("font_color", color)
	l.rect_position = pos
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.text = text
	return l

func _bar_bg(pos: Vector2, size: Vector2) -> Panel:
	var p := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.05, 0.08, 0.7)
	sb.border_color = Color(1, 0.85, 0.4, 0.8)
	sb.set_border_width_all(1)
	p.add_stylebox_override("panel", sb)
	p.rect_position = pos
	p.rect_size = size
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p

func crosshair_spread(s: float) -> void:
	if cross.has_method("set_spread"):
		cross.set_spread(s)

func pulse_crosshair() -> void:
	if cross.has_method("set_spread"):
		cross.set_spread(9.0)

func hitmarker() -> void:
	if cross.has_method("hitmark"):
		cross.hitmark()

func update_hp(hp: int, maxhp: int) -> void:
	hp_label.text = "HP " + str(hp)
	hp_fill.rect_size.x = 126.0 * float(hp) / float(maxhp)
	hp_fill.color = Color(0.35, 0.85, 0.35) if hp > 40 else Color(0.9, 0.3, 0.2)

func update_ammo(ammo: int, reserve: int, reloading: bool) -> void:
	if reloading:
		ammo_label.text = "RELOADING..."
	else:
		ammo_label.text = str(ammo) + " | " + str(reserve)

func update_score(score: int) -> void:
	score_label.text = "SCORE " + str(score)

func update_wave(w: int, remaining: int) -> void:
	wave_label.text = "WAVE " + str(w)
	enemies_label.text = "HOSTILES " + str(remaining)

func damage_flash() -> void:
	vignette.color.a = 0.45

func set_drag_hint(on: bool) -> void:
	drag_hint.text = "POINTER LOCK BLOCKED - HOLD LEFT MOUSE TO LOOK / FIRE (OR POP OUT)" if on else ""
	fps_note.visible = on

func warn(on: bool) -> void:
	warn_label.visible = on

func feed_line(text: String, color: Color) -> void:
	var row := ColorRect.new()
	row.color = Color(0.03, 0.03, 0.06, 0.65)
	row.rect_min_size = Vector2(200, 14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := _label(text, font_small, color, Vector2(4, 1))
	l.rect_min_size = Vector2(192, 12)
	row.add_child(l)
	feed.add_child(row)
	feed_entries.append(row)
	while feed_entries.size() > 5:
		var old = feed_entries.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	var timer := main.get_tree().create_timer(4.0)
	timer.connect("timeout", self, "_feed_expire", [row])

func _feed_expire(row) -> void:
	if is_instance_valid(row):
		row.queue_free()

func show_banner(text: String, dur: float) -> void:
	banner.text = text
	banner.visible = true
	main.get_tree().create_timer(dur).connect("timeout", self, "_hide_banner")

func _hide_banner() -> void:
	banner.visible = false

func show_streak(text: String) -> void:
	streak_popup.text = text
	streak_popup.visible = true
	main.get_tree().create_timer(1.4).connect("timeout", self, "_hide_streak")

func _hide_streak() -> void:
	streak_popup.visible = false

func show_toast(text: String) -> void:
	toast.text = text
	toast.visible = true
	main.get_tree().create_timer(1.6).connect("timeout", self, "_hide_toast")

func _hide_toast() -> void:
	toast.visible = false

func show_death(wave: int, score: int) -> void:
	death_overlay.visible = true
	death_stats.text = "WAVE " + str(wave) + "   SCORE " + str(score)
	start_overlay.visible = false
	banner.visible = false
	streak_popup.visible = false

func hide_start() -> void:
	start_overlay.visible = false
