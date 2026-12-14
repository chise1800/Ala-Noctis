shader_type canvas_item;

// A transparent veil leaves the phone, cursor and pause UI above the grain.
uniform float density = 0.055;
uniform float shade = 0.24;
uniform float flicker = 1.0;

void fragment() {
	vec2 pixel = floor(FRAGCOORD.xy * 0.82);
	vec3 p = fract(vec3(pixel.xyx + flicker * floor(TIME * 12.0)) * 0.1031);
	p += dot(p, p.yzx + 33.33);
	float n = fract((p.x + p.y) * p.z);
	float edge = dot(UV - 0.5, UV - 0.5);
	float alpha = shade + 0.34 * edge;
	float grain = max(0.0, n - 0.45) * density;
	COLOR = vec4(vec3(grain / max(0.001, alpha)), alpha * COLOR.a);
}
