// For full-screen containers whose picture is empty or completely covered: collapses the quad so
// no pixel is shaded, while the node stays visible and keeps receiving input.
shader_type canvas_item;
render_mode unshaded;

void vertex() {
	VERTEX = vec2(0.0);
}
