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

These references inform design research. They are not Roblox API documentation or proof that this implementation reproduces the original game's internals.

**Official Nintendo manuals**
- [Metroid Prime manual (Nintendo GameCube)](https://csassets.nintendo.com/noaext/image/private/t_KA_PDF/GCN_Metroid_Prime?_a=DATC1RAAZAA0)
- [Metroid Prime Trilogy manual (Nintendo Wii)](https://m1.nintendo.net/docvc/RVL/EUR/R3MP/R3MP_E.pdf)

**Additional historical/developer reference**
- [Metroid development stories](https://threewave.com/metroid-stories), a developer-story archive rather than formal API documentation.

The original research references are retained for traceability:
- [Metroid Prime manual archive](https://www.gamesdatabase.org/Media/SYSTEM/Nintendo_GameCube/manual/Formated/Metroid_Prime_-_2002_-_Nintendo.pdf)
- [Metroid Prime Trilogy manual archive](https://metroiddatabase.com/old_site/mp3/mpt_manual.pdf)

## Validation

GitHub Actions parses every Luau source file and runs the repository's standalone behavioral tests. It does not execute Roblox engine behavior in Studio. Roblox-aware strict analysis and engine-backed integration still require the appropriate Roblox tooling.

## Development rules

The following workflow rules are retained from the original project README:

1. Before presenting a project, conduct a search for relevant information, especially reviewing official documents, related archives, and community discussions. Gathering this information will be beneficial for development.
2. The repository comes first; constantly monitor the files for accuracy, rather than assuming previous versions are the source of truth.
3. Suggest feasible ideas before starting. No revisions will be made without approval.
4. Keep evidence, official documents, repository facts, player reviews, and developer decisions separate. Do not mix them together.

The original note about translation is retained in spirit: wording may be revised for clarity, but the workflow requirements above are preserved.
