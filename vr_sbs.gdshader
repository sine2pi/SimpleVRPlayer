shader_type spatial;
render_mode unshaded, cull_front, blend_mix, depth_draw_opaque;

uniform sampler2D video_tex : source_color, filter_linear;
uniform sampler2D alpha_tex : source_color, filter_linear;
uniform sampler2D depth_tex : filter_linear, repeat_disable;
uniform bool depth_enabled = false;
uniform float convergence_offset : hint_range(-0.05, 0.05) = 0.0;
uniform vec2 left_eye_offset = vec2(0.0);
uniform vec2 right_eye_offset = vec2(0.0);
uniform bool swap_stereo_eyes = false;
uniform float view_zoom : hint_range(0.7, 2.5) = 1.0;
uniform float screen_height_offset : hint_range(-0.15, 0.15) = 0.0;
uniform float screen_horizontal_offset : hint_range(-0.15, 0.15) = 0.0;
uniform int stereo_mode = 1;
uniform int alpha_mode = 0;
uniform float deovr_pack_scale : hint_range(0.1, 1.0) = 0.40;
uniform float deovr_padding_px : hint_range(0.0, 512.0) = 0.0;
uniform float external_alpha_multiplier : hint_range(0.0, 4.0) = 2.0;
uniform bool fisheye_projection = false;
uniform int color_space : hint_range(1, 4) = 2;
uniform int output_gamut : hint_range(0, 1) = 0;
uniform float brightness : hint_range(-0.5, 0.5) = 0.0;
uniform float contrast : hint_range(0.0, 2.0) = 1.0;
uniform float saturation : hint_range(0.0, 2.0) = 1.0;
uniform float sharpness : hint_range(0.0, 2.0) = 0.0;
uniform float projection_fov_scale : hint_range(0.5, 1.0) = 1.0;

varying vec3 local_vertex;

vec2 equirectangular_uv(vec3 vertex) {
	vec3 direction = normalize(vertex);
	float azimuth = atan(-direction.x, direction.y);
	float elevation = asin(clamp(direction.z, -1.0, 1.0));
	return vec2(
	
		azimuth / 3.14159265359 + 0.5,
		elevation / 3.14159265359 + 0.5
	);
}

vec2 fisheye_uv(vec3 vertex) {
	vec3 direction = normalize(vertex);
	float planar_length = length(vec2(direction.x, direction.z));
	vec2 planar_direction = planar_length > 0.00001
		? vec2(-direction.x, direction.z) / planar_length
		: vec2(0.0);
	float angle = acos(clamp(direction.y, -1.0, 1.0));
	float radius = clamp(angle / (3.14159265359 * 0.5), 0.0, 1.0);
	return clamp(
		vec2(0.5) + planar_direction * radius * 0.5,
		vec2(0.0),
		vec2(1.0)
	);
}

vec2 projection_uv(vec3 vertex) {
	vec2 uv = alpha_mode == 3 || fisheye_projection
		? fisheye_uv(vertex)
		: equirectangular_uv(vertex);
	uv = (uv - vec2(0.5)) / view_zoom + vec2(0.5);
	uv.x = (uv.x - 0.5) * projection_fov_scale + 0.5;
	uv.y += screen_height_offset;
	uv.x -= screen_horizontal_offset * projection_fov_scale;
	return uv;
}

float source_eye(float display_eye) {
	return swap_stereo_eyes ? 1.0 - display_eye : display_eye;
}

vec2 aligned_view_uv(vec3 vertex, float display_eye) {
	vec2 uv = projection_uv(vertex);
	uv.x += display_eye < 0.5 ? convergence_offset : -convergence_offset;
	return uv + (display_eye < 0.5 ? left_eye_offset : right_eye_offset);
}

void vertex() {

	local_vertex = VERTEX;
	if (depth_enabled) {
		float display_eye = VIEW_INDEX == 0 ? 0.0 : 1.0;
		vec2 uv = clamp(aligned_view_uv(VERTEX, display_eye), vec2(0.0), vec2(1.0));

		float half_texel = 0.5 / float(textureSize(depth_tex, 0).x);
		uv.x = source_eye(display_eye) * 0.5 + clamp(uv.x * 0.5, half_texel, 0.5 - half_texel);
		float near_weight = textureLod(depth_tex, uv, 0.0).r;
		VERTEX *= mix(1.0, 0.4, clamp(near_weight, 0.0, 1.0));
	}
}

