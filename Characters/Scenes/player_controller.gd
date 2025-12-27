extends CharacterBody2D

# ==================================================
# ENUMS & CONSTANTS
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

# Combo sequences stored as packed arrays for matching
const COMBO_SEQUENCES := [
	{"input": ["Y","Y","Y"], "move": "Light_3"},
	{"input": ["Y","Y","X"], "move": "Light_Launch"},
	{"input": ["X","X","X"], "move": "Heavy_3"},
	{"input": ["Y","X","Y","X"], "move": "Breaker"}
]

const MOVE_DATA := {
	"Light_3": {"kb": 780, "scale": 1.5, "angle": 60, "dmg": 18},
	"Light_Launch": {"kb": 260, "scale": 1.15, "angle": 40, "dmg": 9},
	"Heavy_3": {"kb": 420, "scale": 1.4, "angle": 50, "dmg": 23},
	"Breaker": {"kb": 620, "scale": 1.8, "angle": 70, "dmg": 47},
	"Attack_Y_1": {"kb": 10, "scale": 1.1, "angle": 35, "dmg": 7},
	"Attack_Y_2": {"kb": 10, "scale": 1.15, "angle": 40, "dmg": 9},
	"Attack_X_1": {"kb": 10, "scale": 1.4, "angle": 50, "dmg": 13}
}

# ==================================================
# EXPORT VARIABLES
# ==================================================

@export_category("Movement")
@export var walk_speed := 160.0
@export var run_speed := 300.0
@export var dash_speed := 560.0
@export var accel := 2600.0
@export var gravity := 1600.0
@export var max_fall_speed := 1400.0

@export_category("Jump")
@export var jump_speed := 520.0
@export var max_jumps := 3
@export var max_jump_hold := 0.3
@export var jump_hold_speed := 900.0
@export var jump_hold_gravity_scale := 0.5

@export_category("Wall Movement")
@export var wall_jump_x := 320.0
@export var wall_jump_y := 420.0

@export_category("Attack & Defense")
@export var attack_friction_ground := 4200.0
@export var attack_friction_air := 600.0
@export var shield_max := 100.0
@export var shield_drain := 35.0
@export var shield_regen := 20.0

@export_category("Damage & Knockback")
@export var weight := 1.0
@export var hitlag_frames := 6
@export var hitstun_scale := 0.008

@export_category("Gameplay")
@export var stocks := 3
@export var combo_buffer := 0.5

@export_category("Platform")
@export var drop_through_time := 0.2
@export var platform_layer := 8

@export_category("Player")
@export var player_number := 1
@export var character_texture: Texture

# ==================================================
# STATE VARIABLES
# ==================================================

var current_state: State = State.IDLE
var previous_state: State = State.IDLE
var facing_right := true
var is_dead := false

# ==================================================
# MOVEMENT STATE
# ==================================================

var jump_count := 0
var dash_timer := 0.0
var dash_duration := 0.28
var jump_hold_timer := 0.0
var is_holding_jump := false

# ==================================================
# COMBAT STATE
# ==================================================

var percent := 0.0
var shield := 0.0
var combo_timer := 0.0
var current_combo: Array[String] = [] as Array[String]
var attack_step := 0
var can_dash_cancel := false
var active_move := ""
var combo_hits := 0

# ==================================================
# HITSTUN & KNOCKBACK
# ==================================================

var hitlag_timer := 0
var hitstun_timer := 0.0
var hitstun_locked := false
var input_lock_timer := 0.0
var pending_kb := Vector2.ZERO
var pending_hitstun := 0.0

# ==================================================
# NODE REFERENCES
# ==================================================

@onready var visuals := $Visuals
@onready var sprite := $Visuals/Sprite2D
@onready var anim := $AnimationPlayer
@onready var hitbox := $Visuals/Hitbox
@onready var shield_area := $Shield
@onready var wall_ray: RayCast2D = $Visuals/Sprite2D/WallRay
@onready var shield_sprite := $Visuals/ShieldSprite

# ==================================================
# STATE MACHINE CORE
# ==================================================

