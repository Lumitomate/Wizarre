shader_type canvas_item;
render_mode world_vertex_coords;

// Ligne d'occlusion de la machine : tout ce que le réceptacle dessine
// SOUS cette hauteur (coordonnées monde) est effacé — il s'enfonce
// visuellement dans la machine quand il descend, et en émerge quand il
// monte. La ligne est réglée par la cabine (hauteur du rebord de la
// machine, réglable dans l'inspector de la cabine). Valeur par défaut
// hors cabine : jamais coupé (99999 = rien sous la ligne).
uniform float ligne_y = 99999.0;

void fragment() {
	if (VERTEX.y > ligne_y) {
		discard;
	}
}
