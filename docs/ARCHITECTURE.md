VisorSystem Architecture

1. Overview

VisorSystem is a client-side exploration and scanning system designed for environments where the client can inspect objects, characters, and environmental information available to it.
The architecture separates camera-state detection, presentation, lifecycle management, identity resolution, snapshot serialization, scanning, and visual representation into independent modules.

The design itself prioritizes:

- Client-side execution.
- Separation of responsibilities.
- Explicit lifecycle ownership.
- Session-local information.
- Modular expansion.
- Preservation of player camera and movement control.
- Honest representation of available information.

The system does not assume that information unavailable to the client can be inspected.

2. Architectural Boundaries

2.1 Client-only execution

VisorSystem operates entirely on the client.

It does not depend on:

- Server scripts.
- RemoteEvents.
- RemoteFunctions.
- DataStoreService.
- Persistent storage.
- Shared discovery records.

Information collected during a session remains local to that session. Leaving the session ends the lifetime of its discovery records.

2.2 Player control

The system provides scanning and visual presentation without taking control of the player's camera or movement.
Target locking controls visual references, reticles, and annotations. 
It does not automatically rotate the camera toward a target.

2.3 Information availability

The system can only inspect information accessible to the local client.

It must not fabricate unavailable properties, assume that an object's name establishes its identity, or present uncertain observations as confirmed information.

3. System Structure
3.1 Deployment hierarchy

The intended Stage 1 deployment structure is:

StarterPlayer/
└── StarterPlayerScripts/
    └── VisorSystem/
        ├── Shared/
        │   ├── VisorConfig.luau
        │   ├── VisorTypes.luau
        │   ├── ScanIdentity.luau
        │   └── SnapshotSerializer.luau
        │
        ├── Core/
        │   ├── SessionRunCounter.luau
        │   ├── LifecycleManager.luau
        │   ├── CameraModeDetector.luau
        │   ├── CameraPresentationController.luau
        │   ├── VisorPresentationManager.luau
        │   ├── VisorShell.luau
        │   ├── VisorActivation.luau
        │   ├── VisorTransitionController.luau
        │   └── SystemBootstrap.client.luau
        │
        ├── HUD/
        │   ├── ReticleController.luau
        │   ├── XRayVisualController.luau
        │   ├── XRaySilhouetteController.luau
        │   ├── XRayEncounterController.luau
        │   ├── ThermalVisualController.luau
        │   ├── ThermalHeatController.luau
        │   └── GuidanceMarkerRenderer.luau
        │
        └── Targeting/
            ├── EncounterRecordStore.luau
            └── Targeting and scan modules
The repository's "src/" directory may organize source files differently. The deployment hierarchy above describes the intended runtime placement, not necessarily the repository's directory structure.

3.2 Architectural module groups

The broader architecture is organized into the following groups:

Group| Responsibility
Shared| Configuration, types, identity, serialization
Core| Initialization, lifecycle, camera state, discovery coordination
Startup| Startup presentation and transitions
Input| Input recognition and device-specific controls
Modes| SCAN, X-RAY, THERMAL
WorldVisuals| Reticles, annotations, connectors, scene effects
Interface| Visor presentation, scan information, codex
Audio| Audio feedback

The broader groups describe the intended architecture. Their inclusion does not imply that every module has been implemented.

4. Module Responsibilities

4.1 Shared

VisorConfig

Contains centralized configuration values used by system modules.

Configuration is recursively frozen to prevent unintended runtime modification.

VisorTypes

Defines shared types and contracts for camera states, scan modes, identity records, snapshots, and lifecycle resources.

ScanIdentity

Resolves identity using the following priority:

1. Explicit identity attributes.
2. Registered identity keys.
3. Tentative spatial fallback.
4. Unresolved identity.

Spatial identity is tentative. It does not independently prove that two observations represent the same object.

Names alone are not sufficient to establish identity.

SnapshotSerializer

Creates independent snapshots of supported values.

Its responsibilities include:

- Deep copying.
- Cyclic-reference handling.
- Unsupported-value handling.
- Instance-reference handling.
- Array and dictionary conversion.
- Optional recursive freezing.

Snapshots must not retain unintended live references to inspected objects.

4.2 Core

SystemBootstrap

Coordinates module loading, initialization, restart, rollback, and shutdown.

It is responsible for bringing the runtime modules together without taking ownership of their internal implementation details.

LifecycleManager

Tracks resources according to lifecycle scopes.

