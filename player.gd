extends Node3D

const SUBTITLES_SCRIPT := preload("res://addons/rubonnek.subtitles_importer/subtitles.gd")
const HANDY_BLE_RPC := preload("res://handy_ble_rpc.gd")
const SETTINGS_PATH := "user://vr_player.ini"
const MARKERS_PATH := "user://vr_player_markers.json"
const VIDEO_RECORDS_PATH := "user://vr_player_videos.json"
const PHONON_VOICE_NAMES := ["Zoey", "Honeysuckle"]
const DEFAULT_PHONON_VOICE := "Zoey"
const SCREEN_TYPE_NAMES := ["Dome 180", "Sphere 360", "Fisheye 180"]
const SCREEN_TYPE_IDS := ["dome", "sphere", "fisheye"]
const STEREO_MODE_IDS := ["off", "sbs", "tb"]
const PER_VIDEO_KEYS := [
	"screen_type",
	"stereo_mode",
	"view_zoom",
	"screen_horizontal_offset",
	"screen_height_offset",
	"convergence_offset",
	"left_eye_offset",
	"right_eye_offset",
	"swap_stereo_eyes",
	"image_brightness",
	"image_contrast",
	"image_saturation",
	"image_sharpness",
]

const RECORD_CORRECTIONS := [
	["x", "screen_horizontal_offset", 180.0, 0.0],
	["y", "screen_height_offset", 180.0, 0.0],
	["zoom", "view_zoom", 1.0, 0.0],
	["convergence", "convergence_offset", 180.0, 0.0],
	["br", "image_brightness", 100.0, 0.0],
	["cont", "image_contrast", 100.0, 1.0],
	["sat", "image_saturation", 100.0, 1.0],
	["sharp", "image_sharpness", 100.0, 0.0],
]
const RESUME_MIN_SECONDS := 15.0
const RESUME_END_MARGIN_SECONDS := 60.0
const RESUME_SAVE_INTERVAL := 10.0
const HANDY_API_BASE := "https://www.handyfeeling.com/api/handy/v2"
const HANDY_API_V3_BASE := "https://www.handyfeeling.com/api/handy-rest/v3"
const HANDY_HOSTING_UPLOAD_URL := "https://www.handyfeeling.com/api/hosting/v2/upload"
const HANDY_TIME_SAMPLES := 10
const VIDEO_EXTENSIONS := ["mp4", "mov", "m4v"]
const STEREO_NAMES := ["Monoscopic", "Side by side", "Over under"]
const ALPHA_NAMES := ["No alpha", "Alpha below", "Alpha right", "DeoVR corners", "External XALPHA"]
const COLOR_SPACE_NAMES := ["Auto", "BT.601", "BT.709 / sRGB", "BT.2020", "DCI-P3"]
const OUTPUT_GAMUT_NAMES := ["BT.709 / HMD fallback", "DCI-P3"]
const CONTROLLER_BINDING_NAMES := [
	"left_ax_button",
	"right_ax_button",
	"left_by_button",
	"right_by_button",
	"left_primary_click",
	"right_primary_click",
	"left_menu_button",
	"right_menu_button",
]
const DEFAULT_CONTROLLER_BINDINGS := {
	"menu": "right_ax_button",
	"browser": "right_menu_button",
	"search_address": "left_ax_button",
	"settings": "left_primary_click",
	"stereo": "right_by_button",
	"subtitles": "right_primary_click",
	"subtitle_voice": "left_by_button",
}
const MENU_ROWS := 6
const BROWSER_COLUMNS := 3
const SEARCH_CHARACTERS := "abcdefghijklmnopqrstuvwxyz0123456789 -_.:/@?&=#+"
const MENU_PANEL_SIZE := Vector2(4.0, 2.571428571)
const BROWSER_VIDEO_BRIDGE_SCRIPT := """
(() => {
  if (window.__vrPlayerMediaBridge) return;
  window.__vrPlayerMediaBridge = true;
  document.addEventListener("click", (event) => {
    const target = event.target;
	if (!target || typeof target.closest !== "function") return;
	const link = target.closest("a[href]");
    if (!link) return;
    let url;
    try {
      url = new URL(link.href, window.location.href);
    } catch (_error) {
      return;
    }
    const path = url.pathname.toLowerCase();
	if (!path.endsWith(".mp4") && !path.endsWith(".mov") && !path.endsWith(".m4v")) {
      return;
    }
    event.preventDefault();
    event.stopImmediatePropagation();
    window.sendIpcMessage(JSON.stringify({
	  type: "play_video",
      url: url.href
    }));
  }, true);
})();
"""

@export var default_library_path := r"G:\VR3" 
@export var web_library_url := "http://localhost/deovr.php"
@export var browser_home_url := "https://localhost/index.php"
@export_dir var web_document_root := r"C:\wamp64\www"
@export_range(0, 2) var stereo_mode := 1
@export_range(0, 4) var alpha_mode := 0
@export_range(0, 4) var color_space_mode := 0
@export_range(0, 1) var output_gamut_mode := 0
@export_range(-0.5, 0.5, 0.01) var image_brightness := 0.0
@export_range(0.0, 2.0, 0.05) var image_contrast := 1.0
@export_range(0.0, 2.0, 0.05) var image_saturation := 1.0
@export_range(0.0, 2.0, 0.05) var image_sharpness := 0.0
var current_video_markers: Array[float] = []
var current_video_timestamps: Array[Dictionary] = []
var video_records: Dictionary = {}
var video_records_loaded := false
var active_record_key := ""
var global_video_values: Dictionary = {}
var video_baseline_values: Dictionary = {}
var resume_pending_seconds := -1.0
var resume_save_elapsed := 0.0
var video_notice_text := ""
var video_notice_until := 0
var handy_enabled := false
var handy_api_version := 3
var handy_connection_key := "QLTPmgKK"
var handy_api_key := "QLTPmgKK"
var handy_manual_offset_ms := 0
var handy_server_offset_ms := 0
var handy_server_offset_samples: Array[int] = []
var handy_time_sample_sent_at_ms := 0
var handy_time_sync_in_progress := false
var handy_time_sync_request: HTTPRequest
var handy_script_download_request: HTTPRequest
var handy_hosting_request: HTTPRequest
var handy_script_path := ""
var handy_hosted_script_url := ""
var handy_prepared_script_path := ""
var handy_connected := false
var ble_manager: Object
var ble_device: Object
var ble_device_signals_connected := false
var ble_scan_requested := false
var ble_devices: Dictionary = {}
var ble_selected_address := ""
var ble_status := "UNAVAILABLE"
var ble_service_count := 0
var ble_handy_ready := false
var ble_handy_subscription_ready := false
var ble_rpc_request_id := 0
var ble_pending_requests: Dictionary = {}
var ble_pending_write_operations: Dictionary = {}
var ble_clock_offsets: Array[int] = []
var ble_clock_sample_sent_at := 0
var ble_clock_sync_active := false
var ble_clock_sync_ready := false
var ble_device_clock_offset_ms := 0
var ble_script_points: Array[Dictionary] = []
var ble_stream_id := 0
var ble_next_point_index := 0
var ble_buffered_until_ms := 0
var ble_hsp_session_active := false
var ble_hsp_request_busy := false
var ble_stream_last_refill_msec := 0
var ble_waiting_to_play := false
var ble_active_script_path := ""
@export_range(-0.05, 0.05, 0.001) var convergence_offset := 0.0
@export var left_eye_offset := Vector2.ZERO
@export var right_eye_offset := Vector2.ZERO
@export var swap_stereo_eyes := false
@export_range(0.0, 4.0, 0.1) var external_alpha_multiplier := 2.0
@export_range(0.1, 1.0, 0.01) var deovr_pack_scale := 0.4
@export_range(0.0, 512.0, 1.0) var deovr_padding_px := 0.0
@export_range(0.7, 2.5, 0.05) var view_zoom := 1.0
@export_range(-0.15, 0.15, 0.005) var screen_height_offset := 0.0
@export_range(-0.15, 0.15, 0.005) var screen_horizontal_offset := 0.0
@export_range(0, 2) var screen_type := 0
@export var menu_distance := 2.0

@onready var xr_origin: XROrigin3D = $XROrigin3D
@onready var xr_camera: XRCamera3D = $XROrigin3D/XRCamera3D
@onready var left_controller: XRController3D = $XROrigin3D/LeftController
@onready var right_controller: XRController3D = $XROrigin3D/RightController

var video_player: VideoStreamPlayer
var alpha_player: VideoStreamPlayer
var depth_player: VideoStreamPlayer
var depth_sidecars_enabled := true
var depth_path := ""
var active_depth_texture: Texture2D
var spatial_stereo_enabled := false
const SpatialStereo := preload("res://spatial_stereo.gd")
var spatial_stereo: SpatialStereo
var preview_player: VideoStreamPlayer
var shader_material: ShaderMaterial
var screen_pivot: Node3D
var screen: MeshInstance3D
var menu_root: Node3D
var menu_viewport: SubViewport
var browser_panel: MeshInstance3D
var library_ui: Control
var browser_ui: VBoxContainer
var settings_ui: Control
var settings_scroll: ScrollContainer
var settings_rows: Array[Dictionary] = []
var web_browser: Control
var address_bar: LineEdit
var web_cursor: ColorRect
var menu_grid: GridContainer
var path_label: Label
var search_label: Label
var status_label: Label
var menu_cards: Array[Dictionary] = []
var catalog_request: HTTPRequest
var detail_request: HTTPRequest
var preview_request: HTTPRequest
var thumbnail_requests: Array[HTTPRequest] = []
var thumbnail_request_urls: PackedStringArray = PackedStringArray()
var thumbnail_cache: Dictionary = {}
var placeholder_texture: Texture2D

const DECODER_NAME := "Media Foundation"
var openxr_interface: XRInterface
var passthrough_active := false
var active_texture: Texture2D
var active_alpha_texture: Texture2D
var playback_path := ""
var active_color_space := 2
var pending_playback_path := ""
var playback_loading := false
var external_alpha_path := ""
var alpha_sync_elapsed := 0.0
var playback_paused := false
var current_directory := ""
var browser_entries: Array[Dictionary] = []
var web_catalog_entries: Array[Dictionary] = []
var browser_source_entries: Array[Dictionary] = []
var search_index: Dictionary = {}
var search_tag_index: Dictionary = {}
var search_actor_index: Dictionary = {}
var actress_image_index: Dictionary = {}
var actress_image_cache: Dictionary = {}
var search_index_loaded := false
var search_active := false
var address_editing := false
var search_query := ""
var marker_name_editing := false
var marker_name_draft := ""
var marker_name_position := 0.0
var keyboard_root: Node3D
var keyboard_label: Label
var keyboard_keys: Array[Dictionary] = []
var keyboard_cursor_row := 0
var keyboard_cursor_column := 0
var selected_index := 0
var menu_open := true
var browser_mode := false
var settings_mode := false
var settings_selected_index := 0
var handy_key_editing := false
var handy_api_key_editing := false
var handy_key_draft := ""
var browser_started := false
var controller_bindings: Dictionary = DEFAULT_CONTROLLER_BINDINGS.duplicate(true)
var using_web_library := false
var using_videodb_library := false
var videodb_entries: Array[Dictionary] = []
var videodb_loaded_modified_time := -1
var videodb_parts_scenes: Array[Dictionary] = []
var videodb_parts_scene_index := -1
var videodb_saved_search_query := ""
var web_catalog_loading := false
var web_parts_title := ""
var requested_web_item := -1
var requested_web_part := -1
var preview_entry_index := -1
var volume_db := -6.0
var scrubber_root: Node3D
var scrubber_viewport: SubViewport
var scrubber_panel_mesh: MeshInstance3D
var scrubber_progress: ProgressBar
var scrubber_label: Label
var scrubber_play_button: Button
var scrubber_previous_button: Button
var scrubber_next_button: Button
var scrubber_volume_label: Label
var scrubber_previous_marker_button: Button
var scrubber_next_marker_button: Button
var scrubber_remove_marker_button: Button
var scrubber_marker_row: HBoxContainer
var scrubber_marker_buttons: Array[Button] = []
var scrubber_marker_signature := ""
var scrubber_marker_page := 0
var scrubber_next_video_marker_button: Button
var scrubber_selected_marker := ""
var subtitle_root: Node3D
var subtitle_label: Label
var subtitles: Resource
var subtitle_path := ""
var subtitles_enabled := true
var phonon_speaker: Node
var tts_audio_player: AudioStreamPlayer
var subtitle_tts_enabled := false
var phonon_loaded := false
var phonon_load_started := false
var phonon_status := "OFF"
var phonon_voice := DEFAULT_PHONON_VOICE
var phonon_voices: PackedStringArray = PackedStringArray()
var phonon_notice_until := 0
var last_spoken_subtitle := ""
var playback_queue: Array[Dictionary] = []
var playback_queue_index := -1
var playback_web_catalog_index := -1
var playback_from_offline_queue := false
var pending_marker_seek_seconds := -1.0
var pending_marker_seek_paused := false
var pending_marker_name := ""
var pending_web_detail_catalog_index := -1
var web_detail_autoplay := false
var web_parts_catalog_index := -1
const TTS_MUTE_VOLUME_DB := -80.0
var left_grip_held := false
var right_grip_held := false
var drag_start_controller_basis := Basis()
var drag_start_screen_basis := Basis()
var last_stick_values := {
	&"left": Vector2.ZERO,
	&"right": Vector2.ZERO,
}

func _ready() -> void:
	_initialize_openxr()
	_create_video_screen()
	_create_menu()
	_create_virtual_keyboard()
	_create_scrubber()
	_create_subtitle_tts()
	_create_subtitles()
	_connect_controller_input()
	_load_settings()
	_apply_settings()
	_create_http_clients()
	_create_handy_clients()
	_create_gdble_client()
	if not _load_videodb_library():
		_refresh_browser()
	_recenter_menu()
	_update_menu()
	_handle_user_arguments()

func _process(delta: float) -> void:
	_update_video_texture()
	_update_preview_texture()
	_update_status()
	_update_scrubber()
	_update_subtitles()
	_sync_video_companions(delta)
	if is_instance_valid(spatial_stereo):
		spatial_stereo.update_audio(spatial_stereo_enabled and video_player.is_playing()
				and not playback_paused and not subtitle_tts_enabled)
	_update_orientation_drag()
	_process_thumbsticks()
	_update_handy_ble(delta)
	_process_video_record(delta)

func _initialize_openxr() -> void:
	openxr_interface = XRServer.find_interface("OpenXR")
	if openxr_interface == null:
		_show_startup_warning("OpenXR is unavailable. Running in desktop preview mode.")
		return
	if not openxr_interface.is_initialized() and not openxr_interface.initialize():
		_show_startup_warning("OpenXR could not start. Launch SteamVR and reconnect the headset.")
		return

	get_viewport().use_xr = true
	get_viewport().transparent_bg = false
	get_viewport().physics_object_picking = false
	openxr_interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_OPAQUE
	print(
		"OpenXR started with ",
		openxr_interface.get_name(),
		"; blend modes: ",
		openxr_interface.get_supported_environment_blend_modes()
	)

func _create_video_screen() -> void:
	video_player = VideoStreamPlayer.new()
	video_player.name = "VideoDecoder"
	video_player.visible = false
	video_player.expand = true
	video_player.loop = false
	_apply_tts_video_volume()
	add_child(video_player)

	alpha_player = VideoStreamPlayer.new()
	alpha_player.name = "ExternalAlphaDecoder"
	alpha_player.visible = false
	alpha_player.expand = true
	alpha_player.loop = false
	alpha_player.volume_db = -80.0
	add_child(alpha_player)

	depth_player = VideoStreamPlayer.new()
	depth_player.name = "ExternalDepthDecoder"
	depth_player.hide()
	depth_player.volume_db = -80.0
	add_child(depth_player)

	preview_player = VideoStreamPlayer.new()
	preview_player.name = "PreviewDecoder"
	preview_player.visible = false
	preview_player.expand = true
	preview_player.loop = true
	preview_player.volume_db = -80.0
	add_child(preview_player)

	shader_material = ShaderMaterial.new()
	shader_material.shader = load("res://vr_sbs.gdshader")
	shader_material.set_shader_parameter("video_tex", PlaceholderTexture2D.new())
	shader_material.set_shader_parameter("alpha_tex", PlaceholderTexture2D.new())

	screen_pivot = Node3D.new()
	screen_pivot.name = "ScreenPivot"
	add_child(screen_pivot)

	var sphere := SphereMesh.new()
	sphere.radius = 5.0
	sphere.height = 10.0
	sphere.is_hemisphere = true
	sphere.radial_segments = 96
	sphere.rings = 48
	sphere.material = shader_material

	screen = MeshInstance3D.new()
	screen.name = "VR180Screen"
	screen.mesh = sphere
	screen.rotation_degrees = Vector3(90.0, 180.0, 0.0)
	screen.visible = false
	screen_pivot.add_child(screen)

	spatial_stereo = SpatialStereo.new()
	screen_pivot.add_child(spatial_stereo)

	video_player.finished.connect(_on_video_finished)
	_update_video_texture()

func _create_menu() -> void:
	menu_root = Node3D.new()
	menu_root.name = "VRMenu"
	add_child(menu_root)

	menu_viewport = SubViewport.new()
	menu_viewport.size = Vector2i(1680, 1080)
	menu_viewport.disable_3d = true
	menu_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	menu_viewport.gui_disable_input = false
	menu_viewport.handle_input_locally = true
	menu_viewport.transparent_bg = false
	menu_viewport.size_2d_override = menu_viewport.size
	menu_viewport.size_2d_override_stretch = true
	add_child(menu_viewport)

	var background := ColorRect.new()
	library_ui = background
	background.color = Color(0.018, 0.025, 0.04, 1.0)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_viewport.add_child(background)

	var page := MarginContainer.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.add_theme_constant_override("margin_left", 42)
	page.add_theme_constant_override("margin_right", 42)
	page.add_theme_constant_override("margin_top", 30)
	page.add_theme_constant_override("margin_bottom", 24)
	background.add_child(page)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	page.add_child(column)

	var title := Label.new()
	title.text = "VR VIDEO LIBRARY"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 44)
	title.add_theme_color_override("font_color", Color(0.95, 0.86, 0.58))
	column.add_child(title)

	path_label = Label.new()
	path_label.text = "Loading library..."
	path_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	path_label.clip_text = true
	path_label.custom_minimum_size.y = 34
	path_label.add_theme_font_size_override("font_size", 22)
	path_label.add_theme_color_override("font_color", Color(0.65, 0.75, 0.88))
	column.add_child(path_label)

	search_label = Label.new()
	search_label.text = "Press F or left A/X to search titles, filenames, tags, and performers"
	search_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	search_label.clip_text = true
	search_label.custom_minimum_size.y = 44
	search_label.add_theme_font_size_override("font_size", 25)
	search_label.add_theme_color_override("font_color", Color(0.55, 0.72, 0.88))
	column.add_child(search_label)

	menu_grid = GridContainer.new()
	menu_grid.columns = BROWSER_COLUMNS
	menu_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	menu_grid.add_theme_constant_override("h_separation", 18)
	menu_grid.add_theme_constant_override("v_separation", 16)
	column.add_child(menu_grid)

	placeholder_texture = _create_placeholder_texture()
	for card_index in MENU_ROWS:
		menu_cards.append(_create_browser_card(card_index))

	status_label = Label.new()
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.custom_minimum_size.y = 74
	status_label.add_theme_font_size_override("font_size", 18)
	status_label.add_theme_color_override("font_color", Color(0.67, 0.76, 0.88))
	column.add_child(status_label)

	var quad_material := StandardMaterial3D.new()
	quad_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	quad_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	quad_material.albedo_texture = menu_viewport.get_texture()

	var quad := QuadMesh.new()
	quad.size = MENU_PANEL_SIZE
	browser_panel = MeshInstance3D.new()
	browser_panel.name = "BrowserPanel"
	browser_panel.mesh = quad
	browser_panel.material_override = quad_material
	menu_root.add_child(browser_panel)
	_create_web_browser()
	_create_settings_menu()

func _create_settings_menu() -> void:
	settings_ui = PanelContainer.new()
	settings_ui.name = "SettingsUI"
	settings_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	settings_ui.visible = false
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.018, 0.025, 0.04, 0.985)
	settings_ui.add_theme_stylebox_override("panel", panel_style)
	menu_viewport.add_child(settings_ui)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 54)
	margin.add_theme_constant_override("margin_right", 54)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 24)
	settings_ui.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	var title := Label.new()
	title.text = "VR PLAYER SETTINGS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", Color(0.96, 0.84, 0.52))
	column.add_child(title)

	var help := Label.new()
	help.text = "Thumbstick up/down: select  |  Trigger/click: change  |  Left A: close  |  Picture changes during playback are saved per video"
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.custom_minimum_size.y = 36
	help.add_theme_font_size_override("font_size", 21)
	help.add_theme_color_override("font_color", Color(0.6, 0.76, 0.9))
	column.add_child(help)

	settings_scroll = ScrollContainer.new()
	settings_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	settings_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(settings_scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 8)
	settings_scroll.add_child(rows)

	for index in 35:
		var button := Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size.y = 44
		button.add_theme_font_size_override("font_size", 20)
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.055, 0.075, 0.11)
		style.border_color = Color(0.18, 0.28, 0.39)
		style.border_width_left = 2
		style.border_width_right = 2
		style.border_width_top = 2
		style.border_width_bottom = 2
		button.add_theme_stylebox_override("normal", style)
		button.pressed.connect(_activate_settings_row.bind(index))
		rows.add_child(button)
		settings_rows.append({"button": button, "style": style})
	_refresh_settings_menu()

func _create_web_browser() -> void:
	if not ClassDB.class_exists("CefTexture"):
		push_warning("Godot CEF is not installed; web browser mode is unavailable.")
		return
	var browser_instance: Object = ClassDB.instantiate("CefTexture") as Object
	if browser_instance is not Control:
		push_error("CefTexture did not instantiate as a Control.")
		return

	browser_ui = VBoxContainer.new()
	browser_ui.name = "BrowserUI"
	browser_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	browser_ui.visible = false
	menu_viewport.add_child(browser_ui)

	var toolbar := PanelContainer.new()
	toolbar.custom_minimum_size.y = 82.0
	var toolbar_style := StyleBoxFlat.new()
	toolbar_style.bg_color = Color(0.035, 0.05, 0.075, 1.0)
	toolbar_style.border_color = Color(0.18, 0.28, 0.39, 1.0)
	toolbar_style.border_width_bottom = 3
	toolbar.add_theme_stylebox_override("panel", toolbar_style)
	browser_ui.add_child(toolbar)

	var toolbar_margin := MarginContainer.new()
	toolbar_margin.add_theme_constant_override("margin_left", 18)
	toolbar_margin.add_theme_constant_override("margin_right", 18)
	toolbar_margin.add_theme_constant_override("margin_top", 12)
	toolbar_margin.add_theme_constant_override("margin_bottom", 12)
	toolbar.add_child(toolbar_margin)

	var toolbar_row := HBoxContainer.new()
	toolbar_row.add_theme_constant_override("separation", 12)
	toolbar_margin.add_child(toolbar_row)

	var home_button := Button.new()
	home_button.text = "Home"
	home_button.custom_minimum_size.x = 112.0
	home_button.add_theme_font_size_override("font_size", 24)
	home_button.pressed.connect(_go_to_browser_home)
	toolbar_row.add_child(home_button)

	address_bar = LineEdit.new()
	address_bar.name = "AddressBar"
	address_bar.placeholder_text = "Enter a web address"
	address_bar.text = browser_home_url
	address_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	address_bar.custom_minimum_size.y = 56.0
	address_bar.add_theme_font_size_override("font_size", 27)
	address_bar.text_submitted.connect(_on_address_bar_submitted)
	toolbar_row.add_child(address_bar)

	var go_button := Button.new()
	go_button.text = "Go"
	go_button.custom_minimum_size.x = 92.0
	go_button.add_theme_font_size_override("font_size", 24)
	go_button.pressed.connect(func() -> void: _navigate_web_address(address_bar.text))
	toolbar_row.add_child(go_button)

	web_browser = browser_instance as Control
	web_browser.name = "EmbeddedWebBrowser"
	web_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	web_browser.focus_mode = Control.FOCUS_CLICK
	web_browser.mouse_filter = Control.MOUSE_FILTER_STOP
	web_browser.visible = false
	web_browser.set("enable_accelerated_osr", true)
	web_browser.set("pause_rendering_when_hidden", true)
	web_browser.set("browser_hidden", true)
	web_browser.set("popup_policy", 1)
	web_browser.set("background_color", Color(0.018, 0.025, 0.04, 1.0))
	web_browser.connect("load_started", _on_web_browser_load_started)
	web_browser.connect("load_finished", _on_web_browser_load_finished)
	web_browser.connect("load_error", _on_web_browser_load_error)
	web_browser.connect("ipc_message", _on_web_browser_ipc_message)
	browser_ui.add_child(web_browser)
	web_cursor = ColorRect.new()
	web_cursor.name = "BrowserCursor"
	web_cursor.color = Color(1.0, 1.0, 1.0, 0.95)
	web_cursor.size = Vector2(10.0, 10.0)
	web_cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	web_cursor.visible = false
	menu_viewport.add_child(web_cursor)

func _create_browser_card(card_index: int) -> Dictionary:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size = Vector2(500.0, 300.0)
	menu_grid.add_child(panel)

	var panel_box := StyleBoxFlat.new()
	panel_box.bg_color = Color(0.045, 0.06, 0.09, 1.0)
	panel_box.border_width_left = 4
	panel_box.border_width_right = 4
	panel_box.border_width_top = 4
	panel_box.border_width_bottom = 4
	panel_box.border_color = Color(0.16, 0.23, 0.32)
	panel_box.corner_radius_top_left = 12
	panel_box.corner_radius_top_right = 12
	panel_box.corner_radius_bottom_left = 12
	panel_box.corner_radius_bottom_right = 12
	panel.add_theme_stylebox_override("panel", panel_box)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(margin)

	var card_column := VBoxContainer.new()
	card_column.add_theme_constant_override("separation", 8)
	margin.add_child(card_column)

	var image := TextureRect.new()
	image.texture = placeholder_texture
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	image.custom_minimum_size = Vector2(0.0, 185.0)
	image.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card_column.add_child(image)

	var title := Label.new()
	title.text = ""
	title.clip_text = true
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.max_lines_visible = 2
	title.custom_minimum_size.y = 52
	title.add_theme_font_size_override("font_size", 21)
	title.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0))
	card_column.add_child(title)

	var meta := Label.new()
	meta.text = ""
	meta.clip_text = true
	meta.add_theme_font_size_override("font_size", 17)
	meta.add_theme_color_override("font_color", Color(0.55, 0.72, 0.88))
	card_column.add_child(meta)

	return {
		"index": card_index,
		"panel": panel,
		"style": panel_box,
		"image": image,
		"title": title,
		"meta": meta,
		"entry_index": -1,
	}

