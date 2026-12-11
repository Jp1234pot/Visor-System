--!strict

export type CoreGuiToggleMap = {
[EnumItem]: boolean,
}

export type VisorConfigTable = {
Camera: {
-- Provisional tuning defaults; adjust for local character scale and zoom limits.
FirstPersonEnterDistance: number,
FirstPersonExitDistance: number,
TransitionDebounceSeconds: number,
HysteresisHoldSeconds: number,
SuspendOnScriptableCamera: boolean,
SuspendOnMissingCamera: boolean,
SuspendOnMissingCharacter: boolean,
},
CoreGui: {
ConditionalRestore: boolean,
TargetStates: CoreGuiToggleMap,
},
Identity: {
ExplicitIdAttributes: { string },
RegistryKeyAttribute: string,
AllowTentativeSpatialFallback: boolean,
SpatialBucketSize: number,
},
Serialization: {
RecursiveFreeze: boolean,
StripInstanceReferences: boolean,
IncludeInstanceMetadata: boolean,
UnsupportedValueMarker: string,
CyclicTableMarker: string,
},
Lifecycle: {
DefaultScope: string,
BootstrapScope: string,
CharacterScope: string,
CameraScope: string,
VisorScope: string,
},
Shell: {
StartVisible: boolean,
DefaultModeName: string,
},
Capabilities: {
ScanAvailable: boolean,
},
}

local VisorConfig: VisorConfigTable = {
Camera = {
-- Provisional tuning defaults; keep character scale and zoom limits in mind on your target client.
FirstPersonEnterDistance = 0.75,
FirstPersonExitDistance = 1.25,
TransitionDebounceSeconds = 0.08,
HysteresisHoldSeconds = 0.12,
SuspendOnScriptableCamera = true,
SuspendOnMissingCamera = true,
SuspendOnMissingCharacter = true,
},
CoreGui = {
ConditionalRestore = true,
TargetStates = {
[Enum.CoreGuiType.Health] = false,
[Enum.CoreGuiType.Backpack] = false,
[Enum.CoreGuiType.PlayerList] = false,
[Enum.CoreGuiType.EmotesMenu] = false,
},
},
Identity = {
ExplicitIdAttributes = { "ScanId", "VisorId", "TargetId" },
RegistryKeyAttribute = "VisorRegistryKey",
AllowTentativeSpatialFallback = true,
SpatialBucketSize = 4.0,
},
Serialization = {
RecursiveFreeze = true,
StripInstanceReferences = true,
IncludeInstanceMetadata = false,
UnsupportedValueMarker = "<UNSUPPORTED>",
CyclicTableMarker = "<CYCLIC_REF>",
},
Lifecycle = {
DefaultScope = "Default",
BootstrapScope = "Bootstrap",
CharacterScope = "Character",
CameraScope = "Camera",
VisorScope = "Visor",
},
Shell = {
StartVisible = false,
DefaultModeName = "SCAN",,
Capabilities = {
	-- Disable for games where SCAN is not supported.
	ScanAvailable = true,
}
},
}

local function deepFreeze<T>(tbl: T): T
if type(tbl) ~= "table" then
return tbl
end

for _, value in pairs(tbl :: { [any]: any }) do  
	if type(value) == "table" and not table.isfrozen(value) then  
		deepFreeze(value)  
	end  
end  

if not table.isfrozen(tbl) then  
	table.freeze(tbl)  
end  

return tbl

end

return deepFreeze(VisorConfig)
