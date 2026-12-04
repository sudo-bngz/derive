# Textures

Everything in Dérive is coloured by vertex; the textures add grain to those
colours. There are eight, all made with alea
(`assets/textures/textures.alea`), all grey, all repeating without a seam.

![Ground, rock, asphalt, paving, concrete, brick, glass, foliage](textures-sheet.jpg)

This runs in Godot 4.7.2 in desktop mode. It has not been tried on a headset.

![A street of an invented city](textures-street.jpg)

## How they are used

A texture is a grey picture laid over a colour as light and shade: middle
grey leaves the colour as it is. So the palette, the hour of the day and the
tint of each building stay what they were, and one brick picture serves
walls of every colour.

Nothing in the world has texture coordinates. A picture is laid out from
the position in the world: seen from above on what is flat, from the side on
what stands (`shaders/detail.gdshaderinc`). Each repeats every 2, 4 or 8 m.

| Texture | Where | Repeats every |
|---------|-------|---------------|
| Ground | The land, where it is not steep; lawns | 8 m (4 m on lawns) |
| Rock | The land where it is steep | 8 m |
| Asphalt | Flat surfaces of towns that are dark: streets, flat roofs | 4 m |
| Paving | Flat surfaces of towns that are light: sidewalks, places | 4 m (slabs of 1 m) |
| Concrete | Walls | 4 m (panels of 2 m) |
| Brick | Walls painted brick red only (one wall colour in six) | 2 m (courses of 25 cm) |
| Glass | What a wall of glass reflects: slanting bands of sky and cloud | 24 m |
| Foliage | The crowns of trees | 2 m |

Which one a surface gets is decided in the shader from its slope and its
colour, because the meshes carry nothing else: a wall is brick when its
colour is warm and light, a flat surface is lawn when it is green. Two marks
in the alpha of a vertex colour override that: foliage, and "no texture"
for cars and people.

The faces of towers and of every building of a real city, whose windows the
shader draws, get the same concrete or brick between their windows.

## Walls of glass

![A wall of glass on the right, concrete on the left](glass-wall.jpg)

Many buildings are modern: three towers in four, and four in ten of the
lower buildings of a city (five floors and more; all those of a real
city). Their walls are glass from floor to ceiling between thin dark
frames, 1.6 m apart. The glass takes the colour of the sky of the hour,
in the slanting bands of the glass texture, and its rooms light up at
night like any window. `is_glass()` in `town.gd` sets the shares.

![A street of Monaco, from the map](textures-real.jpg)

![Open country](textures-country.jpg)

## Making others

```sh
assets/textures/build.sh          # seed 1, the set in the repository
SEED=7 assets/textures/build.sh   # another set: other grain, patches, stains
```

Needs alea and ffmpeg (ffmpeg only stores the pictures as grey). In
`textures.alea`, the function `wrap()` is what makes a field repeat: towards
each edge the field fades into itself seen one canvas further. Brick, paving
and the concrete panels repeat by construction.

After adding or replacing a picture, set `mipmaps/generate=true` in its
`.import` file (or in the editor's Import tab), or it shimmers in the
distance.

## Cost

One or two texture reads per pixel. The seven pictures are 512 × 512 and
take 1.4 MB in the repository.

## Tuning

| To change | Edit |
|-----------|------|
| How strongly the textures show | `detail` in `shaders/detail.gdshaderinc` (0 turns them off) |
| The size of a texture on the ground or a wall | The divisors in `detail.gdshaderinc` and `props.gdshader`. Keep sizes that divide 2048 m |
| Which walls are brick | `wall_detail()` in `detail.gdshaderinc` |
| The pictures themselves | `assets/textures/textures.alea` |

## Limits

- Interiors, water and the sky have no texture.
- The choice between brick and concrete, or paving and asphalt, follows the
  colour: a pale roof gets paving slabs.
- A wall of glass reflects the sky's colour, not what stands in front of it.
- Road markings and signs take the texture of what they are on.
- A texture that repeats every few metres shows its repetition from above.