func _create_scrubber() -> void:
	scrubber_root = Node3D.new()
	scrubber_root.name = "PauseScrubber"
	scrubber_root.position = Vector3(0.0, -0.72, -1.5)
	scrubber_root.visible = false
	xr_camera.add_child(scrubber_root)

	scrubber_viewport = SubViewport.new()
	scrubber_viewport.size = Vector2i(1280, 380)
	scrubber_viewport.disable_3d = true
	scrubber_viewport.transparent_bg = true
	scrubber_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	scrubber_viewport.gui_disable_input = false
	scrubber_viewport.handle_input_locally = true
	scrubber_root.add_child(scrubber_viewport)

	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.015, 0.02, 0.03, 0.92)
	panel_style.border_color = Color(0.32, 0.46, 0.58, 0.9)
	panel_style.border_width_left = 3
	panel_style.border_width_right = 3
	panel_style.border_width_top = 3
	panel_style.border_width_bottom = 3
	panel_style.corner_radius_top_left = 18
	panel_style.corner_radius_top_right = 18
	panel_style.corner_radius_bottom_left = 18
	panel_style.corner_radius_bottom_right = 18
	panel.add_theme_stylebox_override("panel", panel_style)
	scrubber_viewport.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 30)
	margin.add_theme_constant_override("margin_right", 30)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 18)
	panel.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	margin.add_child(column)

	scrubber_label = Label.new()
	scrubber_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	scrubber_label.add_theme_font_size_override("font_size", 25)
	scrubber_label.add_theme_color_override("font_color", Color(0.93, 0.97, 1.0))
	column.add_child(scrubber_label)

	scrubber_progress = ProgressBar.new()
	scrubber_progress.custom_minimum_size.y = 34
	scrubber_progress.show_percentage = false
	var progress_background := StyleBoxFlat.new()
	progress_background.bg_color = Color(0.07, 0.10, 0.14)
	progress_background.corner_radius_top_left = 9
	progress_background.corner_radius_top_right = 9
	progress_background.corner_radius_bottom_left = 9
	progress_background.corner_radius_bottom_right = 9
	scrubber_progress.add_theme_stylebox_override("background", progress_background)
	var progress_fill := progress_background.duplicate()
	progress_fill.bg_color = Color(0.28, 0.68, 0.96)
	scrubber_progress.add_theme_stylebox_override("fill", progress_fill)
	column.add_child(scrubber_progress)

	var controls := HBoxContainer.new()
	controls.alignment = BoxContainer.ALIGNMENT_CENTER
	controls.add_theme_constant_override("separation", 12)
	column.add_child(controls)

	scrubber_previous_button = _create_transport_button("Previous", _previous_playback)
	controls.add_child(scrubber_previous_button)
	controls.add_child(_create_transport_button("-10s", func() -> void: _seek(-10.0)))
	scrubber_play_button = _create_transport_button("Play", _toggle_pause)
	controls.add_child(scrubber_play_button)
	controls.add_child(_create_transport_button("+10s", func() -> void: _seek(10.0)))
	scrubber_next_button = _create_transport_button("Next", _next_playback)
	controls.add_child(scrubber_next_button)
	controls.add_child(_create_transport_button("Vol -", func() -> void: _change_volume(-2.0)))
	scrubber_volume_label = Label.new()
	scrubber_volume_label.custom_minimum_size.x = 110.0
	scrubber_volume_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	scrubber_volume_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	scrubber_volume_label.add_theme_font_size_override("font_size", 24)
	controls.add_child(scrubber_volume_label)
	controls.add_child(_create_transport_button("Vol +", func() -> void: _change_volume(2.0)))
	controls.add_child(_create_transport_button("Close", _close_playback))

	var marker_controls := HBoxContainer.new()
	marker_controls.alignment = BoxContainer.ALIGNMENT_CENTER
	marker_controls.add_theme_constant_override("separation", 12)
	column.add_child(marker_controls)
	marker_controls.add_child(_create_transport_button("Restart", _restart_playback))
	scrubber_previous_marker_button = _create_transport_button("Previous marker", func() -> void: _seek_video_marker(-1))
	marker_controls.add_child(scrubber_previous_marker_button)
	marker_controls.add_child(_create_transport_button("Add marker", _add_video_marker))
	marker_controls.add_child(_create_transport_button("Name marker", _begin_marker_name_input))
	scrubber_remove_marker_button = _create_transport_button("Remove nearby", _remove_video_marker)
	marker_controls.add_child(scrubber_remove_marker_button)
	scrubber_next_marker_button = _create_transport_button("Next marker", func() -> void: _seek_video_marker(1))
	marker_controls.add_child(scrubber_next_marker_button)

	scrubber_marker_row = HBoxContainer.new()
	scrubber_marker_row.alignment = BoxContainer.ALIGNMENT_CENTER
	scrubber_marker_row.add_theme_constant_override("separation", 10)
	column.add_child(scrubber_marker_row)

	scrubber_next_video_marker_button = _create_transport_button(
		"Next video with this marker", _seek_marker_in_next_offline_video
	)
	scrubber_next_video_marker_button.custom_minimum_size.y = 42.0
	scrubber_next_video_marker_button.hide()
	column.add_child(scrubber_next_video_marker_button)

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	material.albedo_texture = scrubber_viewport.get_texture()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var quad := QuadMesh.new()
	quad.size = Vector2(2.4, 0.7125)
	scrubber_panel_mesh = MeshInstance3D.new()
	scrubber_panel_mesh.mesh = quad
	scrubber_panel_mesh.material_override = material
	scrubber_root.add_child(scrubber_panel_mesh)

func _create_transport_button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(112.0, 58.0)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 22)
	button.pressed.connect(callback)
	return button

func _create_virtual_keyboard() -> void:
	keyboard_root = Node3D.new()
	keyboard_root.name = "SearchKeyboard"
	keyboard_root.position = Vector3(0.0, -2.0, 0.08)
	keyboard_root.visible = false
	menu_root.add_child(keyboard_root)

	var viewport := SubViewport.new()
	viewport.size = Vector2i(1440, 560)
	viewport.disable_3d = true
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	keyboard_root.add_child(viewport)

	var background := PanelContainer.new()
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background_style := StyleBoxFlat.new()
	background_style.bg_color = Color(0.015, 0.022, 0.035, 0.96)
	background_style.border_color = Color(0.36, 0.5, 0.62, 0.95)
	background_style.border_width_left = 3
	background_style.border_width_right = 3
	background_style.border_width_top = 3
	background_style.border_width_bottom = 3
	background_style.corner_radius_top_left = 18
	background_style.corner_radius_top_right = 18
	background_style.corner_radius_bottom_left = 18
	background_style.corner_radius_bottom_right = 18
	background.add_theme_stylebox_override("panel", background_style)
	viewport.add_child(background)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 34)
	margin.add_theme_constant_override("margin_right", 34)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 22)
	background.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)

	keyboard_label = Label.new()
	keyboard_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	keyboard_label.custom_minimum_size.y = 48
	keyboard_label.add_theme_font_size_override("font_size", 27)
	keyboard_label.add_theme_color_override("font_color", Color(0.95, 0.87, 0.55))
	column.add_child(keyboard_label)

	var rows: Array[Array] = [
		["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
		["Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P"],
		["A", "S", "D", "F", "G", "H", "J", "K", "L"],
		["Z", "X", "C", "V", "B", "N", "M", "-", "_", "."],
		["/", ":", "@", "?", "&", "=", "#", "+"],
		["SPACE", "BACK", "CLEAR", "DONE"],
	]
	for row_index in rows.size():
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 9)
		column.add_child(row)
		for column_index in rows[row_index].size():
			var key_text := str(rows[row_index][column_index])
			var key := Button.new()
			key.text = key_text
			key.focus_mode = Control.FOCUS_NONE
			key.custom_minimum_size = Vector2(
				350.0 if key_text == "SPACE" else 170.0 if key_text in ["BACK", "CLEAR", "DONE"] else 108.0,
				72.0
			)
			key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			key.add_theme_font_size_override("font_size", 27)
			var normal := StyleBoxFlat.new()
			normal.bg_color = Color(0.09, 0.13, 0.18)
			normal.border_color = Color(0.23, 0.34, 0.46)
			normal.border_width_left = 2
			normal.border_width_right = 2
			normal.border_width_top = 2
			normal.border_width_bottom = 2
			normal.corner_radius_top_left = 10
			normal.corner_radius_top_right = 10
			normal.corner_radius_bottom_left = 10
			normal.corner_radius_bottom_right = 10
			key.add_theme_stylebox_override("normal", normal)
			key.add_theme_stylebox_override("hover", normal.duplicate())
			key.add_theme_stylebox_override("pressed", normal.duplicate())
			row.add_child(key)
			keyboard_keys.append({
				"row": row_index,
				"column": column_index,
				"text": key_text,
				"button": key,
				"style": normal,
				"hover_style": key.get_theme_stylebox("hover"),
				"pressed_style": key.get_theme_stylebox("pressed"),
			})

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	material.albedo_texture = viewport.get_texture()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var quad := QuadMesh.new()
	quad.size = Vector2(4.0, 1.555555556)
	var mesh := MeshInstance3D.new()
	mesh.mesh = quad
	mesh.material_override = material
	keyboard_root.add_child(mesh)
	_update_keyboard_selection()

func _create_subtitles() -> void:
	subtitle_root = Node3D.new()
	subtitle_root.name = "SubtitleOverlay"
	subtitle_root.position = Vector3(0.0, -0.48, -1.25)
	subtitle_root.visible = false
	xr_camera.add_child(subtitle_root)

	var viewport := SubViewport.new()
	viewport.size = Vector2i(1600, 220)
	viewport.disable_3d = true
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	subtitle_root.add_child(viewport)

	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.0, 0.0, 0.0, 0.72)
	panel_style.border_color = Color(0.15, 0.2, 0.28, 0.8)
	panel_style.border_width_left = 2
	panel_style.border_width_right = 2
	panel_style.border_width_top = 2
	panel_style.border_width_bottom = 2
	panel_style.corner_radius_top_left = 14
	panel_style.corner_radius_top_right = 14
	panel_style.corner_radius_bottom_left = 14
	panel_style.corner_radius_bottom_right = 14
	panel.add_theme_stylebox_override("panel", panel_style)
	viewport.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 18)
	panel.add_child(margin)

	subtitle_label = Label.new()
	subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle_label.max_lines_visible = 3
	subtitle_label.add_theme_font_size_override("font_size", 39)
	subtitle_label.add_theme_color_override("font_color", Color.WHITE)
	subtitle_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	subtitle_label.add_theme_constant_override("shadow_offset_x", 3)
	subtitle_label.add_theme_constant_override("shadow_offset_y", 3)
	margin.add_child(subtitle_label)

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	material.albedo_texture = viewport.get_texture()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var quad := QuadMesh.new()
	quad.size = Vector2(2.8, 0.385)
	var mesh := MeshInstance3D.new()
	mesh.mesh = quad
	mesh.material_override = material
	subtitle_root.add_child(mesh)

func _create_subtitle_tts() -> void:
	tts_audio_player = AudioStreamPlayer.new()
	tts_audio_player.name = "SubtitleVoice"
	tts_audio_player.volume_db = 0.0
	add_child(tts_audio_player)

	if not ClassDB.class_exists("PhononSpeaker"):
		return
	phonon_speaker = ClassDB.instantiate("PhononSpeaker")
	phonon_speaker.name = "PhononTTS"
	phonon_speaker.set("player", NodePath("../SubtitleVoice"))
	phonon_speaker.set("model", _find_phonon_model_path())
	phonon_speaker.set("quant", "q8")
	phonon_speaker.set("language", "en")
	phonon_speaker.set("voice", phonon_voice)
	phonon_speaker.connect("loaded", _on_phonon_loaded)
	phonon_speaker.connect("load_failed", _on_phonon_load_failed)
	phonon_speaker.connect("started", _on_phonon_started)
	phonon_speaker.connect("finished", _on_phonon_finished)
	phonon_speaker.connect("error", _on_phonon_error)
	add_child(phonon_speaker)

func _find_phonon_model_path() -> String:
	var executable_dir := OS.get_executable_path().get_base_dir()
	var candidates: Array[String] = [
		executable_dir.path_join("phonon-31m-en"),
		executable_dir.path_join("addons").path_join("phonon-31m-en"),
		ProjectSettings.globalize_path("res://addons/phonon-31m-en"),
		ProjectSettings.globalize_path("user://phonon-31m-en"),
	]
	for candidate in candidates:
		var normalized := candidate.replace("\\", "/")
		if FileAccess.file_exists(normalized.path_join("config.json")) \
				and FileAccess.file_exists(normalized.path_join("model.q8.gguf")):
			print("Using local Phonon model: ", normalized)
			return normalized
	push_error("No usable Phonon model folder was found.")
	return candidates[0]

func _create_placeholder_texture() -> Texture2D:
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([
		Color(0.08, 0.12, 0.18),
		Color(0.025, 0.04, 0.07),
	])
	gradient.offsets = PackedFloat32Array([0.0, 1.0])
	var texture := GradientTexture2D.new()
	texture.width = 640
	texture.height = 360
	texture.gradient = gradient
	texture.fill_from = Vector2.ZERO
	texture.fill_to = Vector2(1.0, 1.0)
	return texture

func _create_http_clients() -> void:
	catalog_request = HTTPRequest.new()
	catalog_request.name = "WebCatalogRequest"
	catalog_request.request_completed.connect(_on_web_catalog_completed)
	add_child(catalog_request)

	detail_request = HTTPRequest.new()
	detail_request.name = "WebDetailRequest"
	detail_request.request_completed.connect(_on_web_detail_completed)
	add_child(detail_request)

	preview_request = HTTPRequest.new()
	preview_request.name = "WebPreviewRequest"
	preview_request.request_completed.connect(_on_preview_detail_completed)
	add_child(preview_request)

	thumbnail_request_urls.resize(MENU_ROWS)
	for card_index in MENU_ROWS:
		var request := HTTPRequest.new()
		request.name = "ThumbnailRequest%d" % card_index
		request.download_chunk_size = 262144
		request.request_completed.connect(_on_thumbnail_completed.bind(card_index))
		add_child(request)
		thumbnail_requests.append(request)
		thumbnail_request_urls[card_index] = ""

func _create_handy_clients() -> void:
	handy_time_sync_request = HTTPRequest.new()
	handy_time_sync_request.name = "HandyTimeSyncRequest"
	handy_time_sync_request.request_completed.connect(_on_handy_time_sample_completed)
	add_child(handy_time_sync_request)

	handy_script_download_request = HTTPRequest.new()
	handy_script_download_request.name = "HandyScriptDownloadRequest"
	handy_script_download_request.request_completed.connect(_on_handy_script_download_completed)
	add_child(handy_script_download_request)

	handy_hosting_request = HTTPRequest.new()
	handy_hosting_request.name = "HandyHostingRequest"
	handy_hosting_request.request_completed.connect(_on_handy_hosting_upload_completed)
	add_child(handy_hosting_request)

func _create_gdble_client() -> void:
	if not ClassDB.class_exists("BluetoothManager"):
		ble_status = "ADDON MISSING"
		return
	ble_manager = ClassDB.instantiate("BluetoothManager")
	if ble_manager == null or ble_manager is not Node:
		ble_manager = null
		ble_status = "ADDON INVALID"
		push_error("GDBLE BluetoothManager did not instantiate as a Node.")
		return
	ble_manager.connect("adapter_initialized", _on_ble_adapter_initialized)
	ble_manager.connect("device_discovered", _on_ble_device_discovered)
	ble_manager.connect("device_updated", _on_ble_device_discovered)
	ble_manager.connect("device_connected", _on_ble_manager_connected)
	ble_manager.connect("device_disconnected", _on_ble_manager_disconnected)
	ble_manager.connect("error_occurred", _on_ble_error)
	ble_manager.connect("ble_event", _on_ble_event)
	add_child(ble_manager as Node)
	ble_status = "READY"

func _load_web_catalog() -> void:
	using_web_library = true
	using_videodb_library = false
	web_catalog_loading = true
	web_parts_title = ""
	_replace_browser_source([], true)
	selected_index = 0
	_update_menu()

	var error := catalog_request.request(web_library_url)
	if error != OK:
		_fallback_to_local_library("Could not start WAMP library request: %s" % error)

func _on_web_catalog_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray
) -> void:
	web_catalog_loading = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_fallback_to_local_library("WAMP catalog request failed (HTTP %d, result %d)." % [response_code, result])
		return

	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if parsed is not Dictionary:
		_fallback_to_local_library("WAMP catalog returned invalid JSON.")
		return

	var entries: Array[Dictionary] = []
	var scenes = parsed.get("scenes", [])
	if scenes is Array:
		for scene in scenes:
			if scene is not Dictionary:
				continue
			var list = scene.get("list", [])
			if list is not Array:
				continue
			for item in list:
				if item is not Dictionary:
					continue
				var title := str(item.get("title", "Untitled"))
				var detail_url := _normalize_web_detail_url(str(item.get("video_url", "")))
				if detail_url.is_empty():
					continue
				entries.append({
					"name": title,
					"path": detail_url,
					"is_dir": false,
					"is_remote": true,
					"catalog_id": _catalog_id_from_url(detail_url),
					"duration": float(item.get("videoLength", 0.0)),
					"thumbnail": str(item.get("thumbnailUrl", "")),
					"search_text": title.to_lower(),
				})

	if entries.is_empty():
		_fallback_to_local_library("The WAMP catalog is empty.")
		return

	web_catalog_entries = entries
	_replace_browser_source(entries, true)
	_ensure_search_index()
	selected_index = 0
	print("Loaded ", entries.size(), " WAMP library entries from ", web_library_url)
	_update_menu()
	_request_queued_web_item()

func _request_queued_web_item() -> void:
	if requested_web_item < 0 or requested_web_item >= web_catalog_entries.size():
		return
	selected_index = requested_web_item
	_request_web_detail(web_catalog_entries[requested_web_item])
	requested_web_item = -1

func _normalize_web_detail_url(url: String) -> String:
	return url.replace("/deovr/", "/heresphere/")

func _catalog_id_from_url(url: String) -> String:
	return url.trim_suffix("/").get_file()

func _request_web_detail(entry: Dictionary) -> void:
	if detail_request.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	pending_web_detail_catalog_index = _web_catalog_index_for_entry(entry)
	web_detail_autoplay = false
	var error := detail_request.request(str(entry.path))
	if error != OK:
		_show_error("Could not start WAMP video-detail request: %s" % error)

func _request_web_detail_for_playback(entry: Dictionary) -> void:
	if detail_request.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	pending_web_detail_catalog_index = _web_catalog_index_for_entry(entry)
	web_detail_autoplay = true
	var error := detail_request.request(str(entry.path))
	if error != OK:
		_show_error("Could not start WAMP video-detail request: %s" % error)

func _on_web_detail_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray
) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_show_error("WAMP video-detail request failed (HTTP %d, result %d)." % [response_code, result])
		return

	var detail = JSON.parse_string(body.get_string_from_utf8())
	if detail is not Dictionary:
		_show_error("WAMP video detail returned invalid JSON.")
		return

	var media = detail.get("media", [])
	if media is not Array or media.is_empty():
		_show_error("WAMP video detail did not contain a media source.")
		return

	var part_entries: Array[Dictionary] = []
	var subtitle_url := ""
	var script_url := ""
	var subtitle_tracks = detail.get("subtitles", [])
	if subtitle_tracks is Array:
		for track in subtitle_tracks:
			if track is Dictionary and not str(track.get("url", "")).is_empty():
				subtitle_url = str(track.url)
				break
	var script_tracks = detail.get("scripts", [])
	if script_tracks is Array:
		for track in script_tracks:
			if track is Dictionary and not str(track.get("url", "")).is_empty():
				script_url = str(track.url)
				break
	var scene_group_id := "web:%d" % pending_web_detail_catalog_index
	for media_item in media:
		if media_item is not Dictionary:
			continue
		var sources = media_item.get("sources", [])
		if sources is not Array or sources.is_empty():
			continue
		var first_source = sources[0]
		if first_source is not Dictionary:
			continue
		var source_url := str(first_source.get("url", ""))
		if source_url.is_empty():
			continue
		part_entries.append({
			"name": str(media_item.get("name", "Play video")),
			"path": source_url,
			"is_dir": false,
			"is_remote_media": true,
			"scene_group_id": scene_group_id,
			"subtitle": subtitle_url,
			"script": script_url,
		})

	if part_entries.is_empty():
		_show_error("WAMP video detail did not contain a playable URL.")
		return

	if part_entries.size() == 1 or web_detail_autoplay:
		_set_playback_queue(part_entries, 0, pending_web_detail_catalog_index)
		_play_queued_entry(part_entries[0])
		_toggle_menu(false)
		return

	web_parts_title = str(detail.get("title", "Video"))
	web_parts_catalog_index = pending_web_detail_catalog_index
	var entries: Array[Dictionary] = [{
		"name": ".. Back to WAMP library",
		"path": "",
		"is_dir": true,
		"is_web_back": true,
	}]
	entries.append_array(part_entries)
	_replace_browser_source(entries, true)
	selected_index = 1
	_update_menu()
	if requested_web_part >= 0 and requested_web_part < part_entries.size():
		var selected_part: Dictionary = part_entries[requested_web_part]
		requested_web_part = -1
		load_video(
			_resolve_web_media_path(str(selected_part.path)),
			_resolve_web_media_path(str(selected_part.get("subtitle", "")))
		)
		_toggle_menu(false)

func _request_selected_preview(entry_index: int) -> void:
	preview_player.stop()
	preview_player.stream = null
	preview_entry_index = -1
	if not menu_open or entry_index < 0 or entry_index >= browser_entries.size():
		return
	var entry: Dictionary = browser_entries[entry_index]
	var local_preview := str(entry.get("preview_path", ""))
	if not local_preview.is_empty():
		_play_local_preview(entry_index, local_preview)
		return
	var detail_url := str(entry.get("path", ""))
	if not bool(entry.get("is_remote", false)) or detail_url.is_empty():
		return

	preview_entry_index = entry_index
	if preview_request.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		preview_request.cancel_request()
	preview_request.request(detail_url)

func _on_preview_detail_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray
) -> void:
	if not menu_open or result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		return
	var detail = JSON.parse_string(body.get_string_from_utf8())
	if detail is not Dictionary:
		return
	var preview_url := str(detail.get("thumbnailVideo", ""))
	if preview_url.is_empty():
		return
	var preview_path := _resolve_web_media_path(preview_url)
	if preview_path.is_empty() or not ClassDB.class_exists("NativeVideoStream"):
		return
	var stream := _load_native_video_stream(preview_path)
	if stream == null:
		return
	stream.set("output_mode", 0)
	preview_player.stream = stream
	preview_player.play()

func _play_local_preview(entry_index: int, preview_path: String) -> void:
	if not ClassDB.class_exists("NativeVideoStream") or not FileAccess.file_exists(preview_path):
		return
	var stream := _load_native_video_stream(preview_path)
	if stream == null:
		return
	stream.set("output_mode", 0)
	preview_entry_index = entry_index
	preview_player.stream = stream
	preview_player.play()

func _update_preview_texture() -> void:
	if preview_entry_index < 0 or preview_player.stream == null:
		return
	var preview_texture := preview_player.get_video_texture()
	if preview_texture == null:
		return
	for card in menu_cards:
		if int(card.entry_index) == preview_entry_index:
			var image: TextureRect = card.image
			image.texture = preview_texture
			var meta: Label = card.meta
			if not meta.text.begins_with("PREVIEW  "):
				meta.text = "PREVIEW  " + meta.text
			return

func _on_thumbnail_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray,
	card_index: int
) -> void:
	if card_index < 0 or card_index >= thumbnail_request_urls.size():
		return
	var url := thumbnail_request_urls[card_index]
	thumbnail_request_urls[card_index] = ""
	if url.is_empty() or result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		return
	var texture := _image_texture_from_bytes(body)
	if texture == null:
		return
	thumbnail_cache[url] = texture
	var image: TextureRect = menu_cards[card_index].image
	image.texture = texture

func _image_texture_from_bytes(body: PackedByteArray) -> Texture2D:
	var image := Image.new()
	var error := image.load_jpg_from_buffer(body)
	if error != OK:
		error = image.load_png_from_buffer(body)
	if error != OK:
		error = image.load_webp_from_buffer(body)
	if error != OK:
		return null
	return ImageTexture.create_from_image(image)

func _find_local_thumbnail(path: String) -> Texture2D:
	var stem := path.trim_suffix("." + path.get_extension())
	var candidates := PackedStringArray()
	for extension in ["jpg", "jpeg", "png", "webp"]:
		candidates.append(stem + "." + extension)
	return _find_first_local_image(candidates)

func _find_first_local_image(candidates: PackedStringArray) -> Texture2D:
	for candidate in candidates:
		var cache_key := "file:" + candidate
		if thumbnail_cache.has(cache_key):
			return thumbnail_cache[cache_key]
		if not FileAccess.file_exists(candidate):
			continue
		var image := Image.load_from_file(candidate)
		if image != null and not image.is_empty():
			var texture := ImageTexture.create_from_image(image)
			thumbnail_cache[cache_key] = texture
			return texture
	return null

