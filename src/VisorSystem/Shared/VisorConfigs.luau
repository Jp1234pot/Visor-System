--!strict

local Types = require(script.Parent:WaitForChild("Types"))

export type SystemConstants = {
	TARGET_TAG: string,
	MAX_ACQUISITION_DISTANCE_STUDS: number,
	ACQUISITION_DURATION_SECONDS: number,
	OCCLUSION_GRACE_SECONDS: number,
	LOST_RESET_SECONDS: number,
	VISOR_TRANSITION_DURATION_SECONDS: number,
	SCAN_DURATION_SECONDS: number,
	DEFAULT_HEAT_SIGNATURE: boolean,
	DEFAULT_SCANNABLE: boolean,
	DEFAULT_SCANNED: boolean,
}

local SystemConstants: SystemConstants = {
	TARGET_TAG = "VisorTarget",
	MAX_ACQUISITION_DISTANCE_STUDS = 140,
	ACQUISITION_DURATION_SECONDS = 0.14,
	OCCLUSION_GRACE_SECONDS = 0.65,
	LOST_RESET_SECONDS = 0.25,
	VISOR_TRANSITION_DURATION_SECONDS = 0.5,
	SCAN_DURATION_SECONDS = 2.0,
	DEFAULT_HEAT_SIGNATURE = false,
	DEFAULT_SCANNABLE = false,
	DEFAULT_SCANNED = false,
}

local VisorConfigs: { [Types.VisorId]: Types.VisorConfig } = {
	Combat = {
		id = "Combat",
		hudSectionName = "CombatHud",
		tintColor = Color3.fromRGB(255, 255, 255),
		tintTransparency = 1,
		colorCorrectionTint = Color3.fromRGB(255, 255, 255),
		saturation = 0,
		contrast = 0,
		bracketColor = Color3.fromRGB(255, 175, 35),
		reticleColor = Color3.fromRGB(120, 235, 255),
		allowsLockOn = true,
		allowsScanning = false,
		transitionDuration = SystemConstants.VISOR_TRANSITION_DURATION_SECONDS,
	},

	Thermal = {
		id = "Thermal",
		hudSectionName = "ThermalHud",
		tintColor = Color3.fromRGB(115, 20, 155),
		tintTransparency = 0.72,
		colorCorrectionTint = Color3.fromRGB(195, 120, 255),
		saturation = -0.35,
		contrast = 0.35,
		bracketColor = Color3.fromRGB(255, 225, 60),
		reticleColor = Color3.fromRGB(255, 130, 35),
		allowsLockOn = true,
		allowsScanning = false,
		transitionDuration = SystemConstants.VISOR_TRANSITION_DURATION_SECONDS,
	},

	XRay = {
		id = "XRay",
		hudSectionName = "XRayHud",
		tintColor = Color3.fromRGB(35, 110, 170),
		tintTransparency = 0.86,
		colorCorrectionTint = Color3.fromRGB(120, 205, 255),
		saturation = -0.2,
		contrast = 0.2,
		bracketColor = Color3.fromRGB(95, 205, 255),
		reticleColor = Color3.fromRGB(145, 225, 255),
		allowsLockOn = false,
		allowsScanning = false,
		transitionDuration = SystemConstants.VISOR_TRANSITION_DURATION_SECONDS,
	},

	Scan = {
		id = "Scan",
		hudSectionName = "ScanHud",
		tintColor = Color3.fromRGB(30, 140, 210),
		tintTransparency = 0.82,
		colorCorrectionTint = Color3.fromRGB(145, 225, 255),
		saturation = -0.15,
		contrast = 0.1,
		bracketColor = Color3.fromRGB(80, 235, 255),
		reticleColor = Color3.fromRGB(130, 250, 220),
		allowsLockOn = true,
		allowsScanning = true,
		transitionDuration = SystemConstants.VISOR_TRANSITION_DURATION_SECONDS,
	},
}

return {
	Constants = SystemConstants,
	Visors = VisorConfigs,
}
