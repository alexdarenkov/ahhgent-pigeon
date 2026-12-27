shader_type spatial;
render_mode unshaded, cull_front, shadows_disabled;
uniform float thickness = 0.024;
void vertex() {
	vec3 world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	VERTEX += inverse(mat3(MODEL_MATRIX)) * world_normal * thickness;
}
void fragment() {
	ALBEDO = vec3(1.0, 0.008, 0.015);
	EMISSION = vec3(3.0, 0.0, 0.0);
}
