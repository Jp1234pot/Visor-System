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