Supported resource categories include connections, threads, tweens, and instances.

It provides scoped cleanup and preservation of registered module references.

It does not reconstruct the system or independently perform bootstrap operations.

SessionRunCounter

Tracks execution starts within the current client session.

The initial execution is recorded once after successful initial startup.

Restarting the system does not increment the counter.

The counter is not persistent across sessions.

CameraModeDetector

Detects camera presentation state and manages transitions between:

- "THIRD_PERSON"
- "ENTERING_FIRST_PERSON"
- "FIRST_PERSON_ACTIVE"
- "LEAVING_FIRST_PERSON"

Camera suspension is handled internally rather than represented as an additional public camera state.

CameraPresentationController

Receives camera-state information and exposes presentation-state notifications.

It separates camera-state detection from the visual behavior activated by those states.

VisorPresentationManager

Owns the single shared screen-space presentation GUI and its named layers. It controls the shared container visibility and lifetime. The Shell, HUD, static-frame, dynamic-reticle, effects, and world-overlay layers are separate attachment points within that container.

VisorShell

Owns the visor shell frame and active mode state inside the shared presentation container. It does not create or destroy a ScreenGui.

VisorActivation

Owns the first-person activation overlay and its entry and exit presentation.

It has an independent interface container and does not depend on VisorShell for its lifetime.

VisorTransitionController

Coordinates entry/exit playback through VisorActivation and mode-change transition cues in the shared Effects layer.

It does not own mode-specific visual layouts, camera behavior, or target acquisition.

XRayVisualController

Owns the X-Ray central circular reticle, including its stationary rings and tick marks in StaticFrame and its independently animated scanning pip in DynamicReticle.

The pip wanders within a bounded screen-space region and preserves its position when X-Ray is temporarily hidden. It does not infer target acquisition or control the camera.

XRaySilhouetteController

Renders silhouettes for up to twelve nearest discovered candidates that explicitly declare XRayEligible=true. It uses client-side Highlight instances with AlwaysOnTop depth and a restrained blue fill/outline. It does not select a primary target, control the central pip, or imply acquisition or lock. Silhouettes are removed when candidates become ineligible, leave the discovery/range set, or the X-Ray presentation becomes inactive.

4.3 Scanning Modules and Remaining Core Work

The following targeting and scan modules are present in the repository:

Module| Responsibility
CandidateDiscoveryService| Maintains the client-visible set of tagged scan candidates
ModeEligibilityFilter| Determines candidate eligibility independently for SCAN, X-RAY, and THERMAL
TargetDetector| Resolves candidates and constructs current target observations
TargetPropertyCollector| Collects currently accessible target properties
TargetLockController| Maintains the legacy visual target-lock state
CursorGuidanceController| Produces read-only candidate markers and offscreen guidance
ScanCoordinator| Owns the deliberate SCAN-visor request lifecycle and the latest base scan result
DataAvailabilityController| Provides optional Client Intelligence enrichment with AVAILABLE / UNAVAILABLE / UNKNOWN field states

SessionCodex remains planned work. The presence of these modules does not imply that every mode-specific analysis source, scan input, result interface, or Codex behavior is implemented.

All scanning modules must follow the same client-only and information-availability boundaries.

5. Dependency Architecture

The intended Stage 1 dependency relationships are:

VisorConfig ───────────────┐
VisorTypes ────────────────┤
                           │
ScanIdentity ──────────────┤
SnapshotSerializer ────────┤
                           │
SessionRunCounter ─────────┤
                           │
LifecycleManager ──────────┤
                           │
CameraModeDetector ────────┤
                           │
CameraPresentationController
                           │
VisorPresentationManager ───┤
VisorShell ────────────────┤
VisorActivation ───────────┤
                           │
SystemBootstrap

More specifically:

Module| Internal dependencies
VisorConfig| None
VisorTypes| None
ScanIdentity| VisorConfig, VisorTypes
SnapshotSerializer| VisorConfig, VisorTypes
SessionRunCounter| VisorConfig, VisorTypes
LifecycleManager| VisorTypes
CameraModeDetector| VisorConfig, VisorTypes, LifecycleManager
CameraPresentationController| VisorConfig, VisorTypes, LifecycleManager, CameraModeDetector
VisorPresentationManager| VisorConfig, LifecycleManager
VisorShell| VisorConfig, VisorTypes, VisorPresentationManager
VisorActivation| VisorConfig, VisorTypes, LifecycleManager
VisorTransitionController| VisorConfig, VisorPresentationManager, VisorActivation, LifecycleManager
XRayVisualController| VisorConfig, VisorShell, VisorPresentationManager, LifecycleManager, TweenService
XRaySilhouetteController| VisorConfig, VisorShell, LifecycleManager, TargetDetector, ModeEligibilityFilter
SystemBootstrap| Stage 1 modules

