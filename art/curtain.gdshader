shader_type canvas_item;
uniform float gathered : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float width = 1.0 - 0.67 * gathered;
	float anchor = 0.048;
	float u = (UV.x - anchor) / width;
	float folds = sin(90.0 * u + 0.7 * sin(UV.y * 3.0));
	float source_x = anchor + u + 0.005 * gathered * folds * smoothstep(0.0, 0.12, u);
	vec4 cloth = texture(TEXTURE, vec2(clamp(source_x, 0.0, 1.0), UV.y));
	cloth.rgb *= 1.0 - gathered * (0.10 + 0.10 * folds);
	COLOR = vec4(cloth.rgb, cloth.a * step(0.0, source_x) * step(source_x, 1.0));
}
