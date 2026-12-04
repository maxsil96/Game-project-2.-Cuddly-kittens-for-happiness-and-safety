extends RefCounted
## Immutable assets retained by the application controller across navigation.
## Standalone instruments may own a local instance; no node references or
## script-static state. Mutable commands, animation buffers and controls stay local.
var particle_quads: Dictionary = {}
var particle_textures: Dictionary = {}
var service_hit_styles: Dictionary = {}
var service_gauge_mask: ImageTexture

# COMMS logical geometry is independent of layout and palette. Compact styles
# are palette-specific. Source-style entries retain only the current source
# and its compact copy per palette/state, not an unbounded theme history.
var comms_fitted_art: Dictionary = {}
var comms_anchors: Dictionary = {}
var comms_regions: Dictionary = {}
var comms_paths: Dictionary = {}
var comms_hatches: Dictionary = {}
var comms_styles: Dictionary = {}
var comms_source_styles: Dictionary = {}

# Fixed Logistics MAIN paths, rails, marks, highlight edges and fitted art.
# Geometry containers are read-only; styles are bounded by palette/state.
var logistics_geometry: Dictionary = {}
var logistics_hit_styles: Dictionary = {}

# DATA native selection and scrollbar style variants; no record data or view state.
var data_styles: Dictionary = {}
