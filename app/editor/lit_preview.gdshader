// Lit preview for parts: same lighting model as Pixel Art Lighter (point light with height,
// 1/(1+(d/r)^2) falloff, light mask scales direct light), computed in linear colour.
// Normal maps: green = up. The normal is rotated with the part, so bones can turn it.
shader_type canvas_item;

uniform sampler2D normal_tex : filter_nearest;
uniform sampler2D mask_tex : filter_nearest;
uniform bool has_normal = false;
uniform bool has_mask = false;
uniform vec2 light_pos = vec2(0.0, -40.0);
uniform float light_height = 25.0;
uniform float falloff = 70.0;
uniform float power = 2.5;
uniform float ambient = 0.15;
uniform float mask_mix = 1.0;
uniform vec3 light_color : source_color = vec3(1.0);
uniform int view = 0; // 0 lit, 1 albedo, 2 normal, 3 mask

varying vec2 world_pos;
varying vec2 axis_x;
varying vec2 axis_y;

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}
vec3 to_srgb(vec3 c) {
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	axis_x = normalize(MODEL_MATRIX[0].xy);
	axis_y = normalize(MODEL_MATRIX[1].xy);
}

void fragment() {
	vec4 albedo = texture(TEXTURE, UV);
	vec3 nmap = has_normal ? texture(normal_tex, UV).rgb : vec3(0.5, 0.5, 1.0);
	float mask = has_mask ? dot(texture(mask_tex, UV).rgb, vec3(0.2126, 0.7152, 0.0722)) : 1.0;
	if (view == 1) {
		COLOR = albedo;
	} else if (view == 2) {
		COLOR = vec4(nmap, albedo.a);
	} else if (view == 3) {
		COLOR = vec4(vec3(mask), albedo.a);
	} else {
		vec3 n = normalize(nmap * 2.0 - 1.0);
		// image right = axis_x, image up = -axis_y (canvas y grows down); express in "x right, y up"
		vec2 w = axis_x * n.x - axis_y * n.y;
		vec3 nw = vec3(w.x, -w.y, n.z);
		vec3 to_light = vec3(light_pos.x - world_pos.x, world_pos.y - light_pos.y, light_height);
		float d = max(length(to_light), 0.000001);
		float diffuse = max(0.0, dot(nw, to_light) / d);
		float atten = 1.0 / (1.0 + pow(d / max(falloff, 0.000001), 2.0));
		float direct = power * diffuse * atten * (1.0 - mask_mix + mask_mix * mask);
		vec3 lit = to_linear(albedo.rgb) * (ambient + direct * light_color);
		COLOR = vec4(clamp(to_srgb(clamp(lit, 0.0, 1.0)), 0.0, 1.0), albedo.a);
	}
}
