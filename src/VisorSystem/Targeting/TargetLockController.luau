--!strict

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local VisorSystemFolder = script.Parent.Parent
local SharedFolder = VisorSystemFolder:WaitForChild("Shared")

local Types = require(SharedFolder:WaitForChild("Types"))
local VisorConfigs = require(SharedFolder:WaitForChild("VisorConfigs"))
local TargetDetector = require(script.Parent:WaitForChild("TargetDetector"))

type TargetCandidate = Types.TargetCandidate
type TargetSnapshot = Types.TargetSnapshot
type VisorConfig = Types.VisorConfig
type LockStateListener = Types.LockStateListener

local Constants = VisorConfigs.Constants

local TargetLockController = {}

local state: Types.TargetLockState = "IDLE"
local currentCandidate: TargetCandidate? = nil

local acquisitionElapsed = 0
local lostElapsed = 0
local scanState: Types.ScanState = "IDLE"
local scanProgress = 0

local listeners: { [LockStateListener]: boolean } = {}

local function makeSnapshot(): TargetSnapshot
	local candidate = currentCandidate

	return {
		state = state,
		targetModel = if candidate then candidate.model else nil,
		targetKey = if candidate then candidate.targetKey else nil,
		displayName = if candidate then candidate.displayName else nil,
		worldPosition = if candidate then candidate.focusPart.Position else nil,
		screenPosition = if candidate then candidate.screenPos else nil,
		onScreen = candidate ~= nil,
		distanceStuds = if candidate then candidate.distanceStuds else nil,
		isScannable = if candidate then candidate.isScannable else false,
		isScanned = if candidate then candidate.isScanned else false,
		scanState = scanState,
		scanProgress = scanProgress,
		acquisitionProgress = math.clamp(
			acquisitionElapsed / Constants.ACQUISITION_DURATION_SECONDS,
			0,
			1
		),
	}
end

local function publish(): TargetSnapshot
	local snapshot = makeSnapshot()

	for listener in pairs(listeners) do
		task.spawn(function()
			local ok, err = pcall(listener, snapshot)
			if not ok then
				warn("[VisorSystem] Target lock listener failed:", err)
			end
		end)
	end

	return snapshot
end

local function resetTarget(): ()
	currentCandidate = nil
	acquisitionElapsed = 0
	lostElapsed = 0
	scanState = "IDLE"
	scanProgress = 0
	state = "IDLE"
end

local function isVisible(candidate: TargetCandidate): boolean
	local camera = Workspace.CurrentCamera
	if not camera then
		return false
	end

	if not candidate.model:IsDescendantOf(Workspace)
		or not candidate.focusPart:IsDescendantOf(candidate.model) then
		return false
	end

	local localPlayer = Players.LocalPlayer
	local character = if localPlayer then localPlayer.Character else nil

	local raycastParams = RaycastParams.new()
	raycastParams.FilterType = Enum.RaycastFilterType.Exclude
	raycastParams.FilterDescendantsInstances = if character
		then { character }
		else {}

	local origin = camera.CFrame.Position
	local direction = candidate.focusPart.Position - origin

	if direction.Magnitude <= 0 then
		return true
	end

	local result = Workspace:Raycast(origin, direction, raycastParams)

	return result == nil
		or result.Instance:IsDescendantOf(candidate.model)
end

local function sameTarget(
	a: TargetCandidate?,
	b: TargetCandidate?
): boolean
	return a ~= nil and b ~= nil and a.model == b.model
end

function TargetLockController.GetSnapshot(): TargetSnapshot
	return makeSnapshot()
end

function TargetLockController.Subscribe(
	listener: LockStateListener
): () -> ()
	listeners[listener] = true
	task.spawn(listener, makeSnapshot())

	return function()
		listeners[listener] = nil
	end
end

function TargetLockController.Release(): TargetSnapshot
	resetTarget()
	return publish()
end

function TargetLockController.Update(
	deltaTime: number,
	visorConfig: VisorConfig
): TargetSnapshot
	local dt = math.max(deltaTime, 0)

	if not visorConfig.allowsLockOn then
		if state ~= "IDLE" then
			resetTarget()
			return publish()
		end

		return makeSnapshot()
	end

	local bestCandidate = TargetDetector.GetBestCandidate()

	if state == "IDLE" or state == "CANDIDATE" then
		if not bestCandidate then
			if state ~= "IDLE" then
				resetTarget()
				return publish()
			end

			return makeSnapshot()
		end

		if not sameTarget(currentCandidate, bestCandidate) then
			currentCandidate = bestCandidate
			acquisitionElapsed = 0
			state = "ACQUIRING"
		else
			currentCandidate = bestCandidate
		end

		acquisitionElapsed += dt

		if acquisitionElapsed >= Constants.ACQUISITION_DURATION_SECONDS then
			state = "LOCKED"
			lostElapsed = 0
		else
			state = "ACQUIRING"
		end

		return publish()
	end

	if state == "ACQUIRING" then
		if not bestCandidate then
			resetTarget()
			return publish()
		end

		if not sameTarget(currentCandidate, bestCandidate) then
			currentCandidate = bestCandidate
			acquisitionElapsed = 0
		else
			currentCandidate = bestCandidate
		end

		acquisitionElapsed += dt

		if acquisitionElapsed >= Constants.ACQUISITION_DURATION_SECONDS then
			state = "LOCKED"
			lostElapsed = 0
		end

		return publish()
	end

	if state == "LOCKED" or state == "TEMPORARILY_OCCLUDED" then
		local matchedCandidate: TargetCandidate? = nil

		if currentCandidate then
			for _, candidate in ipairs(TargetDetector.GetCandidates()) do
				if candidate.model == currentCandidate.model then
					matchedCandidate = candidate
					break
				end
			end
		end

		if matchedCandidate then
			currentCandidate = matchedCandidate

			if isVisible(matchedCandidate) then
				state = "LOCKED"
				lostElapsed = 0
			else
				state = "TEMPORARILY_OCCLUDED"
				lostElapsed += dt
			end
		else
			state = "TEMPORARILY_OCCLUDED"
			lostElapsed += dt
		end

		if lostElapsed >= Constants.OCCLUSION_GRACE_SECONDS then
			state = "LOST"
			publish()
			resetTarget()
		end

		return publish()
	end

	if state == "LOST" then
		lostElapsed += dt

		if lostElapsed >= Constants.LOST_RESET_SECONDS then
			resetTarget()
		end

		return publish()
	end

	return makeSnapshot()
end

return TargetLockController
