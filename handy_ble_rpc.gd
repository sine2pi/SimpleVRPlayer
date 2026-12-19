extends RefCounted

const SERVICE_UUID := "77834d26-40f7-11ee-be56-0242ac120002"
const WRITE_CHARACTERISTIC_UUID := "77835032-40f7-11ee-be56-0242ac120002"
const NOTIFY_CHARACTERISTIC_UUID := "77835410-40f7-11ee-be56-0242ac120002"

const MESSAGE_TYPE_REQUEST := 1
const REQUEST_FIELD_ID := 2
const REQUEST_CLOCK_OFFSET_GET := 712
const REQUEST_HSP_SETUP := 860
const REQUEST_HSP_ADD := 861
const REQUEST_HSP_FLUSH := 862
const REQUEST_HSP_PLAY := 863
const REQUEST_HSP_STOP := 864
const REQUEST_HSP_PAUSE := 865
const REQUEST_HSP_RESUME := 866
const REQUEST_HSP_STATE_GET := 867
const REQUEST_HSP_CURRENT_TIME_SET := 868

static func encode_clock_offset_get(request_id: int) -> PackedByteArray:
	return _wrap_request(REQUEST_CLOCK_OFFSET_GET, PackedByteArray(), request_id)

static func encode_hsp_setup(request_id: int, stream_id: int) -> PackedByteArray:
	var payload := PackedByteArray()
	_append_varint_field(payload, 1, stream_id)
	return _wrap_request(REQUEST_HSP_SETUP, payload, request_id)

static func encode_hsp_add(
	request_id: int,
	points: Array,
	flush: bool,
	tail_point_stream_index: int
) -> PackedByteArray:
	var payload := PackedByteArray()
	for point: Variant in points:
		if point is not Dictionary:
			continue
		var encoded_point := PackedByteArray()
		_append_varint_field(encoded_point, 1, maxi(int(point.get("t", 0)), 0))
		_append_varint_field(encoded_point, 2, clampi(int(point.get("x", 0)), 0, 100))
		_append_bytes_field(payload, 1, encoded_point)
	if flush:
		_append_varint_field(payload, 2, 1)
	_append_varint_field(payload, 3, maxi(tail_point_stream_index, 0))
	return _wrap_request(REQUEST_HSP_ADD, payload, request_id)

static func encode_hsp_play(
	request_id: int,
	start_time_ms: int,
	estimated_device_time_ms: int,
	pause_on_starving: bool = true
) -> PackedByteArray:
	var payload := PackedByteArray()
	_append_varint_field(payload, 1, maxi(start_time_ms, 0))
	_append_varint_field(payload, 2, maxi(estimated_device_time_ms, 0))
	_append_float32_field(payload, 3, 1.0)
	_append_varint_field(payload, 5, 1 if pause_on_starving else 0)
	return _wrap_request(REQUEST_HSP_PLAY, payload, request_id)

static func encode_hsp_current_time(
	request_id: int,
	current_time_ms: int,
	estimated_device_time_ms: int
) -> PackedByteArray:
	var payload := PackedByteArray()
	_append_varint_field(payload, 1, maxi(current_time_ms, 0))
	_append_varint_field(payload, 2, maxi(estimated_device_time_ms, 0))
	_append_float32_field(payload, 3, 0.5)
	return _wrap_request(REQUEST_HSP_CURRENT_TIME_SET, payload, request_id)

static func encode_hsp_stop(request_id: int) -> PackedByteArray:
	return _wrap_request(REQUEST_HSP_STOP, PackedByteArray(), request_id)

static func encode_hsp_pause(request_id: int) -> PackedByteArray:
	return _wrap_request(REQUEST_HSP_PAUSE, PackedByteArray(), request_id)

static func encode_hsp_resume(request_id: int, pick_up: bool) -> PackedByteArray:
	var payload := PackedByteArray()
	_append_varint_field(payload, 1, 1 if pick_up else 0)
	return _wrap_request(REQUEST_HSP_RESUME, payload, request_id)

static func encode_hsp_flush(request_id: int) -> PackedByteArray:
	return _wrap_request(REQUEST_HSP_FLUSH, PackedByteArray(), request_id)