func _resolve_web_media_path(url: String) -> String:
	var lower_url := url.to_lower()
	for prefix in ["http://localhost/", "http://127.0.0.1/", "https://localhost/", "https://127.0.0.1/"]:
		if lower_url.begins_with(prefix):
			var relative := url.substr(prefix.length()).split("?", false, 1)[0].uri_decode()
			var local_path := web_document_root.path_join(relative).replace("\\", "/")
			if FileAccess.file_exists(local_path):
				return local_path
			_show_error("Mapped WAMP video was not found: %s" % local_path)
			return ""
	return url

func _fallback_to_local_library(message: String) -> void:
	push_warning(message)
	using_web_library = false
	web_catalog_loading = false
	web_parts_title = ""
	if not _load_videodb_library():
		_refresh_browser()
	_update_menu()

# Cycles offline videodb.json catalog -> filesystem folders -> WAMP catalog.
func _toggle_library_source() -> void:
	if using_web_library:
		catalog_request.cancel_request()
		using_web_library = false
		web_catalog_loading = false
		web_parts_title = ""
		if not _load_videodb_library():
			_refresh_browser()
	elif using_videodb_library:
		_refresh_browser()
	else:
		_load_web_catalog()
	_update_menu()

func _videodb_path() -> String:
	return web_document_root.path_join("videodb.json").replace("\\", "/")

func _videodb_local_path(relative_path: String) -> String:
	var relative := relative_path.replace("\\", "/").trim_prefix("./")
	return web_document_root.path_join(relative).replace("\\", "/")

# Reads the catalog generated by generatescan.php directly from disk so the
# library remains browsable when Apache/WAMP is not serving it.
func _load_videodb_library() -> bool:
	var database_path := _videodb_path()
	if not FileAccess.file_exists(database_path):
		push_warning("Offline library not found: %s" % database_path)
		return false
	var modified_time := FileAccess.get_modified_time(database_path)
	if videodb_entries.is_empty() or modified_time != videodb_loaded_modified_time:
		var entries := _parse_videodb_entries(database_path)
		if entries.is_empty():
			return false
		videodb_entries = entries
		videodb_loaded_modified_time = modified_time
	using_web_library = false
	using_videodb_library = true
	web_parts_title = ""
	videodb_parts_scenes.clear()
	videodb_parts_scene_index = -1
	_load_actress_image_index()
	_replace_browser_source(videodb_entries, true)
	selected_index = 0
	print("Loaded ", videodb_entries.size(), " offline library entries from ", database_path)
	return true

func _parse_videodb_entries(database_path: String) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(database_path))
	if parsed is not Dictionary:
		push_warning("Could not parse offline library %s." % database_path)
		return entries
	for base_name: Variant in parsed:
		var data: Variant = parsed[base_name]
		if data is not Dictionary:
			continue
		var item: Dictionary = data
		var asset_dir := _videodb_local_path(str(item.get("assetDir", "")))
		var thumbnails := PackedStringArray()
		if not str(item.get("cover", "")).is_empty():
			thumbnails.append(_videodb_local_path(str(item.cover)))
		for extension in ["webp", "jpg", "jpeg", "png"]:
			thumbnails.append(asset_dir.path_join("%s.%s" % [base_name, extension]))
		var script_path := ""
		if not str(item.get("funscript", "")).is_empty():
			script_path = _videodb_local_path(str(item.funscript))

		var raw_id: Variant = item.get("id", base_name)
		var scene_group_id := "videodb:%s" % str(raw_id)
		var parts: Array[Dictionary] = []
		var videos: Variant = item.get("videos", [])
		if videos is Array:
			for video: Variant in videos:
				if video is not Dictionary:
					continue
				var file_name := str(video.get("file", ""))
				if file_name.is_empty() or _is_depth_sidecar(file_name):
					continue
				var video_dir := _videodb_local_path(str(video.get("dir", item.get("assetDir", ""))))
				var part := {
					"name": file_name,
					"path": video_dir.path_join(file_name),
					"is_dir": false,
					"is_videodb_part": true,
					"scene_group_id": scene_group_id,
					"thumbnail_candidates": thumbnails,
				}
				if not script_path.is_empty():
					part["script"] = script_path
				parts.append(part)
		if parts.is_empty():
			continue
		parts.sort_custom(
			func(a: Dictionary, b: Dictionary) -> bool:
				return str(a.name).naturalnocasecmp_to(str(b.name)) < 0
		)
		for part_index in parts.size():
			parts[part_index]["part_index"] = part_index

		var metadata: Dictionary = item.get("metadata", {}) if item.get("metadata", {}) is Dictionary else {}
		var tags := _catalog_metadata_tags(metadata)
		var actors: Array[String] = []
		var raw_actors: Variant = metadata.get("actors", [])
		if raw_actors is Array:
			for actor: Variant in raw_actors:
				_append_tag(actors, str(actor))
		var search_parts: Array[String] = [str(base_name), str(metadata.get("title", ""))]
		search_parts.append_array(tags)
		for part in parts:
			search_parts.append(str(part.name))
		var preview := str(item.get("preview", ""))
		entries.append({
			"name": str(base_name),
			"path": str(parts[0].path),
			"is_dir": false,
			"is_videodb": true,
			"catalog_id": str(int(raw_id)) if raw_id is int or raw_id is float else str(raw_id),
			"duration": str(metadata.get("runtime", "")).to_float() * 60.0,
			"preview_path": _videodb_local_path(preview) if not preview.is_empty() else "",
			"thumbnail_candidates": thumbnails,
			"search_text": " ".join(search_parts).to_lower(),
			"tags": tags,
			"actors": actors,
			"videodb_parts": parts,
		})
	if entries.is_empty():
		push_warning("Offline library contains no playable entries: %s" % database_path)
	return entries

func _open_videodb_scene(scene_index: int) -> void:
	var scene: Dictionary = browser_entries[scene_index]
	var parts: Array = scene.get("videodb_parts", [])
	if parts.size() <= 1:
		_play_videodb_queue(browser_entries, scene_index, 0)
		return
	videodb_parts_scenes = browser_entries.duplicate()
	videodb_parts_scene_index = scene_index
	videodb_saved_search_query = search_query
	web_parts_title = str(scene.name)
	var entries: Array[Dictionary] = [{
		"name": ".. Back to offline library",
		"path": "",
		"is_dir": true,
		"is_videodb_back": true,
	}]
	for part: Variant in parts:
		entries.append(part)
	_replace_browser_source(entries, true)
	selected_index = 1
	_update_menu()

# Queues every part of every visible scene so Previous/Next walks through the
# current part list and then into neighboring scenes.
func _play_videodb_queue(scenes: Array[Dictionary], scene_index: int, part_index: int) -> void:
	var queue: Array[Dictionary] = []
	var start_index := 0
	for index in scenes.size():
		var parts: Variant = scenes[index].get("videodb_parts", null)
		if parts is not Array:
			continue
		for scene_part_index in parts.size():
			if index == scene_index and scene_part_index == part_index:
				start_index = queue.size()
			queue.append(parts[scene_part_index])
	if queue.is_empty():
		return
	_set_playback_queue(queue, start_index, -1)
	_play_queued_entry(playback_queue[playback_queue_index])
	_toggle_menu(false)

func _return_to_videodb_scenes() -> void:
	var catalog_id := ""
	if videodb_parts_scene_index >= 0 and videodb_parts_scene_index < videodb_parts_scenes.size():
		catalog_id = str(videodb_parts_scenes[videodb_parts_scene_index].get("catalog_id", ""))
	web_parts_title = ""
	search_query = videodb_saved_search_query
	_replace_browser_source(videodb_entries, false)
	selected_index = 0
	for index in browser_entries.size():
		if str(browser_entries[index].get("catalog_id", "")) == catalog_id:
			selected_index = index
			break
	videodb_parts_scenes.clear()
	videodb_parts_scene_index = -1
	_update_menu()

func _connect_controller_input() -> void:
	left_controller.button_pressed.connect(_on_controller_button_pressed.bind(&"left"))
	left_controller.button_released.connect(_on_controller_button_released.bind(&"left"))
	right_controller.button_pressed.connect(_on_controller_button_pressed.bind(&"right"))
	right_controller.button_released.connect(_on_controller_button_released.bind(&"right"))

	left_controller.input_vector2_changed.connect(_on_left_stick_changed)
	right_controller.input_vector2_changed.connect(_on_right_stick_changed)
	left_controller.input_float_changed.connect(_on_grip_float_changed.bind(&"left"))
	right_controller.input_float_changed.connect(_on_grip_float_changed.bind(&"right"))

func _on_controller_button_pressed(action_name: StringName, hand: StringName) -> void:
	var binding_name := "%s_%s" % [hand, action_name]
	var logical_action := _logical_action_for_binding(binding_name)
	if not logical_action.is_empty():
		_handle_bound_controller_action(logical_action, hand)
		return
	match action_name:
		&"trigger_click":
			if settings_mode and menu_open:
				if handy_key_editing or handy_api_key_editing:
					_activate_keyboard_key()
					return
				_activate_settings_row(settings_selected_index)
				return
			if browser_mode and menu_open:
				if address_editing:
					_activate_keyboard_key()
				return
			elif menu_open and (search_active or marker_name_editing):
				_activate_keyboard_key()
			else:
				_select_current_entry()
		&"grip_click":
			if hand == &"right":
				_start_orientation_drag()
			elif not (menu_open and _keyboard_input_active()):
				_recenter_screen()

func _logical_action_for_binding(binding_name: String) -> String:
	for logical_action: Variant in controller_bindings:
		if str(controller_bindings[logical_action]) == binding_name:
			return str(logical_action)
	return ""

func _handle_bound_controller_action(logical_action: String, hand: StringName) -> void:
	match logical_action:
		"menu":
			_toggle_menu()
		"browser":
			_toggle_browser_mode()
		"settings":
			if menu_open:
				_toggle_settings_mode()
			else:
				_toggle_pause()
		"search_address":
			if menu_open and settings_mode:
				return
			if menu_open:
				if marker_name_editing:
					return
				if browser_mode:
					_toggle_address_editing()
				else:
					_toggle_search()
			elif hand == &"left":
				_adjust_convergence(-0.002)
		"stereo":
			_cycle_stereo_mode()
		"subtitles":
			if menu_open and not browser_mode and not settings_mode:
				_toggle_subtitles()
			elif not menu_open:
				_toggle_pause()
		"subtitle_voice":
			if menu_open and not browser_mode and not settings_mode and not search_active:
				_toggle_subtitle_tts()
			elif not menu_open and hand == &"left":
				_adjust_convergence(0.002)

func _on_controller_button_released(action_name: StringName, hand: StringName) -> void:
	if hand == &"right" and action_name == &"grip_click":
		right_grip_held = false

func _on_grip_float_changed(action_name: StringName, value: float, hand: StringName) -> void:
	if action_name != &"grip":
		return
	var held := value >= 0.65
	if hand == &"left":
		if menu_open and _keyboard_input_active():
			if held and not left_grip_held:
				_backspace_keyboard_input()
		elif held and not left_grip_held:
			_recenter_screen()
		left_grip_held = held
	else:
		if held and not right_grip_held:
			_start_orientation_drag()
		elif not held:
			right_grip_held = false

func _start_orientation_drag() -> void:
	if menu_open or playback_path.is_empty():
		return
	right_grip_held = true
	drag_start_controller_basis = right_controller.global_basis
	drag_start_screen_basis = screen_pivot.global_basis

func _update_orientation_drag() -> void:
	if not right_grip_held:
		return
	var controller_delta := right_controller.global_basis * drag_start_controller_basis.inverse()
	screen_pivot.global_basis = (controller_delta * drag_start_screen_basis).orthonormalized()

func _on_left_stick_changed(action_name: StringName, value: Vector2) -> void:
	_handle_stick_change(&"left", action_name, value)

func _on_right_stick_changed(action_name: StringName, value: Vector2) -> void:
	_handle_stick_change(&"right", action_name, value)

func _handle_stick_change(hand: StringName, action_name: StringName, value: Vector2) -> void:
	if action_name != &"primary":
		return

	last_stick_values[hand] = value

func _process_thumbsticks() -> void:
	for hand in [&"left", &"right"]:
		var value: Vector2 = last_stick_values[hand]
		if value.length() < 0.85:
			continue
		if hand == &"left":
			last_stick_values[hand] = Vector2.ZERO
		else:
			last_stick_values[hand] = Vector2.ZERO

		if menu_open:
			if settings_mode:
				if handy_key_editing or handy_api_key_editing:
					if value.y > 0.5:
						_move_keyboard_cursor(0, -1)
					elif value.y < -0.5:
						_move_keyboard_cursor(0, 1)
					elif value.x > 0.5:
						_move_keyboard_cursor(1, 0)
					elif value.x < -0.5:
						_move_keyboard_cursor(-1, 0)
					continue
				if value.y > 0.5:
					_move_settings_selection(-1)
				elif value.y < -0.5:
					_move_settings_selection(1)
				elif value.x > 0.5:
					_activate_settings_row(settings_selected_index, 1)
				elif value.x < -0.5:
					_activate_settings_row(settings_selected_index, -1)
				continue
			if browser_mode:
				if address_editing:
					if value.y > 0.5:
						_move_keyboard_cursor(0, -1)
					elif value.y < -0.5:
						_move_keyboard_cursor(0, 1)
					elif value.x > 0.5:
						_move_keyboard_cursor(1, 0)
					elif value.x < -0.5:
						_move_keyboard_cursor(-1, 0)
				continue
			if search_active or marker_name_editing:
				if value.y > 0.5:
					_move_keyboard_cursor(0, -1)
				elif value.y < -0.5:
					_move_keyboard_cursor(0, 1)
				elif value.x > 0.5:
					_move_keyboard_cursor(1, 0)
				elif value.x < -0.5:
					_move_keyboard_cursor(-1, 0)
				continue
			var navigation_amount := MENU_ROWS if hand == &"right" else 1
			if value.y > 0.5:
				_move_selection(-navigation_amount)
			elif value.y < -0.5:
				_move_selection(navigation_amount)
			elif value.x > 0.5:
				_select_current_entry()
			elif value.x < -0.5:
				_go_to_parent_directory()
		elif right_grip_held and hand == &"left" and value.x > 0.5:
			_adjust_screen_horizontal(0.005)
		elif right_grip_held and hand == &"left" and value.x < -0.5:
			_adjust_screen_horizontal(-0.005)
		elif value.x > 0.5:
			_seek(1.0 if playback_paused and hand == &"right" else 10.0)
		elif value.x < -0.5:
			_seek(-1.0 if playback_paused and hand == &"right" else -10.0)
		elif hand == &"right" and value.y > 0.5:
			_adjust_zoom(0.05)
		elif hand == &"right" and value.y < -0.5:
			_adjust_zoom(-0.05)
		elif right_grip_held and hand == &"left" and value.y > 0.5:
			_adjust_screen_height(0.005)
		elif right_grip_held and hand == &"left" and value.y < -0.5:
			_adjust_screen_height(-0.005)
		elif hand == &"left" and value.y > 0.5:
			_change_volume(2.0)
		elif hand == &"left" and value.y < -0.5:
			_change_volume(-2.0)

func _unhandled_input(event: InputEvent) -> void:
	if not menu_open and scrubber_root != null and scrubber_root.visible \
			and event is InputEventMouse and _forward_desktop_mouse_to_scrubber(event):
		return
	if menu_open and (browser_mode or settings_mode) and event is InputEventMouse:
		_forward_desktop_mouse_to_web_browser(event)
		return
	if event is not InputEventKey or not event.pressed or event.echo:
		return

	if menu_open and marker_name_editing:
		if event.keycode == KEY_ESCAPE or event.keycode == KEY_M:
			_cancel_marker_name_input()
			return
		if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
			_finish_keyboard_input()
			return
		if event.keycode == KEY_BACKSPACE:
			_backspace_keyboard_input()
			return
		var marker_character := char(event.unicode)
		if not marker_character.is_empty() and marker_character.unicode_at(0) >= 32:
			_append_keyboard_input(marker_character)
		return

	if event.keycode == KEY_F2 or event.keycode == KEY_I:
		_toggle_settings_mode()
		return
	if settings_mode and menu_open:
		if handy_key_editing or handy_api_key_editing:
			if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
				_finish_keyboard_input()
			elif event.keycode == KEY_ESCAPE:
				_toggle_handy_key_editing(false)
				_toggle_handy_api_key_editing(false)
			elif event.keycode == KEY_BACKSPACE:
				_backspace_keyboard_input()
			else:
				var character := char(event.unicode)
				if not character.is_empty() and (
						handy_api_key_editing and character.unicode_at(0) >= 32
						or "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789".contains(character)
				):
					_append_keyboard_input(character)
			return
		match event.keycode:
			KEY_UP:
				_move_settings_selection(-1)
			KEY_DOWN:
				_move_settings_selection(1)
			KEY_LEFT:
				_activate_settings_row(settings_selected_index, -1)
			KEY_RIGHT, KEY_ENTER, KEY_KP_ENTER:
				_activate_settings_row(settings_selected_index, 1)
			KEY_ESCAPE, KEY_M:
				_toggle_settings_mode(false)
		return

	if browser_mode and menu_open and address_bar != null and address_bar.has_focus():
		if event.keycode == KEY_ESCAPE:
			address_bar.release_focus()
			web_browser.grab_focus()
		else:
			address_bar.call("_gui_input", event)
		return

	if event.keycode == KEY_B:
		_toggle_browser_mode()
		return
	if browser_mode and menu_open and event.keycode != KEY_M \
			and event.keycode != KEY_ESCAPE:
		web_browser.call("_gui_input", event)
		return

	if menu_open and search_active:
		if event.keycode == KEY_ESCAPE \
				or event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
			_toggle_search(false)
			return
		if event.keycode == KEY_BACKSPACE:
			_backspace_search()
			return
		var character := char(event.unicode).to_lower()
		if not character.is_empty() and SEARCH_CHARACTERS.contains(character):
			_append_search_text(character)
			return

	match event.keycode:
		KEY_F:
			_toggle_search()
		KEY_M, KEY_ESCAPE:
			_toggle_menu()
		KEY_ENTER, KEY_KP_ENTER:
			_select_current_entry()
		KEY_UP:
			_move_selection(-1)
		KEY_DOWN:
			_move_selection(1)
		KEY_PAGEUP:
			_move_selection(-MENU_ROWS)
		KEY_PAGEDOWN:
			_move_selection(MENU_ROWS)
		KEY_BACKSPACE:
			_go_to_parent_directory()
		KEY_SPACE:
			_toggle_pause()
		KEY_LEFT:
			_seek(-10.0)
		KEY_RIGHT:
			_seek(10.0)
		KEY_COMMA:
			_previous_playback()
		KEY_PERIOD:
			_next_playback()
		KEY_EQUAL, KEY_KP_ADD:
			_change_volume(2.0)
		KEY_MINUS, KEY_KP_SUBTRACT:
			_change_volume(-2.0)
		KEY_1:
			_set_stereo_mode(0)
		KEY_2:
			_set_stereo_mode(1)
		KEY_3:
			_set_stereo_mode(2)
		KEY_A:
			_cycle_alpha_mode()
		KEY_S:
			_toggle_swap_stereo_eyes()
		KEY_T:
			_reset_stereo_alignment()
		KEY_C:
			_adjust_stereo_alignment_from_keyboard(-1.0, event)
		KEY_V:
			_adjust_stereo_alignment_from_keyboard(1.0, event)
		KEY_Z:
			_adjust_zoom(-0.05)
		KEY_X:
			_adjust_zoom(0.05)
		KEY_U:
			_toggle_subtitles()
		KEY_P:
			_toggle_subtitle_tts()
		KEY_O:
			_cycle_tts_voice()
		KEY_K:
			_cycle_color_space()
		KEY_J:
			_cycle_output_gamut()
		KEY_G:
			_adjust_screen_height(0.005)
		KEY_H:
			_adjust_screen_height(-0.005)
		KEY_BRACKETLEFT:
			_adjust_screen_horizontal(-0.005)
		KEY_BRACKETRIGHT:
			_adjust_screen_horizontal(0.005)
		KEY_R:
			if event.shift_pressed:
				_reset_view_corrections()
			else:
				_recenter_screen()
		KEY_L:
			_toggle_library_source()

func _forward_desktop_mouse_to_web_browser(event: InputEventMouse) -> void:
	var ray_origin := xr_camera.project_ray_origin(event.position)
	var ray_direction := xr_camera.project_ray_normal(event.position)
	var browser_position: Variant = _browser_position_from_ray(ray_origin, ray_direction)
	if browser_position == null:
		web_cursor.visible = false
		return
	web_cursor.position = Vector2(browser_position) - web_cursor.size * 0.5
	web_cursor.visible = browser_mode and menu_open
	var forwarded := event.duplicate() as InputEventMouse
	forwarded.position = browser_position
	forwarded.global_position = browser_position
	menu_viewport.push_input(forwarded)
	get_viewport().set_input_as_handled()

func _forward_desktop_mouse_to_scrubber(event: InputEventMouse) -> bool:
	if scrubber_viewport == null or scrubber_panel_mesh == null:
		return false
	var ray_origin := xr_camera.project_ray_origin(event.position)
	var ray_direction := xr_camera.project_ray_normal(event.position)
	var normal := scrubber_panel_mesh.global_basis.z.normalized()
	var denominator := ray_direction.dot(normal)
	if absf(denominator) < 0.0001:
		return false
	var distance := (scrubber_panel_mesh.global_position - ray_origin).dot(normal) / denominator
	if distance <= 0.0:
		return false
	var hit_local := scrubber_panel_mesh.to_local(ray_origin + ray_direction * distance)
	var quad := scrubber_panel_mesh.mesh as QuadMesh
	if quad == null:
		return false
	var half_size := quad.size * 0.5
	if absf(hit_local.x) > half_size.x or absf(hit_local.y) > half_size.y:
		return false
	var uv := Vector2(hit_local.x / quad.size.x + 0.5, 0.5 - hit_local.y / quad.size.y)
	var forwarded := event.duplicate() as InputEventMouse
	var control_position := uv * Vector2(scrubber_viewport.size)
	forwarded.position = control_position
	forwarded.global_position = control_position
	scrubber_viewport.push_input(forwarded)
	get_viewport().set_input_as_handled()
	return true

func _browser_position_from_ray(ray_origin: Vector3, ray_direction: Vector3) -> Variant:
	if browser_panel == null:
		return null
	var normal := browser_panel.global_basis.z.normalized()
	var denominator := ray_direction.dot(normal)
	if absf(denominator) < 0.0001:
		return null
	var distance := (browser_panel.global_position - ray_origin).dot(normal) / denominator
	if distance <= 0.0:
		return null
	var hit_local := browser_panel.to_local(ray_origin + ray_direction * distance)
	var half_size := MENU_PANEL_SIZE * 0.5
	if absf(hit_local.x) > half_size.x or absf(hit_local.y) > half_size.y:
		return null
	var uv := Vector2(
		hit_local.x / MENU_PANEL_SIZE.x + 0.5,
		0.5 - hit_local.y / MENU_PANEL_SIZE.y
	)
	return uv * Vector2(menu_viewport.size)

func _load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) == OK:
		current_directory = str(config.get_value("library", "directory", ""))
		stereo_mode = int(config.get_value("video", "stereo_mode", stereo_mode))
		alpha_mode = int(config.get_value("video", "alpha_mode", alpha_mode))
		convergence_offset = float(config.get_value("video", "convergence_offset", convergence_offset))
		left_eye_offset = config.get_value("video", "left_eye_offset", left_eye_offset)
		right_eye_offset = config.get_value("video", "right_eye_offset", right_eye_offset)
		swap_stereo_eyes = bool(config.get_value("video", "swap_stereo_eyes", swap_stereo_eyes))
		view_zoom = float(config.get_value("video", "view_zoom", view_zoom))
		screen_height_offset = float(config.get_value("video", "screen_height_offset", screen_height_offset))
		screen_horizontal_offset = float(config.get_value("video", "screen_horizontal_offset", screen_horizontal_offset))
		external_alpha_multiplier = float(config.get_value("video", "external_alpha_multiplier", external_alpha_multiplier))
		deovr_pack_scale = float(config.get_value("video", "deovr_pack_scale", deovr_pack_scale))
		deovr_padding_px = float(config.get_value("video", "deovr_padding_px", deovr_padding_px))
		volume_db = float(config.get_value("video", "volume_db", volume_db))
		spatial_stereo_enabled = bool(config.get_value("video", "spatial_stereo", false))
		depth_sidecars_enabled = bool(config.get_value("video", "depth_sidecars", true))
		subtitles_enabled = bool(config.get_value("video", "subtitles_enabled", subtitles_enabled))
		color_space_mode = int(config.get_value("video", "color_space_mode", color_space_mode))
		output_gamut_mode = int(config.get_value("video", "output_gamut_mode", output_gamut_mode))
		image_brightness = float(config.get_value("video", "image_brightness", image_brightness))
		image_contrast = float(config.get_value("video", "image_contrast", image_contrast))
		image_saturation = float(config.get_value("video", "image_saturation", image_saturation))
		image_sharpness = float(config.get_value("video", "image_sharpness", image_sharpness))
		phonon_voice = str(config.get_value("video", "phonon_voice", phonon_voice))
		if phonon_voice not in PHONON_VOICE_NAMES:
			phonon_voice = DEFAULT_PHONON_VOICE
		handy_enabled = bool(config.get_value("handy", "enabled", handy_enabled))
		handy_api_version = int(config.get_value("handy", "api_version", handy_api_version))
		handy_connection_key = str(config.get_value("handy", "connection_key", handy_connection_key))
		handy_api_key = str(config.get_value("handy", "api_key", handy_api_key))
		handy_manual_offset_ms = int(config.get_value("handy", "offset_ms", handy_manual_offset_ms))
		for binding_name: Variant in DEFAULT_CONTROLLER_BINDINGS:
			controller_bindings[binding_name] = str(config.get_value(
				"controls",
				str(binding_name),
				DEFAULT_CONTROLLER_BINDINGS[binding_name]
			))

	if current_directory.is_empty() or not DirAccess.dir_exists_absolute(current_directory):
		current_directory = _find_default_library_directory()

