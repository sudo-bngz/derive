# Sound

Everything you hear is made with [alea](https://github.com/sudo-bngz/alea):
the sound files are renders of the `.alea` works in `assets/audio/`, and the
game only plays and mixes them.

The sounds were checked by measurement (levels, lengths, spectrum, loops), not
by ear. Expect to retune them: that is what the `.alea` files are for.

## What plays

| Sound | When |
|-------|------|
| Countryside (wind, birds) | Outdoors, away from towns; the wind grows with altitude |
| City (far traffic, a hum) | In and near a town; fades 200 m from its edge, and from high up |
| Lake shore (small waves) | When there is water within about 30 m |
| Indoors (ventilation) | Inside a building |
| Footsteps | Every 1.5 m walked (2.6 m running): on grass, on a hard floor (streets, roads) or indoors. Four takes of each, with small changes of pitch |
| Whoosh | Going through a door or changing floor |
| Music | A piece of about four and a half minutes, then 15 to 45 seconds of silence, then another: a city piece in town, a country piece elsewhere. Quieter indoors |

Nothing is positional: ambiences and music are plain stereo.

On the `Main` node, `sound_volume` sets the overall level and `music_volume`
the music alone (0 turns it off).

## The alea works

| File | Renders |
|------|---------|
| `sounds.alea` | Three footsteps and the whoosh (synths: noise through filters, a sine thud, percussive envelopes), then the four ambiences (alea's `texture` layers for wind and waves, drones of filtered noise for traffic and ventilation, a chirping synth on a random pattern for birds) |
| `music-country.alea` | Ambient music with no pulse, in the manner of Brian Eno's quiet records, in a major, lydian, mixolydian or dorian mode: a soft pad through four long chords played three times, single notes on three lines of different densities (a soft piano-like synth with a five to eight second decay, and a few glass notes), a faint choir, a low tone that takes nine seconds to arrive |
| `music-city.alea` | The same idea, darker, in a minor, dorian or phrygian mode: a wide pad of slow brass (three saws behind a filter that takes seven seconds to open), a swelling bass tone, glass notes far apart with long echoes, a few low bells, a little wind |

Every seed is another edition: the same work drawn again. The game ships
four editions of each footstep, one of each ambience, two country pieces and
two city pieces (about 11 MB of music).

## Making them again

```sh
assets/audio/build.sh
```

It needs `alea` on the PATH, `python3` with numpy and scipy, and `ffmpeg`.
The script runs alea for each seed, then `build.py`:

- trims and levels the short sounds, and saves them as mono WAV;
- folds the last three seconds of each ambience over its start, so it loops
  without a click, and saves it as Ogg Vorbis;
- fades the music at both ends and saves it as Ogg Vorbis.

To change a sound, edit its `.alea` work or the seeds in `build.sh`, run the
script, and reopen the project so Godot imports the new files. To add music,
add seeds: the game plays every `music_country_N.ogg` and `music_city_N.ogg`
it finds, for N from 1 to 8.

One thing to know when writing one-shot sounds in alea: `render sound` lasts
at least half a second, and a note placed exactly at `t: 0` loses its attack.
`sounds.alea` places its single hit a little later and `build.py` trims the
silence.

## In the game

`scripts/audio.gd`. Every 0.3 s it works out how loud each ambience should
be from where the player is, and the levels glide there. Footsteps count the
distance walked on the ground and pick the surface from the world generator.

Checked in Godot with simulated walking: 4 ambiences playing, the right one
loud in the city, in the country and indoors; footsteps on the right surface
at the expected rate, none while flying; music starts.

## Limits

- No sound for cars or passers-by, and nothing comes from a direction.
- One edition of each ambience: a 20 to 28 second loop.
- Music does not follow what happens; it only knows town from country.
