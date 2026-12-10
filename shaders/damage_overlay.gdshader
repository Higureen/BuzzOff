shader_type spatial;
render_mode unshaded, depth_test_disabled, cull_disabled, shadows_disabled;

uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform vec4 tint : source_color = vec4(0.8, 0.0, 0.0, 1.0);

void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float vignette = smoothstep(0.2, 0.75, d);
	ALBEDO = tint.rgb;
	ALPHA = (0.1 + vignette * 0.9) * intensity;
}