func _ready() -> void:
	shield = shield_max
	hitbox.monitoring = false
	shield_area.monitoring = false
	anim.animation_finished.connect(_on_anim_finished)
	hitbox.area_entered.connect(_on_hitbox_hit)
	
	_enter_state(State.IDLE)

func _physics_process(delta: float) -> void:
	if is_dead:
		return
	
	# Process hitlag freeze
	if hitlag_timer > 0:
		hitlag_timer -= 1
		return
	
	# Update timers
	_update_timers(delta)
	
	# Process current state
	_process_state(delta)
	
	# Check for state transitions
	var new_state := _get_next_state()
	if new_state != current_state:
		_change_state(new_state)
	
	# Apply physics
	move_and_slide()

# ==================================================
# STATE MACHINE METHODS
# ==================================================

func _change_state(new_state: State) -> void:
	if current_state == new_state:
		return
	
	_exit_state(current_state)
	previous_state = current_state
	current_state = new_state
	_enter_state(new_state)

func _enter_state(state: State) -> void:
	if state == State.IDLE or state == State.IDLE_TURN:
		_enter_idle()
	elif state == State.WALK or state == State.WALK_TURN:
		_enter_walk()
	elif state == State.RUN or state == State.RUN_TURN or state == State.RUN_TO_IDLE:
		_enter_run()
	elif state == State.SLIDE:
		_enter_slide()
	elif state == State.DASH:
		_enter_dash()
	elif state == State.JUMP:
		_enter_jump()
	elif state == State.FALL or state == State.FALL_LOOP:
		_enter_fall()
	elif state == State.WALL_SLIDE:
		_enter_wall_slide()
	elif state == State.WALL_JUMP:
		_enter_wall_jump()
	elif state == State.ATTACK:
		_enter_attack()
	elif state == State.ATTACK_END:
		_enter_attack_end()
	elif state == State.SHIELD:
		_enter_shield()
	elif state == State.HITSTUN:
		_enter_hitstun()
	elif state == State.TUMBLE:
		_enter_tumble()
	elif state == State.DEATH:
		_enter_death()
	
	_play_state_animation()

func _exit_state(state: State) -> void:
	if state == State.DASH:
		_exit_dash()
	elif state == State.ATTACK:
		_exit_attack()
	elif state == State.SHIELD:
		_exit_shield()
	elif state == State.HITSTUN:
		_exit_hitstun()

func _process_state(delta: float) -> void:
	if current_state == State.IDLE or current_state == State.IDLE_TURN:
		_process_idle(delta)
	elif current_state == State.WALK or current_state == State.WALK_TURN:
		_process_walk(delta)
	elif current_state == State.RUN or current_state == State.RUN_TURN or current_state == State.RUN_TO_IDLE:
		_process_run(delta)
	elif current_state == State.SLIDE:
		_process_slide(delta)
	elif current_state == State.DASH:
		_process_dash(delta)
	elif current_state == State.JUMP:
		_process_jump(delta)
	elif current_state == State.FALL or current_state == State.FALL_LOOP:
		_process_fall(delta)
	elif current_state == State.WALL_SLIDE:
		_process_wall_slide(delta)
	elif current_state == State.WALL_JUMP:
		_process_wall_jump(delta)
	elif current_state == State.ATTACK:
		_process_attack(delta)
	elif current_state == State.ATTACK_END:
		_process_attack_end(delta)
	elif current_state == State.SHIELD:
		_process_shield(delta)
	elif current_state == State.HITSTUN:
		_process_hitstun(delta)
	elif current_state == State.TUMBLE:
		_process_tumble(delta)

func _get_next_state() -> State:
	# Priority 1: Death check
	if _should_die():
		return State.DEATH
	
	# Priority 2: Locked states (can't transition out normally)
	if _is_state_locked():
		return current_state
	
	# Priority 3: Floor landing
	if is_on_floor() and _was_airborne():
		return _get_landing_state()
	
	# Priority 4: Airborne check (force air state if not on floor)
	if not is_on_floor() and _is_grounded_state():
		return State.FALL
	
	# Priority 5: State-specific transitions
	if current_state in [State.IDLE, State.IDLE_TURN, State.WALK, State.WALK_TURN, 
						 State.RUN, State.RUN_TURN, State.RUN_TO_IDLE, State.SLIDE]:
		return _get_ground_movement_state()
	elif current_state in [State.JUMP, State.FALL, State.FALL_LOOP]:
		return _get_air_movement_state()
	elif current_state == State.WALL_SLIDE:
		return _get_wall_slide_state()
	
	return current_state

