# Fish Racer: a low-poly aquarium

Design an aquarium in the browser: choose a tank, place rocks, wood and plants,
add fish, and swim through it as any fish. Made with Godot 4.7 and GDScript
(Compatibility renderer, so it runs on WebGL 2).

## Run it

Open the folder in Godot 4.7 and press Play, or from a terminal:

    godot --path .

Press **H** in the game for every control.

## Build for the web

The Web export needs the **standard** Godot 4.7.2 (not the .NET build, which
can't export to the web) with its export templates installed
(Editor → Manage Export Templates → Download).

    godot --headless --path . --export-release "Web" build/web/index.html

The preset is single-threaded, so the game runs from any static web host
without special server headers. To try it locally:

    python3 -m http.server --directory build/web 8000

then open http://localhost:8000. Saves and settings are kept in the
browser (IndexedDB).

## Sample tanks

The six tanks under Open → Sample tanks live in `data/samples/*.json`, in the
normal save format. They're made by `tools/make_samples.gd`; to rebuild them
after changing the catalog:

    godot --path . --fixed-fps 60 -s res://tools/make_samples.gd

It runs in a window (decorations need real physics to check they fit) and
gives the same files every time.

## Where things are

| Folder | What's in it |
|---|---|
| `data/fish`, `data/decor` | One resource per fish species and decoration, with their color forms |
| `data/catalog.tres` | What the build bar offers, in order |
| `scripts/tank` | The tank, built in code from its size |
| `scripts/fish` | Fish meshes, looks and swimming behaviour |
| `scripts/decor` | Decoration meshes and placement |
| `scripts/build`, `scripts/ui` | Build tools, undo, and the interface |
| `scripts/fish_view` | Swimming as a fish |
| `scripts/audio` | Sounds, all generated in code |
| `scripts/save`, `scripts/settings` | Saves (`user://aquariums`) and settings (`user://settings.cfg`) |
| `shaders` | Water, caustics, swimming, plant sway and patterns |