func _save_settings() -> void:
	if not active_record_key.is_empty():
		_store_active_video_overrides()
		_save_video_records()
	var config := ConfigFile.new()
	config.set_value("library", "directory", current_directory)
	config.set_value("video", "stereo_mode", _global_video_value("stereo_mode"))
	config.set_value("video", "alpha_mode", alpha_mode)
	config.set_value("video", "convergence_offset", _global_video_value("convergence_offset"))
	config.set_value("video", "left_eye_offset", _global_video_value("left_eye_offset"))
	config.set_value("video", "right_eye_offset", _global_video_value("right_eye_offset"))
	config.set_value("video", "swap_stereo_eyes", _global_video_value("swap_stereo_eyes"))
	config.set_value("video", "view_zoom", _global_video_value("view_zoom"))
	config.set_value("video", "screen_height_offset", _global_video_value("screen_height_offset"))
	config.set_value("video", "screen_horizontal_offset", _global_video_value("screen_horizontal_offset"))
	config.set_value("video", "external_alpha_multiplier", external_alpha_multiplier)
	config.set_value("video", "deovr_pack_scale", deovr_pack_scale)
	config.set_value("video", "deovr_padding_px", deovr_padding_px)
	config.set_value("video", "volume_db", volume_db)
	config.set_value("video", "spatial_stereo", spatial_stereo_enabled)
	config.set_value("video", "depth_sidecars", depth_sidecars_enabled)
	config.set_value("video", "subtitles_enabled", subtitles_enabled)
	config.set_value("video", "color_space_mode", color_space_mode)
	config.set_value("video", "output_gamut_mode", output_gamut_mode)
	config.set_value("video", "image_brightness", _global_video_value("image_brightness"))
	config.set_value("video", "image_contrast", _global_video_value("image_contrast"))
	config.set_value("video", "image_saturation", _global_video_value("image_saturation"))
	config.set_value("video", "image_sharpness", _global_video_value("image_sharpness"))
	config.set_value("video", "phonon_voice", phonon_voice)
	config.set_value("handy", "enabled", handy_enabled)
	config.set_value("handy", "api_version", handy_api_version)
	config.set_value("handy", "connection_key", handy_connection_key)
	config.set_value("handy", "api_key", handy_api_key)
	config.set_value("handy", "offset_ms", handy_manual_offset_ms)
	for binding_name: Variant in controller_bindings:
		config.set_value("controls", str(binding_name), str(controller_bindings[binding_name]))
	var error := config.save(SETTINGS_PATH)
	if error != OK:
		push_warning("Could not save VR player settings: %s" % error)

func _find_default_library_directory() -> String:
	var candidates: Array[String] = [
		default_library_path,
		OS.get_system_dir(OS.SYSTEM_DIR_MOVIES),
		OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS),
		OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS),
		"C:/",
	]
	for candidate in candidates:
		var normalized := candidate.replace("\\", "/").rstrip("/")
		if normalized.is_empty() and candidate.begins_with("/"):
			normalized = "/"
		elif normalized.ends_with(":"):
			normalized += "/"
		if not normalized.is_empty() and DirAccess.dir_exists_absolute(normalized):
			return normalized
	return "."

func _apply_settings() -> void:
	stereo_mode = clampi(stereo_mode, 0, 2)
	alpha_mode = clampi(alpha_mode, 0, 4)
	color_space_mode = clampi(color_space_mode, 0, 4)
	output_gamut_mode = clampi(output_gamut_mode, 0, 1)
	image_brightness = clampf(image_brightness, -0.5, 0.5)
	image_contrast = clampf(image_contrast, 0.0, 2.0)
	image_saturation = clampf(image_saturation, 0.0, 2.0)
	image_sharpness = clampf(image_sharpness, 0.0, 2.0)
	active_color_space = _resolve_color_space(playback_path)
	external_alpha_multiplier = clampf(external_alpha_multiplier, 0.0, 4.0)
	view_zoom = clampf(view_zoom, 0.7, 2.5)
	screen_height_offset = clampf(screen_height_offset, -0.15, 0.15)
	screen_horizontal_offset = clampf(screen_horizontal_offset, -0.15, 0.15)
	deovr_pack_scale = clampf(deovr_pack_scale, 0.1, 1.0)
	deovr_padding_px = clampf(deovr_padding_px, 0.0, 512.0)
	volume_db = clampf(volume_db, -60.0, 0.0)
	handy_manual_offset_ms = clampi(handy_manual_offset_ms, -5000, 5000)
	handy_api_version = 3 if handy_api_version != 2 else 2
	convergence_offset = clampf(convergence_offset, -0.05, 0.05)
	left_eye_offset = left_eye_offset.clamp(Vector2(-0.02, -0.02), Vector2(0.02, 0.02))
	right_eye_offset = right_eye_offset.clamp(Vector2(-0.02, -0.02), Vector2(0.02, 0.02))
	for binding_name: Variant in DEFAULT_CONTROLLER_BINDINGS:
		var binding := str(controller_bindings.get(binding_name, DEFAULT_CONTROLLER_BINDINGS[binding_name]))
		if binding not in CONTROLLER_BINDING_NAMES:
			binding = str(DEFAULT_CONTROLLER_BINDINGS[binding_name])
		controller_bindings[binding_name] = binding
	_apply_tts_video_volume()
	shader_material.set_shader_parameter("stereo_mode", stereo_mode)
	shader_material.set_shader_parameter("alpha_mode", alpha_mode)
	shader_material.set_shader_parameter("color_space", active_color_space)
	shader_material.set_shader_parameter("output_gamut", output_gamut_mode)
	shader_material.set_shader_parameter("brightness", image_brightness)
	shader_material.set_shader_parameter("contrast", image_contrast)
	shader_material.set_shader_parameter("saturation", image_saturation)
	shader_material.set_shader_parameter("sharpness", image_sharpness)
	shader_material.set_shader_parameter("convergence_offset", convergence_offset)
	shader_material.set_shader_parameter("left_eye_offset", left_eye_offset)
	shader_material.set_shader_parameter("right_eye_offset", right_eye_offset)
	shader_material.set_shader_parameter("swap_stereo_eyes", swap_stereo_eyes)
	shader_material.set_shader_parameter("external_alpha_multiplier", external_alpha_multiplier)
	shader_material.set_shader_parameter("view_zoom", view_zoom)
	shader_material.set_shader_parameter("screen_height_offset", screen_height_offset)
	shader_material.set_shader_parameter("screen_horizontal_offset", screen_horizontal_offset)
	shader_material.set_shader_parameter("deovr_pack_scale", deovr_pack_scale)
	shader_material.set_shader_parameter("deovr_padding_px", deovr_padding_px)
	_apply_screen_type()

func _refresh_browser() -> void:
	using_web_library = false
	using_videodb_library = false
	web_parts_title = ""
	var entries: Array[Dictionary] = []
	selected_index = 0
	var directory := DirAccess.open(current_directory)
	if directory == null:
		_show_error("Cannot open directory: %s" % current_directory)
		return

	directory.list_dir_begin()
	var file_name := directory.get_next()
	while not file_name.is_empty():
		if not file_name.begins_with("."):
			var full_path := current_directory.path_join(file_name).replace("\\", "/")
			if directory.current_is_dir():
				entries.append({"name": file_name + "/", "path": full_path, "is_dir": true})
			elif file_name.get_extension().to_lower() in VIDEO_EXTENSIONS \
					and not file_name.get_basename().to_lower().contains("_xalpha") \
					and not _is_depth_sidecar(file_name):
				var nfo_metadata := _load_local_nfo_metadata(full_path)
				var tags: Array[String] = []
				tags.assign(nfo_metadata.get("tags", []))
				entries.append({
					"name": file_name,
					"path": full_path,
					"is_dir": false,
					"search_text": " ".join([file_name.to_lower(), " ".join(tags).to_lower()]),
					"tags": tags,
				})
		file_name = directory.get_next()
	directory.list_dir_end()

	entries.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			if a.is_dir != b.is_dir:
				return bool(a.is_dir)
			return str(a.name).naturalnocasecmp_to(str(b.name)) < 0
	)
	_replace_browser_source(entries, true)

func _replace_browser_source(entries: Array[Dictionary], reset_search: bool) -> void:
	browser_source_entries = entries.duplicate(true)
	if reset_search:
		search_active = false
		search_query = ""
		keyboard_cursor_row = 0
		keyboard_cursor_column = 0
	_apply_search_filter()

func _apply_search_filter() -> void:
	browser_entries.clear()
	var needle := search_query.strip_edges().to_lower()
	for entry in browser_source_entries:
		if needle.is_empty() or bool(entry.get("is_dir", false)):
			browser_entries.append(entry)
			continue
		var haystack := str(entry.get("search_text", entry.get("name", ""))).to_lower()
		var matches := true
		for word in needle.split(" ", false):
			var normalized_word := word.trim_prefix("#")
			if not normalized_word.is_empty() and not haystack.contains(normalized_word):
				matches = false
				break
		if matches:
			browser_entries.append(entry)
	selected_index = clampi(selected_index, 0, maxi(browser_entries.size() - 1, 0))

func _ensure_search_index() -> void:
	if search_index_loaded:
		return
	search_index_loaded = true
	var database_path := web_document_root.path_join("videodb.json").replace("\\", "/")
	if not FileAccess.file_exists(database_path):
		push_warning("Search index not found at %s; filename search will use catalog titles." % database_path)
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(database_path))
	if parsed is not Dictionary:
		push_warning("Could not parse %s for filename search." % database_path)
		return
	for base_name: Variant in parsed:
		var data: Variant = parsed[base_name]
		if data is not Dictionary:
			continue
		var item: Dictionary = data
		var metadata: Dictionary = item.get("metadata", {})
		var tags := _catalog_metadata_tags(metadata)
		var search_parts: Array[String] = [str(base_name), str(metadata.get("title", ""))]
		search_parts.append_array(tags)
		for video: Variant in item.get("videos", []):
			if video is Dictionary:
				search_parts.append(str(video.get("file", "")))
		var searchable := " ".join(search_parts).to_lower()
		var raw_id: Variant = item.get("id", base_name)
		var item_id := str(int(raw_id)) if raw_id is int or raw_id is float else str(raw_id)
		search_index[item_id] = searchable
		search_index[str(base_name)] = searchable
		search_tag_index[item_id] = tags
		search_tag_index[str(base_name)] = tags
		var actors: Array[String] = []
		for actor: Variant in metadata.get("actors", []):
			_append_tag(actors, str(actor))
		search_actor_index[item_id] = actors
		search_actor_index[str(base_name)] = actors
	_apply_search_index()
	_load_actress_image_index()

func _apply_search_index() -> void:
	for entry_index in browser_source_entries.size():
		var entry: Dictionary = browser_source_entries[entry_index]
		var catalog_id := str(entry.get("catalog_id", ""))
		if search_index.has(catalog_id):
			entry["search_text"] = str(search_index[catalog_id])
			entry["tags"] = search_tag_index.get(catalog_id, [])
			entry["actors"] = search_actor_index.get(catalog_id, [])
			browser_source_entries[entry_index] = entry
	for entry_index in web_catalog_entries.size():
		var entry: Dictionary = web_catalog_entries[entry_index]
		var catalog_id := str(entry.get("catalog_id", ""))
		if search_index.has(catalog_id):
			entry["search_text"] = str(search_index[catalog_id])
			entry["tags"] = search_tag_index.get(catalog_id, [])
			entry["actors"] = search_actor_index.get(catalog_id, [])
			web_catalog_entries[entry_index] = entry
	_apply_search_filter()

func _catalog_metadata_tags(metadata: Dictionary) -> Array[String]:
	var tags: Array[String] = []
	_append_tag(tags, str(metadata.get("studio", "")))
	_append_tag(tags, str(metadata.get("director", "")))
	_append_tag(tags, str(metadata.get("year", "")))
	for genre: Variant in metadata.get("genres", []):
		_append_tag(tags, str(genre))
	for actor: Variant in metadata.get("actors", []):
		_append_tag(tags, str(actor))
	if bool(metadata.get("has_funscript", false)):
		_append_tag(tags, "Scripted")
	if bool(metadata.get("has_srt", false)):
		_append_tag(tags, "Subtitles")
	return tags

func _append_tag(tags: Array[String], value: String) -> void:
	var tag := value.strip_edges()
	if not tag.is_empty() and not tags.has(tag):
		tags.append(tag)

func _load_actress_image_index() -> void:
	if not actress_image_index.is_empty():
		return
	var xml_path := web_document_root.path_join("Actresses.xml").replace("\\", "/")
	if not FileAccess.file_exists(xml_path):
		return
	var parser := XMLParser.new()
	if parser.open(xml_path) != OK:
		push_warning("Could not open actress image index: %s" % xml_path)
		return
	var actress_name := ""
	var image_file := ""
	var current_element := ""
	var in_image_files := false
	while parser.read() == OK:
		match parser.get_node_type():
			XMLParser.NODE_ELEMENT:
				current_element = parser.get_node_name()
				if current_element == "ActressData":
					actress_name = ""
					image_file = ""
				elif current_element == "ImageFileNames":
					in_image_files = true
			XMLParser.NODE_TEXT:
				var text := parser.get_node_data().strip_edges()
				if current_element == "Name" and actress_name.is_empty():
					actress_name = text
				elif current_element == "string" and in_image_files and image_file.is_empty():
					image_file = text
			XMLParser.NODE_ELEMENT_END:
				var ended_element := parser.get_node_name()
				if ended_element == "ImageFileNames":
					in_image_files = false
				elif ended_element == "ActressData":
					if not actress_name.is_empty() and not image_file.is_empty():
						actress_image_index[actress_name.to_lower()] = image_file
				current_element = ""

func _load_local_nfo_metadata(video_path: String) -> Dictionary:
	var nfo_path := video_path.get_basename() + ".nfo"
	if not FileAccess.file_exists(nfo_path):
		return {}
	var parser := XMLParser.new()
	if parser.open(nfo_path) != OK:
		return {}
	var tags: Array[String] = []
	var current_element := ""
	while parser.read() == OK:
		match parser.get_node_type():
			XMLParser.NODE_ELEMENT:
				current_element = parser.get_node_name().to_lower()
			XMLParser.NODE_TEXT:
				if current_element in ["title", "studio", "director", "year", "genre", "name"]:
					_append_tag(tags, parser.get_node_data())
			XMLParser.NODE_ELEMENT_END:
				current_element = ""
	return {"tags": tags}

func _toggle_search(force_state: Variant = null) -> void:
	if not menu_open or not web_parts_title.is_empty():
		return
	if using_web_library:
		_ensure_search_index()
	address_editing = false
	search_active = not search_active if force_state == null else bool(force_state)
	_update_keyboard_selection()
	_update_menu()

func _move_keyboard_cursor(column_delta: int, row_delta: int) -> void:
	var max_row := 0
	for entry in keyboard_keys:
		max_row = maxi(max_row, int(entry.row))
	keyboard_cursor_row = posmod(keyboard_cursor_row + row_delta, max_row + 1)
	var row_length := _keyboard_row_length(keyboard_cursor_row)
	keyboard_cursor_column = posmod(
		keyboard_cursor_column + column_delta,
		maxi(row_length, 1)
	)
	_update_keyboard_selection()

func _activate_keyboard_key() -> void:
	var text := _selected_keyboard_text()
	match text:
		"SPACE":
			_append_keyboard_input(" ")
		"BACK":
			_backspace_keyboard_input()
		"CLEAR":
			_clear_keyboard_input()
		"DONE":
			_finish_keyboard_input()
		_:
			_append_keyboard_input(text.to_lower())

func _keyboard_input_active() -> bool:
	return search_active or address_editing or handy_key_editing or handy_api_key_editing \
			or marker_name_editing

func _append_keyboard_input(text: String) -> void:
	if handy_key_editing or handy_api_key_editing:
		if text.strip_edges().is_empty():
			return
		for index in text.length():
			var character := text.substr(index, 1)
			if handy_api_key_editing or "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789".contains(character):
				handy_key_draft += character
		_update_keyboard_selection()
		return
	if address_editing:
		address_bar.text += text
		address_bar.caret_column = address_bar.text.length()
		return
	if marker_name_editing:
		marker_name_draft = (marker_name_draft + text).left(40)
		_update_keyboard_selection()
		return
	_append_search_text(text)

func _backspace_keyboard_input() -> void:
	if handy_key_editing or handy_api_key_editing:
		handy_key_draft = handy_key_draft.left(maxi(handy_key_draft.length() - 1, 0))
		_update_keyboard_selection()
		return
	if address_editing:
		address_bar.text = address_bar.text.left(maxi(address_bar.text.length() - 1, 0))
		address_bar.caret_column = address_bar.text.length()
		return
	if marker_name_editing:
		marker_name_draft = marker_name_draft.left(maxi(marker_name_draft.length() - 1, 0))
		_update_keyboard_selection()
		return
	_backspace_search()

func _clear_keyboard_input() -> void:
	if handy_key_editing or handy_api_key_editing:
		handy_key_draft = ""
		_update_keyboard_selection()
		return
	if address_editing:
		address_bar.text = ""
		address_bar.caret_column = 0
		return
	if marker_name_editing:
		marker_name_draft = ""
		_update_keyboard_selection()
		return
	search_query = ""
	_apply_search_filter()
	_update_menu()

func _finish_keyboard_input() -> void:
	if marker_name_editing:
		var marker_name := marker_name_draft.strip_edges()
		var marker_position := marker_name_position
		marker_name_editing = false
		marker_name_draft = ""
		if not marker_name.is_empty():
			_add_video_marker(marker_name, marker_position)
		_toggle_menu(false)
		return
	if handy_api_key_editing:
		handy_api_key = handy_key_draft.strip_edges()
		handy_key_draft = ""
		handy_api_key_editing = false
		_save_settings()
		_refresh_settings_menu()
		_update_keyboard_selection()
		_test_handy_connection()
		return
	if handy_key_editing:
		handy_connection_key = handy_key_draft.strip_edges()
		handy_key_draft = ""
		handy_key_editing = false
		_save_settings()
		_refresh_settings_menu()
		_update_keyboard_selection()
		_test_handy_connection()
		return
	if address_editing:
		_navigate_web_address(address_bar.text)
		_toggle_address_editing(false)
		return
	_toggle_search(false)

func _selected_keyboard_text() -> String:
	for entry in keyboard_keys:
		if int(entry.row) == keyboard_cursor_row and int(entry.column) == keyboard_cursor_column:
			return str(entry.text)
	keyboard_cursor_column = 0
	return str(keyboard_keys[0].text) if not keyboard_keys.is_empty() else ""

func _keyboard_row_length(row_index: int) -> int:
	var length := 0
	for entry in keyboard_keys:
		if int(entry.row) == row_index:
			length += 1
	return length

func _update_keyboard_selection() -> void:
	if keyboard_root == null:
		return
	keyboard_root.visible = menu_open and _keyboard_input_active()
	keyboard_cursor_column = mini(keyboard_cursor_column, maxi(_keyboard_row_length(keyboard_cursor_row) - 1, 0))
	for entry in keyboard_keys:
		var selected := int(entry.row) == keyboard_cursor_row and int(entry.column) == keyboard_cursor_column
		var button: Button = entry.button
		button.disabled = false
		var style: StyleBoxFlat = entry.style
		style.bg_color = Color(0.26, 0.55, 0.72) if selected else Color(0.09, 0.13, 0.18)
		style.border_color = Color(1.0, 0.8, 0.28) if selected else Color(0.23, 0.34, 0.46)
		style.border_width_left = 5 if selected else 2
		style.border_width_right = 5 if selected else 2
		style.border_width_top = 5 if selected else 2
		style.border_width_bottom = 5 if selected else 2
	if keyboard_label != null:
		if handy_api_key_editing:
			keyboard_label.text = "HANDY V3 API KEY: %s" % "*".repeat(handy_key_draft.length())
		elif handy_key_editing:
			keyboard_label.text = "HANDY KEY: %s" % "*".repeat(handy_key_draft.length())
		elif marker_name_editing:
			keyboard_label.text = "MARKER LABEL (reuse or new): %s" % marker_name_draft
		else:
			keyboard_label.text = "ADDRESS: %s" % address_bar.text if address_editing \
					else "TYPE: %s" % search_query

func _append_search_text(text: String) -> void:
	search_query += text
	_apply_search_filter()
	_update_menu()

func _backspace_search() -> void:
	if search_query.is_empty():
		return
	search_query = search_query.left(search_query.length() - 1)
	_apply_search_filter()
	_update_menu()

func _move_selection(amount: int) -> void:
	if not menu_open or browser_entries.is_empty():
		return
	selected_index = clampi(selected_index + amount, 0, browser_entries.size() - 1)
	_update_menu()

func _select_current_entry() -> void:
	if not menu_open or browser_entries.is_empty():
		return
	var entry: Dictionary = browser_entries[selected_index]
	search_active = false
	if bool(entry.get("is_web_back", false)):
		_replace_browser_source(web_catalog_entries, true)
		web_parts_title = ""
		selected_index = 0
		_update_menu()
		return
	if bool(entry.get("is_videodb_back", false)):
		_return_to_videodb_scenes()
		return
	if bool(entry.get("is_videodb", false)):
		_open_videodb_scene(selected_index)
		return
	if bool(entry.get("is_videodb_part", false)):
		_play_videodb_queue(videodb_parts_scenes, videodb_parts_scene_index, int(entry.get("part_index", 0)))
		return
	if bool(entry.get("is_remote", false)):
		_request_web_detail(entry)
		return
	if bool(entry.get("is_remote_media", false)):
		_set_playback_queue_from_browser_entries(selected_index, web_parts_catalog_index)
		_play_queued_entry(entry)
		_toggle_menu(false)
		return
	if entry.is_dir:
		current_directory = str(entry.path).replace("\\", "/")
		_refresh_browser()
		_save_settings()
		_update_menu()
	else:
		_set_playback_queue_from_browser_entries(selected_index, -1)
		_play_queued_entry(entry)
		_toggle_menu(false)

func _adjust_screen_height(amount: float) -> void:
	if playback_path.is_empty():
		return
	screen_height_offset = clampf(screen_height_offset + amount, -0.15, 0.15)
	_apply_settings()
	_save_settings()
	_update_menu()

func _adjust_screen_horizontal(amount: float) -> void:
	if playback_path.is_empty():
		return
	screen_horizontal_offset = clampf(screen_horizontal_offset + amount, -0.15, 0.15)
	_apply_settings()
	_save_settings()
	_update_menu()

func _go_to_parent_directory() -> void:
	if not menu_open:
		return
	if using_web_library and not web_parts_title.is_empty():
		_replace_browser_source(web_catalog_entries, true)
		web_parts_title = ""
		selected_index = 0
		_update_menu()
		return
	if using_videodb_library:
		if not web_parts_title.is_empty():
			_return_to_videodb_scenes()
		return
	if using_web_library:
		return
	var parent := current_directory.get_base_dir()
	if parent.is_empty() or parent == current_directory:
		return
	current_directory = parent
	_refresh_browser()
	_save_settings()
	_update_menu()

func load_video(
	path: String,
	subtitle_override: String = "",
	marker_seek_seconds: float = -1.0,
	marker_seek_paused: bool = false,
	marker_name: String = ""
) -> bool:
	path = path.replace("\\", "/")
	var is_remote := path.begins_with("http://") or path.begins_with("https://")
	if not is_remote and not FileAccess.file_exists(path):
		_show_error("Video not found: %s" % path)
		return false

	_stop_playback()
	pending_marker_seek_seconds = marker_seek_seconds
	pending_marker_seek_paused = marker_seek_paused
	pending_marker_name = marker_name
	pending_playback_path = path
	subtitle_path = subtitle_override
	playback_loading = true
	call_deferred("_begin_pending_playback")
	return true

func _set_playback_queue(entries: Array[Dictionary], index: int, web_catalog_index: int) -> void:
	playback_queue = entries.duplicate(true)
	playback_queue_index = clampi(index, 0, maxi(playback_queue.size() - 1, 0))
	playback_web_catalog_index = web_catalog_index
	scrubber_selected_marker = ""

func _set_playback_queue_from_browser_entries(entry_index: int, web_catalog_index: int) -> void:
	var entries: Array[Dictionary] = []
	var queue_index := -1
	for browser_index in browser_entries.size():
		var entry: Dictionary = browser_entries[browser_index]
		if bool(entry.get("is_dir", false)):
			continue
		if not bool(entry.get("is_remote_media", false)) and web_catalog_index >= 0:
			continue
		if browser_index == entry_index:
			queue_index = entries.size()
		entries.append(entry)
	_set_playback_queue(entries, maxi(queue_index, 0), web_catalog_index)

func _play_queued_entry(
	entry: Dictionary,
	marker_seek_seconds: float = -1.0,
	marker_seek_paused: bool = false,
	marker_name: String = ""
) -> void:
	var media_path := _resolve_web_media_path(str(entry.get("path", "")))
	if media_path.is_empty():
		return
	var subtitle_path := _resolve_web_media_path(str(entry.get("subtitle", "")))
	if load_video(media_path, subtitle_path, marker_seek_seconds, marker_seek_paused, marker_name):
		playback_from_offline_queue = bool(entry.get("is_videodb_part", false))
		_prepare_handy_for_video_script(str(entry.get("script", _find_funscript_for_video(media_path))))

func _web_catalog_index_for_entry(entry: Dictionary) -> int:
	var catalog_id := str(entry.get("catalog_id", ""))
	var path := str(entry.get("path", ""))
	for index in web_catalog_entries.size():
		var candidate: Dictionary = web_catalog_entries[index]
		if catalog_id == str(candidate.get("catalog_id", "")) or path == str(candidate.get("path", "")):
			return index
	return -1

func _previous_playback() -> void:
	_navigate_playback(-1)

func _next_playback() -> void:
	_navigate_playback(1)

func _navigate_playback(direction: int) -> void:
	if playback_queue.is_empty():
		return
	var target_index := playback_queue_index + direction
	if target_index >= 0 and target_index < playback_queue.size():
		playback_queue_index = target_index
		_play_queued_entry(playback_queue[target_index])
		return
	if playback_web_catalog_index < 0 or web_catalog_entries.is_empty():
		return
	var catalog_index := playback_web_catalog_index + direction
	if catalog_index < 0 or catalog_index >= web_catalog_entries.size():
		return
	_request_web_detail_for_playback(web_catalog_entries[catalog_index])

func _close_playback() -> void:
	_stop_playback()
	playback_queue.clear()
	playback_queue_index = -1
	playback_web_catalog_index = -1
	_toggle_menu(true)