# ==================================================
# STATE CHECKS
# ==================================================

func _is_state_locked() -> bool:
	return current_state in [
		State.ATTACK, State.ATTACK_END, State.DASH,
		State.HITSTUN, State.TUMBLE, State.DEATH,
		State.WALL_JUMP
	]

func _was_airborne() -> bool:
	return previous_state in [
		State.JUMP, State.FALL, State.FALL_LOOP,
		State.WALL_SLIDE, State.WALL_JUMP, State.TUMBLE
	]

func _is_grounded_state() -> bool:
	return current_state in [
		State.IDLE, State.IDLE_TURN, State.WALK, State.WALK_TURN,
		State.RUN, State.RUN_TURN, State.RUN_TO_IDLE, State.SLIDE
	]

func _should_die() -> bool:
	# Add death condition logic here (e.g., fall below kill plane)
	return false

# ==================================================
# STATE TRANSITIONS
# ==================================================

func _get_landing_state() -> State:
	velocity.y = 0.0
	jump_count = 0
	is_holding_jump = false
	hitstun_locked = false
	input_lock_timer = 0.0
	return State.IDLE

func _get_ground_movement_state() -> State:
	var dir := Input.get_axis(A("left"), A("right"))
	var speed: float = abs(velocity.x)
	var is_turning := dir != 0 and ((dir > 0) != facing_right)
	var is_running := Input.is_action_pressed(A("run"))
	
	# Slide state
	if speed > 150 and dir == 0:
		return State.SLIDE
	
	# Idle states
	if speed < 10:
		return State.IDLE_TURN if is_turning else State.IDLE
	
	# Walk states
	if speed < run_speed:
		return State.WALK_TURN if is_turning else State.WALK
	
	# Run states
	if is_turning:
		return State.RUN_TURN
	elif dir == 0:
		return State.RUN_TO_IDLE
	else:
		return State.RUN

func _get_air_movement_state() -> State:
	# Check wall slide
	if wall_ray.is_colliding() and velocity.y > 0:
		return State.WALL_SLIDE
	
	# Jump or fall based on velocity
	if velocity.y < 0:
		return State.JUMP
	else:
		return State.FALL

func _get_wall_slide_state() -> State:
	# Exit wall slide if conditions no longer met
	if not wall_ray.is_colliding() or velocity.y <= 0 or is_on_floor():
		return State.FALL
	
	return State.WALL_SLIDE

# ==================================================
# STATE ENTER METHODS
# ==================================================

func _enter_idle() -> void:
	pass

func _enter_walk() -> void:
	pass

func _enter_run() -> void:
	pass

func _enter_slide() -> void:
	pass

func _enter_dash() -> void:
	dash_timer = dash_duration
	velocity.x = dash_speed if facing_right else -dash_speed
	velocity.y = 0
	can_dash_cancel = false
	current_combo.clear()
	attack_step = 0

func _enter_jump() -> void:
	pass

func _enter_fall() -> void:
	pass

func _enter_wall_slide() -> void:
	pass

func _enter_wall_jump() -> void:
	var dir := -1 if facing_right else 1
	velocity = Vector2(wall_jump_x * dir, -wall_jump_y)
	jump_count = 1
	is_holding_jump = true
	jump_hold_timer = 0.0

func _enter_attack() -> void:
	hitbox.monitoring = true
	can_dash_cancel = true

func _enter_attack_end() -> void:
	pass

func _enter_shield() -> void:
	shield_area.monitoring = true
	shield_sprite.visible = true
	velocity.x = 0

func _enter_hitstun() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	velocity = pending_kb
	hitstun_timer = pending_hitstun
	hitlag_timer = hitlag_frames
	
	if is_on_floor():
		velocity.y = min(velocity.y, -120)
	
	input_lock_timer = clamp(pending_hitstun * 0.2, 0.1, 0.2)
	hitstun_locked = true
	
	pending_kb = Vector2.ZERO
	pending_hitstun = 0.0
	combo_hits = 0

