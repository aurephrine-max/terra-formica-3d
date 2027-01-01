class_name GPUVRAMManager
extends Node

enum QualityPreset {
	LOW = 0,
	MEDIUM = 1,
	HIGH = 2,
	ULTRA = 3,
}

enum UpscalerMode {
	OFF = 0,
	FSR_1 = 1,
	FSR_2 = 2,
	DLSS = 3,
}

enum UpscalerQuality {
	NATIVE = 0,
	ULTRA_QUALITY = 1,
	QUALITY = 2,
	BALANCED = 3,
	PERFORMANCE = 4,
	CUSTOM = 5,
}

const PRESET_NAMES: Array[String] = ["Low", "Medium", "High", "Ultra"]
const UPSCALER_NAMES: Array[String] = ["Off", "FSR 1.0", "FSR 2.2", "DLSS"]
const UPSCALE_QUALITY_NAMES: Array[String] = ["Native", "Ultra Q", "Quality", "Balanced", "Perf", "Custom"]

static func get_upscale_quality_scale(q: int, custom_scale: float = 1.0) -> float:
	match q:
		UpscalerQuality.NATIVE:
			return 1.0
		UpscalerQuality.ULTRA_QUALITY:
			return 0.77
		UpscalerQuality.QUALITY:
			return 0.67
		UpscalerQuality.BALANCED:
			return 0.59
		UpscalerQuality.PERFORMANCE:
			return 0.50
		_:
			return clampf(custom_scale, 0.50, 1.0)

var gpu_adapter: String = "Unknown"
var gpu_vendor: String = "Unknown"
var render_api: String = "Headless"
var vram_budget_mb: int = 512
var total_evictions: int = 0
var dlss_available: bool = false
var dlss_status_reason: String = ""
var active_upscaler_mode: int = UpscalerMode.OFF
var active_upscaler_label: String = "Off"
var active_render_scale: float = 1.0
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
				"render_scale": 0.50,
				"upscaler_mode": UpscalerMode.FSR_2,
				"upscaler_quality": UpscalerQuality.PERFORMANCE,
				"fsr_sharpness": 0.25,
				"render_distance": 2,
				"vram_budget_mb": 256,
			}
		QualityPreset.MEDIUM:
			return {
				"graphics_preset": QualityPreset.MEDIUM,
				"msaa_3d": Viewport.MSAA_DISABLED,
				"ssao_enabled": false,
				"glow_enabled": true,
				"shadows_enabled": true,
				"render_scale": 0.67,
				"upscaler_mode": UpscalerMode.FSR_2,
				"upscaler_quality": UpscalerQuality.QUALITY,
				"fsr_sharpness": 0.20,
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
				"upscaler_mode": UpscalerMode.OFF,
				"upscaler_quality": UpscalerQuality.NATIVE,
				"fsr_sharpness": 0.20,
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
				"upscaler_mode": UpscalerMode.OFF,
				"upscaler_quality": UpscalerQuality.NATIVE,
				"fsr_sharpness": 0.20,
				"render_distance": 3,
				"vram_budget_mb": 768,
			}

func detect_gpu_info() -> void:
	_initialized = true
	if DisplayServer.get_name() == "headless":
		gpu_adapter = "Headless (Software)"
		gpu_vendor = "Godot"
		render_api = "Dummy"
		dlss_available = false
		dlss_status_reason = "DLSS requires an NVIDIA RTX GPU + Streamline GDExtension (not bundled in Godot 4.8). Using FSR 2.2 fallback."
		return
	var name_str: String = RenderingServer.get_video_adapter_name()
	var vendor_str: String = RenderingServer.get_video_adapter_vendor()
	var api_ver: String = RenderingServer.get_video_adapter_api_version()
	var method_str: String = str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "forward_plus"))
	gpu_adapter = name_str if name_str != "" else "Unknown GPU"
	gpu_vendor = vendor_str if vendor_str != "" else "Unknown"
	render_api = "%s (%s)" % [method_str, api_ver] if api_ver != "" else method_str

	var is_nvidia: bool = gpu_vendor.to_lower().contains("nvidia") or gpu_adapter.to_lower().contains("nvidia") or gpu_adapter.to_lower().contains("rtx") or gpu_adapter.to_lower().contains("geforce")
	var has_dlss_ext: bool = (
		Engine.has_singleton("DLSS")
		or Engine.has_singleton("StreamlineDLSS")
		or ClassDB.class_exists("DLSS")
		or ClassDB.class_exists("StreamlineDLSS")
	)
	dlss_available = (is_nvidia and has_dlss_ext)
	if dlss_available:
		dlss_status_reason = "NVIDIA DLSS ready."
	elif not is_nvidia:
		dlss_status_reason = "DLSS requires an NVIDIA RTX GPU (detected %s). Use AMD FSR 2.2 instead — works on all GPUs." % gpu_adapter
	else:
		dlss_status_reason = "NVIDIA GPU detected, but no Streamline/DLSS GDExtension is installed (not bundled in Godot 4.8). Falling back to FSR 2.2."