Dependency rules:

- Shared modules must not require Core modules.
- Shared modules must not depend on interface or presentation modules.
- LifecycleManager must not reconstruct SystemBootstrap.
- CameraPresentationController must not take ownership of unrelated shared camera resources.
- Modules should communicate through their defined public interfaces.
- Circular internal dependencies must be avoided.

6. Lifecycle Architecture

6.1 Initialization

"SystemBootstrap.Initialize()" coordinates initial startup.

The intended sequence is:

1. Validate the current initialization state.
2. Create a new generation token.
3. Load the required modules.
4. Register the preserved SessionRunCounter reference.
5. Start VisorPresentationManager and create its shared ScreenGui and named layers.
6. Mount VisorShell into the shared Shell layer and initialize activation presentation in an inactive state.
7. Start ReticleController inside the shared HUD layer.
8. Bind camera presentation notifications.
9. Start CameraPresentationController.
10. Synchronize the initial presentation state.
11. Record the initial execution start once.
12. Commit the initialized and running state.

Initialization must reject duplicate concurrent requests.

6.2 Restart

"SystemBootstrap.RestartSystem()" reconstructs the active runtime without ending the client session.

The intended sequence is:

1. Reject conflicting restart or initialization operations.
2. Invalidate the previous generation token.
3. Stop the current presentation runtime.
4. Reset the activation presentation.
5. Destroy ReticleController and the VisorShell frame.
6. Destroy VisorPresentationManager and its shared presentation container.
7. Perform preserving lifecycle cleanup.
8. Reconstruct the shared presentation container and child controllers.
9. Rebind presentation notifications.
10. Restore the current camera presentation state.
11. Commit the new runtime state.

Restart must preserve:

- SessionRunCounter.
- Its registered preserved module reference.
- The current session's execution history.

Restart must not record another initial execution start.

6.3 Shutdown

Shutdown is distinct from restart.

It performs final cleanup and releases preserved module registrations.

The intended sequence includes:

1. Invalidate active operations.
2. Stop presentation notifications.
3. Stop camera presentation.
4. Reset and destroy VisorActivation.
5. Destroy ReticleController and the VisorShell frame.
6. Destroy VisorPresentationManager and its shared presentation container.
7. Perform final lifecycle cleanup without preservation.

Shutdown must not be followed by stale preserving cleanup from an invalidated initialization or restart operation.

6.4 Generation tokens

Generation tokens prevent outdated initialization, restart, and rollback operations from continuing after a newer lifecycle operation has invalidated them.

Preserving cleanup must verify:

- The operation's token still matches the current generation.
- Shutdown has not occurred.

This prevents an outdated operation from performing preserving cleanup after final shutdown.

7. Lifecycle Resource Ownership

Lifecycle resources are organized into scopes:

Scope| Intended ownership
Default| General runtime resources
Bootstrap| Bootstrap-owned resources
Character| Character-related resources
Camera| Camera-related resources
Visor| Visor presentation resources

Modules must clean up resources they own without unintentionally clearing resources owned by other modules.

In particular:

- A module must not casually clear a shared lifecycle scope.
- Resource ownership must remain explicit.
- Destroyed instances must be safe to encounter during later cleanup.
- Preserved module references must remain separate from the resources cleaned during ordinary runtime teardown.

8. Camera and Presentation Flow

The camera architecture separates state detection from presentation.

Player Camera
     |
     v
CameraModeDetector
     |
     v
CameraPresentationController
     |
     v
SystemBootstrap
     |
     +------------------------------+
     |                              |
     v                              v
VisorPresentationManager       VisorActivation
     |
     +----------------------+------------------+
     |                      |                  |
     v                      v                  v
VisorShell             ReticleController   Future mode layers

The detector determines the current camera state.

The presentation controller communicates whether the first-person presentation should be active.

SystemBootstrap coordinates the resulting visual changes.

VisorPresentationManager is the sole owner of the shared ScreenGui. It creates named full-screen layers for the shell, existing HUD, static visor frames, dynamic reticles, transition effects, and future world overlays. VisorShell mounts only its frame into the Shell layer; ReticleController mounts its current HUD content into the HUD layer. Neither controller creates a ScreenGui or controls the shared GUI's Enabled state.

