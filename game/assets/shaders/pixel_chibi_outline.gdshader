shader_type canvas_item;

// Renders the 3D chibi SubViewport with crisp pixel-art edges and a 1px warm-espresso outline
// so the 3D character blends naturally into the cozy 2D pixel-art room.

uniform vec4 outline_color : source_color = vec4(0.169, 0.118, 0.110, 1.0);
uniform float alpha_threshold : hint_range(0.1, 0.9) = 0.45;
uniform float color_steps : hint_range(6.0, 32.0) = 14.0;

void fragment() {
	vec2 px = TEXTURE_PIXEL_SIZE;
	vec4 c = texture(TEXTURE, UV);

	if (c.a >= alpha_threshold) {
		// Subtle color quantization to harmonize 3D shading with 2D pixel art
		vec3 quant = floor(c.rgb * color_steps + 0.5) / color_steps;
		COLOR = vec4(mix(c.rgb, quant, 0.55), 1.0);
	} else {
		// Crisp 2px warm-espresso outline at 104x104 (= 1px in world pixel space!)
		vec2 o = px * 1.5;
		float n = texture(TEXTURE, UV + vec2(0.0, -o.y)).a;
		float s = texture(TEXTURE, UV + vec2(0.0,  o.y)).a;
		float e = texture(TEXTURE, UV + vec2( o.x, 0.0)).a;
		float w = texture(TEXTURE, UV + vec2(-o.x, 0.0)).a;
		if (n >= alpha_threshold || s >= alpha_threshold || e >= alpha_threshold || w >= alpha_threshold) {
			COLOR = outline_color;
		} else {
			COLOR = vec4(0.0);
		}
	}
}
