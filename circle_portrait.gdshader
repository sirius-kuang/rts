shader_type canvas_item;

// 只做一件事：把方形贴图裁成正圆，并在透明处垫一层底色。
// 圆框（描边）不在这里画 —— 由 garrison_icon.tscn 的 Line2D 负责。

uniform vec4 bg_color : source_color = vec4(0.30, 0.36, 0.33, 1.0);

void fragment() {
	// 圆外丢弃，硬切边，符合像素风
	if (length(UV - vec2(0.5)) > 0.5) {
		discard;
	}

	vec4 tex = texture(TEXTURE, UV);
	COLOR = mix(vec4(bg_color.rgb, 1.0), vec4(tex.rgb, 1.0), tex.a);
}