SystemBootstrap starts the manager before mounting VisorShell and ReticleController. Presentation activation changes the manager's shared visibility, while the child controllers retain responsibility for their own content and state. During cleanup, child controllers are destroyed before the manager destroys the shared container.

VisorTransitionController mounts its mode-transition wash in the shared Effects layer. SystemBootstrap forwards mode changes to it through the single VisorShell.OnModeChanged subscription and forwards presentation-active state separately. The controller coordinates visor entry and exit by invoking VisorActivation, which retains ownership of its separate activation GUI and flash. Mode changes receive a short mode-accent transition; an in-flight mode transition is cancelled when presentation becomes inactive or the controller stops. The controller does not take ownership of the camera or mode-specific visual layouts.

XRayVisualController mounts its stationary circular frame and tick marks in StaticFrame and its scanning pip in DynamicReticle. The pip uses bounded screen-space offsets and tweened hops with irregular dwell periods. Its movement is independent of camera motion and does not currently retarget to a candidate or represent a confirmed lock. The generic center reticle and candidate guidance brackets in ReticleController are hidden while X-RAY is selected so they do not overlap or introduce target boxes into this presentation. SystemBootstrap owns its startup, mode dispatch, presentation visibility, update calls, and cleanup.

The first-person activation overlay is played when the camera enters first-person presentation. Remaining in first-person does not repeatedly trigger the entry animation. Leaving and subsequently re-entering first-person permits another activation.

Camera suspension, missing characters, camera replacement, and Scriptable camera states must not be interpreted as ordinary first-person transitions.

9. Scanning Architecture

The visor experience has exactly three modes: SCAN, X-RAY, and THERMAL. They are independent visor experiences with distinct recognition, visual interpretation, and presentation responsibilities. They are not submenus.

The three information domains retained from the broader plan are biological investigation (BIO SCAN), object and structural investigation (OBJECT SCAN), and environmental investigation (ENV SCAN). These are investigation domains, not additional visor-mode identifiers. Their emphasis maps primarily to SCAN, X-RAY, and THERMAL respectively, while the modes may expose overlapping information where the available evidence supports it.

Metroid Prime is a functional reference for how each visor behaves, not a requirement to reproduce its game-specific implementation. The visor's own visual and interaction behavior remains the foundation. Client Intelligence is an optional extension that adds structured, client-visible observations to that experience; it must not redefine a visor as a generic property-inspection screen.

Mode| Purpose
SCAN| Investigates players and other lifeforms, including movement, vitals, animations, and biological signatures. It also supports the broader information-gathering role of the Scan Visor: inspecting scannable objects, devices, and registered information rather than restricting scanning to living targets.
X-RAY| Inspects physical objects and concealed or occluded features. Planned observations include mass, velocity, materials, assemblies, and interactive components, alongside revealing designated objects or passages through obstructions. The intended presentation may subdue the ordinary environment and show eligible concealed targets as pale silhouettes with distinct edges and tracking markers. This is selective target and feature revelation, not a promise to reconstruct every hidden part of the world.
THERMAL| Examines environmental conditions through heat-related information. Planned observations include structures, barriers, hazards, lighting, sound, and spatial features, with thermal visualization for temperature differences, heat signatures, and unusual thermal areas. Thermal sensing is one part of environmental analysis; it does not imply that every environmental property is thermal data.

The mode cues are:
- SCAN: “What’s alive?” and, more broadly, “What can be investigated?”
- X-RAY: “What’s there, including what is concealed?”
- THERMAL: “What’s around me, and what environmental conditions can be detected?”

Each visor remains a complete experience rather than a simple display filter. SCAN follows the deliberate information-acquisition pattern: a scan reticle identifies eligible targets, the player deliberately initiates and holds the scan action, feedback communicates analysis progress, and completed information can be retained in session records. X-RAY emphasizes selective visibility of concealed or occluded targets and features. THERMAL emphasizes temperature differences, heat signatures, and abnormal thermal regions. These capabilities describe intended behavior; they are not claims that every rendering or input feature is already implemented.

The current X-RAY presentation includes stationary circular rings and tick marks, a bounded scanning pip that moves independently of camera movement, and passive silhouettes for explicitly eligible discovered candidates. XRayEncounterController displays session encounter information only when a currently discovered X-RAY-eligible candidate has a matching merge-safe encounter record. The panel does not select a primary target, acquire a target, or imply a lock.