func _begin_pending_playback() -> void:
	if not playback_loading or pending_playback_path.is_empty():
		return
	await get_tree().process_frame
	await get_tree().process_frame
	var path := pending_playback_path
	pending_playback_path = ""
	playback_path = path
	playback_paused = false
	global_video_values = _capture_video_values()
	_configure_filename_video_mode(path)
	view_zoom = 1.0
	screen_height_offset = 0.0
	screen_horizontal_offset = 0.0
	_begin_video_record(path)
	_apply_settings()

	_play_with_native_video(path)
	_load_subtitles(path)
	var local_handy_script := _find_funscript_for_video(path)
	if not local_handy_script.is_empty() and local_handy_script != handy_script_path:
		_prepare_handy_for_video_script(local_handy_script)
	playback_loading = false

	_recenter_screen()
	screen.visible = true
	_update_menu()

func _play_with_native_video(path: String) -> void:
	if not ClassDB.class_exists("NativeVideoStream"):
		_show_error("Native Video decoder is unavailable.")
		return

	var stream := _load_native_video_stream(path)
	if stream == null:
		_show_error("Media Foundation could not open video: %s" % path)
		return
	stream.set("output_mode", 0)
	video_player.stream = stream
	_apply_tts_video_volume()
	video_player.play()
	_start_external_alpha_player()
	_start_depth_player()
	print("Playing with ", DECODER_NAME, ": ", path)

func _load_native_video_stream(path: String) -> VideoStream:
	var stream := ResourceLoader.load(path, "VideoStream", ResourceLoader.CACHE_MODE_IGNORE)
	return stream as VideoStream

func _load_subtitles(video_path: String) -> void:
	subtitles = null
	if subtitle_path.is_empty():
		subtitle_path = _find_subtitle_for_video(video_path)
	if subtitle_path.is_empty() or not FileAccess.file_exists(subtitle_path):
		return
	var parsed: Resource = SUBTITLES_SCRIPT.new()
	var error: Error = parsed.call("load_from_file", subtitle_path, 25.0, true, true)
	if error != OK:
		push_warning("Could not parse subtitles %s: %s" % [subtitle_path, error])
		subtitle_path = ""
		return
	subtitles = parsed
	print("Loaded subtitles: ", subtitle_path)

func _find_subtitle_for_video(video_path: String) -> String:
	if video_path.begins_with("http://") or video_path.begins_with("https://"):
		return ""
	var directory := video_path.get_base_dir()
	var stem := video_path.get_file().get_basename()
	var stems: Array[String] = [stem]
	var part_suffix := RegEx.create_from_string("(?i)[-_](?:[a-z0-9]{1,2})$")
	var match := part_suffix.search(stem)
	if match != null:
		stems.append(stem.left(match.get_start()))
	for candidate_stem in stems:
		for extension in [".srt", ".en.srt", ".eng.srt", ".vtt", ".ass", ".ssa"]:
			var adjacent := directory.path_join(candidate_stem + extension).replace("\\", "/")
			if FileAccess.file_exists(adjacent):
				return adjacent
			var central := web_document_root.path_join("nfo").path_join(candidate_stem + extension).replace("\\", "/")
			if FileAccess.file_exists(central):
				return central
	return ""

func _find_funscript_for_video(video_path: String) -> String:
	if video_path.begins_with("http://") or video_path.begins_with("https://"):
		return ""
	var directory := video_path.get_base_dir()
	var stem := video_path.get_file().get_basename()
	var stems: Array[String] = [stem]
	var part_suffix := RegEx.create_from_string("(?i)[-_](?:[a-z0-9]{1,2})$")
	var match := part_suffix.search(stem)
	if match != null:
		stems.append(stem.left(match.get_start()))
	for candidate_stem in stems:
		for extension in [".funscript", ".json"]:
			var adjacent := directory.path_join(candidate_stem + extension).replace("\\", "/")
			if FileAccess.file_exists(adjacent):
				return adjacent
			var central := web_document_root.path_join("interactive").path_join(candidate_stem + extension).replace("\\", "/")
			if FileAccess.file_exists(central):
				return central
	return ""

func _stop_playback() -> void:
	_end_video_record(false)
	playback_from_offline_queue = false
	_handy_stop()
	video_player.stop()
	spatial_stereo.flush()
	_stop_depth_player()
	alpha_player.stop()
	_stop_subtitle_tts()
	tts_audio_player.stop()
	video_player.stream = null
	alpha_player.stream = null
	playback_loading = false
	pending_playback_path = ""
	playback_path = ""
	external_alpha_path = ""
	depth_path = ""
	subtitles = null
	subtitle_path = ""
	alpha_sync_elapsed = 0.0
	active_texture = null
	active_alpha_texture = null
	screen.visible = false
	shader_material.set_shader_parameter("video_tex", PlaceholderTexture2D.new())
	shader_material.set_shader_parameter("alpha_tex", PlaceholderTexture2D.new())

func _toggle_pause() -> void:
	if playback_path.is_empty():
		return
	playback_paused = not playback_paused
	video_player.paused = playback_paused
	alpha_player.paused = playback_paused
	depth_player.paused = playback_paused
	if playback_paused:
		spatial_stereo.flush()
		_stop_current_tts_speech()
		_handy_pause()
		_update_video_resume(true)
		phonon_status = "PAUSED" if subtitle_tts_enabled and phonon_loaded else phonon_status
	else:
		last_spoken_subtitle = ""
		_handy_play_from_current()
		phonon_status = "READY: " + phonon_voice if subtitle_tts_enabled and phonon_loaded else phonon_status
	_update_menu()
	_update_scrubber()

func _seek(seconds: float) -> void:
	if playback_path.is_empty():
		return
	var length := video_player.get_stream_length()
	if length <= 0.0:
		return
	var position := clampf(video_player.get_stream_position() + seconds, 0.0, length)
	video_player.set_stream_position(position)
	spatial_stereo.flush()
	_stop_subtitle_tts()
	if alpha_player.stream != null:
		alpha_player.set_stream_position(position)
	if depth_player.stream != null:
		depth_player.set_stream_position(position)
	if not playback_paused:
		if ble_handy_subscription_ready and ble_hsp_session_active:
			_handy_ble_resync_current_time()
		else:
			_handy_play_from_current()

func _change_volume(amount_db: float) -> void:
	volume_db = clampf(volume_db + amount_db, -60.0, 0.0)
	_apply_tts_video_volume()
	_save_settings()
	_update_menu()

func _ensure_video_records() -> void:
	if video_records_loaded:
		return
	video_records_loaded = true
	if FileAccess.file_exists(VIDEO_RECORDS_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(VIDEO_RECORDS_PATH))
		if parsed is Dictionary and parsed.get("videos", null) is Dictionary:
			video_records = parsed.videos
		else:
			# Keep the unreadable file so the next save cannot silently destroy hand edits.
			push_warning("Could not parse per-video records; moved to %s.corrupt" % VIDEO_RECORDS_PATH)
			DirAccess.rename_absolute(VIDEO_RECORDS_PATH, VIDEO_RECORDS_PATH + ".corrupt")
	_migrate_legacy_markers()

func _migrate_legacy_markers() -> void:
	if not FileAccess.file_exists(MARKERS_PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MARKERS_PATH))
	if parsed is not Dictionary:
		push_warning("Could not parse legacy video markers; leaving %s in place." % MARKERS_PATH)
		return
	var legacy: Dictionary = parsed
	for legacy_path: Variant in legacy:
		if legacy[legacy_path] is not Array:
			continue
		var key := _video_record_key(str(legacy_path))
		if key.is_empty():
			continue
		var record: Dictionary = video_records.get(key, {})
		var timestamps: Array = record.get("timeStamps", [])
		timestamps.append_array(legacy[legacy_path])
		record["timeStamps"] = _normalized_timestamps(timestamps)
		if not record.has("path"):
			record["path"] = str(legacy_path)
		video_records[key] = record
	if _save_video_records():
		DirAccess.rename_absolute(MARKERS_PATH, MARKERS_PATH + ".migrated")

func _save_video_records() -> bool:
	_ensure_video_records()
	var temporary_path := VIDEO_RECORDS_PATH + ".tmp"
	var file := FileAccess.open(temporary_path, FileAccess.WRITE)
	if file == null:
		push_warning("Could not open per-video records for writing.")
		return false
	file.store_string(JSON.stringify({"version": 1, "videos": video_records}, "\t"))
	file.close()
	if DirAccess.rename_absolute(temporary_path, VIDEO_RECORDS_PATH) != OK:
		push_warning("Could not replace %s." % VIDEO_RECORDS_PATH)
		return false
	return true

# Records are keyed by file name so local, WAMP URL, and offline-DB paths share one record.
func _video_record_key(path: String) -> String:
	var file := path.replace("\\", "/").get_slice("?", 0).get_file()
	if path.begins_with("http://") or path.begins_with("https://"):
		file = file.uri_decode()
	return file.strip_edges().to_lower()

func _video_record(path: String) -> Dictionary:
	_ensure_video_records()
	var key := _video_record_key(path)
	if key.is_empty() or video_records.get(key, null) is not Dictionary:
		return {}
	return video_records[key]

func _commit_video_record(record: Dictionary) -> void:
	if active_record_key.is_empty():
		return
	for record_key: Variant in record:
		if str(record_key) != "path":
			if not playback_path.is_empty():
				record["path"] = playback_path
			video_records[active_record_key] = record
			return
	video_records.erase(active_record_key)

func _capture_video_values() -> Dictionary:
	var values := {}
	for key: String in PER_VIDEO_KEYS:
		values[key] = get(key)
	return values

func _global_video_value(key: String) -> Variant:
	if not active_record_key.is_empty() and global_video_values.has(key):
		return global_video_values[key]
	return get(key)

func _parse_screen_type(value: String) -> int:
	value = value.strip_edges().to_lower()
	if value.is_empty():
		return -1
	for token in ["fisheye", "mkx", "rf52", "vrca"]:
		if value.contains(token):
			return 2
	if value.contains("sphere") or value.contains("360"):
		return 1
	if value.contains("dome") or value.contains("180"):
		return 0
	return -1

func _parse_stereo_mode(value: String) -> int:
	value = value.strip_edges().to_lower()
	if value in ["off", "mono", "2d", "none"]:
		return 0
	if value in ["sbs", "lr", "side_by_side"]:
		return 1
	if value in ["tb", "ou", "over_under", "top_bottom"]:
		return 2
	return -1

func _begin_video_record(path: String) -> void:
	video_baseline_values = _capture_video_values()
	active_record_key = _video_record_key(path)
	resume_pending_seconds = -1.0
	resume_save_elapsed = 0.0
	var record := _video_record(path)
	var parsed_screen := _parse_screen_type(str(record.get("screenType", "")))
	if parsed_screen >= 0:
		screen_type = parsed_screen
	var parsed_stereo := _parse_stereo_mode(str(record.get("stereoMode", "")))
	if parsed_stereo >= 0:
		stereo_mode = parsed_stereo
	var corrections: Variant = record.get("corrections", {})
	if corrections is Dictionary:
		for spec: Array in RECORD_CORRECTIONS:
			if corrections.has(spec[0]):
				set(spec[1], float(corrections[spec[0]]) / float(spec[2]) + float(spec[3]))
		for eye: Array in [["leftEye", "left_eye_offset"], ["rightEye", "right_eye_offset"]]:
			var eye_value: Variant = corrections.get(eye[0], null)
			if eye_value is Dictionary:
				set(eye[1], Vector2(float(eye_value.get("x", 0.0)), float(eye_value.get("y", 0.0))) / 180.0)
		if corrections.has("swapEyes"):
			swap_stereo_eyes = bool(corrections.swapEyes)
	current_video_timestamps = _normalized_timestamps(record.get("timeStamps", []))
	_rebuild_marker_times()
	var resume := float(record.get("resume", 0.0))
	if resume >= RESUME_MIN_SECONDS:
		resume_pending_seconds = resume

func _store_active_video_overrides() -> void:
	if active_record_key.is_empty():
		return
	_ensure_video_records()
	var record: Dictionary = video_records.get(active_record_key, {})
	# Hand-written aliases such as "mkx200" are kept when they still describe the active mode.
	if screen_type != int(video_baseline_values.get("screen_type", screen_type)):
		if _parse_screen_type(str(record.get("screenType", ""))) != screen_type:
			record["screenType"] = SCREEN_TYPE_IDS[screen_type]
	else:
		record.erase("screenType")
	if stereo_mode != int(video_baseline_values.get("stereo_mode", stereo_mode)):
		if _parse_stereo_mode(str(record.get("stereoMode", ""))) != stereo_mode:
			record["stereoMode"] = STEREO_MODE_IDS[stereo_mode]
	else:
		record.erase("stereoMode")

	var corrections := {}
	for spec: Array in RECORD_CORRECTIONS:
		var value := float(get(spec[1]))
		if not is_equal_approx(value, float(video_baseline_values.get(spec[1], value))):
			corrections[spec[0]] = snappedf((value - float(spec[3])) * float(spec[2]), 0.001)
	for eye: Array in [["leftEye", "left_eye_offset"], ["rightEye", "right_eye_offset"]]:
		var offset: Vector2 = get(eye[1])
		var baseline: Vector2 = video_baseline_values.get(eye[1], offset)
		if not offset.is_equal_approx(baseline):
			corrections[eye[0]] = {"x": snappedf(offset.x * 180.0, 0.001), "y": snappedf(offset.y * 180.0, 0.001)}
	if swap_stereo_eyes != bool(video_baseline_values.get("swap_stereo_eyes", swap_stereo_eyes)):
		corrections["swapEyes"] = swap_stereo_eyes
	if corrections.is_empty():
		record.erase("corrections")
	else:
		record["corrections"] = corrections

	if current_video_timestamps.is_empty():
		record.erase("timeStamps")
	else:
		record["timeStamps"] = current_video_timestamps.duplicate(true)
	_commit_video_record(record)

func _reset_video_overrides() -> void:
	if active_record_key.is_empty():
		_show_error("Play a video to reset its saved overrides.")
		return
	for key: Variant in video_baseline_values:
		set(str(key), video_baseline_values[key])
	_apply_settings()
	_save_settings()
	_update_menu()
	_show_video_notice("Video overrides cleared (markers and resume kept)")

func _active_override_count() -> int:
	var record: Dictionary = video_records.get(active_record_key, {})
	var count := 0
	for field in ["screenType", "stereoMode"]:
		if record.has(field):
			count += 1
	if record.get("corrections", null) is Dictionary:
		count += record.corrections.size()
	return count

func _update_video_resume(write: bool, finished: bool = false) -> void:
	if active_record_key.is_empty() or playback_path.is_empty():
		return
	var record: Dictionary = video_records.get(active_record_key, {})
	if finished:
		record.erase("resume")
	elif resume_pending_seconds >= 0.0 or not is_instance_valid(video_player) or video_player.stream == null:
		# The saved position has not been restored yet; keep it.
		return
	else:
		var position := video_player.get_stream_position()
		var length := video_player.get_stream_length()
		if position < RESUME_MIN_SECONDS or (length > 0.0 and position > length - RESUME_END_MARGIN_SECONDS):
			record.erase("resume")
		else:
			record["resume"] = snappedf(position, 0.1)
	_commit_video_record(record)
	if write:
		_save_video_records()

func _process_video_record(delta: float) -> void:
	if active_record_key.is_empty() or playback_path.is_empty() or video_player.stream == null:
		return
	if pending_marker_seek_seconds >= 0.0:
		var marker_length := video_player.get_stream_length()
		if marker_length <= 0.0:
			return
		var marker_target := clampf(pending_marker_seek_seconds, 0.0, marker_length)
		pending_marker_seek_seconds = -1.0
		resume_pending_seconds = -1.0
		playback_paused = pending_marker_seek_paused
		_seek(marker_target - video_player.get_stream_position())
		if playback_paused:
			video_player.paused = true
			alpha_player.paused = true
			depth_player.paused = true
		pending_marker_seek_paused = false
		_show_video_notice(
			"Jumped to %s at %s" % [pending_marker_name, _format_time(marker_target)]
			if not pending_marker_name.is_empty()
			else "Jumped to marker at %s" % _format_time(marker_target)
		)
		pending_marker_name = ""
		_update_scrubber()
		return
	if resume_pending_seconds >= 0.0:
		var length := video_player.get_stream_length()
		if length <= 0.0:
			return
		var target := resume_pending_seconds
		resume_pending_seconds = -1.0
		if target < length - RESUME_END_MARGIN_SECONDS:
			_seek(target - video_player.get_stream_position())
			_show_video_notice("Resumed at %s  |  Pause > Restart to start over" % _format_time(target))
		return
	if playback_paused:
		return
	resume_save_elapsed += delta
	if resume_save_elapsed >= RESUME_SAVE_INTERVAL:
		resume_save_elapsed = 0.0
		_update_video_resume(true)

func _end_video_record(finished: bool) -> void:
	if active_record_key.is_empty():
		return
	_update_video_resume(false, finished)
	_store_active_video_overrides()
	_save_video_records()
	active_record_key = ""
	resume_pending_seconds = -1.0
	current_video_timestamps.clear()
	current_video_markers.clear()
	for key: Variant in global_video_values:
		set(str(key), global_video_values[key])
	global_video_values.clear()
	video_baseline_values.clear()
	_apply_settings()

func _restart_playback() -> void:
	if playback_path.is_empty():
		return
	resume_pending_seconds = -1.0
	_seek(-video_player.get_stream_position())
	_update_video_resume(true)
	_update_scrubber()

func _show_video_notice(text: String) -> void:
	video_notice_text = text
	video_notice_until = Time.get_ticks_msec() + 5000

func _resume_label_for_path(path: String) -> String:
	if path.is_empty():
		return ""
	var resume := float(_video_record(path).get("resume", 0.0))
	return "RESUME %s" % _format_time(resume) if resume >= RESUME_MIN_SECONDS else ""

func _normalized_timestamps(raw: Variant) -> Array[Dictionary]:
	var parsed: Array[Dictionary] = []
	if raw is not Array:
		return parsed
	for item: Variant in raw:
		var seconds := -1.0
		var marker_name := ""
		if item is Dictionary:
			seconds = float(item.get("ts", -1.0))
			marker_name = str(item.get("name", "")).strip_edges()
		elif item is float or item is int:
			seconds = float(item)
		if seconds >= 0.0:
			parsed.append({"ts": snappedf(seconds, 0.001), "name": marker_name})
	parsed.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.ts) < float(b.ts))
	var result: Array[Dictionary] = []
	for item in parsed:
		if not result.is_empty() and float(item.ts) - float(result[-1].ts) < 0.5:
			continue
		result.append(item)
	for item in result:
		if str(item.name).is_empty():
			item.name = _next_marker_name(result)
	return result

func _next_marker_name(timestamps: Array[Dictionary]) -> String:
	var highest := 0
	for item in timestamps:
		var marker_name := str(item.get("name", ""))
		if marker_name.begins_with("Marker "):
			highest = maxi(highest, marker_name.trim_prefix("Marker ").to_int())
	return "Marker %d" % (highest + 1)

func _rebuild_marker_times() -> void:
	current_video_markers.clear()
	for item in current_video_timestamps:
		current_video_markers.append(float(item.ts))

func _save_video_markers() -> bool:
	if active_record_key.is_empty():
		return false
	_store_active_video_overrides()
	return _save_video_records()

func _add_video_marker(marker_name: String = "", marker_position: float = -1.0) -> void:
	if playback_path.is_empty():
		return
	var position := maxf(video_player.get_stream_position(), 0.0) \
			if marker_position < 0.0 else maxf(marker_position, 0.0)
	var nearest := _nearest_video_marker_index(position)
	if nearest >= 0 and absf(current_video_markers[nearest] - position) < 0.5:
		_show_error("A marker already exists at this time.")
		return
	var saved_name := marker_name.strip_edges()
	if saved_name.is_empty():
		saved_name = _next_marker_name(current_video_timestamps)
	current_video_timestamps.append({
		"ts": snappedf(position, 0.001),
		"name": saved_name,
	})
	current_video_timestamps = _normalized_timestamps(current_video_timestamps)
	_rebuild_marker_times()
	_save_video_markers()
	_update_scrubber()

func _begin_marker_name_input() -> void:
	if playback_path.is_empty():
		return
	marker_name_position = maxf(video_player.get_stream_position(), 0.0)
	marker_name_draft = _last_scene_marker_name()
	marker_name_editing = true
	_toggle_menu(true)
	browser_mode = false
	settings_mode = false
	search_active = false
	address_editing = false
	_sync_menu_mode()
	_update_keyboard_selection()
	_recenter_menu()

func _cancel_marker_name_input() -> void:
	marker_name_editing = false
	marker_name_draft = ""
	_toggle_menu(false)

func _remove_video_marker() -> void:
	if playback_path.is_empty() or current_video_markers.is_empty():
		return
	var position := video_player.get_stream_position()
	var nearest := _nearest_video_marker_index(position)
	if nearest < 0 or absf(current_video_markers[nearest] - position) > 5.0:
		_show_error("No marker is within five seconds of the current position.")
		return
	current_video_timestamps.remove_at(nearest)
	_rebuild_marker_times()
	_save_video_markers()
	_update_scrubber()

func _scene_queue_indices() -> Array[int]:
	var indices: Array[int] = []
	if playback_queue_index < 0 or playback_queue_index >= playback_queue.size():
		return indices
	var group_id := str(playback_queue[playback_queue_index].get("scene_group_id", ""))
	if group_id.is_empty():
		indices.append(playback_queue_index)
		return indices
	for index in playback_queue.size():
		if str(playback_queue[index].get("scene_group_id", "")) == group_id:
			indices.append(index)
	return indices

func _scene_marker_counts() -> Dictionary:
	var counts := {}
	var canonical_names := {}
	var indices := _scene_queue_indices()
	if indices.is_empty() and not playback_path.is_empty():
		indices.append(-1)
	for queue_index in indices:
		var path := playback_path if queue_index < 0 else str(playback_queue[queue_index].get("path", ""))
		for timestamp in _video_record(path).get("timeStamps", []):
			if timestamp is not Dictionary:
				continue
			var marker_name := str(timestamp.get("name", "")).strip_edges()
			if marker_name.is_empty():
				continue
			var name_key := marker_name.to_lower()
			var display_name := str(canonical_names.get(name_key, marker_name))
			canonical_names[name_key] = display_name
			counts[display_name] = int(counts.get(display_name, 0)) + 1
	return counts

func _last_scene_marker_name() -> String:
	var indices := _scene_queue_indices()
	if indices.is_empty():
		indices.append(-1)
	var current_position := indices.find(playback_queue_index)
	if current_position >= 0:
		var ordered_indices: Array[int] = [playback_queue_index]
		for offset in range(1, indices.size()):
			ordered_indices.append(indices[posmod(current_position + offset, indices.size())])
		indices = ordered_indices
	for queue_index in indices:
		var path := playback_path if queue_index < 0 else str(playback_queue[queue_index].get("path", ""))
		var timestamps: Variant = _video_record(path).get("timeStamps", [])
		if timestamps is Array and not timestamps.is_empty():
			var marker: Variant = timestamps[-1]
			if marker is Dictionary:
				return str(marker.get("name", ""))
	return ""

func _refresh_scene_marker_buttons() -> void:
	var counts := _scene_marker_counts()
	var names: Array[String] = []
	for marker_name: Variant in counts:
		names.append(str(marker_name))
	names.sort_custom(func(a: String, b: String) -> bool: return a.to_lower() < b.to_lower())
	_refresh_next_offline_video_marker_button(names)
	var page_count := maxi(ceili(float(names.size()) / 6.0), 1)
	scrubber_marker_page = clampi(scrubber_marker_page, 0, page_count - 1)
	var signature_parts: Array[String] = []
	for marker_name in names:
		signature_parts.append("%s:%d" % [marker_name, int(counts[marker_name])])
	var signature := "%d/%d|%s" % [scrubber_marker_page, page_count, "|".join(signature_parts)]
	if signature == scrubber_marker_signature:
		return
	scrubber_marker_signature = signature
	for button in scrubber_marker_buttons:
		button.queue_free()
	scrubber_marker_buttons.clear()
	if page_count > 1:
		var previous_button := _create_transport_button(
			"<",
			_change_scene_marker_page.bind(-1)
		)
		previous_button.custom_minimum_size = Vector2(68.0, 52.0)
		previous_button.disabled = scrubber_marker_page == 0
		scrubber_marker_row.add_child(previous_button)
		scrubber_marker_buttons.append(previous_button)
	for name_index in range(scrubber_marker_page * 6, mini((scrubber_marker_page + 1) * 6, names.size())):
		var marker_name := names[name_index]
		var count := int(counts[marker_name])
		var button := _create_transport_button(
			"%s (%d)" % [_shorten_middle(marker_name, 14), count],
			_seek_named_video_marker.bind(marker_name)
		)
		button.custom_minimum_size = Vector2(150.0, 52.0)
		button.add_theme_font_size_override("font_size", 19)
		scrubber_marker_row.add_child(button)
		scrubber_marker_buttons.append(button)
	if page_count > 1:
		var next_button := _create_transport_button(
			">",
			_change_scene_marker_page.bind(1)
		)
		next_button.custom_minimum_size = Vector2(68.0, 52.0)
		next_button.disabled = scrubber_marker_page >= page_count - 1
		scrubber_marker_row.add_child(next_button)
		scrubber_marker_buttons.append(next_button)

func _change_scene_marker_page(direction: int) -> void:
	scrubber_marker_page = maxi(scrubber_marker_page + direction, 0)
	scrubber_marker_signature = ""
	_refresh_scene_marker_buttons()

func _marker_name_near(position: float) -> String:
	var nearest := _nearest_video_marker_index(position)
	if nearest < 0 or absf(current_video_markers[nearest] - position) > 5.0:
		return ""
	return str(current_video_timestamps[nearest].get("name", ""))

func _seek_video_marker(direction: int) -> void:
	if current_video_markers.is_empty() or playback_path.is_empty():
		return
	var position := video_player.get_stream_position()
	var target := -1.0
	if direction < 0:
		for marker in current_video_markers:
			if marker < position - 0.25:
				target = marker
			else:
				break
	else:
		for marker in current_video_markers:
			if marker > position + 0.25:
				target = marker
				break
	if target >= 0.0:
		_seek(target - position)

