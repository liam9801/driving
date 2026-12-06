shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;
// Port Melbourne asphalt: coarse granite chip, patched repairs, tar seams,
// tram-rail polish worn into Bay Street, and a wet sheen after rain.

uniform vec4 base_color : source_color = vec4(0.235, 0.24, 0.255, 1.0);
uniform float grain_scale = 26.0;
uniform float roughness_base = 0.86;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float tar_seams : hint_range(0.0, 1.0) = 0.7;
uniform float wear : hint_range(0.0, 1.0) = 0.55;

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
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		v += vnoise(p) * amp;
		p *= 2.03;
		amp *= 0.5;
	}
	return v;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;

	// Coarse aggregate speckle plus broad, sun-bleached patches.
	float aggregate = vnoise(p * grain_scale) * 0.55 + vnoise(p * grain_scale * 3.1) * 0.3;
	float patch = fbm(p * 0.12);
	float fine = vnoise(p * 2.0);

	vec3 col = base_color.rgb;
	col *= 0.82 + aggregate * 0.34;
	col = mix(col, col * vec3(1.06, 1.05, 1.02), patch * wear);
	col = mix(col, col * vec3(0.86, 0.87, 0.9), smoothstep(0.62, 0.9, patch) * 0.5);

	// Straight tar seams every ~9 m, like a resurfaced suburban street.
	float seam_row = fract(p.y / 9.0 + 0.5);
	float seam_col = fract(p.x / 11.0 + 0.5);
	float seam = max(smoothstep(0.012, 0.0, abs(seam_row - 0.5)),
		smoothstep(0.010, 0.0, abs(seam_col - 0.5)));
	col = mix(col, col * 0.55, seam * tar_seams * 0.55);

	// Wheel-path polish: slightly darker, smoother ribbons.
	float polish = smoothstep(0.35, 0.0, abs(fract(p.x / 6.4) - 0.5) - 0.16);
	col *= 1.0 - polish * 0.08;

	ALBEDO = col * COLOR.rgb;

	float r = roughness_base + (aggregate - 0.5) * 0.16 - polish * 0.1;
	r = mix(r, 0.16, wetness);
	ROUGHNESS = clamp(r, 0.04, 1.0);
	SPECULAR = mix(0.28, 0.72, wetness);
	METALLIC = 0.0;

	// Micro-normal from the aggregate so the low sun catches the surface.
	vec2 e = vec2(0.35 / grain_scale, 0.0);
	float h0 = vnoise(p * grain_scale);
	float hx = vnoise((p + e.xy) * grain_scale);
	float hz = vnoise((p + e.yx) * grain_scale);
	vec3 bump = normalize(vec3((h0 - hx) * 1.6, 1.0, (h0 - hz) * 1.6));
	NORMAL = normalize(mix(NORMAL, mix(NORMAL, bump, 0.35), 1.0 - wetness * 0.7));

	AO = mix(0.72, 1.0, patch * 0.6 + aggregate * 0.4);
	AO_LIGHT_AFFECT = 0.15;
}
