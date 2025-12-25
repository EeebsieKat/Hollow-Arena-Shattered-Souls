extends CharacterBody2D

# ==================================================
# STATES
# ==================================================
enum State {
	IDLE, IDLE_TURN,
	WALK, WALK_TURN,
	RUN, RUN_TURN, RUN_TO_IDLE,
	DASH, SLIDE,
	JUMP, FALL, FALL_LOOP,
	WALL_SLIDE, WALL_JUMP,
	ATTACK, ATTACK_END,
	SHIELD, HITSTUN,
	TUMBLE,
	DEATH
}

var state: State = State.IDLE
var facing_right := true

# ==================================================
# MOVEMENT
# ==================================================
@export var walk_speed := 160.0
@export var run_speed := 300.0
@export var dash_speed := 560.0
@export var accel := 2600.0
@export var gravity := 1600.0
@export var jump_speed := 520.0
@export var max_fall_speed := 1400.0
@export var attack_friction_ground := 4200.0
@export var attack_friction_air := 600.0
@export var drop_through_time := 0.2
@export var platform_layer := 8

# Wall jump variables
@export var wall_jump_x := 320.0
@export var wall_jump_y := 420.0

# Double jump
var max_jumps := 3
var jump_count := 0

var dash_duration := 0.28
var dash_timer := 0.0

# Variable Jump
@export var max_jump_hold := 0.3  # max time jump button can increase height
@export var jump_hold_speed := 900.0  # extra upwards speed while holding
@export var jump_hold_gravity_scale := 0.5  # reduces gravity while holding
var jump_hold_timer := 0.0
var is_holding_jump := false

# ==================================================
# DAMAGE
# ==================================================
@export var weight := 1.0
var percent := 0.0

# ==================================================
# HITSTUN / HITLAG
# ==================================================
@export var hitlag_frames := 6
@export var hitstun_scale := 0.008
var hitlag_timer := 0
var hitstun_timer := 0.0
var hitstun_locked := false
var input_lock_timer := 0.0
var ignore_floor_timer := 0.0

# ==================================================
# SHIELD
# ==================================================
@export var shield_max := 100.0
@export var shield_drain := 35.0
@export var shield_regen := 20.0
var shield := shield_max

# ==================================================
# STOCK
# ==================================================
@export var stocks := 3
var is_dead := false

# ==================================================
# COMBOS
# ==================================================
@export var combo_buffer := 0.5
var combo_timer := 0.0
var current_combo: Array[String] = []
var attack_step := 0
var can_dash_cancel := false
var active_move := ""

var combo_hits := 0
var pending_kb := Vector2.ZERO
var pending_hitstun := 0.0

var was_on_floor_before_hit := false

const COMBOS := {
	["Y","Y","Y"] : "Light_3",
	["Y","Y","X"] : "Light_Launch",
	["X","X","X"] : "Heavy_3",
	["Y","X","Y","X"] : "Breaker"
}

# ==================================================
# MOVE DATA
# ==================================================
const MOVE_DATA := {
	"Light_3": {"kb":780,"scale":1.5,"angle":60,"dmg":18},
	"Light_Launch": {"kb":260,"scale":1.15,"angle":40,"dmg":9},
	"Heavy_3": {"kb":420,"scale":1.4,"angle":50,"dmg":23},
	"Breaker": {"kb":620,"scale":1.8,"angle":70,"dmg":47},
	"Attack_Y_1": {"kb":10,"scale":1.1,"angle":35,"dmg":7},
	"Attack_Y_2": {"kb":10,"scale":1.15,"angle":40,"dmg":9},
	"Attack_X_1": {"kb":10,"scale":1.4,"angle":50,"dmg":13}
}

# ==================================================
# NODES
# ==================================================
@onready var visuals := $Visuals
@onready var sprite := $Visuals/Sprite2D
@onready var anim := $AnimationPlayer
@onready var hitbox := $Visuals/Hitbox
@onready var shield_area := $Shield
@onready var wall_ray: RayCast2D = $Visuals/Sprite2D/WallRay

@export var player_number = 1