func apply_settings(settings: Dictionary, viewport: Viewport, lighting_rig: LightingRig, world: VoxelWorld) -> void:
	if not _initialized:
		detect_gpu_info()
	vram_budget_mb = clampi(int(settings.get("vram_budget_mb", 768)), 128, 4096)
	var msaa_val: int = clampi(int(settings.get("msaa_3d", Viewport.MSAA_2X)), Viewport.MSAA_DISABLED, Viewport.MSAA_4X)
	var rscale: float = clampf(float(settings.get("render_scale", 1.0)), 0.50, 1.0)
	var req_mode: int = clampi(int(settings.get("upscaler_mode", UpscalerMode.OFF)), UpscalerMode.OFF, UpscalerMode.DLSS)
	var u_qual: int = clampi(int(settings.get("upscaler_quality", UpscalerQuality.NATIVE)), UpscalerQuality.NATIVE, UpscalerQuality.CUSTOM)
	var fsr_sharp: float = clampf(float(settings.get("fsr_sharpness", 0.20)), 0.0, 2.0)
	var ssao_on: bool = bool(settings.get("ssao_enabled", true))
	var glow_on: bool = bool(settings.get("glow_enabled", true))
	var shadows_on: bool = bool(settings.get("shadows_enabled", true))

	var eff_scale: float = get_upscale_quality_scale(u_qual, rscale) if req_mode != UpscalerMode.OFF else rscale
	var dlss_fallback: bool = false
	var eff_mode: int = req_mode
	if req_mode == UpscalerMode.DLSS and not dlss_available:
		eff_mode = UpscalerMode.FSR_2
		dlss_fallback = true

	active_upscaler_mode = eff_mode
	active_render_scale = eff_scale

	if eff_mode == UpscalerMode.DLSS and dlss_available:
		if Engine.has_singleton("DLSS"):
			var dlss_s: Object = Engine.get_singleton("DLSS")
			if dlss_s != null and dlss_s.has_method("set_scale"):
				dlss_s.call("set_scale", eff_scale)
		elif Engine.has_singleton("StreamlineDLSS"):
			var sl_s: Object = Engine.get_singleton("StreamlineDLSS")
			if sl_s != null and sl_s.has_method("set_quality"):
				sl_s.call("set_quality", u_qual)
		active_upscaler_label = "DLSS %d%%" % int(round(eff_scale * 100.0))
	elif eff_mode == UpscalerMode.FSR_2:
		var pct2: int = int(round(eff_scale * 100.0))
		if dlss_fallback:
			active_upscaler_label = "FSR2 %d%% (DLSS fallback)" % pct2
		else:
			active_upscaler_label = "FSR2 AA" if eff_scale >= 0.99 else "FSR2 %d%%" % pct2
	elif eff_mode == UpscalerMode.FSR_1:
		active_upscaler_label = "FSR1 %d%%" % int(round(eff_scale * 100.0))
	else:
		active_upscaler_label = "Off"

	if viewport != null:
		viewport.scaling_3d_scale = eff_scale
		match eff_mode:
			UpscalerMode.FSR_1:
				viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
				viewport.fsr_sharpness = fsr_sharp
				viewport.msaa_3d = msaa_val as Viewport.MSAA
			UpscalerMode.FSR_2, UpscalerMode.DLSS:
				viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
				viewport.fsr_sharpness = fsr_sharp
				viewport.use_taa = false
				viewport.msaa_3d = Viewport.MSAA_DISABLED
			_:
				viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
				viewport.msaa_3d = msaa_val as Viewport.MSAA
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
		"upscaler": active_upscaler_label,
		"upscaler_mode": active_upscaler_mode,
		"render_scale": active_render_scale,
		"dlss_available": dlss_available,
		"dlss_reason": dlss_status_reason,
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
