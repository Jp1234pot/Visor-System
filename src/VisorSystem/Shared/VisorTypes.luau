--!strict

export type CameraState =
	"THIRD_PERSON"
	| "ENTERING_FIRST_PERSON"
	| "FIRST_PERSON_ACTIVE"
	| "LEAVING_FIRST_PERSON"

export type ScanMode = "SCAN" | "X_RAY" | "THERMAL"
export type ModeChangedCallback = (newMode: ScanMode, previousMode: ScanMode) -> ()

export type IdentitySource = "EXPLICIT_ID" | "REGISTRY_KEY" | "SPATIAL_TENTATIVE" | "UNRESOLVED"

export type IdentityRecord = {
	id: string,
	source: IdentitySource,
	isTentative: boolean,
	canMerge: boolean,
}

export type SnapshotPrimitive = string | number | boolean | nil
export type SnapshotArray = { SnapshotValue }
export type SnapshotDictionary = { [string]: SnapshotValue }
export type SnapshotValue = SnapshotPrimitive | SnapshotArray | SnapshotDictionary

export type SnapshotRecord = {
	data: SnapshotValue,
	isFrozen: boolean,
	hadInstanceOrUnsupported: boolean,
}

export type LifecycleScope = string
export type DisconnectFn = () -> ()
export type StateChangedCallback = (newState: CameraState, prevState: CameraState) -> ()

export type PreservedModuleRegistry = {
	RegisterPreserved: (self: any, key: string, moduleRef: unknown) -> (),
	GetPreserved: (self: any, key: string) -> unknown,
}

export type LifecycleResourceTracker = {
	TrackConnection: (self: any, conn: RBXScriptConnection, scope: LifecycleScope?) -> RBXScriptConnection,
	UntrackConnection: (self: any, conn: RBXScriptConnection, scope: LifecycleScope?) -> (),
	TrackThread: (self: any, co: thread, scope: LifecycleScope?) -> thread,
	UntrackThread: (self: any, co: thread, scope: LifecycleScope?) -> (),
	TrackTween: (self: any, tween: Tween, scope: LifecycleScope?) -> Tween,
	UntrackTween: (self: any, tween: Tween, scope: LifecycleScope?) -> (),
	TrackInstance: (self: any, inst: Instance, scope: LifecycleScope?) -> Instance,
	CleanupScope: (self: any, scope: LifecycleScope) -> (),
	CleanupAll: (self: any, preserveRegistered: boolean?) -> (),
}

export type SessionRunCounterContract = {
	RecordExecutionStart: (self: any) -> number,
	GetRunCount: (self: any) -> number,
	IsFirstRun: (self: any) -> boolean,
}

export type CameraModeDetectorContract = {
	Start: (self: any) -> (),
	Stop: (self: any) -> (),
	SetSuspended: (self: any, suspended: boolean) -> (),
	GetCameraState: (self: any) -> CameraState,
	IsFirstPerson: (self: any) -> boolean,
	OnStateChanged: (self: any, handler: StateChangedCallback) -> DisconnectFn,
}

export type CameraPresentationControllerContract = {
	Start: (self: any) -> (),
	Stop: (self: any) -> (),
	GetState: (self: any) -> CameraState,
}

export type VisorShellContract = {
	Mount: (self: any) -> boolean,
	SetFrameVisible: (self: any, visible: boolean) -> (),
	SetMode: (self: any, mode: ScanMode) -> boolean,
	GetMode: (self: any) -> ScanMode,
	OnModeChanged: (self: any, listener: ModeChangedCallback) -> DisconnectFn,
	Destroy: (self: any) -> (),
}

export type VisorActivationContract = {
	PlayEnter: (self: any) -> (),
	PlayExit: (self: any) -> (),
	Reset: (self: any) -> (),
	Destroy: (self: any) -> (),
}

export type SystemBootstrapContract = {
	Initialize: (self: any) -> boolean,
	RestartSystem: (self: any) -> boolean,
	Shutdown: (self: any) -> (),
}

return {}