func _seek_named_video_marker(marker_name: String) -> void:
	scrubber_selected_marker = marker_name
	var target := _find_next_named_video_marker(marker_name)
	if target.is_empty():
		return
	var seconds := float(target.seconds)
	if int(target.queue_index) == playback_queue_index:
		_seek(seconds - video_player.get_stream_position())
		return
	_jump_to_named_marker_part(int(target.queue_index), seconds, marker_name)

func _find_next_named_video_marker(marker_name: String, from_seconds: float = -1.0) -> Dictionary:
	if playback_path.is_empty():
		return {}
	var queue_indices := _scene_queue_indices()
	if queue_indices.is_empty():
		return {}
	var current_position := video_player.get_stream_position() if from_seconds < 0.0 else from_seconds
	var current_queue_position := queue_indices.find(playback_queue_index)
	if current_queue_position < 0:
		return {}

	var current_entry: Dictionary = playback_queue[playback_queue_index]
	var current_path := str(current_entry.get("path", playback_path))
	var current_match: Variant = _first_named_marker(current_path, marker_name, current_position + 0.25)
	if current_match != null:
		return {
			"queue_index": playback_queue_index,
			"path": current_path,
			"seconds": float(current_match.ts),
		}

	for offset in range(1, queue_indices.size()):
		var queue_index := queue_indices[posmod(current_queue_position + offset, queue_indices.size())]
		var entry: Dictionary = playback_queue[queue_index]
		var match_value: Variant = _first_named_marker(str(entry.get("path", "")), marker_name)
		if match_value == null:
			continue
		return {
			"queue_index": queue_index,
			"path": str(entry.get("path", "")),
			"seconds": float(match_value.ts),
		}

	var wrap_match: Variant = _first_named_marker(current_path, marker_name)
	if wrap_match != null:
		return {
			"queue_index": playback_queue_index,
			"path": current_path,
			"seconds": float(wrap_match.ts),
		}
	return {}

func _first_named_marker(path: String, marker_name: String, after_seconds: float = -1.0) -> Variant:
	var timestamps: Variant = _video_record(path).get("timeStamps", [])
	if timestamps is not Array:
		return null
	var name_key := marker_name.strip_edges().to_lower()
	var first: Variant = null
	var first_seconds := INF
	for timestamp in timestamps:
		if timestamp is not Dictionary:
			continue
		if str(timestamp.get("name", "")).strip_edges().to_lower() != name_key:
			continue
		var value: Variant = timestamp.get("ts")
		if value is not float and value is not int and not (value is String and value.is_valid_float()):
			continue
		var seconds := float(value)
		if seconds >= 0.0 and seconds > after_seconds and seconds < first_seconds:
			first = timestamp
			first_seconds = seconds
	return first

func _is_offline_queue_playback() -> bool:
	if not playback_from_offline_queue or playback_path.is_empty() \
			or playback_queue_index < 0 or playback_queue_index >= playback_queue.size():
		return false
	var entry := playback_queue[playback_queue_index]
	return bool(entry.get("is_videodb_part", false)) and str(entry.get("path", "")) == playback_path

func _refresh_next_offline_video_marker_button(names: Array[String]) -> void:
	var offline := _is_offline_queue_playback()
	scrubber_next_video_marker_button.visible = offline
	if not offline:
		return
	# Keep the selection across jumps, even if another scene spells the label differently.
	var selected := ""
	for marker_name in names:
		if marker_name.nocasecmp_to(scrubber_selected_marker) == 0:
			selected = marker_name
			break
	if selected.is_empty() and not names.is_empty():
		selected = names[0]
	scrubber_selected_marker = selected
	scrubber_next_video_marker_button.disabled = selected.is_empty()
	scrubber_next_video_marker_button.text = "Next video with this marker" if selected.is_empty() \
			else "Next video with this marker: %s" % _shorten_middle(selected, 40)

func _seek_marker_in_next_offline_video() -> void:
	if not _is_offline_queue_playback() or scrubber_selected_marker.is_empty():
		return
	# The offline queue is already flattened in filtered scene and part order.
	var current_group := str(playback_queue[playback_queue_index].get("scene_group_id", ""))
	var missing_match := false
	for queue_index in range(playback_queue_index + 1, playback_queue.size()):
		var entry := playback_queue[queue_index]
		if not bool(entry.get("is_videodb_part", false)) or entry.get("scene_group_id", "") == current_group:
			continue
		var path := str(entry.get("path", ""))
		var marker: Variant = _first_named_marker(path, scrubber_selected_marker)
		if marker == null:
			continue
		if not FileAccess.file_exists(path):
			push_warning("Offline marker target was not found: %s" % path)
			missing_match = true
			continue
		_jump_to_named_marker_part(queue_index, float(marker.ts), scrubber_selected_marker)
		return
	_show_video_notice(
		"Later videos with this marker are missing: %s" % scrubber_selected_marker
		if missing_match else "No later video has this marker: %s" % scrubber_selected_marker
	)

func _jump_to_named_marker_part(queue_index: int, seconds: float, marker_name: String) -> void:
	var was_paused := playback_paused
	playback_queue_index = queue_index
	_play_queued_entry(playback_queue[queue_index], maxf(seconds, 0.0), was_paused, marker_name)

func _nearest_video_marker_index(position: float) -> int:
	var nearest := -1
	var nearest_distance := INF
	for index in current_video_markers.size():
		var distance := absf(current_video_markers[index] - position)
		if distance < nearest_distance:
			nearest = index
			nearest_distance = distance
	return nearest

func _handy_is_configured() -> bool:
	return handy_enabled and not handy_connection_key.is_empty() \
			and (handy_api_version == 2 or not handy_api_key.is_empty())

func _handy_headers(json_content: bool = true) -> PackedStringArray:
	var headers := PackedStringArray(["X-Connection-Key: " + handy_connection_key])
	if handy_api_version == 3:
		headers.append("X-Api-Key: " + handy_api_key)
	if json_content:
		headers.append("Content-Type: application/json")
	headers.append("Accept: application/json")
	return headers

func _handy_api_url(path: String) -> String:
	var base_url := HANDY_API_V3_BASE if handy_api_version == 3 else HANDY_API_BASE
	return base_url + path

func _send_handy_request(operation: String, method: int, path: String, payload: Dictionary = {}) -> void:
	if not _handy_is_configured():
		return
	var request := HTTPRequest.new()
	request.name = "Handy" + operation.capitalize().replace(" ", "") + "Request"
	add_child(request)
	request.request_completed.connect(
		_on_handy_api_request_completed.bind(operation, request)
	)
	var body := "" if payload.is_empty() else JSON.stringify(payload)
	var error := request.request(
		_handy_api_url(path),
		_handy_headers(not payload.is_empty()),
		method,
		body
	)
	if error != OK:
		request.queue_free()
		handy_connected = false
		_show_error("Could not start Handy request: %s" % operation)

func _on_handy_api_request_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray,
	operation: String,
	request: HTTPRequest
) -> void:
	request.queue_free()
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		handy_connected = false
		var message := "Handy request failed (HTTP %d)." % response_code
		if parsed is Dictionary:
			var response: Dictionary = parsed
			var api_error: Variant = response.get("error", null)
			if api_error is Dictionary:
				message = str(api_error.get("message", message))
		push_warning("%s Handy: %s" % [operation.capitalize(), message])
		_refresh_settings_menu()
		return
	if parsed is Dictionary:
		var response: Dictionary = parsed
		if response.has("error"):
			handy_connected = false
			push_warning("Handy %s error: %s" % [operation, response.error])
			return
	match operation:
		"test_connection":
			handy_connected = false
			if parsed is Dictionary:
				if handy_api_version == 3:
					var connected_result = parsed.get("result", {})
					handy_connected = connected_result is Dictionary and bool(connected_result.get("connected", false))
				else:
					handy_connected = bool(parsed.get("connected", false))
			print("Handy connection: ", "online" if handy_connected else "offline")
			if handy_connected:
				_start_handy_time_sync()
		"setup":
			handy_prepared_script_path = handy_script_path
			handy_connected = true
			_handy_maybe_start_from_playback()
		"play":
			handy_connected = true
		"stop", "offset":
			handy_connected = true
	_refresh_settings_menu()

func _test_handy_connection() -> void:
	if not _handy_is_configured():
		handy_connected = false
		_refresh_settings_menu()
		return
	_send_handy_request(
		"test_connection",
		HTTPClient.METHOD_GET,
		"/connected"
	)

func _set_handy_manual_offset() -> void:
	_send_handy_request(
		"offset",
		HTTPClient.METHOD_PUT,
		"/hstp/offset",
		{"offset": handy_manual_offset_ms}
	)

func _prepare_handy_for_video_script(script_source: String) -> void:
	handy_script_path = script_source.strip_edges()
	handy_hosted_script_url = ""
	handy_prepared_script_path = ""
	if not _handy_is_configured() and not ble_handy_subscription_ready:
		return
	if not ble_handy_subscription_ready:
		_start_handy_time_sync()
	if _handy_is_configured() and not ble_handy_subscription_ready:
		_set_handy_manual_offset()
	if handy_script_path.is_empty():
		return

	var mapped_path := _resolve_web_media_path(handy_script_path)
	if not mapped_path.is_empty() and FileAccess.file_exists(mapped_path):
		_handle_handy_script_bytes(
			FileAccess.get_file_as_bytes(mapped_path),
			mapped_path.get_file()
		)
		return
	if handy_script_path.begins_with("http://") or handy_script_path.begins_with("https://"):
		if handy_script_download_request.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
			handy_script_download_request.cancel_request()
		var error := handy_script_download_request.request(handy_script_path)
		if error != OK:
			push_warning("Could not download Handy script (HTTP %d)." % error)
		return
	push_warning("Handy script was not found: %s" % handy_script_path)

func _on_handy_script_download_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray
) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		push_warning("Could not download funscript (HTTP %d, result %d)." % [response_code, result])
		return
	_handle_handy_script_bytes(body, handy_script_path.get_file())

func _handle_handy_script_bytes(script_data: PackedByteArray, filename: String) -> void:
	_load_handy_ble_funscript(script_data)
	if ble_handy_subscription_ready:
		_setup_handy_ble_script_session()
		return
	if _handy_is_configured():
		_upload_handy_script(script_data, filename)

func _upload_handy_script(script_data: PackedByteArray, filename: String) -> void:
	if script_data.is_empty():
		push_warning("Cannot upload an empty funscript.")
		return
	var boundary := "GodotHandyBoundary%d" % Time.get_ticks_msec()
	var safe_filename := filename.replace("\"", "_").replace("\r", "").replace("\n", "")
	var prefix := (
		"--" + boundary + "\r\n"
		+ "Content-Disposition: form-data; name=\"file\"; filename=\"" + safe_filename + "\"\r\n"
		+ "Content-Type: application/json\r\n\r\n"
	).to_utf8_buffer()
	var suffix := ("\r\n--" + boundary + "--\r\n").to_utf8_buffer()
	var body := PackedByteArray()
	body.append_array(prefix)
	body.append_array(script_data)
	body.append_array(suffix)
	if handy_hosting_request.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		handy_hosting_request.cancel_request()
	var error := handy_hosting_request.request_raw(
		HANDY_HOSTING_UPLOAD_URL,
		PackedStringArray(["Content-Type: multipart/form-data; boundary=" + boundary]),
		HTTPClient.METHOD_POST,
		body
	)
	if error != OK:
		push_warning("Could not start Handy script upload: %d" % error)

func _on_handy_hosting_upload_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray
) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		push_warning("Handy script upload failed (HTTP %d, result %d)." % [response_code, result])
		return
	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if parsed is not Dictionary:
		push_warning("Handy hosting returned invalid JSON.")
		return
	handy_hosted_script_url = str(parsed.get("url", ""))
	if handy_hosted_script_url.is_empty():
		push_warning("Handy hosting did not return a script URL.")
		return
	_send_handy_request(
		"setup",
		HTTPClient.METHOD_PUT,
		"/hssp/setup",
		{"url": handy_hosted_script_url}
	)

func _start_handy_time_sync() -> void:
	if not _handy_is_configured() or handy_time_sync_in_progress:
		return
	handy_time_sync_in_progress = true
	handy_server_offset_samples.clear()
	_request_handy_time_sample()

func _request_handy_time_sample() -> void:
	handy_time_sample_sent_at_ms = int(Time.get_unix_time_from_system() * 1000.0)
	var error := handy_time_sync_request.request(_handy_api_url("/servertime"))
	if error != OK:
		handy_time_sync_in_progress = false
		push_warning("Could not start Handy time synchronization: %d" % error)

func _on_handy_time_sample_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray
) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		handy_time_sync_in_progress = false
		push_warning("Handy server time synchronization failed (HTTP %d, result %d)." % [response_code, result])
		return
	var parsed = JSON.parse_string(body.get_string_from_utf8())
	if parsed is not Dictionary:
		handy_time_sync_in_progress = false
		push_warning("Handy server time response was invalid.")
		return
	var server_time := int(parsed.get("serverTime", parsed.get("server_time", -1)))
	if server_time < 0:
		handy_time_sync_in_progress = false
		push_warning("Handy server time response did not contain a timestamp.")
		return
	var received_at_ms := int(Time.get_unix_time_from_system() * 1000.0)
	var round_trip_ms := maxi(received_at_ms - handy_time_sample_sent_at_ms, 0)
	var estimated_server_time := server_time + round_trip_ms / 2
	handy_server_offset_samples.append(estimated_server_time - received_at_ms)
	if handy_server_offset_samples.size() < HANDY_TIME_SAMPLES:
		call_deferred("_request_handy_time_sample")
		return
	var total := 0
	for sample in handy_server_offset_samples:
		total += sample
	handy_server_offset_ms = total / HANDY_TIME_SAMPLES
	handy_time_sync_in_progress = false
	print("Handy server clock offset: ", handy_server_offset_ms, "ms")
	_refresh_settings_menu()
	_handy_maybe_start_from_playback()

func _handy_maybe_start_from_playback() -> void:
	if ble_handy_subscription_ready and not ble_script_points.is_empty():
		_setup_handy_ble_script_session()
		if ble_hsp_session_active:
			_handy_ble_play_from_current()
		return
	if handy_time_sync_in_progress or handy_prepared_script_path != handy_script_path:
		return
	if playback_path.is_empty() or playback_paused:
		return
	_handy_play_from_current()

func _handy_play_from_current() -> void:
	if ble_handy_subscription_ready and not ble_script_points.is_empty():
		_handy_ble_play_from_current()
		return
	if not _handy_is_configured() or handy_prepared_script_path != handy_script_path:
		return
	var estimated_server_time := int(Time.get_unix_time_from_system() * 1000.0) + handy_server_offset_ms
	var position_ms := int(video_player.get_stream_position() * 1000.0)
	var payload := {
		"estimatedServerTime": estimated_server_time,
		"startTime": position_ms,
	}
	if handy_api_version == 3:
		payload = {
			"server_time": estimated_server_time,
			"start_time": position_ms,
		}
	_send_handy_request(
		"play",
		HTTPClient.METHOD_PUT,
		"/hssp/play",
		payload
	)

func _handy_stop() -> void:
	if ble_handy_subscription_ready:
		_handy_ble_stop_session()
		return
	if _handy_is_configured():
		_send_handy_request("stop", HTTPClient.METHOD_PUT, "/hssp/stop")

func _handy_pause() -> void:
	if ble_handy_subscription_ready and ble_hsp_session_active:
		_send_handy_ble_hsp_pause()
		return
	_handy_stop()

func _load_handy_ble_funscript(script_data: PackedByteArray) -> void:
	ble_script_points.clear()
	ble_next_point_index = 0
	ble_buffered_until_ms = 0
	ble_hsp_session_active = false
	ble_active_script_path = handy_script_path
	var parsed: Variant = JSON.parse_string(script_data.get_string_from_utf8())
	if parsed is not Dictionary:
		push_warning("Handy BLE funscript is not valid JSON.")
		return
	var actions: Variant = parsed.get("actions", [])
	if actions is not Array:
		push_warning("Handy BLE funscript does not contain an actions array.")
		return
	for action: Variant in actions:
		if action is not Dictionary:
			continue
		ble_script_points.append({
			"t": maxi(int(action.get("at", 0)), 0),
			"x": clampi(int(round(float(action.get("pos", 0)))), 0, 100),
		})
	ble_script_points.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return int(a.t) < int(b.t)
	)
	print("Loaded Handy BLE script points: ", ble_script_points.size())

func _start_handy_ble_clock_sync() -> void:
	if not ble_handy_subscription_ready or ble_clock_sync_active:
		return
	ble_clock_sync_active = true
	ble_clock_sync_ready = false
	ble_clock_offsets.clear()
	_request_handy_ble_clock_sample()

func _request_handy_ble_clock_sample() -> void:
	if not ble_clock_sync_active or ble_clock_offsets.size() >= 10:
		return
	var request_id := _next_handy_ble_rpc_id()
	ble_clock_sample_sent_at = int(Time.get_unix_time_from_system() * 1000.0)
	_send_handy_ble_rpc(
		request_id,
		"clock",
		HANDY_BLE_RPC.encode_clock_offset_get(request_id)
	)

func _setup_handy_ble_script_session() -> void:
	if not ble_handy_subscription_ready or ble_script_points.is_empty() \
			or ble_hsp_request_busy or ble_hsp_session_active:
		return
	ble_stream_id += 1
	ble_next_point_index = _handy_ble_index_at(
		int(video_player.get_stream_position() * 1000.0) if not playback_path.is_empty() else 0
	)
	ble_waiting_to_play = not playback_path.is_empty() and not playback_paused
	var request_id := _next_handy_ble_rpc_id()
	_send_handy_ble_rpc(
		request_id,
		"setup",
		HANDY_BLE_RPC.encode_hsp_setup(request_id, ble_stream_id)
	)

func _handy_ble_index_at(time_ms: int) -> int:
	var selected := 0
	for index in ble_script_points.size():
		if int(ble_script_points[index].t) >= time_ms:
			selected = maxi(index - 1, 0)
			break
		selected = index
	return selected

func _refill_handy_ble_buffer(initial: bool = false) -> void:
	if not ble_handy_subscription_ready or not ble_hsp_session_active \
			or ble_hsp_request_busy or ble_next_point_index >= ble_script_points.size():
		return
	var playback_time_ms := int(video_player.get_stream_position() * 1000.0) \
			if not playback_path.is_empty() else 0
	if not initial and ble_buffered_until_ms > playback_time_ms + 15000:
		return
	var points: Array[Dictionary] = []
	var end_index := ble_next_point_index
	while end_index < ble_script_points.size() and points.size() < 40:
		var point: Dictionary = ble_script_points[end_index]
		points.append(point)
		end_index += 1
		if int(point.t) > playback_time_ms + 30000:
			break
	if points.is_empty():
		return
	var request_id := _next_handy_ble_rpc_id()
	var payload := HANDY_BLE_RPC.encode_hsp_add(
		request_id,
		points,
		initial,
		maxi(end_index - 1, 0)
	)
	_send_handy_ble_rpc(
		request_id,
		"add",
		payload,
		{"end_index": end_index, "end_time": int(points[-1].t), "initial": initial}
	)

func _handy_ble_play_from_current() -> void:
	if not ble_handy_subscription_ready:
		return
	if not ble_hsp_session_active:
		ble_waiting_to_play = true
		_setup_handy_ble_script_session()
		return
	if ble_hsp_request_busy or not ble_clock_sync_ready:
		ble_waiting_to_play = true
		return
	ble_waiting_to_play = false
	var request_id := _next_handy_ble_rpc_id()
	_send_handy_ble_rpc(
		request_id,
		"play",
		HANDY_BLE_RPC.encode_hsp_play(
			request_id,
			int(video_player.get_stream_position() * 1000.0),
			_handy_ble_estimated_device_time()
		)
	)

func _handy_ble_resync_current_time() -> void:
	if not ble_handy_subscription_ready or not ble_hsp_session_active \
			or ble_hsp_request_busy or not ble_clock_sync_ready:
		return
	var request_id := _next_handy_ble_rpc_id()
	_send_handy_ble_rpc(
		request_id,
		"current_time",
		HANDY_BLE_RPC.encode_hsp_current_time(
			request_id,
			int(video_player.get_stream_position() * 1000.0),
			_handy_ble_estimated_device_time()
		)
	)

func _handy_ble_stop_session() -> void:
	ble_waiting_to_play = false
	ble_hsp_session_active = false
	ble_buffered_until_ms = 0
	_send_handy_ble_hsp_stop()

func _send_handy_ble_hsp_stop() -> void:
	if not ble_handy_subscription_ready or ble_hsp_request_busy:
		return
	var request_id := _next_handy_ble_rpc_id()
	_send_handy_ble_rpc(
		request_id,
		"stop",
		HANDY_BLE_RPC.encode_hsp_stop(request_id)
	)

func _send_handy_ble_hsp_pause() -> void:
	if not ble_handy_subscription_ready or ble_hsp_request_busy:
		return
	ble_waiting_to_play = false
	var request_id := _next_handy_ble_rpc_id()
	_send_handy_ble_rpc(
		request_id,
		"pause",
		HANDY_BLE_RPC.encode_hsp_pause(request_id)
	)

func _handy_ble_estimated_device_time() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0) + ble_device_clock_offset_ms

func _next_handy_ble_rpc_id() -> int:
	ble_rpc_request_id = ble_rpc_request_id % 0x7fffffff + 1
	return ble_rpc_request_id

func _send_handy_ble_rpc(
	request_id: int,
	operation: String,
	payload: PackedByteArray,
	metadata: Dictionary = {}
) -> void:
	if ble_device == null or not ble_handy_subscription_ready or ble_hsp_request_busy:
		return
	ble_hsp_request_busy = true
	var request_data := metadata.duplicate()
	request_data["operation"] = operation
	request_data["sent_at_msec"] = Time.get_ticks_msec()
	request_data["sent_at_epoch"] = int(Time.get_unix_time_from_system() * 1000.0)
	ble_pending_requests[request_id] = request_data
	var operation_id := int(ble_device.call(
		"write_characteristic",
		HANDY_BLE_RPC.SERVICE_UUID,
		HANDY_BLE_RPC.WRITE_CHARACTERISTIC_UUID,
		payload,
		true
	))
	ble_pending_write_operations[operation_id] = request_id
	if operation_id <= 0:
		ble_pending_requests.erase(request_id)
		ble_hsp_request_busy = false
		push_warning("GDBLE rejected Handy RPC write for %s." % operation)

func _handle_handy_ble_rpc_response(data: PackedByteArray) -> void:
	var decoded := HANDY_BLE_RPC.decode_rpc_message(data)
	if decoded.has("error"):
		push_warning("Invalid Handy BLE RPC response: %s" % decoded.error)
		return
	var request_id := int(decoded.get("id", 0))
	if not ble_pending_requests.has(request_id):
		return
	var pending: Dictionary = ble_pending_requests[request_id]
	ble_pending_requests.erase(request_id)
	ble_hsp_request_busy = false
	if int(decoded.get("error_code", 0)) != 0:
		push_warning("Handy BLE RPC %s failed: %s" % [
			pending.get("operation", "operation"),
			decoded.get("error_message", "device error"),
		])
		return
	match str(pending.get("operation", "")):
		"clock":
			_handle_handy_ble_clock_response(decoded, pending)
		"setup":
			ble_hsp_session_active = true
			_refill_handy_ble_buffer(true)
		"add":
			ble_next_point_index = int(pending.get("end_index", ble_next_point_index))
			ble_buffered_until_ms = int(pending.get("end_time", ble_buffered_until_ms))
			ble_stream_last_refill_msec = Time.get_ticks_msec()
			if bool(pending.get("initial", false)) and ble_waiting_to_play:
				call_deferred("_handy_ble_play_from_current")
		"play":
			ble_status = "PLAYING BLE"
		"pause":
			ble_status = "PAUSED BLE"
		"stop":
			ble_status = "RPC READY"
		"current_time":
			ble_status = "PLAYING BLE"
	_refresh_settings_menu()

func _handle_handy_ble_clock_response(decoded: Dictionary, pending: Dictionary) -> void:
	var device_time := int(decoded.get("device_time", 0))
	var sent_at := int(pending.get("sent_at_epoch", int(Time.get_unix_time_from_system() * 1000.0)))
	var elapsed_ms := Time.get_ticks_msec() - int(pending.get("sent_at_msec", Time.get_ticks_msec()))
	var local_midpoint := sent_at + maxi(elapsed_ms, 0) / 2
	ble_clock_offsets.append(device_time - local_midpoint)
	if ble_clock_offsets.size() < 10:
		call_deferred("_request_handy_ble_clock_sample")
		return
	ble_clock_offsets.sort()
	ble_device_clock_offset_ms = ble_clock_offsets[ble_clock_offsets.size() / 2]
	ble_clock_sync_active = false
	ble_clock_sync_ready = true
	print("Handy BLE device clock offset: ", ble_device_clock_offset_ms, "ms")
	_setup_handy_ble_script_session()
	if ble_waiting_to_play:
		call_deferred("_handy_ble_play_from_current")

func _update_handy_ble(delta: float) -> void:
	ble_stream_last_refill_msec += int(delta * 1000.0)
	var now := Time.get_ticks_msec()
	for request_id: Variant in ble_pending_requests.keys():
		var pending: Dictionary = ble_pending_requests[request_id]
		if now - int(pending.get("sent_at_msec", now)) > 5000:
			push_warning("Handy BLE RPC %s timed out." % pending.get("operation", "operation"))
			ble_pending_requests.erase(request_id)
			ble_hsp_request_busy = false
	if ble_hsp_session_active and not playback_paused and not playback_path.is_empty():
		_refill_handy_ble_buffer(false)

func _start_handy_ble_scan() -> void:
	if ble_manager == null:
		_show_error("GDBLE is unavailable.")
		return
	ble_devices.clear()
	ble_selected_address = ""
	ble_scan_requested = true
	ble_status = "INITIALIZING"
	_refresh_settings_menu()
	if bool(ble_manager.call("is_initialized")):
		_start_handy_ble_scan_now()
	else:
		ble_manager.call("initialize")

