extends Node3D

const BUFFER_SECONDS := 0.08

var capture_bus: StringName
var capture: AudioEffectCapture
var speakers: Array[AudioStreamPlayer3D] = []

func _ready() -> void:
	capture_bus = StringName("Video Stereo Capture %d" % get_instance_id())
	for side in [-1.0, 1.0]:
		var speaker := AudioStreamPlayer3D.new()
		var stream := AudioStreamGenerator.new()
		stream.mix_rate = AudioServer.get_mix_rate()
		stream.buffer_length = BUFFER_SECONDS
		speaker.stream = stream
		speaker.position = Vector3(side * 2.0, 0.0, -3.46)
		speaker.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		speaker.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(speaker)
		speakers.append(speaker)

func route_video(video: VideoStreamPlayer, enabled: bool) -> void:
	if not is_inside_tree() or not is_node_ready():
		return
	if enabled and capture == null:
		AudioServer.add_bus()
		var index := AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, capture_bus)
		AudioServer.set_bus_mute(index, true)
		capture = AudioEffectCapture.new()
		capture.buffer_length = BUFFER_SECONDS * 2.0
		AudioServer.add_bus_effect(index, capture)
	if not enabled and video.bus == capture_bus:
		flush()
	video.bus = capture_bus if enabled else &"Master"

func update_audio(playing: bool) -> void:
	if capture == null:
		return
	if not playing:
		flush()
		return
	var available := capture.get_frames_available()
	if available == 0:
		return
	var limit := int(AudioServer.get_mix_rate() * BUFFER_SECONDS)

	if available > limit:
		capture.get_buffer(available - limit)
		available = limit
	if not speakers[0].playing:
		for speaker in speakers:
			speaker.play()
	var left := speakers[0].get_stream_playback() as AudioStreamGeneratorPlayback
	var right := speakers[1].get_stream_playback() as AudioStreamGeneratorPlayback
	var frames := mini(available, mini(left.get_frames_available(), right.get_frames_available()))
	if frames <= 0:
		return
	var input := capture.get_buffer(frames)
	var left_frames := PackedVector2Array()
	var right_frames := PackedVector2Array()
	left_frames.resize(input.size())
	right_frames.resize(input.size())
	for index in input.size():
		left_frames[index] = Vector2(input[index].x, input[index].x)
		right_frames[index] = Vector2(input[index].y, input[index].y)
	left.push_buffer(left_frames)
	right.push_buffer(right_frames)

func flush() -> void:
	if capture == null:
		return
	for speaker in speakers:
		if speaker.playing:
			speaker.stop()
	if capture.get_frames_available() > 0:
		capture.clear_buffer()

func _exit_tree() -> void:
	var index := AudioServer.get_bus_index(capture_bus)
	if index >= 0:
		AudioServer.remove_bus(index)
