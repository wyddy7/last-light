# Last Light

An endless still sea, a dying star that takes half the sky, and a pocket watch that says how long is left. In 4 minutes
it ends. There is nothing else out here.

![The whole ending](media/end.gif)

A small first-person piece in Godot 4.7. No models and no textures: the star, the blast, the clouds, the black hole, the
sea and the watch are all code.

## Run it

Open the folder in Godot 4.7 and press play. The first import takes a moment.

Or run it inside a browser tab, for example the Browser pane of Claude Code (macOS), with
[godot-pane](https://github.com/wyddy7/godot-pane), which is already in `addons/pane`:

```bash
addons/pane/run.sh
```

Then open <http://127.0.0.1:8099>.

| Key | |
|---|---|
| WASD or arrows, Shift | walk on the water, run |
| Mouse | look |
| F or right button | the watch |
| 1 | jump to 17 seconds before the blast end |
| 2 | jump to 17 seconds before the hole end |
| Esc | let the mouse go |

Arguments after `--`: `--life=240` seconds until the end, `--left=20` start that close to it, `--end=blast` or
`--end=hole` which end comes first (the hole by default; they take turns).

## What is in the sky

- **The star** is a ball of matter that the shader walks through, with fire over its edge.
- **The blast** stops, cools and runs back into the point that opens in its middle.
- **The hole** bends every ray (Schwarzschild). Its disc is hotter inside, and brighter on the side that turns toward you.
- **The clouds** are a layer between 600 and 3000 m, lit only by what is in the sky, and dragged toward it.
- **The light** always has one source, and the film has one cut.

The shots and their seconds are the constants at the top of `main.gd`. The sky is in `heavens.gdshaderinc`, and the sea
mirrors the same function.

## Sound

Every sound is made from one recording: 2 black holes merging on 14 September 2015 (GW150914), as heard by LIGO Hanford.
`sound/real.py` builds them again.

This project has made use of data from the Gravitational Wave Open Science Center (gwosc.org), a service of the
LIGO-Virgo-KAGRA collaboration. The recording is
[GW150914_H1_shifted.wav](https://gwosc.org/GW150914data/GW150914_H1_shifted.wav), licensed under
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The files in `sound/` are changed from it: slowed down,
layered, filtered and looped.

The ending was inspired by Outer Wilds.

## License

The code is MIT. The sound files in `sound/` come from the LIGO recording and stay under CC BY 4.0, see above.
