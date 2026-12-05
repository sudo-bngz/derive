# Atmosphere: the hour, the sky and the city's lights

Dérive has a day and a night, a sky that changes with them, and cities that
look to the future: towers that reach the clouds, neon signs in Japanese
characters, flying cars above the avenues, steam rising from the streets.

![The tower district at night](night-towers.jpg)

This runs in Godot 4.7.2 in desktop mode. It has not been tried on a headset.

## The hour

`scripts/sky.gd` keeps the clock. A whole day lasts 24 minutes of play by
default, and the game starts at the hour it is where you are.

| Setting (on the `Main` node) | Meaning |
|------------------------------|---------|
| `start_hour` | Hour at which the game starts, 0 to 24. -1 (default): your computer's or headset's clock |
| `day_minutes` | Minutes of play for a day and a night. 0 stops the clock |

On a computer, hold `T` to run the clock at one hour per second. There is no
control for this in the headset yet.

The sun rises in the east at 6, is highest (55 degrees) at noon and sets at
18. The moon is always full and keeps opposite the sun. One directional
light serves for both: the sun while it is up, then the moon, much weaker
and blue.

## The sky

The sky is a dome that follows the viewer, drawn by `shaders/sky.gdshader`:

- a gradient from the haze at the horizon to the colour overhead, both set by
  the hour (grey-blue by day, orange then violet at dusk and dawn, nearly
  black at night)
- the sun, with its glare, and the moon, with its seas
- stars at night, twinkling
- two layers of clouds sliding over each other; how much of the sky they
  cover drifts over the hours

It is a mesh of our own, not the engine's sky, so the engine has nothing to
recompute when the sky changes.

![A city seen from the countryside at dusk](dusk-skyline.jpg)

## The haze

Everything outside fades into a haze of the same colour as the horizon. It is
computed in our shaders (`shaders/fog.gdshaderinc`), from four values that
`sky.gd` sets once per frame, with three rules:

1. It thickens with distance and hides the world before the loaded chunks
   end, as before.
2. Near a city it is closer and thicker, brown by day; at night it glows
   with the city's lights.
3. The sky has a ceiling, between 520 and 840 m: whatever rises into it
   fades into the clouds. The tallest towers lose their tops there.

Two exceptions make a city visible from far away: what stands above 200 m
keeps a faint outline however distant, and lights carry farther than
surfaces.

## A darker picture

- All ground, trees and buildings are drawn with less colour and less light
  (`saturation` and `brightness` in `shaders/props.gdshader`).
- Walls are concrete and dark steel, asphalt is nearly black
  (`TOWN_WALLS`, `TOWER_COLORS` in `world_gen.gd`, constants at the top of
  `town.gd`).
- The light is weaker and the ambient light darker than in earlier versions.

## Light without lamps

No light source is computed besides the sun or moon. Things that glow are
drawn brighter than the light would make them, and the alpha of a vertex
colour says how (`props.gd`):

| Alpha | Meaning | Used for |
|-------|---------|----------|
| 1 | An ordinary surface | Nearly everything |
| 0.75 | Glows at night | Street lamps, headlights, traffic lights |
| 0.5 | A window: dark glass by day, lit at night | About a third of the windows of a street, shop windows, village houses |
| 0 | Neon: always glowing | Lines of light on towers, beacons, sign edges, flying cars' lights |

At night a city also raises the ambient light around you, which stands in for
its street lamps. Lamps do not light the ground under them.

## Rooms behind the windows

![Windows of every colour, some with blinds](night-rooms.jpg)

Every window is a room with its own life (`shaders/rooms.gdshaderinc`):

- **On and off.** Each window has its own clock, from 25 seconds to two
  minutes: at each tick the light may go on or off, so across a tower
  there is always someone coming home or leaving. About 10 % of the rooms
  are lit by day and 40 % at night, more in busy towers. A light that has
  just come on stutters for a moment, like a tube starting.
- **Colours.** A bulb (orange), a warm ceiling light, fluorescent tubes
  (blue-white), a television whose light jumps with its pictures, and one
  room in four in colour: red curtains, pink, violet, green or cyan lamps.
  Each room has its own brightness.
- **Inside**, seen from close: the pool of light around the lamp, blinds in
  one room in five, a curtain half drawn in one in six.

The windows of the street fronts of low buildings live the same way. Shop
windows stay lit at night.

## Towers

![Above the tower district at night](night-above.jpg)

- **Giant towers.** In the tower district, a block larger than 1 300 m² is
  usually taken by a single tower, 340 m to about 1 000 m tall, stepping
  back three to five times, with a line of neon up two of its corners, a
  ring of light under each step and a red beacon on its spire. With the
  default seed the start city has 13.
- **Other towers** are taller than before, up to about 130 floors.
- **Their faces are drawn, not built.** A wall of a tower is two triangles;
  the windows are painted by `shaders/lights.gdshader` from the position on
  the wall, about 40 % of them lit at night and 10 % by day. A tower costs
  the same whatever its height. Low buildings far from you are drawn the
  same way, so a distant street has lights too.
- Inside, a giant tower's elevator travels an eighth of the building at a
  time, so the top floor is eight rides away.

These faces and the signs are a third surface of each chunk's mesh, so a
chunk in a city costs one more draw call than before.