var character_texture: Texture

# ==================================================
# INPUT MAP
# ==================================================
func A(name: String) -> String:
	return "%s_p1" % name  # All inputs now hardcoded to _p1

# ==================================================
func _ready():
	hitbox.set_deferred("monitoring", false)
	shield_area.monitoring = false
	anim.animation_finished.connect(_on_anim_finished)
	hitbox.area_entered.connect(_on_hitbox_hit)

# ==================================================
func _physics_process(delta):
	if is_dead:
		return

	# HITLAG
	if hitlag_timer > 0:
		hitlag_timer -= 1
		_update_animation()  # allow Hit anim to advance
		return
		
	# HITSTUN
	if state == State.HITSTUN:
		hitstun_timer -= delta
		
		_apply_gravity(delta)
		move_and_slide()
		
		print("AFTER MOVE:", velocity)
		
		# unlock movement automatically
		if input_lock_timer <= 0:
			hitstun_locked = false
		
		# Only allow jump or dash to cancel knockback
		if hitstun_locked:
			if Input.is_action_just_pressed(A("jump")):
				_jump_from_hitstun()
			elif Input.is_action_just_pressed(A("dash")):
				_dash_cancel_from_hitstun()
			return  # still frozen

		if hitstun_timer <= 0:
			_exit_hitstun()
			hitstun_locked = false

			state = State.TUMBLE
	
	if state == State.TUMBLE:
		_apply_gravity(delta)
		move_and_slide()

		if velocity.y > 0:
			state = State.FALL
		return
	
	# DASH
	if state == State.DASH:
		dash_timer -= delta
		if dash_timer <= 0:
			state = State.IDLE if is_on_floor() else State.FALL
			velocity.x = 0

	_handle_shield(delta)
	_handle_jump()
	# VARIABLE JUMP (Gravity scaling)
	if is_holding_jump:
		jump_hold_timer += delta
		if jump_hold_timer >= max_jump_hold or not Input.is_action_pressed(A("jump")):
			is_holding_jump = false
	_handle_horizontal(delta)
	_apply_attack_friction(delta)
	_apply_gravity(delta)
	_handle_wall_slide()
	move_and_slide()
	_update_state()
	_update_animation()
	_update_timers(delta)

	if is_on_floor() and jump_count != 0:
		jump_count = 0
		is_holding_jump = false

# ==================================================
# TIMERS
func _update_timers(delta):
	if combo_timer > 0:
		combo_timer -= delta
	else:
		_end_attack()


# ==================================================
# SHIELD
# ==================================================
func _handle_shield(delta):
	if state in [State.ATTACK, State.ATTACK_END, State.DASH]:
		return

	var shield_sprite = visuals.get_node("ShieldSprite")

	if Input.is_action_pressed(A("shield")) and shield > 0:
		state = State.SHIELD
		shield_area.monitoring = true
		shield_sprite.visible = true
		shield -= shield_drain * delta
		velocity.x = 0
	else:
		if state == State.SHIELD:
			state = State.IDLE
		shield_area.monitoring = false
		shield_sprite.visible = false
		shield = min(shield_max, shield + shield_regen * delta)

# ==================================================
# HORIZONTAL MOVEMENT
# ==================================================
func _handle_horizontal(delta):
	if state in [State.ATTACK, State.ATTACK_END, State.SHIELD, State.DASH, State.HITSTUN, State.DEATH, State.WALL_SLIDE, State.WALL_JUMP]:
		return

	var dir := Input.get_axis(A("left"), A("right"))
	if dir != 0:
		if (dir > 0 and not facing_right) or (dir < 0 and facing_right):
			facing_right = dir > 0
		visuals.scale.x = 1 if facing_right else -1

	var speed: float = walk_speed
	if Input.is_action_pressed(A("run")):
		speed = run_speed

	velocity.x = move_toward(velocity.x, speed * dir, accel * delta)

