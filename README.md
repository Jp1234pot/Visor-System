# Visor-System

A client-side Roblox visor framework with three modes: **SCAN**, **X-RAY**, and **THERMAL**. Target discovery, mode eligibility, scan execution, visual presentation, and session-local encounter records are separate responsibilities.

## Setup

The repository includes a Rojo project mapping in `default.project.json`.

1. Install [Rojo](https://rojo.space/) and Roblox Studio.
2. Clone this repository.
3. From the repository root, run `rojo serve default.project.json`.
4. Connect the Rojo Studio plugin to the running server.
5. Confirm that `VisorSystem` appears under `StarterPlayer > StarterPlayerScripts`.
6. Press Play and test in first-person. The bootstrap is a LocalScript under `Core`.

See [docs/SETUP.md](docs/SETUP.md) for the exact mapping, target tags, attributes, and validation notes.

## Target registration

Tag a Model, BasePart, Attachment, or supported BillboardGui reference with `VisorTarget`. The target must resolve to a Model containing a BasePart focus part.

Eligibility is explicit:

- SCAN: `Scannable = true`
- X-RAY: `XRayEligible = true`
- THERMAL: `HasHeatSignature = true`

THERMAL gradients require a numeric `HeatLevel` attribute in the range 0 to 1. Without it, the target uses a neutral unmeasured visual state.

During SCAN, a target must remain discovered, eligible, within acquisition range, inside the configured reticle cone, and unobstructed until analysis completes.

## Research references

- [Official Nintendo Metroid Prime manual](https://csassets.nintendo.com/noaext/image/private/t_KA_PDF/GCN_Metroid_Prime?_a=DATC1RAAZAA0)
- [Official Nintendo Metroid Prime Trilogy manual](https://m1.nintendo.net/docvc/RVL/EUR/R3MP/R3MP_E.pdf)
- [Metroid development stories](https://threewave.com/metroid-stories), a developer-story archive rather than formal API documentation.

## Validation

GitHub Actions parses every Luau source file and runs the repository's standalone behavioral tests. It does not execute Roblox engine behavior in Studio. Roblox-aware strict analysis and engine-backed integration still require the appropriate Roblox tooling.

## Development rules

- Treat the repository as the implementation source of truth.
- Keep external references, repository facts, and design decisions distinct.
- Work on feature branches. Do not revise `main` directly.
- Keep all new and modified Luau source under `--!strict`.
