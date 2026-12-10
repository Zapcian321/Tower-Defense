extends Area
# Rotating pickup: health pack or ammo box, collected on player contact.

var kind := "health"
var main: Node
var t := 0.0

func _ready() -> void:
	main = get_tree().root.get_node("Main")
	connect("body_entered", self, "_on_body")

func _process(dt: float) -> void:
	t += dt
	var mi := get_child(1) as MeshInstance
	if mi != null:
		mi.rotation.y += dt * 2.4
		mi.translation.y = sin(t * 3.0) * 0.12

func _on_body(body: Node) -> void:
	if not body.is_in_group("player"):
		return
	if kind == "health":
		body.heal(35)
		main.ui.show_toast("+35 HEALTH")
	else:
		body.add_ammo(45)
		main.ui.show_toast("+45 AMMO")
	main.play_sound("pickup", 1.0, -6.0)
	main.ui.feed_line(("HEALTH PACK" if kind == "health" else "AMMO BOX") + " COLLECTED", Color(0.5, 1.0, 0.5))
	main.pickups.erase(self)
	queue_free()
