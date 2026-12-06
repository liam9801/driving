shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;
// Port Phillip Bay: layered swell, wind chop, sun glitter, fresnel sky tint and
// surf foam along the beach. Vertex colour .r carries the shore depth factor
// written by the world builder (0 at the sand, 1 in open water).

uniform vec4 shallow_color : source_color = vec4(0.24, 0.52, 0.53, 1.0);
uniform vec4 deep_color : source_color = vec4(0.045, 0.16, 0.28, 1.0);
uniform vec4 sky_tint : source_color = vec4(0.55, 0.72, 0.86, 1.0);
uniform float swell_height = 0.16;
uniform float chop = 0.09;
uniform float wave_speed = 1.0;
uniform float glitter = 0.8;
uniform float foam_width = 0.22;
uniform vec3 sun_dir = vec3(0.4, 0.7, 0.3);

varying vec3 world_pos;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
		mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

// Height field shared by the normal calculation so the shading matches the swell.
float wave_height(vec2 p, float t) {
	float h = sin(p.x * 0.075 + t * 0.85) * 0.55;
	h += sin(p.y * 0.093 - t * 0.62) * 0.45;
	h += sin((p.x + p.y) * 0.145 + t * 1.31) * 0.28;
	h += sin(p.x * 0.31 - t * 1.9) * 0.14;
	h += (vnoise(p * 0.22 + vec2(t * 0.35, -t * 0.22)) - 0.5) * 0.5;
	return h;
}

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_pos = world;
	// Gentle vertical motion; the water mesh is subdivided near the shore.
	float shore = COLOR.r;
	VERTEX.y += wave_height(world.xz, TIME * wave_speed) * (swell_height * (0.35 + shore * 0.65))
		+ (vnoise(world.xz * 1.7 + TIME * 0.6) - 0.5) * chop * (0.4 + shore);
}

void fragment() {
	float shore = COLOR.r;
	vec2 p = world_pos.xz;
	float t = TIME * wave_speed;

	// Analytic-ish normal from finite differences of the swell field.
	float e = 0.6;
	float h0 = wave_height(p, t);
	float hx = wave_height(p + vec2(e, 0.0), t);
	float hz = wave_height(p + vec2(0.0, e), t);
	float amp = swell_height * (0.35 + shore * 0.65);
	vec3 n = normalize(vec3((h0 - hx) * amp * 2.2, 1.0, (h0 - hz) * amp * 2.2));

	// Cell-scale ripples for the sun glitter.
	float ripple = vnoise(p * 2.6 + vec2(t * 1.4, -t * 0.9));
	float ripple2 = vnoise(p * 6.1 - vec2(t * 2.1, t * 1.3));
	n = normalize(n + vec3((ripple - 0.5) * 0.16, 0.0, (ripple2 - 0.5) * 0.16));
	NORMAL = n;

	vec3 view_dir = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float fres = pow(1.0 - clamp(dot(n, view_dir), 0.0, 1.0), 4.0);

	vec3 col = mix(shallow_color.rgb, deep_color.rgb, smoothstep(0.0, 0.75, shore));
	col = mix(col, sky_tint.rgb, clamp(fres * 0.75, 0.0, 0.65));

	// Surf: a foamy band plus streaks that ride the swell.
	float surf = smoothstep(foam_width, 0.0, shore);
	float streaks = smoothstep(0.58, 0.78, vnoise(p * 0.9 + vec2(t * 0.5, 0.0)))
		* smoothstep(0.35, 0.0, shore);
	col = mix(col, vec3(0.94, 0.97, 0.98), clamp(surf * 0.85 + streaks * 0.4, 0.0, 0.95));

	ALBEDO = col;
	ROUGHNESS = mix(0.045, 0.34, surf);
	METALLIC = 0.0;
	SPECULAR = 0.65;

	// Sun glitter: sharp sparkle where the ripple normal lines up with the sun.
	vec3 sun = normalize(sun_dir);
	vec3 half_v = normalize(sun + view_dir);
	float spec = pow(max(dot(n, half_v), 0.0), 220.0);
	float sparkle = step(0.965, ripple * ripple2 + spec * 0.35);
	EMISSION = vec3(1.0, 0.96, 0.88) * spec * glitter * 1.6
		+ vec3(0.9, 0.95, 1.0) * sparkle * 0.35 * glitter;

	ALPHA = mix(0.62, 0.97, smoothstep(0.0, 0.4, shore));
	ALPHA = clamp(ALPHA + surf * 0.25, 0.0, 1.0);
}
