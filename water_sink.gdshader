shader_type canvas_item;

uniform float clip_y = 1000.0;

varying float sprite_y;

void vertex() {
	sprite_y = VERTEX.y;
}

void fragment() {
	if (sprite_y > clip_y) {
		discard;
	}
	COLOR = texture(TEXTURE, UV);
}
