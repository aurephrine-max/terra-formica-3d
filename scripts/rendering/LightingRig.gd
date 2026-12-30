class_name LightingRig
extends Node3D

var world_env: WorldEnvironment
var env: Environment
var sky_mat: ProceduralSkyMaterial
var sun_light: DirectionalLight3D
var fill_light: OmniLight3D

func _ready() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky: Sky = Sky.new()
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.26, 0.50, 0.78)
	sky_mat.sky_horizon_color = Color(0.76, 0.80, 0.78)
	sky_mat.ground_bottom_color = Color(0.16, 0.13, 0.10)
	sky_mat.ground_horizon_color = Color(0.45, 0.42, 0.36)
	sky.sky_material = sky_mat
	env.sky = sky

	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.48, 0.44, 0.38)
	env.ambient_light_energy = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.ssao_enabled = true
	env.fog_enabled = true
	env.fog_light_color = Color(0.68, 0.72, 0.68)
	env.fog_density = 0.008

	world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	sun_light = DirectionalLight3D.new()
	sun_light.name = "SunLight"
	sun_light.shadow_enabled = true
	sun_light.shadow_bias = 0.03
	sun_light.directional_shadow_max_distance = 75.0
	sun_light.light_energy = 1.45
	sun_light.light_color = Color(1.0, 0.94, 0.82)
	sun_light.rotation_degrees = Vector3(-48.0, 32.0, 0.0)
	add_child(sun_light)

	# Warm subterranean fill light so sliced tunnels & chambers stay vivid and readable
	fill_light = OmniLight3D.new()
	fill_light.name = "NestFillLight"
	fill_light.position = Vector3(float(GameConstants.QUEEN_POS.x), 9.5, float(GameConstants.QUEEN_POS.z))
	fill_light.omni_range = 42.0
	fill_light.light_color = Color(1.0, 0.84, 0.60)
	fill_light.light_energy = 0.4
	fill_light.shadow_enabled = false
	add_child(fill_light)

func update_lighting(day_time: float, slice_y: int, focus_pos: Vector3 = Vector3(32.0, 6.0, 32.0)) -> void:
	if env == null or sun_light == null:
		return

	# Sun angle sweeps nicely across day/night
	var sun_elev: float = sin((day_time - 0.12) * TAU)
	var is_day: bool = sun_elev > -0.05
	var day_factor: float = clampf((sun_elev + 0.15) / 0.55, 0.0, 1.0)
	var dusk_factor: float = clampf(1.0 - absf(sun_elev - 0.08) * 4.5, 0.0, 1.0)

	sun_light.rotation_degrees = Vector3(-lerpf(22.0, 62.0, day_factor), 25.0 + day_time * 120.0, 0.0)
	var day_col: Color = Color(1.0, 0.94, 0.82)
	var dusk_col: Color = Color(1.0, 0.62, 0.36)
	var night_col: Color = Color(0.46, 0.56, 0.86)
	sun_light.light_color = night_col.lerp(day_col, day_factor).lerp(dusk_col, dusk_factor * 0.65)
	sun_light.light_energy = lerpf(0.55, 1.50, day_factor)

	sky_mat.sky_top_color = Color(0.06, 0.08, 0.18).lerp(Color(0.24, 0.49, 0.80), day_factor)
	sky_mat.sky_horizon_color = Color(0.14, 0.16, 0.28).lerp(Color(0.76, 0.81, 0.80), day_factor).lerp(Color(0.92, 0.56, 0.36), dusk_factor * 0.65)
	env.fog_light_color = sky_mat.sky_horizon_color

	var underground: bool = (slice_y <= 7)
	if underground:
		env.ambient_light_color = Color(0.56, 0.48, 0.38)
		env.ambient_light_energy = 0.82
		fill_light.light_energy = 2.6
		fill_light.position = Vector3(focus_pos.x, float(slice_y) + 4.5, focus_pos.z)
	else:
		env.ambient_light_color = Color(0.24, 0.26, 0.36).lerp(Color(0.48, 0.46, 0.40), day_factor)
		env.ambient_light_energy = lerpf(0.45, 0.72, day_factor)
		fill_light.light_energy = 0.65 if is_day else 1.25
		fill_light.position = Vector3(focus_pos.x, 13.0, focus_pos.z - 4.0)
