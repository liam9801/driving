shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;
// Gloss / metallic-flake / pearl / satin / matte paint with an optional
// two-tone roof and a clear-coat style sheen. The material is instanced per car
// so switching paint in the shop is a uniform update, not a rebuild.

uniform vec4 paint_color : source_color = vec4(0.06, 0.22, 0.6, 1.0);
uniform vec4 pearl_tint : source_color = vec4(0.72, 0.62, 0.9, 1.0);
uniform vec4 roof_color : source_color = vec4(0.05, 0.05, 0.06, 1.0);
uniform float metallic : hint_range(0.0, 1.0) = 0.55;
uniform float flake_strength : hint_range(0.0, 1.0) = 0.65;
uniform float flake_scale = 620.0;
uniform float roughness_base : hint_range(0.0, 1.0) = 0.16;
uniform float clearcoat : hint_range(0.0, 1.0) = 1.0;
uniform float two_tone : hint_range(0.0, 1.0) = 0.0;
uniform float two_tone_split = 1.05;
uniform float dirt : hint_range(0.0, 1.0) = 0.0;

varying vec3 local_pos;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	// Flake sparkle in object space so it sticks to the panels as the car moves.
	vec3 cell = floor(local_pos * flake_scale);
	float flake = hash13(cell);
	float sparkle = smoothstep(0.55, 1.0, flake) * flake_strength;

	vec3 base = paint_color.rgb;
	// Pearl shifts hue with view angle, like a mica top coat.
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	base = mix(base, base * pearl_tint.rgb, (1.0 - facing) * 0.35 * metallic);
	base += vec3(sparkle) * 0.16 * metallic;

	vec3 albedo = base;
	float rough = roughness_base + (1.0 - clearcoat) * 0.5;
	float metallic_out = metallic;

	if (two_tone > 0.5 && local_pos.y > two_tone_split) {
		albedo = roof_color.rgb + vec3(sparkle) * 0.08 * metallic;
		rough = max(rough * 0.9, 0.08);
	}

	// Road film along the sills and behind the wheels.
	float film = smoothstep(0.45, 0.0, local_pos.y) * dirt;
	albedo = mix(albedo, vec3(0.32, 0.3, 0.28), film * 0.55);
	rough = mix(rough, 0.75, film);

	ALBEDO = albedo;
	METALLIC = metallic_out;
	ROUGHNESS = clamp(rough, 0.03, 1.0);
	SPECULAR = mix(0.5, 0.85, clearcoat);

	vec3 n = normalize(NORMAL);
	n = normalize(n + vec3(flake - 0.5, flake - 0.5, hash13(cell + 7.0) - 0.5) * 0.055 * metallic);
	NORMAL = n;

	// Clear-coat sheen: a tight rim highlight without needing Forward+ clearcoat.
	float rim = pow(1.0 - facing, 3.0);
	EMISSION = base * rim * 0.06 * clearcoat + vec3(sparkle) * 0.015;
}
