extends RefCounted
## Immutable assets retained by the application controller across navigation.
## Standalone instruments may own a local instance; no node references or
## script-static state. Mutable commands, animation buffers and controls stay local.
var particle_quads: Dictionary = {}
var particle_textures: Dictionary = {}
var service_hit_styles: Dictionary = {}
var service_gauge_mask: ImageTexture
