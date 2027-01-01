class_name LightingRig
extends Node3D

var world_env: WorldEnvironment
var env: Environment
var sky_mat: ProceduralSkyMaterial
var sun_light: DirectionalLight3D
var rim_light: DirectionalLight3D
var fill_light: OmniLight3D
var exposure_mult: float = 1.0
var _last_sky_day: float = -1.0
var _last_sky_dusk: float = -1.0
var _last_light_day: float = -1.0
var _last_light_slice: int = -999
var _last_light_focus: Vector3 = Vector3(-9999.0, 0.0, 0.0)

func set_exposure_mult(mult: float) -> void:
	exposure_mult = clampf(mult, 0.60, 1.30)
	if env != null:
		env.tonemap_exposure = 0.86 * exposure_mult

func apply_graphics_settings(ssao_on: bool, glow_on: bool, shadows_on: bool) -> void:
	if env != null:
		env.ssao_enabled = ssao_on
		env.glow_enabled = glow_on
	if sun_light != null:
		sun_light.shadow_enabled = shadows_on

func _ready() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky: Sky = Sky.new()
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_energy_multiplier = 0.78
	sky_mat.sky_top_color = Color(0.18, 0.36, 0.62)
	sky_mat.sky_horizon_color = Color(0.52, 0.58, 0.56)
	sky_mat.ground_bottom_color = Color(0.16, 0.13, 0.10)
	sky_mat.ground_horizon_color = Color(0.45, 0.42, 0.36)
	sky.sky_material = sky_mat
	env.sky = sky

	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.36, 0.35, 0.31)
	env.ambient_light_energy = 0.48
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.86 * exposure_mult
	env.ssao_enabled = true
	env.ssao_radius = 0.90
	env.ssao_intensity = 1.45
	env.glow_enabled = true
	env.glow_intensity = 0.36
	env.glow_bloom = 0.10
	env.glow_hdr_threshold = 1.02
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.10
	env.fog_enabled = true
	env.fog_light_color = Color(0.50, 0.55, 0.52)
	env.fog_density = 0.008

	world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	sun_light = DirectionalLight3D.new()
	sun_light.name = "SunLight"
	sun_light.shadow_enabled = true
	sun_light.shadow_bias = 0.03
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun_light.directional_shadow_blend_splits = false
	sun_light.directional_shadow_max_distance = 75.0
	sun_light.light_energy = 0.90
	sun_light.light_color = Color(1.0, 0.94, 0.82)
	sun_light.rotation_degrees = Vector3(-48.0, 32.0, 0.0)
	add_child(sun_light)

	# Shadowless cool rim/bounce light to sculpt chitin clearcoat & faceted terrain
	rim_light = DirectionalLight3D.new()
	rim_light.name = "RimBounceLight"
	rim_light.shadow_enabled = false
	rim_light.light_color = Color(0.62, 0.78, 1.0)
	rim_light.light_energy = 0.24
	rim_light.rotation_degrees = Vector3(-28.0, -148.0, 0.0)
	add_child(rim_light)

	# Warm subterranean fill light so sliced tunnels & chambers stay vivid and readable
	fill_light = OmniLight3D.new()
	fill_light.name = "NestFillLight"
	fill_light.position = Vector3(float(GameConstants.QUEEN_POS.x), 9.5, float(GameConstants.QUEEN_POS.z))
	fill_light.omni_range = 42.0
	fill_light.light_color = Color(1.0, 0.84, 0.60)
	fill_light.light_energy = 0.20
	fill_light.shadow_enabled = false
	add_child(fill_light)

func update_lighting(day_time: float, slice_y: int, focus_pos: Vector3 = Vector3(48.0, 6.0, 48.0)) -> void:
	if env == null or sun_light == null:
		return
	if absf(day_time - _last_light_day) < 0.0004 and slice_y == _last_light_slice and focus_pos.distance_squared_to(_last_light_focus) < 0.25:
		return
	_last_light_day = day_time
	_last_light_slice = slice_y
	_last_light_focus = focus_pos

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
	var underground: bool = (slice_y <= 7)
	sun_light.light_energy = lerpf(0.28, 0.45, day_factor) if underground else lerpf(0.45, 0.92, day_factor)

	if absf(day_factor - _last_sky_day) > 0.004 or absf(dusk_factor - _last_sky_dusk) > 0.004:
		_last_sky_day = day_factor
		_last_sky_dusk = dusk_factor
		sky_mat.sky_top_color = Color(0.06, 0.08, 0.18).lerp(Color(0.18, 0.36, 0.62), day_factor)
		sky_mat.sky_horizon_color = Color(0.14, 0.16, 0.28).lerp(Color(0.52, 0.58, 0.56), day_factor).lerp(Color(0.76, 0.46, 0.28), dusk_factor * 0.65)
		env.fog_light_color = sky_mat.sky_horizon_color

	if underground:
		env.ambient_light_color = Color(0.42, 0.36, 0.28)
		env.ambient_light_energy = 0.58
		fill_light.light_energy = 1.45
		fill_light.position = Vector3(focus_pos.x, float(slice_y) + 4.5, focus_pos.z)
		if rim_light != null:
			rim_light.light_energy = 0.16
	else:
		env.ambient_light_color = Color(0.22, 0.24, 0.32).lerp(Color(0.36, 0.35, 0.31), day_factor)
		env.ambient_light_energy = lerpf(0.38, 0.48, day_factor)
		fill_light.light_energy = 0.15 if is_day else 0.75
		fill_light.position = Vector3(focus_pos.x, 13.0, focus_pos.z - 4.0)
		if rim_light != null:
			rim_light.light_energy = lerpf(0.14, 0.26, day_factor)
