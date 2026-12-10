--!strict

local Workspace = game:GetService("Workspace")

local Types = require(script.Parent.Parent:WaitForChild("Shared"):WaitForChild("Types"))
local TargetDetector = require(script.Parent:WaitForChild("TargetDetector"))
local ModeEligibilityFilter = require(script.Parent:WaitForChild("ModeEligibilityFilter"))

type ScanMode = ModeEligibilityFilter.ScanMode

export type Marker = {
	model: Model,
	position: Vector2,
	isPrimary: boolean,
	distanceStuds: number,
}

export type EdgeArrow = {
	model: Model,
	position: Vector2,
	angle: number,
	isPrimary: boolean,
	distanceStuds: number,
}

export type GuidanceSnapshot = {
	markers: { Marker },
	edgeArrows: { EdgeArrow },
	primaryPosition: Vector2?,
}

local CursorGuidanceController = {}

local MAX_VISIBLE_MARKERS = 12
local MAX_EDGE_ARROWS = 4
local EDGE_PADDING = 34

local function isBetterCandidate(candidate: Types.TargetCandidate, best: Types.TargetCandidate?): boolean
	if not best then
		return true
	end
	if candidate.centerDelta ~= best.centerDelta then
		return candidate.centerDelta < best.centerDelta
	end
	return candidate.distanceStuds < best.distanceStuds
end

local function projectForGuidance(camera: Camera, candidate: Types.TargetCandidate): (boolean, Vector2, Vector2)
	local viewport = camera.ViewportSize
	local center = viewport * 0.5
	local cameraPoint = camera.CFrame:PointToObjectSpace(candidate.focusPart.Position)
	local projected = candidate.screenPos
	local direction = projected - center

	-- Points behind the camera project with a reversed screen direction.
	if cameraPoint.Z > 0 then
		direction = -direction
	end

	local onScreen = cameraPoint.Z < 0
		and projected.X >= 0 and projected.Y >= 0
		and projected.X <= viewport.X and projected.Y <= viewport.Y
	return onScreen, projected, direction
end

local function edgePosition(direction: Vector2, viewport: Vector2): (Vector2, number)
	if direction.Magnitude < 0.001 then
		direction = Vector2.new(0, -1)
	end
	local unit = direction.Unit
	local half = viewport * 0.5
	local maxX = math.max(1, half.X - EDGE_PADDING)
	local maxY = math.max(1, half.Y - EDGE_PADDING)
	local scaleX = if math.abs(unit.X) > 0.001 then maxX / math.abs(unit.X) else math.huge
	local scaleY = if math.abs(unit.Y) > 0.001 then maxY / math.abs(unit.Y) else math.huge
	local scale = math.min(scaleX, scaleY)
	local position = half + unit * scale
	return position, math.atan2(unit.Y, unit.X) + math.pi * 0.5
end

function CursorGuidanceController.GetGuidance(mode: ScanMode): GuidanceSnapshot
	local camera = Workspace.CurrentCamera
	local empty: GuidanceSnapshot = { markers = {}, edgeArrows = {}, primaryPosition = nil }
	if not camera then
		return empty
	end

	local visibleCandidates: { Types.TargetCandidate } = {}
	local offscreenCandidates: { Types.TargetCandidate } = {}
	local primaryVisible: Types.TargetCandidate? = nil
	local primaryOffscreen: Types.TargetCandidate? = nil

	for _, candidate in ipairs(TargetDetector.GetAllCandidates(camera)) do
		if ModeEligibilityFilter.Evaluate(candidate, mode) == "ELIGIBLE" then
			local onScreen = projectForGuidance(camera, candidate)
			if onScreen then
				table.insert(visibleCandidates, candidate)
				if isBetterCandidate(candidate, primaryVisible) then
					primaryVisible = candidate
				end
			else
				table.insert(offscreenCandidates, candidate)
				if isBetterCandidate(candidate, primaryOffscreen) then
					primaryOffscreen = candidate
				end
			end
		end
	end

	table.sort(visibleCandidates, function(a, b)
		return isBetterCandidate(a, b)
	end)
	table.sort(offscreenCandidates, function(a, b)
		return isBetterCandidate(a, b)
	end)

	local snapshot: GuidanceSnapshot = { markers = {}, edgeArrows = {}, primaryPosition = nil }
	for index, candidate in ipairs(visibleCandidates) do
		if index > MAX_VISIBLE_MARKERS then
			break
		end
		table.insert(snapshot.markers, {
			model = candidate.model,
			position = candidate.screenPos,
			isPrimary = candidate == primaryVisible,
			distanceStuds = candidate.distanceStuds,
		})
		if candidate == primaryVisible then
			snapshot.primaryPosition = candidate.screenPos
		end
	end

	local viewport = camera.ViewportSize
	for index, candidate in ipairs(offscreenCandidates) do
		if index > MAX_EDGE_ARROWS then
			break
		end
		local _, _, direction = projectForGuidance(camera, candidate)
		local position, angle = edgePosition(direction, viewport)
		table.insert(snapshot.edgeArrows, {
			model = candidate.model,
			position = position,
			angle = angle,
			isPrimary = candidate == primaryOffscreen,
			distanceStuds = candidate.distanceStuds,
		})
	end

	return snapshot
end

return CursorGuidanceController