float sample_deovr_corner_alpha(vec2 eye_uv, float eye) {
	ivec2 size_pixels = textureSize(video_tex, 0);
	float overlay = floor(float(size_pixels.y) * deovr_pack_scale * 0.5) * 2.0;
	float half_overlay = overlay * 0.5;
	float width_pixels = float(size_pixels.x);
	float height_pixels = float(size_pixels.y);
	float x_mid = width_pixels * 0.5 - overlay * 0.5;
	float x_left = deovr_padding_px;
	float x_right = width_pixels - deovr_padding_px - half_overlay;
	float y_top = deovr_padding_px;
	float y_bottom = height_pixels - deovr_padding_px - half_overlay;

	vec2 sample_pixel;
	if (eye < 0.5) {
		sample_pixel.x = x_mid + eye_uv.x * overlay;
		sample_pixel.y = eye_uv.y < 0.5
			? y_bottom + eye_uv.y * overlay
			: y_top + (eye_uv.y - 0.5) * overlay;
	} else {
		float source_x = eye_uv.x < 0.5
			? x_right + eye_uv.x * overlay
			: x_left + (eye_uv.x - 0.5) * overlay;
		float source_y = eye_uv.y < 0.5
			? y_bottom + eye_uv.y * overlay
			: y_top + (eye_uv.y - 0.5) * overlay;
		sample_pixel = vec2(source_x, source_y);
	}

	return texture(video_tex, sample_pixel / vec2(float(size_pixels.x), float(size_pixels.y))).r;
}

mat3 rgb_to_xyz_matrix(vec2 red, vec2 green, vec2 blue, vec2 white) {
	vec3 red_xyz = vec3(red.x / red.y, 1.0, (1.0 - red.x - red.y) / red.y);
	vec3 green_xyz = vec3(green.x / green.y, 1.0, (1.0 - green.x - green.y) / green.y);
	vec3 blue_xyz = vec3(blue.x / blue.y, 1.0, (1.0 - blue.x - blue.y) / blue.y);
	vec3 white_xyz = vec3(
		white.x / white.y,
		1.0,
		(1.0 - white.x - white.y) / white.y
	);
	mat3 primaries = mat3(red_xyz, green_xyz, blue_xyz);
	vec3 scale = inverse(primaries) * white_xyz;
	return mat3(red_xyz * scale.x, green_xyz * scale.y, blue_xyz * scale.z);
}

vec3 adapt_xyz(vec3 color_xyz, vec2 source_white, vec2 target_white) {
	vec3 source_xyz = vec3(
		source_white.x / source_white.y,
		1.0,
		(1.0 - source_white.x - source_white.y) / source_white.y
	);
	vec3 target_xyz = vec3(
		target_white.x / target_white.y,
		1.0,
		(1.0 - target_white.x - target_white.y) / target_white.y
	);
	mat3 bradford = mat3(
		vec3(0.8951, -0.7502, 0.0389),
		vec3(0.2664, 1.7135, -0.0685),
		vec3(-0.1614, 0.0367, 1.0296)
	);
	vec3 source_lms = bradford * source_xyz;
	vec3 target_lms = bradford * target_xyz;
	mat3 scale = mat3(
		vec3(target_lms.x / source_lms.x, 0.0, 0.0),
		vec3(0.0, target_lms.y / source_lms.y, 0.0),
		vec3(0.0, 0.0, target_lms.z / source_lms.z)
	);
	return inverse(bradford) * scale * bradford * color_xyz;
}

vec3 convert_video_gamut(vec3 input_color) {
	vec2 d65 = vec2(0.3127, 0.3290);
	mat3 source_matrix = rgb_to_xyz_matrix(
		vec2(0.64, 0.33),
		vec2(0.30, 0.60),
		vec2(0.15, 0.06),
		d65
	);
	mat3 bt709_matrix = rgb_to_xyz_matrix(
		vec2(0.64, 0.33),
		vec2(0.30, 0.60),
		vec2(0.15, 0.06),
		d65
	);
	vec3 source_xyz;
	if (color_space == 1) {
		source_matrix = rgb_to_xyz_matrix(
			vec2(0.63, 0.34),
			vec2(0.31, 0.595),
			vec2(0.155, 0.07),
			d65
		);
		source_xyz = source_matrix * input_color;
	} else if (color_space == 3) {
		source_matrix = rgb_to_xyz_matrix(
			vec2(0.708, 0.292),
			vec2(0.170, 0.797),
			vec2(0.131, 0.046),
			d65
		);
		source_xyz = source_matrix * input_color;
	} else if (color_space == 4) {
		vec2 dci_white = vec2(0.314, 0.351);
		source_matrix = rgb_to_xyz_matrix(
			vec2(0.680, 0.320),
			vec2(0.265, 0.690),
			vec2(0.150, 0.060),
			dci_white
		);
		source_xyz = adapt_xyz(source_matrix * input_color, dci_white, d65);
	} else {
		source_xyz = source_matrix * input_color;
	}
	if (output_gamut == 1) {
		vec2 dci_white = vec2(0.314, 0.351);
		mat3 dci_p3_matrix = rgb_to_xyz_matrix(
			vec2(0.680, 0.320),
			vec2(0.265, 0.690),
			vec2(0.150, 0.060),
			dci_white
		);
		return clamp(
			inverse(dci_p3_matrix) * adapt_xyz(source_xyz, d65, dci_white),
			vec3(0.0),
			vec3(1.0)
		);
	}
	return clamp(inverse(bt709_matrix) * source_xyz, vec3(0.0), vec3(1.0));
}

