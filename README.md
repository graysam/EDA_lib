EDA Library
===========

A tidy, part-centric library for KiCad 9+ and Autodesk Fusion models. Parts live under `parts/<base-part-number>/`, with optional per-variant folders where packages or temps diverge.

Layout
------
- `parts/<PN>/metadata.json` — structured EE metadata and cross-refs.
- `parts/<PN>/symbols/kicad/<PN>.kicad_sym` — KiCad symbol file for the part (can hold multiple units).
- `parts/<PN>/footprints/kicad/<VARIANT>/*.kicad_mod` — KiCad footprints per variant/package (`<VARIANT>` like `LM555CN`, `LM555CM`).
- `parts/<PN>/models/fusion/<VARIANT>/*.step` — Fusion / mechanical models per variant.
- `parts/<PN>/datasheets/*.pdf` — Datasheets or app notes.
- `kicad/symbols/` — optional shared or generated symbol libs.
- `kicad/footprints/` — optional shared or generated footprint libs.
- `kicad/3dmodels/` — shared 3D models for KiCad.
- `fusion/models/` — shared models for Fusion.
- `tools/` — automation scripts (ingest/import, etc.).
- `templates/` — starter files (metadata stubs, etc.).

Variant naming
--------------
- Base folder: core part number (e.g., `LM555`).
- Variant folders: exact orderable codes when packages/temps change (e.g., `LM555CN`, `LM555CM`, `LM555CMMX`).
- If several variants share one footprint, keep the footprint in the most specific shared folder (e.g., `SOIC-8` under `footprints/kicad/`) and reference it in `metadata.json`.

Metadata stub
-------------
Copy `templates/metadata.example.json` into your part folder and fill in fields. The `variant_map` lets you track which symbol/footprint/model belongs to which orderable code.

GitHub
------
- Repo not yet pushed (credentials needed). To publish:  
  1) `cd EDA_lib`  
  2) `git init`  
  3) `git add . && git commit -m "Initial layout and ingest tooling"`  
  4) `git remote add origin https://github.com/<you>/EDA_lib.git`  
  5) `git push -u origin main`

Ingestion script
----------------
`tools/import_asset.ps1` interactively files downloaded symbols/footprints/models/datasheets into the structure and registers symbol/footprint libs in your KiCad 9+ global tables. Run from anywhere:

```
pwsh -File tools/import_asset.ps1
```

What it does (per import):
- Lets you point at a folder or zip of EDA assets.
- Prompts for friendly name and part base (defaults to file/folder name).
- Copies assets into `parts/<PN>/...` with sensible defaults.
- Adds/updates KiCad `sym-lib-table` and `fp-lib-table` to point at the part’s symbol file and footprint folder.
- Leaves a filled-out `metadata.json` stub you can extend.

Notes
-----
- Designed for KiCad 9+; KiCad config is read from `%APPDATA%\\kicad\\<version>`.
- No network calls are made; Octopart/SnapMagic hooks can be added later in `tools/`.