func _start_handy_ble_scan_now() -> void:
	ble_scan_requested = false
	ble_status = "SCANNING"
	ble_manager.call("start_scan", 8.0)
	_refresh_settings_menu()

func _on_ble_adapter_initialized(success: bool, error: String) -> void:
	if not success:
		ble_status = "ADAPTER ERROR"
		push_warning("GDBLE initialization failed: %s" % error)
		_refresh_settings_menu()
		return
	ble_status = "READY"
	if ble_scan_requested:
		_start_handy_ble_scan_now()
	_refresh_settings_menu()

func _on_ble_device_discovered(device_info: Dictionary) -> void:
	var address := str(device_info.get("address", "")).strip_edges()
	if address.is_empty():
		return
	ble_devices[address] = device_info.duplicate()
	var name := str(device_info.get("name", ""))
	if ble_selected_address.is_empty() and _is_handy_ble_name(name):
		ble_selected_address = address
		ble_status = "HANDY FOUND"
		print("GDBLE found Handy candidate: ", name, " ", address)
	_refresh_settings_menu()

func _is_handy_ble_name(name: String) -> bool:
	var normalized := name.strip_edges().to_upper()
	return normalized.begins_with("OHD") or normalized.contains("HANDY")

func _connect_handy_ble_candidate() -> void:
	if ble_manager == null:
		_show_error("GDBLE is unavailable.")
		return
	if ble_selected_address.is_empty():
		_show_error("No Handy BLE device has been discovered. Run GDBLE scan first.")
		return
	var device: Object = ble_manager.call("get_or_create_device", ble_selected_address)
	if device == null:
		_show_error("GDBLE could not create a device handle for %s." % ble_selected_address)
		return
	if ble_device != device:
		ble_device = device
		ble_device_signals_connected = false
	if not ble_device_signals_connected:
		ble_device.connect("connected", _on_handy_ble_connected)
		ble_device.connect("connection_failed", _on_handy_ble_connection_failed)
		ble_device.connect("disconnected", _on_handy_ble_disconnected)
		ble_device.connect("services_discovered", _on_handy_ble_services_discovered)
		ble_device.connect("characteristic_notified", _on_handy_ble_characteristic_notified)
		ble_device.connect("operation_failed", _on_handy_ble_operation_failed)
		ble_device.connect("ble_event", _on_ble_event)
		ble_device_signals_connected = true
	ble_status = "CONNECTING"
	ble_device.call("connect_async")
	_refresh_settings_menu()

func _on_ble_manager_connected(address: String) -> void:
	ble_selected_address = address
	ble_status = "CONNECTED"
	_refresh_settings_menu()

func _on_ble_manager_disconnected(address: String) -> void:
	if address == ble_selected_address:
		ble_status = "DISCONNECTED"
		ble_service_count = 0
		_refresh_settings_menu()

func _on_handy_ble_connected() -> void:
	ble_status = "CONNECTED"
	ble_service_count = 0
	_refresh_settings_menu()
	if ble_device != null:
		ble_device.call("discover_services")

func _on_handy_ble_connection_failed(error: String) -> void:
	ble_status = "CONNECTION FAILED"
	push_warning("GDBLE connection failed: %s" % error)
	_refresh_settings_menu()

func _on_handy_ble_disconnected() -> void:
	ble_status = "DISCONNECTED"
	ble_service_count = 0
	ble_handy_ready = false
	ble_handy_subscription_ready = false
	ble_clock_sync_active = false
	ble_clock_sync_ready = false
	ble_hsp_session_active = false
	ble_hsp_request_busy = false
	ble_pending_requests.clear()
	ble_pending_write_operations.clear()
	_refresh_settings_menu()

func _on_handy_ble_services_discovered(services: Array) -> void:
	ble_service_count = services.size()
	ble_status = "SERVICES READY"
	ble_handy_ready = false
	ble_handy_subscription_ready = false
	print("GDBLE discovered ", services.size(), " services for Handy candidate.")
	for service: Variant in services:
		if service is Dictionary:
			print("GDBLE service ", service.get("uuid", ""), " characteristics=", service.get("characteristics", []))
			_validate_handy_ble_service(service)
	if not ble_handy_ready:
		ble_status = "HANDY GATT MISSING"
	_refresh_settings_menu()

func _on_handy_ble_operation_failed(operation: String, error: String) -> void:
	push_warning("GDBLE %s failed: %s" % [operation, error])

func _inspect_handy_ble_services() -> void:
	if ble_device == null:
		_show_error("Connect to a Handy BLE device before inspecting services.")
		return
	ble_status = "DISCOVERING"
	ble_device.call("discover_services")
	_refresh_settings_menu()

func _on_ble_error(error: String) -> void:
	ble_status = "ERROR"
	push_warning("GDBLE: %s" % error)
	_refresh_settings_menu()

func _on_ble_event(event: Dictionary) -> void:
	if not bool(event.get("terminal", false)):
		return
	var error: Variant = event.get("error", {})
	if error is Dictionary and not str(error.get("code", "")).is_empty():
		push_warning(
			"GDBLE %s failed (%s): %s" % [
				event.get("operation", "operation"),
				error.get("code", ""),
				error.get("message", ""),
			]
		)
	var operation := str(event.get("operation", ""))
	var phase := str(event.get("phase", ""))
	var operation_id := int(event.get("operation_id", 0))
	if operation == "write" and bool(event.get("terminal", false)):
		if ble_pending_write_operations.has(operation_id):
			var request_id := int(ble_pending_write_operations[operation_id])
			ble_pending_write_operations.erase(operation_id)
			if error is Dictionary and not str(error.get("code", "")).is_empty():
				ble_pending_requests.erase(request_id)
				ble_hsp_request_busy = false
	if operation == "subscribe" and phase == "succeeded":
		ble_handy_subscription_ready = true
		ble_status = "RPC READY"
		ble_clock_sync_active = false
		_start_handy_ble_clock_sync()
		_setup_handy_ble_script_session()

func _validate_handy_ble_service(service: Dictionary) -> void:
	if str(service.get("uuid", "")).to_lower() != HANDY_BLE_RPC.SERVICE_UUID:
		return
	var found_write := false
	var found_notify := false
	for characteristic: Variant in service.get("characteristics", []):
		if characteristic is not Dictionary:
			continue
		var uuid := str(characteristic.get("uuid", "")).to_lower()
		found_write = true if uuid == HANDY_BLE_RPC.WRITE_CHARACTERISTIC_UUID else found_write
		found_notify = true if uuid == HANDY_BLE_RPC.NOTIFY_CHARACTERISTIC_UUID else found_notify
	ble_handy_ready = found_write and found_notify
	if not ble_handy_ready:
		ble_status = "HANDY GATT INCOMPLETE"
		push_warning("Handy RPC service is missing the expected TX/RX characteristics.")
		return
	if ble_device != null:
		ble_device.call(
			"subscribe_characteristic",
			HANDY_BLE_RPC.SERVICE_UUID,
			HANDY_BLE_RPC.NOTIFY_CHARACTERISTIC_UUID
		)
		ble_status = "SUBSCRIBING"

func _on_handy_ble_characteristic_notified(characteristic_uuid: String, data: PackedByteArray) -> void:
	if characteristic_uuid.to_lower() != HANDY_BLE_RPC.NOTIFY_CHARACTERISTIC_UUID:
		return
	_handle_handy_ble_rpc_response(data)

func _set_stereo_mode(value: int) -> void:
	stereo_mode = clampi(value, 0, 2)
	_apply_settings()
	_save_settings()
	_update_menu()

func _cycle_stereo_mode() -> void:
	_set_stereo_mode((stereo_mode + 1) % STEREO_NAMES.size())

func _cycle_alpha_mode() -> void:
	alpha_mode = (alpha_mode + 1) % ALPHA_NAMES.size()
	if alpha_mode == 4 and external_alpha_path.is_empty():
		_show_error("No companion _XALPHA video is loaded for this file.")
		alpha_mode = 0
	_apply_settings()
	_apply_screen_type()
	if not _set_passthrough(alpha_mode != 0):
		alpha_mode = 0
		_apply_settings()
	_save_settings()
	_update_menu()

func _cycle_color_space() -> void:
	color_space_mode = (color_space_mode + 1) % COLOR_SPACE_NAMES.size()
	_apply_settings()
	_save_settings()
	_update_menu()

func _cycle_output_gamut() -> void:
	output_gamut_mode = (output_gamut_mode + 1) % OUTPUT_GAMUT_NAMES.size()
	_apply_settings()
	_save_settings()
	_update_menu()

func _resolve_color_space(path: String) -> int:
	if color_space_mode != 0:
		return color_space_mode
	var name := path.get_file().get_basename().to_lower().replace("-", "").replace("_", "")
	if name.contains("p3"):
		return 4
	for token in ["bt2020", "rec2020"]:
		if name.contains(token):
			return 3
	for token in ["bt601", "rec601", "smpte170m"]:
		if name.contains(token):
			return 1
	for token in ["bt709", "rec709", "srgb"]:
		if name.contains(token):
			return 2
	return 2

func _configure_filename_video_mode(path: String) -> void:
	var name := path.get_file().get_basename().to_lower()
	external_alpha_path = _find_external_alpha_video(path)
	depth_path = _find_depth_sidecar(path)
	var is_fisheye := name.contains("fisheye")
	var is_360 := name.contains("360")
	if name.contains("sbs") or name.contains("_lr") or name.contains("lr_180"):
		stereo_mode = 1
	elif name.contains("over_under") or name.contains("overunder") or name.contains("_ou") or name.contains("_tb"):
		stereo_mode = 2
	elif name.contains("mono") or name.contains("_2d"):
		stereo_mode = 0
	if name.contains("_alpha_right"):
		alpha_mode = 2
	elif name.contains("_alpha_below"):
		alpha_mode = 1
	elif name.contains("_alpha"):
		alpha_mode = 3
	elif not external_alpha_path.is_empty():
		alpha_mode = 4
	else:
		alpha_mode = 0

	shader_material.set_shader_parameter("alpha_mode", alpha_mode)
	shader_material.set_shader_parameter("stereo_mode", stereo_mode)
	if is_fisheye:
		screen_type = 2
	elif is_360:
		screen_type = 1
	else:
		screen_type = 0
	_apply_screen_type()
	if not _set_passthrough(alpha_mode != 0):
		alpha_mode = 0
		shader_material.set_shader_parameter("alpha_mode", alpha_mode)

func _apply_screen_type() -> void:
	if shader_material == null:
		return
	screen_type = clampi(screen_type, 0, SCREEN_TYPE_NAMES.size() - 1)
	var fisheye := screen_type == 2 or alpha_mode == 3
	shader_material.set_shader_parameter("fisheye_projection", fisheye)
	var is_equirectangular_360 := screen_type == 1 and not fisheye
	shader_material.set_shader_parameter("projection_fov_scale", 0.5 if is_equirectangular_360 else 1.0)
	var dome: SphereMesh = null
	if screen != null:
		dome = screen.mesh as SphereMesh
	var hemisphere := screen_type != 1
	if dome != null and dome.is_hemisphere != hemisphere:
		dome.is_hemisphere = hemisphere

func _cycle_screen_type(direction: int = 1) -> void:
	screen_type = posmod(screen_type + signi(direction), SCREEN_TYPE_NAMES.size())
	_apply_settings()
	_save_settings()
	_update_menu()

func _find_external_alpha_video(path: String) -> String:
	if path.begins_with("http://") or path.begins_with("https://"):
		return ""
	var directory := path.get_base_dir()
	var basename := path.get_file().get_basename()
	if basename.to_lower().contains("_xalpha"):
		return ""
	for extension in VIDEO_EXTENSIONS:
		var candidate := directory.path_join(basename + "_XALPHA." + extension)
		if FileAccess.file_exists(candidate):
			return candidate.replace("\\", "/")
	return ""

func _start_external_alpha_player() -> void:
	if external_alpha_path.is_empty() or alpha_mode != 4:
		return
	if not ClassDB.class_exists("NativeVideoStream"):
		_show_error("Native Video decoder is unavailable for the _XALPHA companion video.")
		return
	var mask_stream := _load_native_video_stream(external_alpha_path)
	if mask_stream == null:
		_show_error("Media Foundation could not open the _XALPHA companion video.")
		return
	mask_stream.set("output_mode", 0)
	alpha_player.stream = mask_stream
	alpha_player.play()
	alpha_player.paused = playback_paused
	alpha_player.volume_db = -80.0
	print("Playing external alpha mask: ", external_alpha_path)

func _sync_video_companions(delta: float) -> void:
	if (alpha_player.stream == null and depth_player.stream == null) \
			or not video_player.is_playing() or playback_paused:
		return
	alpha_sync_elapsed += delta
	if alpha_sync_elapsed < 0.5:
		return
	alpha_sync_elapsed = 0.0

	var main_position := video_player.get_stream_position()
	for companion: VideoStreamPlayer in [alpha_player, depth_player]:
		if companion.stream == null:
			continue
		var length := companion.get_stream_length()
		if length > 0.0 and absf(main_position - companion.get_stream_position()) > 0.08:
			companion.set_stream_position(minf(main_position, length))

func _is_depth_sidecar(path: String) -> bool:
	return path.get_file().to_lower().ends_with("_depth.mp4")

func _find_depth_sidecar(path: String) -> String:
	if path.begins_with("http://") or path.begins_with("https://") or _is_depth_sidecar(path):
		return ""
	var candidate := path.get_basename() + "_depth.mp4"
	return candidate if FileAccess.file_exists(candidate) else ""

func _start_depth_player() -> void:
	if not depth_sidecars_enabled or depth_path.is_empty() or video_player.stream == null:
		return
	var stream := _load_native_video_stream(depth_path)
	if stream == null:
		_show_video_notice("Could not open depth companion: " + depth_path.get_file())
		push_warning("Could not open depth companion: " + depth_path)
		return
	stream.set("output_mode", 0)
	depth_player.stream = stream
	depth_player.play()
	var position := video_player.get_stream_position()
	if position > 0.0:
		depth_player.set_stream_position(position)
	depth_player.paused = playback_paused

func _stop_depth_player() -> void:
	depth_player.stop()
	depth_player.stream = null
	active_depth_texture = null
	shader_material.set_shader_parameter("depth_enabled", false)
	shader_material.set_shader_parameter("depth_tex", null)

func _set_passthrough(enabled: bool) -> bool:
	passthrough_active = false
	if not enabled:
		var htc_passthrough := Engine.get_singleton("HTCPassthrough")
		if htc_passthrough != null:
			htc_passthrough.call("set_enabled", false)
		get_viewport().transparent_bg = false
		if openxr_interface != null and openxr_interface.is_initialized():
			openxr_interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_OPAQUE
		return true

	if openxr_interface == null or not openxr_interface.is_initialized():
		_show_error("Alpha video detected, but the Focus Vision/OpenXR passthrough session is not active.")
		return false

	var htc_passthrough := Engine.get_singleton("HTCPassthrough")
	if htc_passthrough == null or not bool(htc_passthrough.call("is_available")):
		_show_error("VIVE's XR_HTC_passthrough composition layer is not available.")
		return false

	htc_passthrough.call("set_enabled", true)
	get_viewport().transparent_bg = true
	passthrough_active = true
	print("VIVE camera passthrough enabled for alpha-packed video.")
	return true

func _adjust_convergence(amount: float) -> void:
	convergence_offset = clampf(convergence_offset + amount, -0.05, 0.05)
	_apply_settings()
	_save_settings()
	_update_menu()

func _adjust_eye_offset(left_eye: bool, amount: Vector2) -> void:
	if left_eye:
		left_eye_offset = (left_eye_offset + amount).clamp(
			Vector2(-0.02, -0.02),
			Vector2(0.02, 0.02)
		)
	else:
		right_eye_offset = (right_eye_offset + amount).clamp(
			Vector2(-0.02, -0.02),
			Vector2(0.02, 0.02)
		)
	_apply_settings()
	_save_settings()
	_update_menu()

func _adjust_stereo_alignment_from_keyboard(direction: float, event: InputEventKey) -> void:
	var amount := 0.001 * direction
	if event.alt_pressed and event.shift_pressed:
		_adjust_eye_offset(false, Vector2(0.0, amount))
	elif event.alt_pressed:
		_adjust_eye_offset(true, Vector2(0.0, amount))
	elif event.shift_pressed:
		_adjust_eye_offset(false, Vector2(amount, 0.0))
	elif event.ctrl_pressed:
		_adjust_eye_offset(true, Vector2(amount, 0.0))
	else:
		_adjust_convergence(0.002 * direction)

func _toggle_swap_stereo_eyes() -> void:
	swap_stereo_eyes = not swap_stereo_eyes
	_apply_settings()
	_save_settings()
	_update_menu()

func _reset_stereo_alignment() -> void:
	convergence_offset = 0.0
	left_eye_offset = Vector2.ZERO
	right_eye_offset = Vector2.ZERO
	swap_stereo_eyes = false
	_apply_settings()
	_save_settings()
	_update_menu()

func _adjust_zoom(amount: float) -> void:
	if playback_path.is_empty():
		return
	view_zoom = clampf(view_zoom + amount, 0.7, 2.5)
	_apply_settings()
	_save_settings()
	_update_menu()

func _toggle_menu(force_state: Variant = null) -> void:
	menu_open = not menu_open if force_state == null else bool(force_state)
	menu_root.visible = menu_open
	if not menu_open:
		search_active = false
		address_editing = false
		if marker_name_editing:
			marker_name_draft = ""
		marker_name_editing = false
		settings_mode = false
		handy_key_editing = false
		handy_api_key_editing = false
	_sync_menu_mode()
	_update_keyboard_selection()
	if menu_open:
		_recenter_menu()
		_update_menu()
	else:
		if preview_request != null and preview_request.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
			preview_request.cancel_request()
		preview_player.stop()
		preview_player.stream = null
		preview_entry_index = -1

func _toggle_browser_mode() -> void:
	if web_browser == null:
		_show_error("Embedded web browser is unavailable.")
		return
	if not menu_open:
		_toggle_menu(true)
		return
	browser_mode = not browser_mode
	settings_mode = false
	search_active = false
	address_editing = false
	if browser_mode and not browser_started:
		browser_started = true
		_navigate_web_address(browser_home_url)
	_sync_menu_mode()
	_update_keyboard_selection()
	_recenter_menu()
	print("VR panel mode: ", "browser" if browser_mode else "library")

func _toggle_settings_mode(force_state: Variant = null) -> void:
	if not menu_open:
		_toggle_menu(true)
	settings_mode = not settings_mode if force_state == null else bool(force_state)
	handy_key_editing = false
	handy_api_key_editing = false
	browser_mode = false
	search_active = false
	address_editing = false
	_refresh_settings_menu()
	_sync_menu_mode()
	_update_keyboard_selection()
	_recenter_menu()
	print("VR panel mode: ", "settings" if settings_mode else "library")

func _sync_menu_mode() -> void:
	if library_ui != null:
		library_ui.visible = not browser_mode and not settings_mode
	if settings_ui != null:
		settings_ui.visible = menu_open and settings_mode
	if web_browser == null:
		return
	var browser_active := menu_open and browser_mode and not settings_mode
	browser_ui.visible = browser_active
	web_browser.visible = browser_active
	web_browser.set("browser_hidden", not browser_active)
	web_browser.call("set_audio_muted", not browser_active)
	if web_cursor != null:
		web_cursor.visible = false
	if browser_active:
		web_browser.grab_focus()

func _toggle_address_editing(force_state: Variant = null) -> void:
	if not browser_mode or not menu_open or address_bar == null:
		return
	search_active = false
	address_editing = not address_editing if force_state == null else bool(force_state)
	_update_keyboard_selection()
	if address_editing:
		address_bar.grab_focus()
		address_bar.caret_column = address_bar.text.length()
	elif web_browser != null:
		web_browser.grab_focus()

func _move_settings_selection(amount: int) -> void:
	settings_selected_index = posmod(settings_selected_index + amount, settings_rows.size())
	_refresh_settings_menu()

func _activate_settings_row(index: int, direction: int = 1) -> void:
	settings_selected_index = clampi(index, 0, settings_rows.size() - 1)
	var binding_actions: Array[String] = [
		"menu",
		"browser",
		"search_address",
		"settings",
		"stereo",
		"subtitles",
		"subtitle_voice",
	]
	if index < binding_actions.size():
		var logical_action := binding_actions[index]
		_cycle_controller_binding(logical_action, direction)
	elif index == 7:
		_cycle_stereo_mode()
	elif index == 8:
		_cycle_alpha_mode()
	elif index == 9:
		_cycle_color_space()
	elif index == 10:
		_cycle_output_gamut()
	elif index == 11:
		_change_volume(2.0 * direction)
	elif index == 12:
		view_zoom = clampf(view_zoom + 0.05 * direction, 0.7, 2.5)
		_apply_settings()
		_save_settings()
	elif index == 13:
		image_brightness = clampf(image_brightness + 0.02 * direction, -0.5, 0.5)
		_apply_settings()
		_save_settings()
	elif index == 14:
		image_contrast = clampf(image_contrast + 0.05 * direction, 0.0, 2.0)
		_apply_settings()
		_save_settings()
	elif index == 15:
		image_saturation = clampf(image_saturation + 0.05 * direction, 0.0, 2.0)
		_apply_settings()
		_save_settings()
	elif index == 16:
		image_sharpness = clampf(image_sharpness + 0.05 * direction, 0.0, 2.0)
		_apply_settings()
		_save_settings()
	elif index == 17:
		_cycle_screen_type(direction)
	elif index == 18:
		_adjust_screen_horizontal(0.005 * direction)
	elif index == 19:
		_adjust_screen_height(0.005 * direction)
	elif index == 20:
		_reset_video_overrides()
	elif index == 21:
		controller_bindings = DEFAULT_CONTROLLER_BINDINGS.duplicate(true)
		_save_settings()
	elif index == 22:
		image_brightness = 0.0
		image_contrast = 1.0
		image_saturation = 1.0
		image_sharpness = 0.0
		_apply_settings()
		_save_settings()
	elif index == 23:
		handy_enabled = not handy_enabled
		_save_settings()
		if handy_enabled and not handy_connection_key.is_empty():
			_test_handy_connection()
	elif index == 24:
		_toggle_handy_key_editing(true)
	elif index == 25:
		_test_handy_connection()
	elif index == 26:
		handy_manual_offset_ms = clampi(
			handy_manual_offset_ms + 25 * direction,
			-5000,
			5000
		)
		_save_settings()
		_set_handy_manual_offset()
	elif index == 27:
		_start_handy_time_sync()
	elif index == 28:
		_start_handy_ble_scan()
	elif index == 29:
		_connect_handy_ble_candidate()
	elif index == 30:
		_inspect_handy_ble_services()
	elif index == 31:
		handy_api_version = 2 if handy_api_version == 3 else 3
		_save_settings()
		handy_connected = false
	elif index == 32:
		_toggle_handy_api_key_editing(true)
	elif index == 33:
		spatial_stereo_enabled = not spatial_stereo_enabled
		_apply_tts_video_volume()
		_save_settings()
	elif index == 34:
		depth_sidecars_enabled = not depth_sidecars_enabled
		if depth_sidecars_enabled:
			_start_depth_player()
		else:
			_stop_depth_player()
		_save_settings()
	_refresh_settings_menu()
	_update_menu()

func _cycle_controller_binding(logical_action: String, direction: int) -> void:
	var current := str(controller_bindings[logical_action])
	var current_index := CONTROLLER_BINDING_NAMES.find(current)
	var next_index := posmod(current_index + signi(direction), CONTROLLER_BINDING_NAMES.size())
	var next_binding: String = CONTROLLER_BINDING_NAMES[next_index]
	for other_action: Variant in controller_bindings:
		if str(other_action) != logical_action and str(controller_bindings[other_action]) == next_binding:
			controller_bindings[other_action] = current
			break
	controller_bindings[logical_action] = next_binding
	_save_settings()

func _refresh_settings_menu() -> void:
	if settings_rows.is_empty():
		return
	var binding_actions: Array[String] = [
		"menu",
		"browser",
		"search_address",
		"settings",
		"stereo",
		"subtitles",
		"subtitle_voice",
	]
	var binding_labels: Array[String] = [
		"Menu button",
		"Library / browser",
		"Search / address",
		"Settings",
		"Stereo mode",
		"Subtitles / pause",
		"Subtitle narration",
	]
	var values: Array[String] = []
	for index in binding_actions.size():
		values.append("%s  ->  %s" % [
			binding_labels[index],
			_controller_binding_label(str(controller_bindings[binding_actions[index]])),
		])
	values.append_array([
		"Stereo layout  ->  %s" % STEREO_NAMES[stereo_mode],
		"Alpha matte  ->  %s" % ALPHA_NAMES[alpha_mode],
		"Color space  ->  %s" % COLOR_SPACE_NAMES[color_space_mode],
		"Output gamut  ->  %s" % OUTPUT_GAMUT_NAMES[output_gamut_mode],
		"Volume  ->  %.0f dB" % volume_db,
		"View zoom  ->  %.2fx" % view_zoom,
		"Brightness  ->  %+.2f" % image_brightness,
		"Contrast  ->  %.2fx" % image_contrast,
		"Saturation  ->  %.2fx" % image_saturation,
		"Sharpness  ->  %.2fx" % image_sharpness,
		"Projection  ->  %s" % SCREEN_TYPE_NAMES[screen_type],
		"Horizontal shift  ->  %+.1f deg" % (screen_horizontal_offset * 180.0),
		"Vertical shift  ->  %+.1f deg" % (screen_height_offset * 180.0),
		"Reset this video's overrides  ->  %s" % (
			"%d saved for %s" % [_active_override_count(), _shorten_middle(playback_path.get_file(), 40)]
			if not active_record_key.is_empty() else "NO VIDEO PLAYING"
		),
		"Reset controller bindings",
		"Reset image filters",
		"Handy REST/HSSP  ->  %s" % ("ON" if handy_enabled else "OFF"),
		"Handy connection key  ->  %s" % ("*" .repeat(mini(handy_connection_key.length(), 16)) if not handy_connection_key.is_empty() else "NOT SET"),
		"Test Handy connection  ->  %s" % ("ONLINE" if handy_connected else "CHECK"),
		"Handy sync offset  ->  %d ms" % handy_manual_offset_ms,
		"Handy clock sync  ->  %d ms server offset" % handy_server_offset_ms,
		"GDBLE scan  ->  %s (%d devices)" % [ble_status, ble_devices.size()],
		"GDBLE connect OHD/Handy  ->  %s" % (ble_selected_address if not ble_selected_address.is_empty() else "NONE"),
		"GDBLE inspect services  ->  %d services" % ble_service_count,
		"Handy REST API  ->  v%d%s" % [
			handy_api_version,
			" (firmware 4)" if handy_api_version == 3 else " (firmware 3)",
		],
		"Handy v3 API key  ->  %s" % ("*" .repeat(mini(handy_api_key.length(), 16)) if not handy_api_key.is_empty() else "REQUIRED FOR V3"),
		"Spatial stereo (virtual speakers)  ->  %s" % ("ON" if spatial_stereo_enabled else "OFF"),
		"Depth sidecars (experimental)  ->  %s" % ("AUTO" if depth_sidecars_enabled else "OFF"),
	])
	for index in settings_rows.size():
		var entry: Dictionary = settings_rows[index]
		var button: Button = entry.button
		var style: StyleBoxFlat = entry.style
		button.text = values[index] if index < values.size() else ""
		style.bg_color = Color(0.22, 0.43, 0.58) if index == settings_selected_index else Color(0.055, 0.075, 0.11)
		style.border_color = Color(1.0, 0.76, 0.25) if index == settings_selected_index else Color(0.18, 0.28, 0.39)
		style.border_width_left = 4 if index == settings_selected_index else 2
		style.border_width_right = 4 if index == settings_selected_index else 2
		style.border_width_top = 4 if index == settings_selected_index else 2
		style.border_width_bottom = 4 if index == settings_selected_index else 2
	if settings_scroll != null and settings_selected_index < settings_rows.size():
		var selected_button: Button = settings_rows[settings_selected_index].button
		settings_scroll.ensure_control_visible.call_deferred(selected_button)