# ==================================================
# JUMP / DOUBLE JUMP / WALL JUMP
# ==================================================
func _handle_jump():
	if state in [State.ATTACK, State.ATTACK_END, State.DASH, State.SHIELD]:
		return

	# Press jump
	if Input.is_action_just_pressed(A("jump")):
		if is_on_floor():
			velocity.y = -jump_speed
			state = State.JUMP
			jump_count = 1
			is_holding_jump = true
			jump_hold_timer = 0.0
			return
		elif jump_count < max_jumps and state != State.WALL_SLIDE:
			velocity.y = -jump_speed
			state = State.JUMP
			jump_count += 1
			is_holding_jump = true
			jump_hold_timer = 0.0
			anim.play("Jump")
			return

	# Wall jump
	if Input.is_action_just_pressed(A("jump")) and state == State.WALL_SLIDE:
		var dir = -1 if facing_right else 1
		velocity = Vector2(wall_jump_x * dir, -wall_jump_y)
		state = State.WALL_JUMP
		anim.play("Wall_Jump")
		jump_count = 1
		is_holding_jump = true
		jump_hold_timer = 0.0

# ==================================================
# INPUT
# ==================================================
func _input(event):
	if state in [State.DEATH, State.HITSTUN]:
		return

	if event.is_action_pressed(A("attack_y")):
		_start_attack("Y")
	elif event.is_action_pressed(A("attack_x")):
		_start_attack("X")

	if event.is_action_pressed(A("dash")):
		_dash_cancel()

# ==================================================
# ATTACK / COMBO SYSTEM
# ==================================================
func _start_attack(btn: String):
	if current_combo.size() >= 4:
		current_combo.pop_front()

	current_combo.append(btn)
	combo_timer = combo_buffer

	if state in [State.IDLE, State.ATTACK_END]:
		_play_next_attack()

func _play_next_attack():
	if attack_step >= current_combo.size():
		_end_attack()
		return

	for key in COMBOS.keys():
		if current_combo.size() >= key.size():
			if current_combo.slice(-key.size(), current_combo.size()) == key:
				var matched = COMBOS[key]
				if anim.has_animation(matched):
					_play_attack(matched)
					attack_step = current_combo.size()
					return

	var btn = current_combo[attack_step]
	var fallback := "Attack_%s_%d" % [btn, attack_step + 1]

	if anim.has_animation(fallback):
		_play_attack(fallback)
		attack_step += 1
	else:
		attack_step += 1
		_play_next_attack()

func _play_attack(anim_name: String):
	active_move = anim_name
	state = State.ATTACK
	hitbox.set_deferred("monitoring", true)
	can_dash_cancel = true
	anim.play(anim_name)
	
	print("Combo/Attack activated: ", active_move)

func _on_anim_finished(name: String):
	if state == State.ATTACK:
		state = State.ATTACK_END
	elif state == State.ATTACK_END:
		state = State.IDLE
	elif state == State.WALL_JUMP:
		state = State.FALL

func _end_attack():
	state = State.IDLE
	active_move = ""
	attack_step = 0
	hitbox.set_deferred("monitoring", false)
	can_dash_cancel = false
	current_combo.clear()

func _dash_cancel(ignore_state := false):
	if not ignore_state and state in [State.DASH, State.HITSTUN, State.DEATH]:
		return

	state = State.DASH
	hitbox.set_deferred("monitoring", false)
	can_dash_cancel = false
	current_combo.clear()
	attack_step = 0
	dash_timer = dash_duration
	velocity.x = dash_speed if facing_right else -dash_speed
	anim.play("Dash")

	# if coming from hitstun, unlock input
	if hitstun_locked:
		hitstun_locked = false


func _apply_attack_friction(delta):
	if state != State.ATTACK:
		return

	if is_on_floor():
		velocity.x = move_toward(velocity.x, 0.0, attack_friction_ground * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, attack_friction_air * delta)