func _enter_tumble() -> void:
	pass

func _enter_death() -> void:
	is_dead = true
	_die()

# ==================================================
# STATE EXIT METHODS
# ==================================================

func _exit_dash() -> void:
	pass

func _exit_attack() -> void:
	hitbox.monitoring = false
	can_dash_cancel = false

func _exit_shield() -> void:
	shield_area.monitoring = false
	shield_sprite.visible = false

func _exit_hitstun() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_GROUNDED
	floor_snap_length = 8.0
	velocity.x = clamp(velocity.x, -200.0, 200.0)

# ==================================================
# STATE PROCESS METHODS
# ==================================================

func _process_idle(delta: float) -> void:
	_handle_ground_input(delta)
	_apply_ground_friction(delta)

func _process_walk(delta: float) -> void:
	_handle_ground_input(delta)

func _process_run(delta: float) -> void:
	_handle_ground_input(delta)

func _process_slide(delta: float) -> void:
	_apply_ground_friction(delta)

func _process_dash(delta: float) -> void:
	dash_timer -= delta
	if dash_timer <= 0:
		_change_state(State.IDLE if is_on_floor() else State.FALL)

func _process_jump(delta: float) -> void:
	_handle_air_input(delta)
	_apply_gravity(delta)
	_process_variable_jump(delta)

func _process_fall(delta: float) -> void:
	_handle_air_input(delta)
	_apply_gravity(delta)

func _process_wall_slide(delta: float) -> void:
	velocity.y = min(velocity.y, 120)

func _process_wall_jump(delta: float) -> void:
	_apply_gravity(delta)
	_process_variable_jump(delta)

func _process_attack(delta: float) -> void:
	_apply_attack_friction(delta)
	_apply_gravity(delta)

func _process_attack_end(delta: float) -> void:
	_apply_attack_friction(delta)
	_apply_gravity(delta)

func _process_shield(delta: float) -> void:
	shield -= shield_drain * delta
	if shield <= 0 or not Input.is_action_pressed(A("shield")):
		_change_state(State.IDLE)

func _process_hitstun(delta: float) -> void:
	hitstun_timer -= delta
	_apply_gravity(delta)
	
	if input_lock_timer > 0:
		input_lock_timer -= delta
	else:
		hitstun_locked = false
	
	# Allow cancel options
	if hitstun_locked:
		if Input.is_action_just_pressed(A("jump")):
			_jump_from_hitstun()
		elif Input.is_action_just_pressed(A("dash")):
			_dash_from_hitstun()
	
	# Exit to tumble
	if hitstun_timer <= 0:
		_change_state(State.TUMBLE)

func _process_tumble(delta: float) -> void:
	_apply_gravity(delta)
	if velocity.y > 0:
		_change_state(State.FALL)

# ==================================================
# INPUT HANDLING
# ==================================================

func _input(event: InputEvent) -> void:
	if _is_input_blocked():
		return
	
	# Attack inputs
	if event.is_action_pressed(A("attack_y")):
		_start_attack("Y")
	elif event.is_action_pressed(A("attack_x")):
		_start_attack("X")
	
	# Dash input
	if event.is_action_pressed(A("dash")):
		_try_dash()
	
	# Jump input
	if event.is_action_pressed(A("jump")):
		_try_jump()
	
	# Shield input handled in _process_state

func _is_input_blocked() -> bool:
	return current_state in [State.DEATH, State.HITSTUN, State.ATTACK, State.ATTACK_END]

func _handle_ground_input(delta: float) -> void:
	var dir := Input.get_axis(A("left"), A("right"))
	
	if dir != 0:
		_update_facing(dir)
		var target_speed := run_speed if Input.is_action_pressed(A("run")) else walk_speed
		velocity.x = move_toward(velocity.x, target_speed * dir, accel * delta)
	
	# Regen shield
	shield = min(shield_max, shield + shield_regen * delta)
	
	# Shield check
	if Input.is_action_pressed(A("shield")) and shield > 0:
		_change_state(State.SHIELD)

