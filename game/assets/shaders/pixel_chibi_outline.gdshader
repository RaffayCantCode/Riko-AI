shader_type canvas_item;

// Renders the 3D chibi SubViewport with crisp pixel-art edges, a 1px warm-espresso outline,
// and an optional cozy golden hover-highlight rim indicating Riko can be picked up!

uniform vec4 outline_color : source_color = vec4(0.169, 0.118, 0.110, 1.0);
uniform vec4 hover_color : source_color = vec4(1.0, 0.93, 0.62, 1.0);
uniform float hover_amount : hint_range(0.0, 1.0) = 0.0;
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
		} else if (hover_amount > 0.02) {
			// Crisp outer golden-cream hover rim right outside his dark outline (never ruins his look!)
			vec2 h = px * 3.1;
			float hn = texture(TEXTURE, UV + vec2(0.0, -h.y)).a;
			float hs = texture(TEXTURE, UV + vec2(0.0,  h.y)).a;
			float he = texture(TEXTURE, UV + vec2( h.x, 0.0)).a;
			float hw = texture(TEXTURE, UV + vec2(-h.x, 0.0)).a;
			float hne = texture(TEXTURE, UV + vec2( h.x * 0.75, -h.y * 0.75)).a;
			float hnw = texture(TEXTURE, UV + vec2(-h.x * 0.75, -h.y * 0.75)).a;
			float hse = texture(TEXTURE, UV + vec2( h.x * 0.75,  h.y * 0.75)).a;
			float hsw = texture(TEXTURE, UV + vec2(-h.x * 0.75,  h.y * 0.75)).a;
			if (hn >= alpha_threshold || hs >= alpha_threshold || he >= alpha_threshold || hw >= alpha_threshold
				|| hne >= alpha_threshold || hnw >= alpha_threshold || hse >= alpha_threshold || hsw >= alpha_threshold) {
				COLOR = vec4(hover_color.rgb, hover_amount * 0.92);
			} else {
				COLOR = vec4(0.0);
			}
		} else {
			COLOR = vec4(0.0);
		}
	}
}