The current THERMAL presentation foundation uses a stationary triangular frame in the shared StaticFrame layer and a separate inner hexagonal/tri-prong motif in DynamicReticle. It has no wandering pip and does not move with camera motion. ThermalHeatController separately creates client-side Highlight instances for up to 24 nearest discovered candidate Models within the shared acquisition range when HasHeatSignature is explicitly true. Those highlights use an occluded depth mode and warm fill/outline colors. The controller does not infer heat from appearance, measure temperature, assign distance-based intensity tiers, or reveal untagged heat sources. The current boolean attribute is a registered heat-signature marker, not a temperature measurement.

The states STANDBY, TARGET ACQUIRED, ANALYZING, and ARCHIVED belong to the deliberate SCAN workflow. They are not global states imposed on X-RAY or THERMAL. Those modes maintain their own visual-analysis behavior without being forced through a hold-to-scan lifecycle.

Target discovery is independent of the active scan mode. The discovery layer identifies potential candidates; it does not decide whether a candidate can be investigated by SCAN, X-RAY, or THERMAL.

Mode eligibility is evaluated separately. A candidate may remain discoverable while being ineligible for the current mode. The eligibility result must distinguish eligible, ineligible, and unknown when the available client-side information is insufficient to decide.

The ScanCoordinator accepts a deliberately supplied Model through BeginScan(), and only while SCAN is the active visor mode. ScanInputController supplies the player-facing path: while the visor presentation is active and SCAN is selected, the player holds E on keyboard, R2 on a gamepad, or the generated touch SCAN button. The controller raycasts from the center reticle at input begin, resolves the hit against the discovered candidate set, and requests a scan only when that exact model is SCAN-eligible. Cursor guidance and legacy target locking do not select the scan target. Releasing the input before completion cancels the scan. During analysis, ScanCoordinator re-resolves the target through the active discovery set and validates Workspace/focus-part membership, acquisition range, explicit SCAN eligibility, a six-degree half-angle cone around the camera's forward direction, and unobstructed line of sight with a fresh raycast. Losing discovery, eligibility, cone alignment, range, or line of sight cancels the scan and publishes a specific invalidation reason. Its states are STANDBY, TARGET ACQUIRED, ANALYZING, and ARCHIVED. Leaving SCAN, losing the target, or leaving the active visor presentation cancels an in-progress scan. Reticle status text reports acquisition, analysis progress, completion, or cancellation.

The base scan result is separate from Client Intelligence. On completion, ScanCoordinator serializes the baseline SCAN observations, then calls DataAvailabilityController.Collect() for optional enrichment. The archived record keeps the baseline under baseScanRecord and the availability-labelled Client Intelligence record under a separate clientIntelligence field. If enrichment collection fails, the baseline result is still archived and the enrichment status is recorded as COLLECTION_FAILED. Each collected field is labelled AVAILABLE, UNAVAILABLE, or UNKNOWN. Client Intelligence is not a prerequisite for scan-state progression, and X-RAY or THERMAL analysis does not depend on ScanCoordinator. Missing properties are not converted into false values.



Completed SCAN encounter records

A session encounter record is created only after ScanCoordinator successfully archives a completed SCAN. Beginning a scan, acquiring a candidate, partial analysis, or a canceled scan does not create an encounter record.

EncounterRecordStore accepts only merge-safe identity keys produced from explicit identity attributes or registered identity keys. Tentative spatial identity and unresolved identity are rejected. Display names are descriptive fields and are never used as identity keys.

Records are held in client memory for the current session. They are not written to DataStoreService, replicated to a server, or retained after the client session ends. An explicit SystemBootstrap shutdown clears the encounter store; a runtime restart preserves it. The store is bounded to 128 records and evicts the oldest record when full. Repeated completed scans of the same merge-safe identity update its latest observation and increment its scan count.

Each record retains its first and latest observation timestamps, display name, identity source, scan count, and latest SCAN observation. Health, maximum health, humanoid presence, alive state, and player/NPC classification retain explicit availability states. A health value is labelled as observed at scan time. It is not refreshed while the target is absent and must not be presented as current health.

XRayEncounterController lists up to four nearest currently discovered X-RAY-eligible candidates that have matching encounter records. It does not show records for targets that are not currently discovered, does not use display-name matching, and does not select or lock a target. The panel labels health as “HEALTH AT SCAN” and includes the age of that observation. Unavailable and unknown health remain distinct from an available numeric value.

