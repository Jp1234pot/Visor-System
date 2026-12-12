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
	SCAN_FOV_HALF_ANGLE_DEGREES: number,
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
	SCAN_FOV_HALF_ANGLE_DEGREES = 6,
	DEFAULT_HEAT_SIGNATURE = false,
	DEFAULT_SCANNABLE = false,
	DEFAULT_SCANNED = false,
}

local VisorConfigs: { [Types.VisorId]: Types.VisorConfig } = {
	SCAN = {
		id = "SCAN",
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
	X_RAY = {
		id = "X_RAY",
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
	THERMAL = {
		id = "THERMAL",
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
}

return {
	Constants = SystemConstants,
	Visors = VisorConfigs,
}