func _handle_air_input(delta: float) -> void:
	var dir := Input.get_axis(A("left"), A("right"))
	
	if dir != 0:
		_update_facing(dir)
		velocity.x = move_toward(velocity.x, run_speed * dir, accel * 0.7 * delta)

func _update_facing(dir: float) -> void:
	if (dir > 0 and not facing_right) or (dir < 0 and facing_right):
		facing_right = dir > 0
		visuals.scale.x = 1 if facing_right else -1

# ==================================================
# MOVEMENT ACTIONS
# ==================================================

func _try_jump() -> void:
	if current_state in [State.SHIELD]:
		return
	
	if is_on_floor():
		velocity.y = -jump_speed
		jump_count = 1
		is_holding_jump = true
		jump_hold_timer = 0.0
		_change_state(State.JUMP)
	
	elif current_state == State.WALL_SLIDE:
		_change_state(State.WALL_JUMP)
	
	elif jump_count < max_jumps:
		velocity.y = -jump_speed
		jump_count += 1
		is_holding_jump = true
		jump_hold_timer = 0.0
		_change_state(State.JUMP)

func _try_dash() -> void:
	if current_state in [State.DASH, State.DEATH]:
		return
	
	if can_dash_cancel:
		_change_state(State.DASH)
	elif current_state not in [State.ATTACK, State.ATTACK_END, State.HITSTUN]:
		_change_state(State.DASH)

func _jump_from_hitstun() -> void:
	velocity.y = -jump_speed
	jump_count = 1
	hitstun_locked = false
	_change_state(State.JUMP)

func _dash_from_hitstun() -> void:
	hitstun_locked = false
	_change_state(State.DASH)

func _process_variable_jump(delta: float) -> void:
	if not is_holding_jump:
		return
	
	jump_hold_timer += delta
	
	if jump_hold_timer >= max_jump_hold or not Input.is_action_pressed(A("jump")):
		is_holding_jump = false

# ==================================================
# PHYSICS
# ==================================================

func _apply_gravity(delta: float) -> void:
	if is_on_floor() or current_state == State.WALL_SLIDE:
		return
	
	var grav_mult := jump_hold_gravity_scale if is_holding_jump else 1.0
	velocity.y = min(velocity.y + gravity * delta * grav_mult, max_fall_speed)

func _apply_ground_friction(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, accel * 0.8 * delta)

func _apply_attack_friction(delta: float) -> void:
	var friction := attack_friction_ground if is_on_floor() else attack_friction_air
	velocity.x = move_toward(velocity.x, 0.0, friction * delta)

# ==================================================
# COMBAT - ATTACKS
# ==================================================

func _start_attack(btn: String) -> void:
	if current_state not in [State.IDLE, State.WALK, State.RUN, State.ATTACK_END]:
		return
	
	if current_combo.size() >= 4:
		current_combo.pop_front()
	
	current_combo.append(btn)
	combo_timer = combo_buffer
	
	_play_next_attack()

func _play_next_attack() -> void:
	if attack_step >= current_combo.size():
		_end_attack()
		return
	
	# Check combos
	for combo_data in COMBO_SEQUENCES:
		if _is_combo_matched(combo_data["input"]):
			_execute_combo(combo_data["move"])
			return
	
	# Basic attack
	_execute_basic_attack()

func _is_combo_matched(combo_seq: Array) -> bool:
	if current_combo.size() < combo_seq.size():
		return false
	var recent := current_combo.slice(-combo_seq.size(), current_combo.size())
	
	# Manual array comparison
	if recent.size() != combo_seq.size():
		return false
	for i in range(recent.size()):
		if recent[i] != combo_seq[i]:
			return false
	return true

func _execute_combo(move_name: String) -> void:
	if anim.has_animation(move_name):
		active_move = move_name
		attack_step = current_combo.size()
		_change_state(State.ATTACK)

func _execute_basic_attack() -> void:
	var btn := current_combo[attack_step]
	var fallback := "Attack_%s_%d" % [btn, attack_step + 1]
	
	if anim.has_animation(fallback):
		active_move = fallback
		attack_step += 1
		_change_state(State.ATTACK)
	else:
		attack_step += 1
		_play_next_attack()

func _end_attack() -> void:
	active_move = ""
	attack_step = 0
	current_combo.clear()
	_change_state(State.IDLE)

