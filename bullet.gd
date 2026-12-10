extends Area
# Enemy projectile: flies straight, hits player or world, expires.

var velocity := Vector3.ZERO
var dmg := 8.0
var friendly := false
var life := 3.0
var main: Node

func _ready() -> void:
	connect("body_entered", self, "_on_body")

func _physics_process(dt: float) -> void:
	global_transform.origin += velocity * dt
	life -= dt
	if life <= 0.0:
		queue_free()

func _on_body(body: Node) -> void:
	if body.is_in_group("player"):
		body.take_damage(dmg)
	queue_free()
