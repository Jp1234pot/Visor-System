--!strict

export type VisorId = "Combat" | "Thermal" | "Scan"
export type CameraAimMode = "StandardLockOn" | "FreeAimLockOn"
export type TargetLockState =
	"IDLE"
	| "CANDIDATE"
	| "ACQUIRING"
	| "LOCKED"
	| "TEMPORARILY_OCCLUDED"
	| "LOST"
	| "RELEASED"
export type ScanState = "IDLE" | "SCANNING" | "COMPLETED"

export type TargetProperties = {
	hasHealth: boolean,
	health: number?,
	maxHealth: number?,
	isAlive: boolean?,

	isMoving: boolean?,
	velocity: Vector3?,

	isAnchored: boolean?,
	hasHumanoid: boolean,
	isPlayer: boolean,
	isNPC: boolean?,
}

-- Lets you decide how Visor-System identifies a target
-- and which part of its model should be used as the focus.
-- Return nil, nil if the instance cannot be resolved.
export type TargetResolver = (
	taggedInstance: Instance
) -> (Model?, BasePart?)

-- Lets you provide target information using your own rig or data structure.
-- Return nil to let Visor-System use its default property collector.
export type TargetPropertyProvider = (
	model: Model,
	focusPart: BasePart
) -> TargetProperties?

-- Optional integrations for developers using custom target setups.
-- You can provide either integration independently, or use both.
export type TargetIntegration = {
	resolver: TargetResolver?,
	propertyProvider: TargetPropertyProvider?,
}

export type TargetCandidate = {
	targetKey: string?,
	model: Model,
	focusPart: BasePart,
	displayName: string,
	distanceStuds: number,
	screenPos: Vector2,
	centerDelta: number,
	isScannable: boolean,
	isScanned: boolean,
	hasHeatSignature: boolean,
	properties: TargetProperties,
}

export type TargetSnapshot = {
	state: TargetLockState,
	targetModel: Model?,
	targetKey: string?,
	displayName: string?,
	worldPosition: Vector3?,
	screenPosition: Vector2?,
	onScreen: boolean,
	distanceStuds: number?,
	isScannable: boolean,
	isScanned: boolean,
	scanState: ScanState,
	scanProgress: number,
	acquisitionProgress: number,
	targetProperties: TargetProperties?,
}

export type VisorConfig = {
	id: VisorId,
	hudSectionName: string,
	tintColor: Color3,
	tintTransparency: number,
	colorCorrectionTint: Color3,
	saturation: number,
	contrast: number,
	bracketColor: Color3,
	reticleColor: Color3,
	allowsLockOn: boolean,
	allowsScanning: boolean,
	transitionDuration: number,
}

export type LockStateListener = (snapshot: TargetSnapshot) -> ()
export type VisorChangeListener = (config: VisorConfig, previousId: VisorId?) -> ()
export type AnimationEventKind =
	"AcquireStart"
	| "LockConfirmed"
	| "TargetLost"
	| "LockReleased"
	| "VisorSwitch"
	| "ScanStarted"
	| "ScanCompleted"

return {}
