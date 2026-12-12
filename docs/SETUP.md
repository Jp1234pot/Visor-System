# Studio setup

## Rojo mapping

The root `default.project.json` maps `src/VisorSystem` into:

```text
StarterPlayer
└── StarterPlayerScripts
    └── VisorSystem
        ├── Core
        │   └── SystemBootstrap.client (LocalScript)
        ├── HUD
        ├── Shared
        └── Targeting
```

Rojo maps `.client.luau` files to LocalScripts and ordinary `.luau` files to ModuleScripts. Preserve the source folder structure because modules resolve dependencies relative to their script hierarchy.

## Target registration

Add the CollectionService tag `VisorTarget` to a Model or supported target reference. The system resolves tagged descendants to a Model and a preferred focus BasePart. The Model must remain in Workspace while it is being scanned.

Set explicit Boolean eligibility attributes on the Model:

| Attribute | Mode | Required value |
| --- | --- | --- |
| `Scannable` | SCAN | `true` |
| `XRayEligible` | X-RAY | `true` |
| `HasHeatSignature` | THERMAL | `true` |

THERMAL visualization accepts a numeric `HeatLevel` from 0 to 1 on the Model or individual BaseParts. Missing values are not interpreted as measured temperatures; they receive a neutral, unmeasured visual state. Optional `HeatWeight` values on BaseParts scale their local contribution.

## Scan validity

SCAN uses the center reticle for initial acquisition. Analysis continues only while all of the following remain true:

- The target remains in the `VisorTarget` discovery set.
- The Model and focus part remain in Workspace and correctly parented.
- SCAN eligibility remains explicitly true.
- The target remains within configured acquisition range.
- The target remains inside the six-degree half-angle cone around the camera's forward direction.
- A fresh camera raycast reaches the target Model without an intervening obstruction.

A failed condition cancels the scan and publishes an invalidation reason. Releasing scan input or leaving SCAN also cancels the in-progress scan. The threshold is configured by `SCAN_FOV_HALF_ANGLE_DEGREES` in `src/VisorSystem/Shared/VisorConfigs.luau`.

## Validation boundaries

The repository workflow validates Luau syntax and runs standalone tests. It does not provide Roblox engine globals for a full Roblox-aware strict type-analysis pass and cannot replace Studio runtime testing. In Studio, test first-person activation, target acquisition, camera drift beyond the cone, occlusion, tag removal, eligibility changes, input release, mode changes, and shutdown/restart cleanup.
