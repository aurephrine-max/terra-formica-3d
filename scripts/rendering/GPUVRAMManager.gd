class_name GPUVRAMManager
extends Node

enum QualityPreset {
	LOW = 0,
	MEDIUM = 1,
	HIGH = 2,
	ULTRA = 3,
}

const PRESET_NAMES: Array[String] = ["Low", "Medium", "High", "Ultra"]

var gpu_adapter: String = "Unknown"
var gpu_vendor: String = "Unknown"
var render_api: String = "Headless"
var vram_budget_mb: int = 512
var total_evictions: int = 0
var _initialized: bool = false

static func get_preset_settings(preset: int) -> Dictionary:
	match clampi(preset, QualityPreset.LOW, QualityPreset.ULTRA):
		QualityPreset.LOW:
			return {
				"graphics_preset": QualityPreset.LOW,
				"msaa_3d": Viewport.MSAA_DISABLED,
				"ssao_enabled": false,
				"glow_enabled": false,
				"shadows_enabled": false,
				"render_scale": 0.75,
				"render_distance": 2,
				"vram_budget_mb": 256,
			}
		QualityPreset.MEDIUM:
			return {
				"graphics_preset": QualityPreset.MEDIUM,
				"msaa_3d": Viewport.MSAA_2X,
				"ssao_enabled": false,
				"glow_enabled": true,
				"shadows_enabled": true,
				"render_scale": 0.90,
				"render_distance": 3,
				"vram_budget_mb": 512,
			}
		QualityPreset.ULTRA:
			return {
				"graphics_preset": QualityPreset.ULTRA,
				"msaa_3d": Viewport.MSAA_4X,
				"ssao_enabled": true,
				"glow_enabled": true,
				"shadows_enabled": true,
				"render_scale": 1.0,
				"render_distance": 6,
				"vram_budget_mb": 1536,
			}
		_:
			# HIGH (default)
			return {
				"graphics_preset": QualityPreset.HIGH,
				"msaa_3d": Viewport.MSAA_2X,
				"ssao_enabled": true,
				"glow_enabled": true,
				"shadows_enabled": true,
				"render_scale": 1.0,
				"render_distance": 3,
				"vram_budget_mb": 768,
			}

func detect_gpu_info() -> void:
	_initialized = true
	if DisplayServer.get_name() == "headless":
		gpu_adapter = "Headless (Software)"
		gpu_vendor = "Godot"
		render_api = "Dummy"
		return
	var name_str: String = RenderingServer.get_video_adapter_name()
	var vendor_str: String = RenderingServer.get_video_adapter_vendor()
	var api_ver: String = RenderingServer.get_video_adapter_api_version()
	var method_str: String = str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "forward_plus"))
	gpu_adapter = name_str if name_str != "" else "Unknown GPU"
	gpu_vendor = vendor_str if vendor_str != "" else "Unknown"
	render_api = "%s (%s)" % [method_str, api_ver] if api_ver != "" else method_str

func apply_settings(settings: Dictionary, viewport: Viewport, lighting_rig: LightingRig, world: VoxelWorld) -> void:
	if not _initialized:
		detect_gpu_info()
	vram_budget_mb = clampi(int(settings.get("vram_budget_mb", 768)), 128, 4096)
	var msaa_val: int = clampi(int(settings.get("msaa_3d", Viewport.MSAA_2X)), Viewport.MSAA_DISABLED, Viewport.MSAA_4X)
	var rscale: float = clampf(float(settings.get("render_scale", 1.0)), 0.50, 1.0)
	var ssao_on: bool = bool(settings.get("ssao_enabled", true))
	var glow_on: bool = bool(settings.get("glow_enabled", true))
	var shadows_on: bool = bool(settings.get("shadows_enabled", true))

	if viewport != null:
		viewport.msaa_3d = msaa_val as Viewport.MSAA
		viewport.scaling_3d_scale = rscale
		var atlas_sz: int = 0
		if shadows_on:
			atlas_sz = 4096 if vram_budget_mb >= 1024 else (2048 if vram_budget_mb >= 512 else 1024)
		viewport.positional_shadow_atlas_size = atlas_sz

	if lighting_rig != null:
		lighting_rig.apply_graphics_settings(ssao_on, glow_on, shadows_on)

	if world != null:
		world.max_inactive_cached_chunks = clampi(int(float(vram_budget_mb) * 0.16), 24, 240)

	Engine.max_fps = clampi(int(settings.get("max_fps", 0)), 0, 360)
	if DisplayServer.get_name() != "headless":
		var vm: int = clampi(int(settings.get("vsync_mode", 0)), 0, 2)
		var mode: DisplayServer.VSyncMode = DisplayServer.VSYNC_DISABLED
		if vm == 1:
			mode = DisplayServer.VSYNC_ENABLED
		elif vm == 2:
			mode = DisplayServer.VSYNC_MAILBOX
		DisplayServer.window_set_vsync_mode(mode)