A target with no merge-safe identity can still be scanned and archived in the ordinary SCAN result. It simply does not create a reusable encounter record. The original scan result remains available through ScanCoordinator's latest archived result; this foundation does not yet implement a multi-record SessionCodex or a full scan-history browser.

The current Client Intelligence collection scope is deliberately limited to properties already represented by the project or directly readable from the candidate's focus part. Its biological domain can report available humanoid, health, movement, and player/NPC observations. Its object domain can report assembly mass/root information, material, anchoring, velocity, collision flags, and transparency. Its environmental domain currently records heat-signature availability and basic visible surface context; environmental lighting, sound, hazard interpretation, and actual temperature measurement do not yet have dedicated data sources. These observations supplement the visor experience and do not themselves implement the visor's visual effects.

The X-RAY assembly fields and movement velocity are local observations, not server-confirmed facts. Roblox documents AssemblyMass and AssemblyLinearVelocity as not replicated properties. An anchored assembly may report infinite AssemblyMass; the snapshot represents that value as the string "INFINITE" rather than attempting to serialize a non-finite number. Anchored state and mass remain separate observations, and neither is treated as a pushability verdict.

The scan guidance layer displays dim corner brackets on a capped set of visible eligible candidates simultaneously. The nearest visible eligible candidate, measured from the screen center with world distance as a tie-breaker, receives expanded and brighter brackets. Nearby eligible candidates outside the viewport may receive edge arrows that point toward their projected direction. These markers communicate possible scan targets only; they do not select a target, begin analysis, or modify the camera. Unknown eligibility is never displayed as eligible.

Cursor guidance, target selection, scan execution, and camera control are separate responsibilities:

- Cursor guidance displays multiple eligible candidates and emphasizes the nearest visible candidate; edge arrows may indicate nearby eligible candidates outside the viewport.
- Scan-target selection is the candidate deliberately selected for a scan.
- Scan execution begins only after the player's explicit scan input.
- Camera follow is disabled by default. If a future camera-follow feature is explicitly enabled, it must be owned by a separate camera-presentation contract and must not be an implicit side effect of cursor guidance.

Changing the active scan mode cancels the previous scan-target selection and clears its in-progress scan state and progress. The new mode then evaluates the discovered candidates using its own eligibility rules. The cursor may begin guiding toward a newly eligible candidate, but this does not resume the canceled scan or begin a new one.

Mode-change notification has one owner: VisorShell publishes through OnModeChanged, and SystemBootstrap's single subscription dispatches the event to ScanInputController, ScanCoordinator, ReticleController, XRayVisualController, XRaySilhouetteController, XRayEncounterController, ThermalVisualController, ThermalHeatController, and VisorTransitionController. These modules expose OnModeChanged handlers and do not subscribe independently. Each handler is isolated so a failure in one does not prevent the other mode-state updates.

The planned scan states remain separate from scan modes. A mode defines what kind of information is being investigated; a state defines the current stage of a deliberate scan. The scan flow is:

Input
  |
  v
Candidate Discovery
  |
  v
Mode Eligibility
  |
  +-----------------------------+
  |                             |
  v                             v
Cursor Guidance            Deliberate Target Selection
  |                             |
  |                             v
  |                        Explicit Scan Input
  |                             |
  |                             v
  |                        Scan Coordinator
  |                             |
  |                             v
  |                       Base SCAN Result
  |                             |
  |                  Optional Client Intelligence
  |                             |
  |                             v
  |                    Enriched Scan Record
  |                             |
  |                    +--------+--------+
  |                    |                 |
  |                    v                 v
  |              Scan Presentation  Session Codex
  |
  v
Visual Attention Only

This represents the intended architecture, not a claim that all scan modules are currently implemented.

Current runtime implementation of cursor guidance:

- `TargetDetector.GetAllCandidates()` returns discovered candidates within the configured acquisition distance, including candidates outside the viewport, without selecting or locking one.
- `ModeEligibilityFilter` evaluates explicit boolean attributes: `Scannable` for SCAN, `XRayEligible` for X-RAY, and `HasHeatSignature` for THERMAL. A missing or non-boolean attribute produces `UNKNOWN`, not an assumed positive match.
- `CursorGuidanceController` sorts visible and off-screen eligible candidates by screen-center distance, with world distance as a tie-breaker. It returns at most 12 visible markers and 4 off-screen edge arrows.
- `GuidanceMarkerRenderer` reuses a fixed pool of marker and arrow UI instances. Visible candidates receive dim brackets; the nearest visible candidate receives expanded, brighter brackets. Edge arrows are limited to the nearest off-screen candidates within the detector's configured range.
- The guidance path does not write to `CurrentCamera.CFrame`, select a scan session, or start analysis.

