shader_type canvas_item;

// DoorVeil — voile noir plein écran percé d'un trou circulaire, pour
// appuyer visuellement la traversée d'une porte de sortie (cf.
// scripts/door_veil.gd). Le voile est noir partout SAUF dans un disque
// centré sur la porte : en réduisant le rayon du disque, l'écran se
// voile progressivement en gardant la porte visible au centre (focus).
//
// Toutes les grandeurs sont en pixels de viewport (1280x720 de base,
// stretch « canvas_items ») : centre_px et rayon_px sont pilotés chaque
// frame depuis door_veil.gd, taille_ecran_px correspond au ColorRect
// plein écran qui porte ce matériau.

// Centre du trou (position écran de la porte), en pixels viewport.
uniform vec2 centre_px = vec2(640.0, 360.0);

// Rayon actuel du trou : grand (couvre les coins de l'écran) = voile
// invisible, réduit vers RAYON_FINAL = seule la porte reste visible.
uniform float rayon_px = 800.0;

// Largeur du dégradé sur le bord du trou (flou doux du contour).
uniform float adoucissement_px = 24.0;

// Taille du ColorRect porteur (le viewport), en pixels.
uniform vec2 taille_ecran_px = vec2(1280.0, 720.0);

void fragment() {
	float distance_centre = distance(UV * taille_ecran_px, centre_px);
	// 0.0 dans le trou (transparent), 1.0 loin du trou (noir opaque),
	// transition adoucie sur le bord du disque.
	float alpha = smoothstep(
		rayon_px - adoucissement_px,
		rayon_px + adoucissement_px,
		distance_centre
	);
	COLOR = vec4(0.0, 0.0, 0.0, alpha);
}