# ==================================================
# DAMAGE
# ==================================================
func apply_hit(move: String, attacker_dir: int, is_finisher := false):
	if not MOVE_DATA.has(move):
		return

	var m: Dictionary = MOVE_DATA[move]
	var kb := float(m["kb"])
	var scale := float(m["scale"])
	var angle := deg_to_rad(float(m["angle"]))
	var dmg := float(m["dmg"])
	
	was_on_floor_before_hit = is_on_floor()
	
	percent += dmg
	combo_hits += 1

	var final_kb := (kb + percent * scale) / weight

	var grounded := is_on_floor()

	# 🔹 FORCE airborne pop if grounded
	if grounded:
		angle = max(angle, deg_to_rad(35))  # minimum launch angle
		final_kb *= 0.9                     # slightly weaker on ground

	pending_kb = Vector2(
		cos(angle) * final_kb * attacker_dir,
		-sin(angle) * final_kb
	)

	# 🔹 DIFFERENT HITSTUN
	if grounded:
		pending_hitstun = clamp(final_kb * hitstun_scale * 0.6, 0.04, 0.07)
	else:
		pending_hitstun = clamp(final_kb * hitstun_scale * 1.3, 0.08, 0.16)

	state = State.HITSTUN
	_release_knockback()

# ==================================================
# STATE RESOLUTION
# ==================================================
func _update_state():
	if state in [
		State.ATTACK,
		State.ATTACK_END,
		State.DASH,
		State.SHIELD,
		State.HITSTUN,
		State.TUMBLE,
		State.DEATH,
		State.WALL_SLIDE,
		State.WALL_JUMP
	]:
		return
	
	if state == State.FALL and is_on_floor():
		state = State.IDLE
	
	var dir := Input.get_axis(A("left"), A("right"))
	var speed: float = abs(velocity.x)
	var on_floor := is_on_floor()

	if on_floor:
		if speed < 10:
			if dir != 0 and ((dir > 0) != facing_right):
				state = State.IDLE_TURN
			else:
				state = State.IDLE
		elif speed < run_speed:
			if dir != 0 and ((dir > 0) != facing_right):
				state = State.WALK_TURN
			else:
				state = State.WALK
		else:
			if dir != 0 and ((dir > 0) != facing_right):
				state = State.RUN_TURN
			elif dir == 0:
				state = State.RUN_TO_IDLE
			else:
				state = State.RUN

		if speed > 150 and dir == 0:
			state = State.SLIDE

	# In _update_state()
	if not is_on_floor():
		if wall_ray.is_colliding() and velocity.y > 0 and state != State.WALL_JUMP:
			state = State.WALL_SLIDE
		elif velocity.y < 0:
			state = State.JUMP
		else:
			state = State.FALL
	else:
		# Landed on floor
		if state in [State.FALL, State.FALL_LOOP, State.TUMBLE, State.WALL_JUMP]:
			_land_from_air()


# ==================================================
# ANIMATION
# ==================================================
func _update_animation():
	if state == State.ATTACK:
		return

	if state == State.ATTACK_END:
		var end_anim := "%s_End" % active_move
		if anim.has_animation(end_anim) and anim.current_animation != end_anim:
			anim.play(end_anim)
		return

	var map := {
		State.IDLE: "Idle",
		State.IDLE_TURN: "Idle_Turn",
		State.WALK: "Walk",
		State.WALK_TURN: "Walk_Turn",
		State.RUN: "Run",
		State.RUN_TURN: "Run_Turn",
		State.RUN_TO_IDLE: "Run_to_Idle",
		State.DASH: "Dash",
		State.SLIDE: "Slide",
		State.JUMP: "Jump",
		State.FALL: "Fall",
		State.FALL_LOOP: "Fall_Loop",
		State.WALL_SLIDE: "Wall_Slide",
		State.WALL_JUMP: "Wall_Jump",
		State.SHIELD: "Shield",
		State.HITSTUN: "Hurt",
		State.TUMBLE: "Hurt_Air",
		State.DEATH: "Death"
	}

	if map.has(state) and anim.current_animation != map[state]:
		anim.play(map[state])

# ==================================================
# HITBOX
# ==================================================
func _on_hitbox_hit(area: Area2D):
	if not area.is_in_group("hurtbox"):
		return

	var target := area.get_parent()
	if target == self:
		return
	if target.is_dead:
		return

	var dir := 1 if facing_right else -1
	var is_finisher := COMBOS.values().has(active_move)

	target.apply_hit(active_move, dir, is_finisher)

	hitbox.set_deferred("monitoring", false)
	