The current guidance implementation includes capped on-screen brackets and off-screen edge arrows. Marker pools are reused rather than recreated on each update. The current target-lock display remains a separate legacy presentation path; it must not be treated as the scan cursor or as proof that a scan has begun.

Changing the active mode causes the guidance query to use the new mode's eligibility rule on its next update. ScanCoordinator provides the deliberate scan-request lifecycle only for SCAN, with ScanInputController handling explicit hold input and center-reticle target resolution. A full scan-result detail interface and SessionCodex-backed session history remain future work. Initial X-RAY and THERMAL visual controllers are present, while their broader mode-specific analysis remains incomplete.

Scanning must not disable player movement or camera control. Cursor guidance must not move the camera. Any explicitly enabled camera-follow behavior must remain a separate, opt-in feature.

10. Identity and Information Integrity

Identity resolution and information collection are separate responsibilities.

A candidate's identity must not be inferred solely from its display name.

Tentative spatial identity may support provisional association, but it must not be treated as confirmed identity.

Information presentation must distinguish between:

- Confirmed available information.
- Registered properties.
- Uncertain observations.
- Information that cannot be accessed.

Unavailable information must not be replaced with invented values or misleading placeholders.

11. Annotation and Codex Separation

World annotations and codex records have different responsibilities.

Annotations represent active visual references in the world.

SessionCodex maintains session-local discovery records.

Closing an annotation hides its active display without deleting its corresponding codex record.

Pinning preserves an annotation association.

Clearing active annotations does not erase codex records.

Multiple annotations may coexist. Offscreen annotations may hide their visual panels while their underlying records remain available for later restoration.

12. Visual Effects Ownership

SceneEffectController is responsible for visual effects created by the visor system.

It must only modify or remove effects that it owns.

The system may use available presentation techniques such as:

- Lighting effects.
- Color correction.
- Atmosphere.
- Depth of field.
- Bloom.
- Highlight instances.
- Local visualizer parts.
- HUD overlays.

Visual effects must not be represented as providing information that the client cannot actually inspect.

13. Input Architecture

Input handling is separated from scan coordination.

The intended input modules are:

Module| Responsibility
TapHoldRecognizer| Distinguishes tap and hold interactions
MultifunctionButtonController| Coordinates multifunction scan input
PCInputController| Handles PC input
MobileInputController| Handles mobile input
DirectionalClusterController| Handles directional interface controls

Input modules must not interfere unnecessarily with camera movement, default controls, or unrelated interface behavior.

14. Architectural Invariants

The following constraints must remain true as the architecture develops:

1. The system remains client-side.
2. No persistent discovery storage is introduced.
3. Exactly three scan modes exist.
4. The camera remains under player control.
5. Scanning does not take control of player movement.
6. Target locking does not automatically rotate the camera.
7. Only client-accessible information may be inspected.
8. Uncertain identity must not be presented as confirmed identity.
9. Shared lifecycle scopes must not be indiscriminately cleared.
10. Restart must preserve the session counter.
11. Shutdown must invalidate outdated lifecycle operations.
12. Visual effects must remain under explicit ownership.
13. Modules must respect their defined dependency boundaries.
14. Planned modules must not be documented as implemented modules.

15. Implementation Status

Stage 1 foundation

The following modules have passed individual static review:

- VisorConfig
- VisorTypes
- ScanIdentity
- SnapshotSerializer
- SessionRunCounter
- LifecycleManager
- CameraModeDetector
- CameraPresentationController
- VisorPresentationManager
- VisorShell
- VisorActivation
- VisorTransitionController

"SystemBootstrap.client.luau" has also passed individual static review.

These approvals do not establish runtime correctness, integration correctness, or strict typechecker success.

Scanning foundation

The repository includes CandidateDiscoveryService, ModeEligibilityFilter, TargetDetector, TargetPropertyCollector, TargetLockController, CursorGuidanceController, and GuidanceMarkerRenderer. TargetDetector resolves tagged descendants to one preferred focus part per Model and returns each Model once per candidate snapshot.

