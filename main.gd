extends Node3D
# name, color, engine force, top speed m/s, rear grip
const CARS = [["Bavaria M", Color(0.1,0.3,0.9), 2600.0, 45.0, 3.0],
	["Stuttgart S", Color(0.9,0.75,0.1), 2900.0, 50.0, 3.4],
	["Bull V12", Color(0.85,0.08,0.08), 3400.0, 58.0, 2.6]]
var car: VehicleBody3D
var rear = []
var paint: StandardMaterial3D
var smoke: CPUParticles3D
var cam: Camera3D
var hud: Label
var pads = {}
var touches = {}
var pieces = []
var cursor = Vector3(0, 20, -10)
var heading = 0.0
var last_kind = ""
var checkpoint = Transform3D()
var car_id = 0
var turbo = 1.0
var score = 0.0
var combo = 0.0
var best = 0.0
var audio: AudioStreamGeneratorPlayback
var phase = 0.0

func mat(c, metal = 0.0, rough = 0.8):
	var m = StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metal
	m.roughness = rough
	return m

func box(parent, size, pos, m):
	var n = MeshInstance3D.new()
	var b = BoxMesh.new()
	b.size = size
	n.mesh = b
	n.position = pos
	n.material_override = m
	parent.add_child(n)
	return n

func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	randomize()
	var env = WorldEnvironment.new()
	env.environment = Environment.new()
	var sky = Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.environment.background_mode = Environment.BG_SKY
	env.environment.sky = sky
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment.fog_enabled = true
	env.environment.fog_density = 0.002
	add_child(env)
	var sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.shadow_enabled = true
	add_child(sun)
	cam = Camera3D.new()
	cam.far = 800
	add_child(cam)
	var cfg = ConfigFile.new()
	if cfg.load("user://save.cfg") == OK:
		best = cfg.get_value("save", "best", 0.0)
		car_id = cfg.get_value("save", "car", 0)
	checkpoint = Transform3D(Basis(), Vector3(0, 21.5, 0))
	make_car()
	add_road(60.0, 0.0, 14.0)
	make_ui()
	var p = AudioStreamPlayer.new()
	var gen = AudioStreamGenerator.new()
	gen.mix_rate = 22050
	gen.buffer_length = 0.1
	p.stream = gen
	p.volume_db = -10
	add_child(p)
	p.play()
	audio = p.get_stream_playback()
	reset_car()

func make_car():
	car = VehicleBody3D.new()
	car.mass = 900
	car.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	car.center_of_mass = Vector3(0, -0.3, 0)
	var col = CollisionShape3D.new()
	col.shape = BoxShape3D.new()
	col.shape.size = Vector3(1.8, 0.6, 3.8)
	col.position.y = 0.2
	car.add_child(col)
	paint = mat(CARS[car_id][1], 0.7, 0.2)
	box(car, Vector3(1.9, 0.5, 4.0), Vector3(0, 0.2, 0), paint)
	box(car, Vector3(1.6, 0.5, 1.8), Vector3(0, 0.7, -0.3), mat(Color(0.05,0.08,0.12), 0.5, 0.05))
	box(car, Vector3(1.9, 0.08, 0.4), Vector3(0, 0.75, -1.85), paint)
	for x in [-0.65, 0.65]:
		box(car, Vector3(0.4, 0.15, 0.05), Vector3(x, 0.3, 2.01), mat(Color(1,1,0.8)))
		box(car, Vector3(0.4, 0.15, 0.05), Vector3(x, 0.3, -2.01), mat(Color(1,0,0)))
	for z in [1.35, -1.35]:
		for x in [-0.95, 0.95]:
			var w = VehicleWheel3D.new()
			w.position = Vector3(x, 0.1, z)
			w.wheel_radius = 0.4
			w.wheel_friction_slip = 3.5
			w.wheel_rest_length = 0.2
			w.suspension_stiffness = 45
			w.suspension_max_force = 12000
			w.use_as_steering = z > 0
			w.use_as_traction = z < 0
			w.wheel_roll_influence = 0.3
			var tyre = MeshInstance3D.new()
			var cyl = CylinderMesh.new()
			cyl.top_radius = 0.4
			cyl.bottom_radius = 0.4
			cyl.height = 0.35
			tyre.mesh = cyl
			tyre.rotation.z = PI / 2
			tyre.material_override = mat(Color(0.03,0.03,0.03))
			w.add_child(tyre)
			box(w, Vector3(0.37, 0.5, 0.12), Vector3.ZERO, mat(Color(0.8,0.8,0.85), 1.0, 0.25))
			car.add_child(w)
			if z < 0:
				rear.append(w)
	smoke = CPUParticles3D.new()
	smoke.position = Vector3(0, -0.2, -1.8)
	smoke.amount = 40
	smoke.local_coords = false
	smoke.emitting = false
	smoke.direction = Vector3.UP
	smoke.gravity = Vector3(0, 1, 0)
	smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	smoke.emission_box_extents = Vector3(1, 0.1, 0.2)
	var s = SphereMesh.new()
	s.radius = 0.25
	s.height = 0.5
	s.radial_segments = 6
	s.rings = 3
	s.material = mat(Color(0.8,0.8,0.8,0.35))
	s.material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke.mesh = s
	car.add_child(smoke)
	car.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(car)