## Signs

![A side street at night](night-street.jpg)

Signs use the characters of `assets/signs/glyphs.png`, which
`assets/signs/build.py` draws with the Noto Sans CJK font: 64 Japanese
characters, kanji such as 光 (light), 夢 (dream), 龍 (dragon), 茶 (tea), 薬
(medicine) and some katakana, then the capitals, the digits and a few marks.

A sign is in one of two languages. In Japanese it strings a few characters
together by chance, so the name means nothing. In English it says what the
place is: half of the shops (GROCERY, DRUGS, NOODLES, RECORDS, 24H MARKET…,
40 words in `SHOP_WORDS` in `town.gd`) and nearly half of the vertical signs
(HOTEL, BAR, PAWN, OPEN…, `BLADE_WORDS`). The word is drawn by chance: it
does not say what is inside the building.

![A shop with its name in English](english-sign.jpg)

| Sign | Where |
|------|-------|
| Vertical sign standing out from the wall | A third of a city's low buildings |
| Name over the shop, with a line of neon | Most shops in a city |
| Billboard on the roof, two rows | Some buildings, more near the centre |
| Column of giant characters, up to 13 m each | Towers of 16 floors and more; every long side of a giant tower |

Some signs pulse slowly and a few flicker. Small towns and villages have
none.

## Advertisements

![A screen on a giant tower](night-screen.jpg)

Whole faces of towers are screens: half of the long sides of the giant
towers, from above the lobby to the first step (a face can be 80 m wide and
300 m tall), and the front of some towers of 30 floors and more. A face is
much taller than a film, so it shows several, one above the other,
alternating the two films, each stretched to at most 1.6 times its height. There are two films, both made with alea
(`assets/ads/*.alea`), eight seconds each, looping:

| Film | What it sells |
|------|---------------|
| `ubik.alea` | UBIK, the spray from Philip K. Dick's novel: the can and its cloud, "in every home", a halo. The slogans are ours, not the book's |
| `orbital.alea` | Orbital Lines, an invented company: a ringed planet and a ship, "leave tonight", a departure board |

alea renders each film as a small video (256 × 144, 8 frames a second);
`assets/ads/build.sh` lays its 64 frames out on one sheet, 8 by 8, and
`shaders/lights.gdshader` shows the frame of the moment. That costs one
texture per film (about 9 MB of video memory each) and no video decoding.
Every seed is another cut of each film.

To add a film: write its `.alea`, add it to `build.sh`, to `ADS` in
`terrain.gd`, a sampler `ad_2` in the shader, and raise the `% 2` in
`banners()` in `town.gd`. The films have no sound.

## In the air and on the ground

- **Flying cars** follow lanes above each avenue of a city, at four heights
  from 36 to about 225 m, in both directions, faster in the higher lanes.
  Like the cars on the ground, their position depends only on the clock.
  Up to 360 are drawn, within 420 m, in one draw call.
- **Steam** rises from about a third of the manhole covers of a city: five
  soft puffs each, within 75 m of you, in one draw call.

Limits: flying cars appear and vanish at the ends of an avenue, pass through
each other where avenues cross a place (at different heights), and cannot be
boarded. Nothing of this makes a sound yet.

## A city from far away

Chunks end 640 m from you, but `scripts/skyline.gd` keeps one small mesh per
city within 6.5 km, holding only its towers taller than 150 m. Each is a
little thinner than the real tower, which hides it once loaded.

## Cost

Measured in desktop mode at the default view distance, in the start city:

| View | Triangles | Draw calls |
|------|-----------|------------|
| On an avenue | about 190 000 | 358 |
| Above the tower district, facing a screen | about 166 000 | 326 |

Draw calls rose with the third surface (358 on an avenue against 270
before it), and triangles with the shaped cars (190 000 against 156 000). None of this has been measured on a Quest 2. If it is too
much there, lower `view_radius` first.

## A note on colours

The Compatibility renderer, which Dérive uses, works with colours as they
look on screen. The shaders here rely on that and check `OUTPUT_IS_SRGB`
where they read vertex colours. Under another renderer the colours passed
from `sky.gd` would need converting.

## Tuning

| To change | Edit |
|-----------|------|
| Length of the day, starting hour | `day_minutes`, `start_hour` on the `Main` node |
| Sky and haze colours | The constants at the top of `sky.gd` |
| How dark and how grey the picture is | `brightness`, `saturation` in `props.gdshader` and `lights.gdshader` |
| Height of the cloud ceiling | `CEILING_FROM`, `CEILING_TO` in `sky.gd` |
| Height of the giant towers | `dress_building()` in `world_gen.gd` |
| How many blocks get a giant tower | The test before `_fill_mega()` in `town_plan.gd` |
| Share of lit windows | `share` in `lights.gdshader`, `_pane()` in `town.gd` |
| Neon colours | `NEON_COLORS` in `world_gen.gd` |
| Characters on the signs | `GLYPHS` in `assets/signs/build.py`, then run it |
| How many signs | `dress_building()` in `world_gen.gd` |
| Flying traffic | `FLY_*` at the top of `town_life.gd` |
| Steam | `PUFFS`, `STEAM_RANGE` in `town_life.gd`, `manholes()` in `town_plan.gd` |