This implementation includes DataAvailabilityController, ScanCoordinator, ScanInputController, and EncounterRecordStore. ScanInputController binds keyboard E, gamepad R2, and a touch SCAN action while the visor presentation is active and SCAN is selected. It raycasts from the center reticle and submits only an explicitly hit, discovered, SCAN-eligible model. Releasing before completion cancels the active scan. Reticle status text exposes the scan lifecycle and progress.

XRayVisualController adds the initial X-RAY central reticle: stationary circular rings and tick marks in StaticFrame, plus a bounded, independently animated diamond pip in DynamicReticle. XRaySilhouetteController adds passive silhouettes for up to twelve nearest discovered candidates with explicit XRayEligible=true, using client-side Highlight instances with AlwaysOnTop depth. XRayEncounterController displays up to four nearest currently discovered X-RAY-eligible candidates that match session encounter records. It presents stored health explicitly as a time-stamped “HEALTH AT SCAN” observation. Neither controller selects a target, drives the central pip, or implies acquisition/lock. The generic center reticle and candidate guidance brackets are suppressed in X-RAY. Source-level checks cover eligibility, bounded selection, cleanup, and bootstrap integration.

ThermalVisualController adds a stationary triangular frame in StaticFrame and a separate inner hexagonal/tri-prong motif in DynamicReticle. ThermalHeatController separately highlights up to 24 nearest discovered candidates within the shared acquisition range when they are explicitly THERMAL-eligible through HasHeatSignature=true, using client-side Highlight instances. It does not measure temperature or infer heat signatures. If no numeric HeatLevel exists on the Model or individual BaseParts, the controller uses a neutral unmeasured visual state rather than assigning a synthetic heat value. Both controllers are started, mode-dispatched, presentation-gated, updated, and destroyed by SystemBootstrap. Source-level integration checks cover their module loading, mode gating, presentation state, heat-highlight ownership, and all three cleanup paths. Roblox Studio visual/runtime validation and Luau strict typechecking remain outstanding.

ScanCoordinator archives a baseline SCAN result and separately attaches optional Client Intelligence enrichment from DataAvailabilityController. Enrichment failures do not discard the baseline result. After successful archival, EncounterRecordStore creates or updates a session-local encounter record only when the candidate has a merge-safe explicit or registered identity. Tentative spatial and unresolved identities are not merged. XRayEncounterController presents matching records for currently discovered X-RAY-eligible candidates, without primary-target selection. Health remains labelled as an observation from scan time, not current health. The current base scan result is still the latest archived result held by ScanCoordinator; this foundation does not yet provide a multi-record SessionCodex.

The implementation does not yet provide a full scan-result detail interface, X-RAY target acquisition/retargeting, broader THERMAL environmental analysis, SessionCodex, world annotations, or multi-record scan-history browsing. X-Ray silhouette rendering and encounter information are passive and limited to currently discovered, explicitly eligible candidates. The current Thermal heat highlight is limited to the 24 nearest explicitly registered candidate Models within the shared acquisition range and is not a general environmental heat sensor.

Remaining planned work

- Full scan-result detail interface and session history.
- X-RAY target acquisition/retargeting rules and primary-target selection.
- The complete THERMAL visual-analysis experience.
- Mode-specific analysis beyond the currently available candidate properties.
- Dedicated environmental sources for lighting, sound, hazards, and thermal measurements.
- World annotations and SessionCodex.
- Remaining audio and interface modules.

Repository source remains the authority for implementation status. Static source inspection does not establish runtime correctness or Studio integration.

---

16. Maintenance

The GitHub Actions Luau syntax workflow uses actions/checkout v7 (Node 24), builds the official Luau compiler, parses every `.luau` file under `src/`, and runs the standalone behavioral tests. It does not provide Roblox engine globals, perform Roblox-aware strict type analysis, or execute modules in Roblox Studio. The root `default.project.json` maps `src/VisorSystem` into `StarterPlayerScripts`; see `docs/SETUP.md` for installation and target registration.


This document describes the intended architecture and the reviewed Stage 1 foundation.

When modifying the system:

- Update this document when module responsibilities or dependency boundaries change.
- Keep deployment paths consistent with the actual project hierarchy.
- Do not document proposed behavior as existing behavior.
- Preserve the architectural invariants unless a deliberate architectural revision is approved.
- Verify module interfaces against their actual source files.

The implementation remains the source of truth for exact method signatures, configuration values, and runtime behavior.
