shader_type spatial;
render_mode unshaded, cull_back, world_vertex_coords;

// Retro PS1 look: vertex snapping (via view-space reconstruction), RGB555
// color quantization with 4x4 Bayer dithering, hand-rolled Lambert sun +
// ambient, and depth fog. world_vertex_coords gives VERTEX/NORMAL in world
// space, which lets us run the snap math with the built-in camera matrices.

uniform vec4 albedo : hint_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float snap_res = 200.0;
uniform vec3 sun_dir = vec3(0.45, 0.72, 0.28);
uniform vec3 sun_col = vec3(1.0, 0.83, 0.60);
uniform vec3 amb_col = vec3(0.34, 0.30, 0.44);
uniform vec3 fog_col = vec3(0.30, 0.26, 0.40);
uniform float fog_begin = 55.0;
uniform float fog_end = 150.0;
uniform float flash = 0.0;
uniform vec2 dither_res = vec2(640.0, 360.0);

varying vec3 v_col;
varying float v_depth;

float bayer2(vec2 a) {
	a = floor(a);
	return fract(a.x * 0.5 + a.y * a.y * 0.75);
}
float bayer4(vec2 a) {
	return bayer2(0.5 * a) * 0.25 + bayer2(a);
}

void vertex() {
	vec3 wn = normalize(NORMAL);
	float ndl = clamp(dot(wn, normalize(sun_dir)), 0.0, 1.0);
	v_col = albedo.rgb * (amb_col + sun_col * ndl) + vec3(flash);
	vec4 mv = INV_CAMERA_MATRIX * vec4(VERTEX, 1.0);
	v_depth = -mv.z;
	vec4 p = PROJECTION_MATRIX * mv;
	// Snap NDC xy to a virtual grid -> classic PS1 vertex wobble.
	vec2 ndc = floor(p.xy / p.w * snap_res + 0.5) / snap_res;
	// Reconstruct view-space xy from the snapped NDC at unchanged depth.
	float w = -mv.z;
	mv.x = ndc.x * w / PROJECTION_MATRIX[0][0];
	mv.y = ndc.y * w / PROJECTION_MATRIX[1][1];
	VERTEX = (CAMERA_MATRIX * mv).xyz;
}

void fragment() {
	vec3 c = clamp(v_col, 0.0, 1.0);
	c += (bayer4(SCREEN_UV * dither_res) - 0.5) / 22.0;
	c = floor(clamp(c, 0.0, 1.0) * 31.0) / 31.0;
	float f = clamp((v_depth - fog_begin) / (fog_end - fog_begin), 0.0, 1.0);
	ALBEDO = mix(c, fog_col, f);
}