func get_telemetry(world: VoxelWorld = null, ecosystem: SurfaceEcosystem = null) -> Dictionary:
	if not _initialized:
		detect_gpu_info()
	var chunk_bytes: int = world.get_estimated_chunk_vram_bytes() if world != null else 0
	var vram_bytes: int = 0
	var draw_calls: int = 0
	var primitives: int = 0
	if DisplayServer.get_name() != "headless":
		vram_bytes = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED))
		draw_calls = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		primitives = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
		var rd: RenderingDevice = RenderingServer.get_rendering_device()
		if rd != null:
			var rd_mem: int = int(rd.get_memory_usage(RenderingDevice.MEMORY_TOTAL))
			if rd_mem > vram_bytes:
				vram_bytes = rd_mem
	if vram_bytes <= 0:
		vram_bytes = chunk_bytes

	var budget_bytes: int = maxi(1, vram_budget_mb * 1024 * 1024)
	var vram_mb: float = float(vram_bytes) / (1024.0 * 1024.0)
	var pressure: float = clampf(float(vram_bytes) / float(budget_bytes), 0.0, 2.0)
	var decor_batches: int = ecosystem.get_decor_draw_batch_count() if ecosystem != null else 0

	return {
		"adapter": gpu_adapter,
		"vendor": gpu_vendor,
		"api": render_api,
		"vram_used_bytes": vram_bytes,
		"vram_used_mb": vram_mb,
		"vram_budget_mb": vram_budget_mb,
		"pressure": pressure,
		"chunk_vram_bytes": chunk_bytes,
		"draw_calls": draw_calls,
		"primitives": primitives,
		"decor_batches": decor_batches,
		"evictions": total_evictions,
	}

func enforce_vram_budget(world: VoxelWorld, focus_pos: Vector3) -> int:
	if world == null:
		return 0
	var tel: Dictionary = get_telemetry(world, null)
	var used_bytes: int = int(tel["vram_used_bytes"])
	var chunk_bytes: int = int(tel["chunk_vram_bytes"])
	var budget_bytes: int = vram_budget_mb * 1024 * 1024

	var inactive_built: int = 0
	for ch in world.chunks:
		if ch.is_built and not ch.is_active:
			inactive_built += 1

	var over_budget: bool = (used_bytes > budget_bytes)
	var over_cache: bool = (inactive_built > world.max_inactive_cached_chunks)
	if not over_budget and not over_cache:
		return 0

	var target_chunk_bytes: int = -1
	if over_budget:
		var non_chunk: int = maxi(0, used_bytes - chunk_bytes)
		var target_total: int = int(float(budget_bytes) * 0.85)
		target_chunk_bytes = maxi(0, target_total - non_chunk)
	var max_evict: int = maxi(0, inactive_built - world.max_inactive_cached_chunks) if (not over_budget and over_cache) else 9999
	var evicted: int = world.evict_lru_inactive_chunks(focus_pos, target_chunk_bytes, max_evict)
	total_evictions += evicted
	return evicted
