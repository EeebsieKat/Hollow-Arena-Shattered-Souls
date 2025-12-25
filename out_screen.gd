extends CanvasLayer

@export var display_time := 1.5

@onready var root := $Root
@onready var player_sprite := $Root/Player1
@onready var out_sprite := $Root/OUT

var timer := 0.0

func _ready() -> void:
	visible = false

func show_banner(player_number: int, pos: Vector2) -> void:
	var player_tex := load("res://UIUX/Player%d.png" % player_number)
	var out_tex := load("res://UIUX/OUT.png")
	
	# Double the size
	root.scale = Vector2(2, 2)

	if player_tex == null or out_tex == null:
		push_error("OUTScreen: Missing textures")
		return

	player_sprite.texture = player_tex
	out_sprite.texture = out_tex

	# 60% opacity = alpha 0.6
	player_sprite.modulate = Color(1, 1, 1, 0.8)
	out_sprite.modulate = Color(1, 1, 1, 0.8)

	# Position the banner
	root.position = pos

	visible = true
	timer = display_time

func _process(delta: float) -> void:
	if not visible:
		return

	timer -= delta
	if timer <= 0.0:
		visible = false
