extends MultiplayerSpawner

@export var player_scene := preload("res://Characters/Scenes/player.tscn")
var spawn_points := []

func _ready():
	# Only get Marker2D children
	for child in get_children():
		if child is Marker2D:
			spawn_points.append(child)

	# Spawn one player per Marker2D
	for i in range(spawn_points.size()):
		spawn_player(i + 1, spawn_points[i].global_position)

func spawn_player(player_id: int, pos: Vector2):
	var player = player_scene.instantiate()
	player.player_id = player_id
	player.global_position = pos
	get_parent().call_deferred("add_child", player)
