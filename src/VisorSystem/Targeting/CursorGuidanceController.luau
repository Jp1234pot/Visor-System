--!strict

local Workspace = game:GetService("Workspace")

local Types = require(script.Parent.Parent:WaitForChild("Shared"):WaitForChild("Types"))
local TargetDetector = require(script.Parent:WaitForChild("TargetDetector"))
local ModeEligibilityFilter = require(script.Parent:WaitForChild("ModeEligibilityFilter"))

type ScanMode = ModeEligibilityFilter.ScanMode

export type GuidanceSnapshot = {
	targetModel: Model?,
	targetPosition: Vector2?,
	eligibility: ModeEligibilityFilter.Eligibility?,
}

local CursorGuidanceController = {}

local function isBetterCandidate(
	candidate: Types.TargetCandidate,
	best: Types.TargetCandidate?
): boolean
	if not best then
		return true
	end

	if candidate.centerDelta ~= best.centerDelta then
		return candidate.centerDelta < best.centerDelta
	end

	return candidate.distanceStuds < best.distanceStuds
end

function CursorGuidanceController.GetGuidance(mode: ScanMode): GuidanceSnapshot
	local camera = Workspace.CurrentCamera
	if not camera then
		return {
			targetModel = nil,
			targetPosition = nil,
			eligibility = nil,
		}
	end

	local best: Types.TargetCandidate? = nil

	for _, candidate in ipairs(TargetDetector.GetAllCandidates(camera)) do
		if ModeEligibilityFilter.Evaluate(candidate, mode) == "ELIGIBLE"
			and isBetterCandidate(candidate, best) then
			best = candidate
		end
	end

	if not best then
		return {
			targetModel = nil,
			targetPosition = nil,
			eligibility = nil,
		}
	end

	return {
		targetModel = best.model,
		targetPosition = best.screenPos,
		eligibility = "ELIGIBLE",
	}
end

return CursorGuidanceController
