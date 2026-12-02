# Setting brief

## Status

This is the current working setting for the bunker game, not a finalized lore bible or a specification of gameplay systems. Details can develop organically. The fundamental creative constraints remain in [DESIGN_PRINCIPLES.md](DESIGN_PRINCIPLES.md).

## World and opening situation

The game takes place in an alternate-history 2020s, at a remote and inhospitable inland site in East Antarctica. The site and reference coordinates below are the agreed working setting. The institutional ownership and wider political circumstances remain deliberately unspecified. The setting is not conceived as post-apocalyptic.

The player is the lone professional operator of a largely autonomous research station and scientific repository. They are stationed there as part of their job. The game begins several days after communications with the outside world have been cut. An unclear external threat exists, may grow in severity and may attempt to enter the facility. Its nature, origin and relationship to the communications failure are undecided.

The intended atmosphere is one of isolation, uncertainty and mounting pressure, rather than immediate catastrophe.

## Meridian site and surrounding terrain

Meridian occupies a fictional inland site in Dronning Maud Land, in the vicinity of the Sør Rondane mountain region. Working simulation coordinates are 72.200° S, 21.500° E, with a nominal antenna reference elevation of 1,400 m above mean sea level. These are scenario-design inputs, not a surveyed real building site or a claim about the terrain at that exact point. No connection to an actual research station or national ownership is implied.

The facility stands on a broad, exposed bedrock bench at the edge of an ice-covered upland. Open snowfields and descending ice extend northward; a substantial rocky ridge/nunatak complex rises to the southeast and south, with lower ridges toward the southwest and east. A local ridge relief of roughly 1,000–1,400 m at several kilometres distance makes elevated blocked horizon sectors plausible. The silhouette, distances and relief are conceptual; no physical 3D terrain, elevation map, movement system or surveyed horizon is required. The implemented directional antenna horizon mask constrains satellite contact geometry and is displayed on the sky plot; see [COMMUNICATIONS_SYSTEM.md](COMMUNICATIONS_SYSTEM.md#orbital-constellation-and-contact-model) for the orbital model. Terrain does not currently drive power, weather or movement mechanics; do not introduce unrelated terrain mechanics during communications development.

Real-world visual/geographical inspiration: [Princess Elisabeth Antarctica station](https://www.antarcticstation.org/station), a research station anchored on a granite nunatak in Dronning Maud Land, and [the Sør Rondane regional study](https://acp.copernicus.org/articles/19/275/2019/acp-19-275-2019.html), describing peaks up to approximately 3,300 m. The fictional station is not a reconstruction of either site.

A southern hemisphere site changes seasonal sunlight: the existing February scenario epoch is austral summer. Current provisional irradiance/weather inputs remain unchanged until the shared environment and electrical design are deliberately revisited. Do not silently substitute an Antarctic daylight or climate model, shift the scenario date, or make the station clock a geographic time-zone calculation.

## Facility and operator

The bunker is a substantial but not enormous, predominantly above-ground structure. Its heavily fortified construction is motivated partly by protection from extreme Antarctic weather and partly by the need to safeguard its scientific contents, in the spirit of the Svalbard Global Seed Vault. It is a legitimate scientific facility, not inherently a conspiratorial or sinister institution. The exact research and materials kept in the repository are not yet defined.

The operator occupies a relatively comfortable habitat pod in the innermost part of the facility. From there, they interact with the bunker and its systems through a unified equipment interface, consistent with the diegetic interaction and lone-operator principles. The station's normal operations are largely autonomous; the precise balance of supervision and manual intervention remains to be designed.

Meridian is provisioned for years, potentially decades, of isolation, with extensive strategic material reserves and automated warehousing, workshops and solid-material reclamation infrastructure. The precise installed machinery and servicing methods remain undecided. Strategic supply depletion is outside the intended gameplay abstraction; see [LOGISTICS_SYSTEM.md](LOGISTICS_SYSTEM.md#resource-philosophy--station-wide).

## Spatial concept (provisional)

The facility is conceived as a succession of layers, progressing from the exterior toward the protected habitat:

1. Outer perimeter wall
2. Fortification
3. Research
4. Maintenance and technical infrastructure
5. Storage
6. Habitat core

This is an initial spatial hierarchy, not a final floor plan. The number, order, dimensions and physical arrangement of zones, as well as their equipment and connections, remain open.

The station's full defensive capabilities need not be apparent or accessible to the operator at the beginning. A possible later development is the discovery or availability of sentry guns or other defensive equipment. The justification, availability and gameplay behavior of such systems are not yet established. Their presence should not require reframing the facility as a secret military installation or conspiracy.

## Visual and technological direction

Modern capabilities with an alternate technological lineage rooted in 1980s Cold War cassette futurism. The visual reference supplied by the owner depicts a stark, monolithic structure with tall, dark, largely unbroken exterior surfaces, standing in a bleak snow-covered landscape and obscured by polar fog. It is a reference for atmosphere, scale and exterior character, not an approved architectural blueprint.

The station should feel like a hardened scientific outpost rather than an overtly militarized base at the outset. The contrast between the exposed, inhospitable exterior and the relatively comfortable central habitat is an important part of the concept.

## Open design questions

- Institutional ownership, research mission and repository contents; refine the conceptual terrain if gameplay balancing warrants it.
- Cause of lost communications, nature of the external threat and its development over time.
- Final facility layout, machinery, autonomous routines and operator responsibilities.
- Initial gameplay loop, progression and the justification for any later defensive capabilities.

These are questions for future design discussions, not requirements to resolve before any development can proceed.