void fragment() {
	float display_eye = VIEW_INDEX == 0 ? 0.0 : 1.0;
	float eye = source_eye(display_eye);
	vec2 view_uv = aligned_view_uv(local_vertex, display_eye);
	bool uv_is_visible = all(greaterThanEqual(view_uv, vec2(0.0)))
		&& all(lessThanEqual(view_uv, vec2(1.0)));
	vec2 sampled_uv = clamp(view_uv, vec2(0.0), vec2(1.0));

	vec2 color_origin = vec2(0.0);
	vec2 color_scale = vec2(1.0);
	vec2 alpha_origin = vec2(0.0);
	vec2 alpha_scale = vec2(1.0);

	if (alpha_mode == 1) {
		color_scale.y = 0.5;
		alpha_origin.y = 0.5;
		alpha_scale.y = 0.5;
	} else if (alpha_mode == 2) {
		color_scale.x = 0.5;
		alpha_origin.x = 0.5;
		alpha_scale.x = 0.5;
	}

	vec2 stereo_origin = color_origin;
	vec2 stereo_scale = color_scale;
	if (stereo_mode == 1) {
		stereo_origin.x += color_scale.x * eye * 0.5;
		stereo_scale.x *= 0.5;
	} else if (stereo_mode == 2) {
		stereo_origin.y += color_scale.y * eye * 0.5;
		stereo_scale.y *= 0.5;
	}

	vec2 source_uv = stereo_origin + sampled_uv * stereo_scale;
	vec2 texel_size = 1.0 / vec2(textureSize(video_tex, 0));
	vec3 source_color_sample = texture(video_tex, source_uv).rgb;
	vec3 blur = (
		texture(video_tex, clamp(source_uv + vec2(texel_size.x, 0.0), vec2(0.0), vec2(1.0))).rgb
		+ texture(video_tex, clamp(source_uv - vec2(texel_size.x, 0.0), vec2(0.0), vec2(1.0))).rgb
		+ texture(video_tex, clamp(source_uv + vec2(0.0, texel_size.y), vec2(0.0), vec2(1.0))).rgb
		+ texture(video_tex, clamp(source_uv - vec2(0.0, texel_size.y), vec2(0.0), vec2(1.0))).rgb
	) * 0.25;
	vec3 color = convert_video_gamut(
		clamp(source_color_sample + (source_color_sample - blur) * sharpness, vec3(0.0), vec3(1.0))
	);
	color = (color - vec3(0.5)) * contrast + vec3(0.5 + brightness);
	float luma = dot(color, vec3(0.2126, 0.7152, 0.0722));
	color = clamp(mix(vec3(luma), color, saturation), vec3(0.0), vec3(1.0));
	float opacity = 1.0;
	if (alpha_mode == 1 || alpha_mode == 2) {
		vec2 matte_origin = alpha_origin;
		vec2 matte_scale = alpha_scale;
		if (stereo_mode == 1) {
			matte_origin.x += alpha_scale.x * eye * 0.5;
			matte_scale.x *= 0.5;
		} else if (stereo_mode == 2) {
			matte_origin.y += alpha_scale.y * eye * 0.5;
			matte_scale.y *= 0.5;
		}
		opacity = texture(video_tex, matte_origin + sampled_uv * matte_scale).r;
	} else if (alpha_mode == 3) {
		opacity = sample_deovr_corner_alpha(sampled_uv, eye);
	} else if (alpha_mode == 4) {
		vec2 external_origin = vec2(0.0);
		vec2 external_scale = vec2(1.0);
		if (stereo_mode == 1) {
			external_origin.x = eye * 0.5;
			external_scale.x = 0.5;
		} else if (stereo_mode == 2) {
			external_origin.y = eye * 0.5;
			external_scale.y = 0.5;
		}
		vec3 mask_color = texture(alpha_tex, external_origin + sampled_uv * external_scale).rgb;
		opacity = clamp(
			(mask_color.r + mask_color.g + mask_color.b) * external_alpha_multiplier,
			0.0,
			1.0
		);
	}

	ALBEDO = color;
	ALPHA = uv_is_visible ? opacity : 0.0;
}
