extends CanvasLayer

@export var player_1: NodePath
@export var player_2: NodePath
@onready var player_1_node = get_node(player_1)
@onready var player_2_node = get_node(player_2)
@onready var damage_label_1 = $DamageLabel
@onready var portrait_1 = $CharacterPortrait
@onready var stock_bar_1 = $StockBar
@onready var damage_label_2 = $DamageLabel2
@onready var portrait_2 = $CharacterPortrait2
@onready var stock_bar_2 = $StockBar2

# Textures for each stock state
@export var stock_3: Texture
@export var stock_2: Texture
@export var stock_1: Texture
@export var stock_0: Texture

func _process(delta):
	if not player_1_node:
		return
	
	# --- Update Damage Percentage ---
	damage_label_1.text = str(int(player_1_node.percent)) + "%"
	damage_label_2.text = str(int(player_2_node.percent)) + "%"
	
	# --- Update Character Portrait ---
	if player_1_node.character_texture:
		portrait_1.texture = player_1_node.character_texture
	
	if player_2_node.character_texture:
		portrait_2.texture = player_2_node.character_texture
		
	# --- Update StockBar ---
	match player_1_node.stocks:
		3:
			stock_bar_1.texture = stock_3
		2:
			stock_bar_1.texture = stock_2
		1:
			stock_bar_1.texture = stock_1
		0:
			stock_bar_1.texture = stock_0
			
	match player_2_node.stocks:
		3:
			stock_bar_2.texture = stock_3
		2:
			stock_bar_2.texture = stock_2
		1:
			stock_bar_2.texture = stock_1
		0:
			stock_bar_2.texture = stock_0