func _controller_binding_label(binding_name: String) -> String:
	return binding_name.replace("left_", "Left ").replace("right_", "Right ") \
			.replace("ax_button", "A/X").replace("by_button", "B/Y") \
			.replace("primary_click", "Stick click").replace("menu_button", "Menu")

func _toggle_handy_key_editing(force_state: Variant = null) -> void:
	handy_key_editing = not handy_key_editing if force_state == null else bool(force_state)
	if handy_key_editing:
		handy_api_key_editing = false
		handy_key_draft = ""
		keyboard_cursor_row = 0
		keyboard_cursor_column = 0
	_update_keyboard_selection()

func _toggle_handy_api_key_editing(force_state: Variant = null) -> void:
	handy_api_key_editing = not handy_api_key_editing if force_state == null else bool(force_state)
	if handy_api_key_editing:
		handy_key_editing = false
		handy_key_draft = ""
		keyboard_cursor_row = 0
		keyboard_cursor_column = 0
	_update_keyboard_selection()

func _navigate_web_address(raw_address: String) -> void:
	if web_browser == null:
		return
	var address := raw_address.strip_edges()
	if address.is_empty():
		return
	if not address.contains("://") and not address.begins_with("about:"):
		address = "https://" + address
	address_bar.text = address
	address_bar.caret_column = address.length()
	browser_started = true
	web_browser.set("url", address)
	web_browser.grab_focus()

func _go_to_browser_home() -> void:
	_navigate_web_address(browser_home_url)

func _on_address_bar_submitted(address: String) -> void:
	_navigate_web_address(address)
	_toggle_address_editing(false)

func _on_web_browser_load_started(url: String) -> void:
	print("Web browser loading: ", url)
	if address_bar != null and not address_editing:
		address_bar.text = url

func _on_web_browser_load_finished(url: String, status_code: int) -> void:
	print("Web browser loaded: ", url, " (HTTP ", status_code, ")")
	if address_bar != null and not address_editing:
		address_bar.text = url
	web_browser.call("eval", BROWSER_VIDEO_BRIDGE_SCRIPT)

func _on_web_browser_ipc_message(message: String) -> void:
	var payload: Variant = JSON.parse_string(message)
	if payload is not Dictionary:
		push_warning("Web browser sent an invalid IPC message.")
		return
	var request := payload as Dictionary
	if str(request.get("type", "")) != "play_video":
		return
	var media_url := str(request.get("url", ""))
	if media_url.is_empty():
		push_warning("Web browser requested playback without a video URL.")
		return
	var media_path := _resolve_web_media_path(media_url)
	if media_path.is_empty():
		return
	print("Web browser selected video: ", media_url)
	load_video(media_path)
	_toggle_menu(false)

func _on_web_browser_load_error(url: String, error_code: int, error_text: String) -> void:
	push_warning("Web browser load error %s (%d): %s" % [error_text, error_code, url])
	if address_bar != null and not address_editing:
		address_bar.text = url

func _recenter_menu() -> void:
	menu_root.global_position = xr_camera.to_global(Vector3(0.0, -0.05, -menu_distance))
	menu_root.rotation.y = xr_camera.global_rotation.y

func _recenter_screen() -> void:
	screen_pivot.global_position = xr_camera.global_position
	screen_pivot.global_basis = Basis(Vector3.UP, xr_camera.global_rotation.y)
	right_grip_held = false

func _reset_view_corrections() -> void:
	if playback_path.is_empty():
		return
	view_zoom = float(video_baseline_values.get("view_zoom", 1.0))
	screen_height_offset = float(video_baseline_values.get("screen_height_offset", 0.0))
	screen_horizontal_offset = float(video_baseline_values.get("screen_horizontal_offset", 0.0))
	_apply_settings()
	_save_settings()
	_update_menu()

func _update_video_texture() -> void:
	var next_texture := video_player.get_video_texture()
	if next_texture != null and next_texture.get_width() > 0 and next_texture.get_height() > 0 \
			and next_texture != active_texture:
		active_texture = next_texture
		shader_material.set_shader_parameter("video_tex", next_texture)
		print("Video texture resolution: ", next_texture.get_size())
	var next_alpha_texture := alpha_player.get_video_texture() if alpha_player.stream != null else null
	if next_alpha_texture != null and next_alpha_texture.get_width() > 0 and next_alpha_texture.get_height() > 0 \
			and next_alpha_texture != active_alpha_texture:
		active_alpha_texture = next_alpha_texture
		shader_material.set_shader_parameter("alpha_tex", next_alpha_texture)
		print("External alpha texture resolution: ", next_alpha_texture.get_size())
	if depth_player.stream != null:
		var next_depth_texture := depth_player.get_video_texture()
		if next_depth_texture != null and next_depth_texture.get_width() > 0 \
				and next_depth_texture.get_height() > 0 and next_depth_texture != active_depth_texture:
			active_depth_texture = next_depth_texture
			shader_material.set_shader_parameter("depth_tex", next_depth_texture)
			shader_material.set_shader_parameter("depth_enabled", true)

func _on_video_finished() -> void:
	_end_video_record(true)
	_handy_stop()
	playback_paused = false
	screen.visible = false
	playback_path = ""
	playback_queue.clear()
	playback_queue_index = -1
	playback_web_catalog_index = -1
	_set_passthrough(false)
	_toggle_menu(true)
	call_deferred("_release_finished_streams")

func _release_finished_streams() -> void:
	preview_player.stop()
	video_player.stop()
	spatial_stereo.flush()
	_stop_depth_player()
	depth_path = ""
	alpha_player.stop()
	tts_audio_player.stop()
	video_player.stream = null
	alpha_player.stream = null
	active_texture = null
	active_alpha_texture = null
	subtitles = null
	subtitle_path = ""
	shader_material.set_shader_parameter("video_tex", PlaceholderTexture2D.new())
	shader_material.set_shader_parameter("alpha_tex", PlaceholderTexture2D.new())

func _update_menu() -> void:
	if not is_node_ready():
		return
	_refresh_settings_menu()
	if using_web_library:
		path_label.text = web_parts_title if not web_parts_title.is_empty() else web_library_url
	elif using_videodb_library:
		path_label.text = web_parts_title if not web_parts_title.is_empty() \
				else "Offline library (WAMP unavailable): " + _videodb_path()
	elif not current_directory.is_empty():
		path_label.text = _shorten_left(current_directory.replace("\\", "/"), 80)
	if search_active:
		_update_keyboard_selection()
		search_label.text = "SEARCH %s  |  %d matches  |  Stick: move  |  Trigger: select  |  Grip: delete  |  Left A: finish" % [
			search_query,
			browser_entries.size(),
		]
		search_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.35))
	elif not search_query.is_empty():
		search_label.text = "SEARCH: %s  |  %d results  |  F or left A/X to edit" % [
			search_query,
			browser_entries.size(),
		]
		search_label.add_theme_color_override("font_color", Color(0.78, 0.9, 1.0))
	else:
		search_label.text = "Search %d videos by title, filename, tag, performer, studio, or year" % browser_source_entries.size()
		search_label.add_theme_color_override("font_color", Color(0.55, 0.72, 0.88))

	@warning_ignore("integer_division")
	var first_visible := (selected_index / MENU_ROWS) * MENU_ROWS
	for card_index in MENU_ROWS:
		var card: Dictionary = menu_cards[card_index]
		var panel: PanelContainer = card.panel
		var image: TextureRect = card.image
		var title: Label = card.title
		var meta: Label = card.meta
		var style: StyleBoxFlat = card.style
		var entry_index := first_visible + card_index
		card.entry_index = entry_index
		if entry_index >= browser_entries.size():
			panel.visible = false
			continue

		panel.visible = true
		var entry: Dictionary = browser_entries[entry_index]
		var selected := entry_index == selected_index
		style.border_color = Color(0.98, 0.72, 0.25) if selected else Color(0.16, 0.23, 0.32)
		style.bg_color = Color(0.075, 0.10, 0.15) if selected else Color(0.045, 0.06, 0.09)
		title.text = str(entry.name)
		meta.text = _browser_entry_meta(entry)
		image.texture = placeholder_texture
		_load_card_thumbnail(card_index, entry)

	_request_selected_preview(selected_index)
	_update_status()

func _browser_entry_meta(entry: Dictionary) -> String:
	if bool(entry.get("is_web_back", false)) or bool(entry.get("is_videodb_back", false)):
		return "RETURN TO LIBRARY"
	if bool(entry.get("is_dir", false)):
		return "FOLDER"
	if bool(entry.get("is_remote_media", false)) or bool(entry.get("is_videodb_part", false)):
		var part_resume := _resume_label_for_path(str(entry.get("path", "")))
		return "VIDEO PART" + ("  |  " + part_resume if not part_resume.is_empty() else "")
	if bool(entry.get("is_videodb", false)):
		var details: Array[String] = []
		var duration := float(entry.get("duration", 0.0))
		if duration > 0.0:
			details.append(_format_time(duration))
		var part_count: int = entry.get("videodb_parts", []).size()
		if part_count > 1:
			details.append("%d PARTS" % part_count)
		var actor := _matching_actor_name(entry)
		if not actor.is_empty():
			details.append(actor)
		details.append(_format_entry_tags(entry.get("tags", [])))
		return "  |  ".join(details)
	if bool(entry.get("is_remote", false)):
		var seconds := float(entry.get("duration", 0.0))
		var media_meta := "%s  |  " % _format_time(seconds) if seconds > 0.0 else ""
		var matching_actor := _matching_actor_name(entry)
		return media_meta + matching_actor + ("  |  " if not matching_actor.is_empty() else "") \
				+ _format_entry_tags(entry.get("tags", []))
	var local_meta := "VIDEO  |  " + str(entry.path).get_extension().to_upper()
	var local_resume := _resume_label_for_path(str(entry.path))
	if not local_resume.is_empty():
		local_meta += "  |  " + local_resume
	var tags := _format_entry_tags(entry.get("tags", []))
	return local_meta + ("  |  " + tags if not tags.is_empty() else "")

func _format_entry_tags(value: Variant) -> String:
	if value is not Array:
		return "VR VIDEO"
	var raw_tags: Array = value
	var display_tags: Array[String] = []
	for raw_tag: Variant in raw_tags:
		var tag := str(raw_tag).strip_edges()
		if not tag.is_empty() and not display_tags.has(tag):
			display_tags.append(tag)
		if display_tags.size() >= 3:
			break
	return " · ".join(display_tags) if not display_tags.is_empty() else "VR VIDEO"

func _load_card_thumbnail(card_index: int, entry: Dictionary) -> void:
	var image: TextureRect = menu_cards[card_index].image
	var actress_texture := _find_matching_actress_texture(entry)
	if actress_texture != null:
		image.texture = actress_texture
		return
	var thumbnail_candidates: Variant = entry.get("thumbnail_candidates", null)
	if thumbnail_candidates is PackedStringArray:
		var cover := _find_first_local_image(thumbnail_candidates)
		if cover != null:
			image.texture = cover
			return
	var thumbnail_url := str(entry.get("thumbnail", ""))
	if thumbnail_url.is_empty() and not bool(entry.get("is_remote", false)):
		var thumbnail := _find_local_thumbnail(str(entry.get("path", "")))
		if thumbnail != null:
			image.texture = thumbnail
		return
	if thumbnail_url.is_empty():
		return
	if thumbnail_cache.has(thumbnail_url):
		image.texture = thumbnail_cache[thumbnail_url]
		return

	thumbnail_request_urls[card_index] = thumbnail_url
	var request := thumbnail_requests[card_index]
	if request.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		request.cancel_request()
	request.request(thumbnail_url)

func _matching_actor_name(entry: Dictionary) -> String:
	var needle := search_query.strip_edges().to_lower()
	if needle.is_empty() or entry.get("actors", []) is not Array:
		return ""
	var words := needle.replace("#", "").split(" ", false)
	var actors: Array = entry.get("actors", [])
	for actor_value: Variant in actors:
		var actor := str(actor_value).strip_edges()
		var actor_lower := actor.to_lower()
		var matches := true
		for word in words:
			if not word.is_empty() and not actor_lower.contains(word):
				matches = false
				break
		if matches:
			return actor
	return ""

func _find_matching_actress_texture(entry: Dictionary) -> Texture2D:
	var actor := _matching_actor_name(entry).to_lower()
	if actor.is_empty() or not actress_image_index.has(actor):
		return null
	var image_file := str(actress_image_index[actor])
	if actress_image_cache.has(image_file):
		return actress_image_cache[image_file]
	var image_path := web_document_root.path_join("actresses").path_join(image_file).replace("\\", "/")
	if not FileAccess.file_exists(image_path):
		return null
	var loaded_image := Image.load_from_file(image_path)
	if loaded_image == null or loaded_image.is_empty():
		push_warning("Could not load actress portrait: %s" % image_path)
		return null
	var texture := ImageTexture.create_from_image(loaded_image)
	actress_image_cache[image_file] = texture
	return texture

func _update_scrubber() -> void:
	if scrubber_root == null:
		return
	scrubber_root.visible = playback_paused and not menu_open and not playback_path.is_empty()
	if not scrubber_root.visible:
		return
	var length := video_player.get_stream_length()
	var position := video_player.get_stream_position()
	scrubber_progress.max_value = maxf(length, 1.0)
	scrubber_progress.value = clampf(position, 0.0, maxf(length, 1.0))
	var marker_name := _marker_name_near(position)
	scrubber_label.text = "%s   %s / %s   |   %d markers%s" % [
		playback_path.get_file(),
		_format_time(position),
		_format_time(length),
		current_video_markers.size(),
		"   |   " + marker_name if not marker_name.is_empty() else "",
	]
	scrubber_play_button.text = "Play" if playback_paused else "Pause"
	scrubber_previous_button.disabled = not _can_navigate_playback(-1)
	scrubber_next_button.disabled = not _can_navigate_playback(1)
	scrubber_volume_label.text = "%.0f dB" % volume_db
	scrubber_previous_marker_button.disabled = current_video_markers.is_empty()
	scrubber_next_marker_button.disabled = current_video_markers.is_empty()
	scrubber_remove_marker_button.disabled = current_video_markers.is_empty()
	_refresh_scene_marker_buttons()

func _can_navigate_playback(direction: int) -> bool:
	if playback_queue.is_empty():
		return false
	var queue_target := playback_queue_index + direction
	if queue_target >= 0 and queue_target < playback_queue.size():
		return true
	if playback_web_catalog_index < 0:
		return false
	var catalog_target := playback_web_catalog_index + direction
	return catalog_target >= 0 and catalog_target < web_catalog_entries.size()

func _update_subtitles() -> void:
	if subtitle_root == null:
		return
	var data_available := subtitles != null and not menu_open and not playback_path.is_empty()
	if Time.get_ticks_msec() < video_notice_until and not menu_open and not playback_path.is_empty():
		subtitle_root.visible = true
		subtitle_label.text = video_notice_text
		return
	if Time.get_ticks_msec() < phonon_notice_until and not menu_open and not playback_path.is_empty():
		subtitle_root.visible = true
		subtitle_label.text = phonon_status
		return
	subtitle_root.visible = subtitles_enabled and data_available
	if not data_available:
		return
	var text := str(subtitles.call("get_subtitle_at_time", video_player.get_stream_position()))
	subtitle_label.text = text if subtitles_enabled else ""
	subtitle_root.visible = subtitles_enabled and not text.is_empty()
	_update_subtitle_tts(text)

func _toggle_subtitles() -> void:
	subtitles_enabled = not subtitles_enabled
	_save_settings()
	_update_subtitles()
	_update_menu()

func _toggle_subtitle_tts() -> void:
	if phonon_speaker == null:
		phonon_status = "UNAVAILABLE"
		_show_error("Phonon TTS addon is unavailable.")
		return
	subtitle_tts_enabled = not subtitle_tts_enabled
	if subtitle_tts_enabled:
		subtitles_enabled = true
		_apply_tts_video_volume()
		last_spoken_subtitle = ""
		phonon_status = "LOADING" if not phonon_loaded else "READY"
		phonon_notice_until = Time.get_ticks_msec() + 8000
		if not phonon_loaded and not phonon_load_started:
			phonon_load_started = true
			phonon_speaker.call("load_model")
			print("Loading experimental subtitle voice...")
	else:
		phonon_status = "OFF"
		_stop_subtitle_tts()
		_restore_video_volume()
	_save_settings()
	_update_subtitles()
	_update_menu()

func _update_subtitle_tts(text: String) -> void:
	if not subtitle_tts_enabled or not phonon_loaded or playback_paused:
		return
	var cue := text.strip_edges()
	if cue.is_empty() or cue == last_spoken_subtitle:
		return
	last_spoken_subtitle = cue
	phonon_status = "SPEAKING"
	if phonon_speaker.call("is_speaking"):
		phonon_speaker.call("stop")
	phonon_speaker.call("speak", cue)

func _on_phonon_loaded() -> void:
	phonon_load_started = false
	last_spoken_subtitle = ""
	phonon_voices.clear()
	var discovered_voices: PackedStringArray = phonon_speaker.call("voices")
	for voice: String in discovered_voices:
		if voice in PHONON_VOICE_NAMES:
			phonon_voices.append(voice)
	if phonon_voices.is_empty():
		_on_phonon_load_failed("No supported subtitle voices are installed.")
		return
	phonon_loaded = true
	if phonon_voice not in phonon_voices:
		phonon_voice = DEFAULT_PHONON_VOICE if DEFAULT_PHONON_VOICE in phonon_voices else phonon_voices[0]
	phonon_speaker.set("voice", phonon_voice)
	phonon_status = "READY: " + phonon_voice
	phonon_notice_until = 0
	print("Experimental subtitle voice ready. Voice: ", phonon_voice, ". Available: ", phonon_voices)

func _cycle_tts_voice(direction: int = 1) -> void:
	if phonon_speaker == null or not phonon_loaded or phonon_voices.is_empty():
		_show_error("Load subtitle narration with P before choosing a voice.")
		return
	_stop_current_tts_speech()
	var current_index := phonon_voices.find(phonon_voice)
	var next_index := posmod(current_index + direction, phonon_voices.size())
	phonon_voice = phonon_voices[next_index]
	phonon_speaker.set("voice", phonon_voice)
	phonon_status = "READY: " + phonon_voice
	phonon_notice_until = Time.get_ticks_msec() + 4000
	_save_settings()
	_update_menu()

func _on_phonon_load_failed(message: String) -> void:
	phonon_loaded = false
	phonon_load_started = false
	subtitle_tts_enabled = false
	phonon_status = "LOAD FAILED: " + _shorten_middle(message, 72)
	phonon_notice_until = Time.get_ticks_msec() + 10000
	_restore_video_volume()
	push_error("Subtitle TTS failed to load: %s" % message)
	_update_menu()

func _on_phonon_started() -> void:
	_apply_tts_video_volume()

func _on_phonon_finished() -> void:
	_apply_tts_video_volume()
	phonon_status = "READY" if subtitle_tts_enabled else "OFF"

func _on_phonon_error(message: String) -> void:
	_apply_tts_video_volume()
	phonon_status = "ERROR"
	push_warning("Subtitle TTS error: " + message)

func _apply_tts_video_volume() -> void:
	video_player.volume_db = TTS_MUTE_VOLUME_DB if subtitle_tts_enabled else volume_db
	if is_instance_valid(spatial_stereo):
		spatial_stereo.route_video(video_player, spatial_stereo_enabled)

func _restore_video_volume() -> void:
	_apply_tts_video_volume()

func _stop_subtitle_tts() -> void:
	_stop_current_tts_speech()
	_restore_video_volume()
	last_spoken_subtitle = ""
	phonon_status = "READY" if subtitle_tts_enabled and phonon_loaded else "OFF" if not subtitle_tts_enabled else phonon_status

func _stop_current_tts_speech() -> void:
	if phonon_speaker != null and phonon_speaker.call("is_speaking"):
		phonon_speaker.call("stop")
	_apply_tts_video_volume()

func _update_status() -> void:
	if status_label == null:
		return
	var position := ""
	if not playback_path.is_empty():
		position = "  |  %s / %s" % [
			_format_time(video_player.get_stream_position()),
			_format_time(video_player.get_stream_length()),
		]
	status_label.text = (
		"Library: %s  |  Decoder: %s  |  Stereo: %s%s  |  Matte: %s  |  Color: %s -> %s  |  Passthrough: %s  |  Subs: %s  |  TTS: %s  |  Zoom: %.2fx  |  Shift X/Y: %+.3f/%+.3f  |  Vol: %.0fdB%s\n"
		+ "Alignment: shared X %+.3f  |  L %+.3f,%+.3f  |  R %+.3f,%+.3f\n"
		+ "Menu button: library/browser  |  Left A search/address  |  Left stick click settings  |  Trigger select\n"
		+ "Keyboard: B browser, F search, F2/I settings, Enter, Space, A matte, K color, U subtitles, P voice"
	) % [
		"WAMP" if using_web_library else "Offline DB" if using_videodb_library else "Local",
		DECODER_NAME,
		STEREO_NAMES[stereo_mode],
		" [SWAPPED]" if swap_stereo_eyes else "",
		ALPHA_NAMES[alpha_mode],
		COLOR_SPACE_NAMES[active_color_space] if color_space_mode == 0 else COLOR_SPACE_NAMES[color_space_mode],
		OUTPUT_GAMUT_NAMES[output_gamut_mode],
		"ON" if passthrough_active else "OFF",
		"ON" if subtitles_enabled and subtitles != null else "OFF",
		phonon_status,
		view_zoom,
		screen_horizontal_offset,
		screen_height_offset,
		volume_db,
		position,
		convergence_offset,
		left_eye_offset.x,
		left_eye_offset.y,
		right_eye_offset.x,
		right_eye_offset.y,
	]

func _handle_user_arguments() -> void:
	var arguments := OS.get_cmdline_user_args()
	for index in arguments.size():
		if arguments[index] == "--web-item" and index + 1 < arguments.size():
			requested_web_item = arguments[index + 1].to_int()
		elif arguments[index].begins_with("--web-item="):
			requested_web_item = arguments[index].trim_prefix("--web-item=").to_int()
		if arguments[index] == "--web-part" and index + 1 < arguments.size():
			requested_web_part = arguments[index + 1].to_int()
		elif arguments[index].begins_with("--web-part="):
			requested_web_part = arguments[index].trim_prefix("--web-part=").to_int()
	if requested_web_item >= 0:
		_load_web_catalog()

	for index in arguments.size():
		if arguments[index] == "--library" and index + 1 < arguments.size():
			_use_argument_directory(arguments[index + 1])
		elif arguments[index].begins_with("--library="):
			_use_argument_directory(arguments[index].trim_prefix("--library="))
		elif arguments[index] == "--video" and index + 1 < arguments.size():
			load_video(arguments[index + 1])
		elif arguments[index].begins_with("--video="):
			load_video(arguments[index].trim_prefix("--video="))

func _use_argument_directory(path: String) -> void:
	path = path.replace("\\", "/").rstrip("/")
	if not DirAccess.dir_exists_absolute(path):
		_show_error("Command-line library path does not exist: %s" % path)
		return
	catalog_request.cancel_request()
	web_catalog_loading = false
	current_directory = path
	_refresh_browser()
	_save_settings()
	_update_menu()

func _format_time(seconds: float) -> String:
	if seconds <= 0.0:
		return "--:--"
	var whole_seconds := int(seconds)
	@warning_ignore("integer_division")
	return "%02d:%02d" % [whole_seconds / 60, whole_seconds % 60]

func _shorten_left(text: String, maximum: int) -> String:
	if text.length() <= maximum:
		return text
	return "..." + text.right(maximum - 3)

func _shorten_middle(text: String, maximum: int) -> String:
	if text.length() <= maximum:
		return text
	var keep := (maximum - 3) / 2
	return text.left(keep) + "..." + text.right(keep)

func _show_error(message: String) -> void:
	push_error(message)
	if status_label != null:
		status_label.text = "ERROR: " + message
		menu_root.visible = true

func _show_startup_warning(message: String) -> void:
	push_warning(message)
	print("VR Player: ", message)

func _exit_tree() -> void:
	_end_video_record(false)
	_stop_subtitle_tts()
	_set_passthrough(false)
	if openxr_interface != null and openxr_interface.is_initialized():
		openxr_interface.uninitialize()
	_save_settings()
