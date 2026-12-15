extends Node3D
# A visual pivot under a stable physics root. One two-beat bar per second.
static var intensity := 0.0
static var serial := 0
var style := "cast"
var offset := 0.0


func _init(role:String = "cast", phase:float = -100.0):
	style = role
	serial += 1
	offset = phase if phase > -90 else (PI if serial % 2 else 0.0) + 0.19 * sin(serial * 2.4)
	process_priority = 10

func _process(dt:float) -> void:
	if intensity == 0.0:
		if transform != Transform3D.IDENTITY:
			transform = Transform3D.IDENTITY
			if style == "cast":
				var parts: Array = get_parent().get_meta("parts")
				parts[0].rotation.z = 0.0
				parts[0].position = Vector3(0,0.64,0)
				for i in [2,3]:
					parts[i].scale.y = 1
					parts[i].position.y = 0.58
		return
	if not is_visible_in_tree():
		return
	# The secondary motion trails the downbeat like a loose spring.
	var a := TAU * Time.get_ticks_msec() * 0.001 + offset
	var sway := sin(a) + 0.09 * sin(3.0 * a)
	var dip := cos(a * 2.0)
	var bounce := (0.87 * dip - 0.13 * cos(4.0 * a)) * intensity
	var drag := sin(a - 0.57) * intensity
	sway *= intensity
	if style == "block":
		# Shear about street level. Foundations, thresholds and curbs stay put.
		basis = Basis(Vector3.RIGHT, Vector3(0.064 * sway, 1.0 + 0.064 * bounce, 0.032 * drag), Vector3.BACK)
	elif style == "ship":
		var thrust: float = float(get_parent().get_meta("swing_power", 0.0))
		var air := clampf(thrust * 4.0, 0, 1)
		position.y = 0.12 * bounce * air
		rotation.z = 0.032 * drag * air
		rotation.x = 0.015 * bounce * air
		scale = Vector3(1.0 - bounce * 0.013, 1.0 + bounce * 0.036, 1.0 - 0.016 * bounce)
	elif style == "ride":
		position.y = 0.10 * bounce
		rotation.z = 0.062 * sway
		rotation.x = 0.026 * drag
	else:
		var actor := get_parent()
		var pose: Dictionary = actor.get_meta("pose", {})
		var sitting := float(pose.get("hR",0)) < -1.25 and float(pose.get("hL",0)) < -1.25
		var strength := 0.38 if sitting else 1.0
		var stretch := 1.0 + 0.094 * bounce * strength
		var width := 1.0 / sqrt(stretch)
		basis = Basis(Vector3.RIGHT * width, Vector3(0.096 * sway * strength, stretch, 0.019 * drag), Vector3.BACK * width)
		position.y = (1.0 - stretch) * 0.85 if sitting else 0.0
		var pieces: Array = actor.get_meta("parts")
		var head: Node3D = pieces[0]
		head.rotation.z = 0.093 * drag - 0.035 * sway
		head.position.x = 0.033 * drag
		head.position.y = 0.64 + 0.041 * sin(a * 2.0 - 0.8) * intensity
		for i in 2:
			var arm: Node3D = pieces[2+i]
			arm.scale.y = 1.0 + strength * 0.085 * intensity * sin(2.0 * a - 1.0 + i * 0.42)
			arm.position.y = 0.58 + (1 - 2 * i) * 0.052 * drag * strength