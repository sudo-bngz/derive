# Interiors and the map

## Going inside

Every building of a town or city, and every village house, can be entered.
Walk into its street door: the view fades, and you are inside.

![The concourse of a shopping mall](interior-mall.jpg)

Each floor is a small level generated from the building's position and the
floor number, so a building always has the same rooms when you come back.
Floors are generated when you reach them; a 48-floor tower costs nothing
until you ride its elevator.

| Building | Floors contain |
|----------|----------------|
| Low building | Flats: living rooms, bedrooms, kitchens, bathrooms |
| Low building with a shop front | A shop on the ground floor, flats above |
| Tower | Offices: desks, meeting rooms, break rooms, storage |
| About a third of towers | A shopping mall on the first three floors, offices above |
| Factory hall, warehouse | A shop floor with machines and a conveyor, storage, an office, a break room |
| Village house | One small flat |

![A kitchen in a flat](interior-flat.jpg)

### Getting around

- **Stairs** at the east end of the corridor go up (green pad), at the west
  end they go down (orange pad). Step on a pad to change floor.
- In **towers** the pads are elevators and travel five floors at a time.
- The **EXIT** door, on the ground floor, takes you back to the street where
  you came in.
- A sign in the corridor says what the floor is and its number.

Walls and large furniture block you. You cannot fly indoors.

### How it works

`scripts/interior.gd` builds a floor on a grid of 3 m cells:

1. A corridor runs east-west (in a shop it is the whole sales floor, in a
   mall a wide concourse). On the ground floor a hall links it to the street
   door.
2. The strips north and south of the corridor are cut into rooms two to four
   cells wide, each with a door onto the corridor.
3. Walls are put on every cell edge between two different rooms, with a gap
   at doors, plus skirting, door frames, windows on outside walls and
   ceiling lights.
4. Each room is furnished according to its type. Furniture is never placed
   in front of a door.

The result is one mesh (one draw call, 700 to 7 200 triangles), a list of
rectangles that block the player, and the pads and doors that take the
player somewhere.

`scripts/interiors.gd` handles the visit. The inside is not built within the
building's walls: it is a separate place 300 m under the street, shown while
the terrain, the water and the town's traffic are hidden. That keeps the
city's geometry simple and lets a floor be larger than the building's
footprint, like a dungeon. Light, fog and background are switched to an
indoor setting and restored on the way out.

Checked in Godot on 8 360 floors from 2 090 buildings: every street door is
detected, every room and every pad can be reached on foot, and the slowest
floor takes 16 ms to build (during the fade).

### Limits

- A floor does not match the building's outside shape or size, and windows
  show a flat light instead of the view.
- No doors that open, no people indoors, nothing to pick up.
- All floors of one kind share the same layout rules; only sizes, room types
  and furniture vary.

## The map

![The map, in the city](map.jpg)

A panel showing 4 km by 4 km around you, north up, with a 1 km grid:
relief and snow, lakes, forests, country roads, villages (red squares),
towns (grey blocks) and cities (streets, parks in green, industry in brown, the towers in a
darker tone). A red arrow shows where you are and where you look, and your
coordinates are written underneath.

| | Show / hide the map |
|---|---|
| Headset | B on the right controller, or X / Y on the left. The map sits above your left hand, like a phone |
| Computer | `M` (the key printed M on your keyboard) or `Tab` |

The picture is drawn from the world generator on a background thread (about
a second) and drawn again when you are more than 900 m from its centre.
Indoors, the arrow stays on the building you are in.

Code: `scripts/map.gd`. `SPAN` sets the area covered, `PIXELS` the
resolution.