func _apply_hitstun_friction(delta):
	# Only apply friction AFTER knockback has mostly resolved
	if not is_on_floor():
		return
	if abs(velocity.x) > 120:
		return  # let knockback breathe

	velocity.x = move_toward(velocity.x, 0.0, 600.0 * delta)
	
func _exit_hitstun():
	motion_mode = CharacterBody2D.MOTION_MODE_GROUNDED
	floor_snap_length = 8.0

	velocity.x = clamp(velocity.x, -200.0, 200.0)

func _release_knockback():
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	
	velocity = pending_kb
	hitstun_timer = pending_hitstun
	hitlag_timer = hitlag_frames
	
	# If hit while grounded, force airborne
	if is_on_floor():
		velocity.y = min(velocity.y, -120)
	
	# lock movement for 0.75 seconds
	input_lock_timer = clamp(pending_hitstun * 0.2, 0.1, 0.2)
	hitstun_locked = true

	anim.stop()
	anim.play("Hurt")
	
	print("KB SET:", velocity)
	
	pending_kb = Vector2.ZERO
	pending_hitstun = 0.0
	combo_hits = 0

# ==================================================
# WALL SLIDE
# ==================================================
func _handle_wall_slide():
	if is_on_floor() or velocity.y <= 0:
		if state == State.WALL_SLIDE:
			state = State.FALL
		return

	if wall_ray.is_colliding() and velocity.y > 0:
		if state != State.WALL_JUMP:
			state = State.WALL_SLIDE
		velocity.y = min(velocity.y, 120)
	else:
		if state == State.WALL_SLIDE:
			state = State.FALL

# ==================================================
# GRAVITY
# ==================================================
func _apply_gravity(delta):
	if is_on_floor():
		return

	if state == State.WALL_SLIDE:
		return

	var gravity_multiplier := 1.0
	if is_holding_jump:
		gravity_multiplier = jump_hold_gravity_scale

	velocity.y = min(
		velocity.y + gravity * delta * gravity_multiplier,
		max_fall_speed
	)

# ==================================================
# DIEEE!!!
# ==================================================

func _die():
	if stocks > 0:
		stocks -= 1
		percent = 0
		shield = shield_max
		jump_count = 0
		state = State.IDLE
		velocity = Vector2.ZERO
 	
		print("Player lost a stock! Remaining stocks: ", stocks)
	else:
		print("Player out of stocks! Removing from scene...")
		is_dead = true
		queue_free()

func _jump_from_hitstun():
	# reset hitstun
	hitstun_locked = false
	state = State.JUMP
	velocity.y = -jump_speed
	jump_count = 1
	anim.play("Jump")

func _dash_cancel_from_hitstun():
	_dash_cancel(true)  # bypass the HITSTUN state check


func reset_after_respawn():
	# Core state
	state = State.IDLE
	is_dead = false

	# Physics
	motion_mode = CharacterBody2D.MOTION_MODE_GROUNDED
	floor_snap_length = 8.0
	velocity = Vector2.ZERO

	# Hit / combo state
	hitstun_timer = 0.0
	hitlag_timer = 0
	hitstun_locked = false
	input_lock_timer = 0.0
	ignore_floor_timer = 0.0
	pending_kb = Vector2.ZERO
	pending_hitstun = 0.0
	combo_hits = 0

	# Jump state
	jump_count = 0
	is_holding_jump = false

	# Shield
	shield = shield_max

	# Animation
	anim.stop()
	anim.play("Idle")

func _land_from_air():
	# Force grounded physics
	motion_mode = CharacterBody2D.MOTION_MODE_GROUNDED
	floor_snap_length = 8.0

	# Clear air / hit flags
	hitstun_locked = false
	input_lock_timer = 0.0
	is_holding_jump = false
	ignore_floor_timer = 0.0

	# Stabilize velocity
	velocity.y = 0

	# Reset state
	state = State.IDLE