# ==================================================
# COMBAT - DAMAGE
# ==================================================

func apply_hit(move: String, attacker_dir: int, is_finisher := false) -> void:
	if not MOVE_DATA.has(move):
		return
	
	var stats: Dictionary = MOVE_DATA[move]
	
	# Apply damage
	percent += float(stats["dmg"])
	combo_hits += 1
	
	# Calculate knockback
	var kb := float(stats["kb"])
	var scale := float(stats["scale"])
	var angle := deg_to_rad(float(stats["angle"]))
	var grounded := is_on_floor()
	
	var final_kb := (kb + percent * scale) / weight
	
	if grounded:
		angle = max(angle, deg_to_rad(35))
		final_kb *= 0.9
	
	pending_kb = Vector2(
		cos(angle) * final_kb * attacker_dir,
		-sin(angle) * final_kb
	)
	
	if grounded:
		pending_hitstun = clamp(final_kb * hitstun_scale * 0.6, 0.04, 0.07)
	else:
		pending_hitstun = clamp(final_kb * hitstun_scale * 1.3, 0.08, 0.16)
	
	_change_state(State.HITSTUN)

func _on_hitbox_hit(area: Area2D) -> void:
	if not area.is_in_group("hurtbox"):
		return
	
	var target := area.get_parent()
	if target == self or target.is_dead:
		return
	
	var dir := 1 if facing_right else -1
	
	# Check if this is a finisher move
	var is_finisher := false
	for combo_data in COMBO_SEQUENCES:
		if combo_data["move"] == active_move:
			is_finisher = true
			break
	
	target.apply_hit(active_move, dir, is_finisher)
	hitbox.monitoring = false

# ==================================================
# ANIMATION
# ==================================================

func _play_state_animation() -> void:
	var anim_name := _get_animation_name()
	if anim_name and anim.current_animation != anim_name:
		anim.play(anim_name)

func _get_animation_name() -> String:
	if current_state == State.IDLE:
		return "Idle"
	elif current_state == State.IDLE_TURN:
		return "Idle_Turn"
	elif current_state == State.WALK:
		return "Walk"
	elif current_state == State.WALK_TURN:
		return "Walk_Turn"
	elif current_state == State.RUN:
		return "Run"
	elif current_state == State.RUN_TURN:
		return "Run_Turn"
	elif current_state == State.RUN_TO_IDLE:
		return "Run_to_Idle"
	elif current_state == State.DASH:
		return "Dash"
	elif current_state == State.SLIDE:
		return "Slide"
	elif current_state == State.JUMP:
		return "Jump"
	elif current_state == State.FALL:
		return "Fall"
	elif current_state == State.WALL_SLIDE:
		return "Wall_Slide"
	elif current_state == State.WALL_JUMP:
		return "Wall_Jump"
	elif current_state == State.SHIELD:
		return "Shield"
	elif current_state == State.HITSTUN:
		return "Hurt"
	elif current_state == State.TUMBLE:
		return "Hurt_Air"
	elif current_state == State.DEATH:
		return "Death"
	elif current_state == State.ATTACK:
		return active_move
	elif current_state == State.ATTACK_END:
		return "%s_End" % active_move
	
	return ""

func _on_anim_finished(anim_name: String) -> void:
	if current_state == State.ATTACK:
		_change_state(State.ATTACK_END)
	elif current_state == State.ATTACK_END:
		_change_state(State.IDLE)
	elif current_state == State.WALL_JUMP:
		_change_state(State.FALL)

# ==================================================
# TIMERS
# ==================================================

func _update_timers(delta: float) -> void:
	if combo_timer > 0:
		combo_timer -= delta
		if combo_timer <= 0:
			_end_attack()

# ==================================================
# UTILITY
# ==================================================

func A(action: String) -> String:
	return "%s_p1" % action

func _die() -> void:
	if stocks > 0:
		stocks -= 1
		reset_after_respawn()
	else:
		queue_free()

func reset_after_respawn() -> void:
	percent = 0
	shield = shield_max
	velocity = Vector2.ZERO
	jump_count = 0
	is_dead = false
	_change_state(State.IDLE)
