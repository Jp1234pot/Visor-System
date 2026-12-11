--!strict
local VisorRules = {}
export type Eligibility = "ELIGIBLE" | "INELIGIBLE" | "UNKNOWN"
export type VisualOwner = "X_RAY" | "THERMAL"
function VisorRules.ClampUnit(value: any, fallback: number?): number
	local safeFallback = if type(fallback) == "number" and fallback == fallback then math.clamp(fallback, 0, 1) else 0
	if type(value) ~= "number" or value ~= value then return safeFallback end
	return math.clamp(value, 0, 1)
end
function VisorRules.GetHeatRampPosition(value: any): (string, number)
	local heat = VisorRules.ClampUnit(value, 0)
	if heat < 0.5 then return "COLD_TO_WARM", heat * 2 end
	return "WARM_TO_HOT", (heat - 0.5) * 2
end
function VisorRules.ResolveDefaultMode(configuredMode: string, scanAvailable: boolean): string
	if configuredMode == "SCAN" and not scanAvailable then return "THERMAL" end
	if configuredMode == "SCAN" or configuredMode == "X_RAY" or configuredMode == "THERMAL" then
		return configuredMode
	end
	return if scanAvailable then "SCAN" else "THERMAL"
end
function VisorRules.ResolveModeTransition(currentMode: string, requestedMode: string, scanAvailable: boolean): (string, boolean)
	if requestedMode == "SCAN" and not scanAvailable then return currentMode, false end
	return requestedMode, true
end
function VisorRules.GetModeAvailability(mode: string, scanAvailable: boolean): string
	if mode == "SCAN" and not scanAvailable then return "UNAVAILABLE" end
	return "AVAILABLE"
end
function VisorRules.EvaluateEligibility(mode: string, attributeValue: any, spectral: boolean): Eligibility
	if spectral then
		return if mode == "X_RAY" then "ELIGIBLE" else "INELIGIBLE"
	end
	if type(attributeValue) ~= "boolean" then return "UNKNOWN" end
	return if attributeValue then "ELIGIBLE" else "INELIGIBLE"
end
function VisorRules.ResolveVisualOwner(spectral: boolean, xrayEligible: boolean, thermalEligible: boolean): VisualOwner?
	if spectral then return "X_RAY" end
	if thermalEligible then return "THERMAL" end
	if xrayEligible then return "X_RAY" end
	return nil
end
return table.freeze(VisorRules)
