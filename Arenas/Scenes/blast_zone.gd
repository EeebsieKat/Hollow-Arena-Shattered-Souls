extends Area2D

# ==================================================
# SETTINGS
# ==================================================
@export var respawn_position: Vector2 = Vector2(0, 50)  # Where the player respawns
@export var fall_kill_message := "Player fell out of bounds!"
@onready var banner = get_node("/root/TestArena/OUTScreen")

# ==================================================
func _ready():
	connect("body_entered", Callable(self, "_on_body_entered"))

# ==================================================
func _on_body_entered(body):
	if not body.has_method("apply_hit"):
		return
	if body.is_dead:
		return

	body.stocks -= 1
	body.is_dead = true
	body.percent = 0
	body.velocity = Vector2.ZERO

	banner.show_banner(body.player_number, Vector2(960, 540))
	
	var t = get_tree().create_timer(banner.display_time)
	await t.timeout

	if body.stocks > 0:
		_respawn_player(body)
	else:
		body._die()

func _respawn_player(player):
	# Reset the player state
	player.position = respawn_position
	player.reset_after_respawn()
