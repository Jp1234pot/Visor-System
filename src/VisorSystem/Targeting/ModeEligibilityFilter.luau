--!strict

local SharedFolder = script.Parent.Parent:WaitForChild("Shared")
local Types = require(SharedFolder:WaitForChild("Types"))
local VisorTypes = require(SharedFolder:WaitForChild("VisorTypes"))
local VisorRules = require(SharedFolder:WaitForChild("VisorRules"))

export type Eligibility = "ELIGIBLE" | "INELIGIBLE" | "UNKNOWN"
export type ScanMode = VisorTypes.ScanMode

local ModeEligibilityFilter = {}

local ATTRIBUTE_BY_MODE: { [ScanMode]: string } = {
	SCAN = "Scannable",
	X_RAY = "XRayEligible",
	THERMAL = "HasHeatSignature",
}

function ModeEligibilityFilter.Evaluate(candidate: Types.TargetCandidate, mode: ScanMode): Eligibility
	local attributeName = ATTRIBUTE_BY_MODE[mode]
	if not attributeName then return "UNKNOWN" end
	local okValue, value = pcall(function() return candidate.model:GetAttribute(attributeName) end)
	local okSpectral, spectral = pcall(function() return candidate.model:GetAttribute("Spectral") end)
	if not okValue then return "UNKNOWN" end
	return VisorRules.EvaluateEligibility(mode, value, okSpectral and spectral == true)
end

return ModeEligibilityFilter
