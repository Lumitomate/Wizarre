shader_type canvas_item;

// Ligne d'occlusion de la machine : tout ce que le réceptacle dessine
// SOUS cette hauteur — en VRAIES coordonnées monde, calculées ici même
// via MODEL_MATRIX (indépendant des échelles des parents) — est effacé.
// Le réceptacle s'enfonce visuellement dans la machine quand il
// descend, en émerge quand il monte. La cabine règle ligne_y à la
// hauteur du repère LigneMachine. Défaut hors cabine : jamais coupé.
uniform float ligne_y = 99999.0;

varying vec2 pos_monde;

void vertex() {
	pos_monde = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	if (pos_monde.y > ligne_y) {
		discard;
	}
}
