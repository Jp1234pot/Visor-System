--!strict

local SharedFolder = script.Parent.Parent:WaitForChild("Shared")
local Types = require(SharedFolder:WaitForChild("Types"))
local VisorTypes = require(SharedFolder:WaitForChild("VisorTypes"))

export type Eligibility = "ELIGIBLE" | "INELIGIBLE" | "UNKNOWN"
export type ScanMode = VisorTypes.ScanMode

local ModeEligibilityFilter = {}

local ATTRIBUTE_BY_MODE: { [ScanMode]: string } = {
	SCAN = "Scannable",
	X_RAY = "XRayEligible",
	THERMAL = "HasHeatSignature",
}

function ModeEligibilityFilter.Evaluate(
	candidate: Types.TargetCandidate,
	mode: ScanMode
): Eligibility
	local attributeName = ATTRIBUTE_BY_MODE[mode]
	if not attributeName then
		return "UNKNOWN"
	end

	local ok, value = pcall(function()
		return candidate.model:GetAttribute(attributeName)
	end)

	if not ok or type(value) ~= "boolean" then
		return "UNKNOWN"
	end

	return if value then "ELIGIBLE" else "INELIGIBLE"
end

return ModeEligibilityFilter