static func encode_hsp_state_get(request_id: int) -> PackedByteArray:
	return _wrap_request(REQUEST_HSP_STATE_GET, PackedByteArray(), request_id)

static func decode_rpc_message(data: PackedByteArray) -> Dictionary:
	var top_level := _decode_fields(data)
	if top_level.has("error"):
		return top_level
	var message_type := int(top_level.get(1, 0))
	if message_type == 3 and top_level.has(4):
		var response := _decode_fields(top_level[4])
		var decoded := {
			"type": 3,
			"id": int(response.get(1, 0)),
			"result_field": 0,
			"error_code": 0,
			"error_message": "",
			"device_time": 0,
		}
		if response.has(2):
			var error := _decode_fields(response[2])
			decoded.error_code = int(error.get(1, 0))
			var error_message: Variant = error.get(2, "")
			decoded.error_message = error_message.get_string_from_utf8() \
					if error_message is PackedByteArray else str(error_message)
		for field in response:
			var field_number := int(field)
			if field_number >= 300:
				decoded.result_field = field_number
				if field_number == REQUEST_CLOCK_OFFSET_GET:
					var clock_response := _decode_fields(response[field_number])
					decoded.device_time = int(clock_response.get(1, 0))
				break
		return decoded
	return {"type": message_type, "id": 0, "result_field": 0}

static func _wrap_request(field_number: int, payload: PackedByteArray, request_id: int) -> PackedByteArray:
	var request := PackedByteArray()
	_append_bytes_field(request, field_number, payload)
	_append_varint_field(request, REQUEST_FIELD_ID, request_id)
	var message := PackedByteArray()
	_append_varint_field(message, 1, MESSAGE_TYPE_REQUEST)
	_append_bytes_field(message, 2, request)
	return message

static func _append_varint_field(target: PackedByteArray, field_number: int, value: int) -> void:
	target.append_array(_encode_varint(field_number << 3))
	target.append_array(_encode_varint(value))

static func _append_bytes_field(target: PackedByteArray, field_number: int, value: PackedByteArray) -> void:
	target.append_array(_encode_varint((field_number << 3) | 2))
	target.append_array(_encode_varint(value.size()))
	target.append_array(value)

static func _append_float32_field(target: PackedByteArray, field_number: int, value: float) -> void:
	target.append_array(_encode_varint((field_number << 3) | 5))
	var encoded := PackedByteArray()
	encoded.resize(4)
	encoded.encode_float(0, value)
	target.append_array(encoded)

static func _encode_varint(value: int) -> PackedByteArray:
	var remaining := value
	var result := PackedByteArray()
	while remaining >= 128:
		result.append((remaining & 0x7f) | 0x80)
		remaining >>= 7
	result.append(remaining)
	return result

static func _decode_fields(data: PackedByteArray) -> Dictionary:
	var fields := {}
	var cursor := 0
	while cursor < data.size():
		var key_result := _decode_varint(data, cursor)
		if key_result.has("error"):
			return key_result
		cursor = key_result.cursor
		var key := int(key_result.value)
		var field_number := key >> 3
		var wire_type := key & 0x07
		match wire_type:
			0:
				var value_result := _decode_varint(data, cursor)
				if value_result.has("error"):
					return value_result
				cursor = value_result.cursor
				fields[field_number] = value_result.value
			2:
				var length_result := _decode_varint(data, cursor)
				if length_result.has("error"):
					return length_result
				cursor = length_result.cursor
				var length := int(length_result.value)
				if cursor + length > data.size():
					return {"error": "Invalid protobuf field length"}
				fields[field_number] = data.slice(cursor, cursor + length)
				cursor += length
			5:
				if cursor + 4 > data.size():
					return {"error": "Invalid protobuf fixed32 field"}
				fields[field_number] = data.decode_float(cursor)
				cursor += 4
			_:
				return {"error": "Unsupported protobuf wire type %d" % wire_type}
	return fields

static func _decode_varint(data: PackedByteArray, start: int) -> Dictionary:
	var value := 0
	var shift := 0
	var cursor := start
	while cursor < data.size() and shift < 64:
		var byte := data[cursor]
		cursor += 1
		value |= (byte & 0x7f) << shift
		if (byte & 0x80) == 0:
			return {"value": value, "cursor": cursor}
		shift += 7
	return {"error": "Invalid protobuf varint"}