# one road slab from cursor, rising by "rise"
func add_road(length, rise, width):
	var start = cursor
	cursor += Vector3(sin(heading) * length, rise, cos(heading) * length)
	var dir = (cursor - start).normalized()
	var side = Vector3.UP.cross(dir).normalized()
	var body = StaticBody3D.new()
	var basis3 = Basis(side, dir.cross(side), dir)
	body.transform = Transform3D(basis3, (start + cursor) / 2 - basis3.y * 0.25)
	var size = Vector3(width, 0.5, start.distance_to(cursor) + 0.4)
	var col = CollisionShape3D.new()
	col.shape = BoxShape3D.new()
	col.shape.size = size
	body.add_child(col)
	box(body, size, Vector3.ZERO, mat(Color(0.18,0.19,0.22)))
	for x in [-width / 2 + 0.2, width / 2 - 0.2]:
		box(body, Vector3(0.25, 0.1, size.z), Vector3(x, 0.3, 0), mat(Color(1,0.75,0.1)))
	add_child(body)
	pieces.append({"node": body, "end": cursor.z, "start": start, "h": heading})

func add_section():
	var kinds = ["curve", "jump", "narrow", "hills", "slalom"]
	kinds.erase(last_kind)
	last_kind = kinds.pick_random()
	add_road(40.0, 0.0, 13.0)
	match last_kind:
		"curve":
			var turn = randf_range(0.1, 0.18) * (-1.0 if heading > 0 else 1.0)
			for i in 6:
				heading = clamp(heading + turn, -0.9, 0.9)
				add_road(14.0, 0.0, 12.0)
		"jump":
			add_road(16.0, 3.0, 11.0)
			var gap = randf_range(9.0, 14.0)
			cursor += Vector3(sin(heading) * gap, -3.0, cos(heading) * gap)
			add_road(65.0, 0.0, 15.0)
		"narrow":
			add_road(randf_range(30.0, 60.0), 0.0, randf_range(5.0, 7.0))
		"hills":
			for i in 2:
				var h = randf_range(2.0, 5.0)
				add_road(25.0, h, 11.0)
				add_road(25.0, -h, 11.0)
		"slalom":
			var side = 1.0
			for i in 3:
				add_road(28.0, 0.0, 14.0)
				var p = pieces[-1].node
				var at = Vector3(side * 3.5, 1.2, 0)
				box(p, Vector3(5, 2, 1), at, mat(Color(0.9,0.2,0.15)))
				var c = CollisionShape3D.new()
				c.shape = BoxShape3D.new()
				c.shape.size = Vector3(5, 2, 1)
				c.position = at
				p.add_child(c)
				side = -side

func label(text, rect, parent):
	var l = Label.new()
	l.text = text
	l.position = rect.position
	l.size = rect.size
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 28)
	parent.add_child(l)
	return l

func make_ui():
	var ui = CanvasLayer.new()
	ui.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(ui)
	var view = get_viewport().get_visible_rect().size
	var w = view.x
	var h = view.y
	var layout = {"LEFT": Rect2(30, h-180, 160, 150), "RIGHT": Rect2(210, h-180, 160, 150),
		"GAS": Rect2(w-190, h-210, 160, 180), "BRAKE": Rect2(w-370, h-160, 160, 130),
		"DRIFT": Rect2(w-370, h-310, 160, 130), "TURBO": Rect2(w-190, h-360, 160, 130),
		"CAR": Rect2(w-300, 20, 130, 70), "PAUSE": Rect2(w-160, 20, 130, 70)}
	for key in layout:
		var bg = ColorRect.new()
		bg.color = Color(0, 0, 0, 0.4)
		bg.position = layout[key].position
		bg.size = layout[key].size
		ui.add_child(bg)
		label(key, layout[key], ui)
		pads[key] = layout[key]
	hud = label("", Rect2(20, 10, 700, 120), ui)

