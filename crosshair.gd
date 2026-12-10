extends Control
# Center crosshair: 4 ticks that spread out, a dot, and a hitmarker flash.

var spread := 4.0
var hit_t := 0.0
var color := Color(1.0, 0.9, 0.6, 0.9)

func _process(dt: float) -> void:
	hit_t = max(0.0, hit_t - dt)
	update()

func set_spread(s: float) -> void:
	spread = s

func hitmark() -> void:
	hit_t = 0.18

func _draw() -> void:
	var c := color
	var h := rect_size * 0.5
	var s := spread
	draw_line(h + Vector2(s, 0), h + Vector2(s + 5, 0), c, 2.0)
	draw_line(h - Vector2(s, 0), h - Vector2(s + 5, 0), c, 2.0)
	draw_line(h + Vector2(0, s), h + Vector2(0, s + 5), c, 2.0)
	draw_line(h - Vector2(0, s), h - Vector2(0, s + 5), c, 2.0)
	draw_rect(Rect2(h - Vector2(1, 1), Vector2(2, 2)), c)
	if hit_t > 0.0:
		var a := hit_t / 0.18
		var hc := Color(1.0, 0.25, 0.2, a)
		var o := 6.0
		draw_line(h + Vector2(-o, -o), h + Vector2(-o + 4, -o + 4), hc, 2.0)
		draw_line(h + Vector2(o, -o), h + Vector2(o - 4, -o + 4), hc, 2.0)
		draw_line(h + Vector2(-o, o), h + Vector2(-o + 4, o - 4), hc, 2.0)
		draw_line(h + Vector2(o, o), h + Vector2(o - 4, o - 4), hc, 2.0)