func _input(event):
	if event is InputEventScreenTouch:
		if event.pressed:
			touches[event.index] = event.position
			if pads["PAUSE"].has_point(event.position):
				get_tree().paused = not get_tree().paused
			if pads["CAR"].has_point(event.position) and not get_tree().paused:
				car_id = (car_id + 1) % CARS.size()
				paint.albedo_color = CARS[car_id][1]
				save_game()
		else:
			touches.erase(event.index)
	elif event is InputEventScreenDrag:
		touches[event.index] = event.position

func _notification(what):
	if what == NOTIFICATION_APPLICATION_PAUSED:
		save_game()

func held(key):
	for p in touches.values():
		if pads[key].has_point(p):
			return true
	return false

func save_game():
	var cfg = ConfigFile.new()
	cfg.set_value("save", "best", best)
	cfg.set_value("save", "car", car_id)
	cfg.save("user://save.cfg")

func reset_car():
	var t = Transform3D(Basis(Vector3.UP, checkpoint.basis.get_euler().y), checkpoint.origin)
	if checkpoint == Transform3D():
		t.origin = Vector3(0, 21.5, 0)
	car.global_transform = t
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	combo = 0

func _process(_d):
	# input events are handled above; generate the engine tone here
	var hz = 55.0 + fmod(car.linear_velocity.length(), 12.0) * 9.0 + car.linear_velocity.length()
	for i in audio.get_frames_available():
		phase = fmod(phase + hz / 22050.0, 1.0)
		var v = (phase - 0.5) * 0.4 + sin(phase * TAU * 2.0) * 0.15
		if smoke.emitting:
			v += randf_range(-0.25, 0.25)
		audio.push_frame(Vector2(v, v))

func _physics_process(d):
	if get_tree().paused:
		return
	while cursor.z < car.position.z + 250:
		add_section()
	var spec = CARS[car_id]
	var vel = car.linear_velocity
	var speed = vel.length()
	var fwd = car.global_basis.z
	var grounded = rear[0].is_in_contact() or rear[1].is_in_contact()
	var boosting = held("TURBO") and turbo > 0.0
	car.engine_force = spec[2] if held("GAS") and speed < spec[3] else 0.0
	car.brake = 25.0 if held("BRAKE") else 0.0
	if held("BRAKE") and vel.dot(fwd) < 1.0:
		car.brake = 0.0
		car.engine_force = -spec[2] * 0.5
	var steer = (float(held("LEFT")) - float(held("RIGHT"))) * lerp(0.5, 0.18, clamp(speed / 40.0, 0.0, 1.0))
	car.steering = move_toward(car.steering, steer, d * 1.8)
	for w in rear:
		w.wheel_friction_slip = 1.1 if held("DRIFT") else spec[4]
	if boosting:
		turbo -= d * 0.35
		if grounded and speed < spec[3] + 15:
			car.apply_central_force(fwd * car.mass * 14.0)
	else:
		turbo = min(1.0, turbo + d * 0.06)
	if not grounded:
		car.apply_torque(Vector3.UP * (float(held("LEFT")) - float(held("RIGHT"))) * 900.0)
	var angle = 0.0
	if speed > 8.0 and grounded and vel.dot(fwd) > 0:
		angle = rad_to_deg(fwd.angle_to(vel))
	smoke.emitting = angle > 12.0
	if angle > 12.0:
		combo += d
		score += angle * speed * d * 0.1 * min(5.0, 1.0 + combo)
		turbo = min(1.0, turbo + d * 0.15)
		best = max(best, score)
	else:
		combo = max(0.0, combo - d * 2.0)
		if combo == 0.0 and score > 0.0:
			score = 0.0
			save_game()
	for p in pieces:
		if grounded and p.start.z < car.position.z and p.start.z > checkpoint.origin.z and p.node.get_child(0).shape.size.x == 13.0:
			checkpoint = Transform3D(Basis(Vector3.UP, p.h), p.start + Vector3(0, 1.5, 0) + Vector3(sin(p.h), 0, cos(p.h)) * 5)
	while pieces[0].end < min(car.position.z - 80, checkpoint.origin.z - 20):
		pieces.pop_front().node.queue_free()
	if car.position.y < checkpoint.origin.y - 20 or car.global_basis.y.y < 0.1 and speed < 2:
		reset_car()
	var target = car.position - Vector3(fwd.x, 0, fwd.z).normalized() * 9 + Vector3(0, 4, 0)
	cam.position = cam.position.lerp(target, min(1.0, d * 6))
	cam.look_at(car.position + Vector3(0, 1, 0))
	cam.fov = lerp(cam.fov, 90.0 if boosting else 72.0, d * 4)
	hud.text = "%s   %d km/h   Turbo %d%%\nDrift %d  x%.1f   Best %d" % [spec[0], speed * 3.6, turbo * 100, score, min(5.0, 1.0 + combo), best]
