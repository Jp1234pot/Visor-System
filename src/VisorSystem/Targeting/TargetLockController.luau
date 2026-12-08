--!strict

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local SharedFolder = script.Parent.Parent:WaitForChild("Shared")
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

local function isCandidateInstanceUsable(candidate: TargetCandidate): boolean
	local ok, usable = pcall(function()
		return candidate.model:IsDescendantOf(Workspace)
			and candidate.focusPart:IsDescendantOf(candidate.model)
	end)
	return ok and usable
end

local function isOnScreen(candidate: TargetCandidate, camera: Camera?): boolean
	if not camera or not isCandidateInstanceUsable(candidate) then
		return false
	end

	local ok, onScreen = pcall(function()
		local point, visible = camera:WorldToViewportPoint(candidate.focusPart.Position)
		local size = camera.ViewportSize
		return visible
			and point.Z > 0
			and point.X >= 0
			and point.Y >= 0
			and point.X <= size.X
			and point.Y <= size.Y
	end)

	return ok and onScreen
end

local function isOccluded(candidate: TargetCandidate): boolean
	local camera = Workspace.CurrentCamera
	if not camera or not isCandidateInstanceUsable(candidate) then
		return true
	end

	local localPlayer = Players.LocalPlayer
	local character = if localPlayer then localPlayer.Character else nil

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = if character then { character } else {}
	params.IgnoreWater = true

	local origin = camera.CFrame.Position
	local direction = candidate.focusPart.Position - origin
	if direction.Magnitude <= 0 then
		return false
	end

	local result = Workspace:Raycast(origin, direction, params)
	return result ~= nil and not result.Instance:IsDescendantOf(candidate.model)
end

local function makeSnapshot(): TargetSnapshot
	local candidate = currentCandidate
	local usable = candidate ~= nil and isCandidateInstanceUsable(candidate)
	local camera = Workspace.CurrentCamera

	local worldPosition: Vector3? = nil
	local screenPosition: Vector2? = nil
	local distanceStuds: number? = nil
	local onScreen = false
	local targetProperties = if usable and candidate
		then candidate.properties
		else nil

	if candidate and usable then
		local ok, values = pcall(function()
			local position = candidate.focusPart.Position
			local projected = camera and camera:WorldToViewportPoint(position) or nil
			return {
				worldPosition = position,
				screenPosition = if projected
					then Vector2.new(projected.X, projected.Y)
					else candidate.screenPos,
				distanceStuds = if camera
					then (position - camera.CFrame.Position).Magnitude
					else candidate.distanceStuds,
			}
		end)

		if ok and values then
			worldPosition = values.worldPosition
			screenPosition = values.screenPosition
			distanceStuds = values.distanceStuds
			onScreen = isOnScreen(candidate, camera)
		end
	end

	return {
		state = state,
		targetModel = if usable then candidate and candidate.model else nil,
		targetKey = if usable then candidate and candidate.targetKey else nil,
		displayName = if usable then candidate and candidate.displayName else nil,
		worldPosition = worldPosition,
		screenPosition = screenPosition,
		onScreen = onScreen,
		distanceStuds = distanceStuds,
		isScannable = if usable then candidate and candidate.isScannable or false else false,
		isScanned = if usable then candidate and candidate.isScanned or false else false,
		scanState = scanState,
		scanProgress = scanProgress,
		acquisitionProgress = math.clamp(
			acquisitionElapsed / math.max(Constants.ACQUISITION_DURATION_SECONDS, 0.001),
			0,
			1
		),
		targetProperties = targetProperties,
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

local function clearTarget(): ()
	currentCandidate = nil
	acquisitionElapsed = 0
	lostElapsed = 0
	scanState = "IDLE"
	scanProgress = 0
	state = "IDLE"
end

local function enterLostState(): ()
	state = "LOST"
	lostElapsed = 0
	scanState = "IDLE"
	scanProgress = 0
end

local function sameTarget(a: TargetCandidate?, b: TargetCandidate?): boolean
	return a ~= nil and b ~= nil and a.model == b.model
end

function TargetLockController.GetSnapshot(): TargetSnapshot
	return makeSnapshot()
end

function TargetLockController.Subscribe(listener: LockStateListener): () -> ()
	if type(listener) ~= "function" then
		return function() end
	end

	listeners[listener] = true

	task.spawn(function()
		if listeners[listener] then
			local ok, err = pcall(listener, makeSnapshot())
			if not ok then
				warn("[VisorSystem] Target lock listener failed:", err)
			end
		end
	end)

	local connected = true
	return function()
		if not connected then
			return
		end
		connected = false
		listeners[listener] = nil
	end
end

function TargetLockController.Release(): TargetSnapshot
	clearTarget()
	return publish()
end

function TargetLockController.Update(deltaTime: number, visorConfig: VisorConfig): TargetSnapshot
	local dt = if deltaTime == deltaTime and deltaTime > 0 then math.min(deltaTime, 0.25) else 0

	if not visorConfig.allowsLockOn then
		if state ~= "IDLE" then
			clearTarget()
			return publish()
		end
		return makeSnapshot()
	end

	-- Keep LOST observable for its configured reset interval.
	if state == "LOST" then
		lostElapsed += dt
		if lostElapsed >= Constants.LOST_RESET_SECONDS then
			clearTarget()
		end
		return publish()
	end

	local startedAcquisition = false

	if state == "IDLE" then
		local best = TargetDetector.GetBestCandidate()

		if not best then
			return makeSnapshot()
		end

		currentCandidate = best
		acquisitionElapsed = 0
		state = "ACQUIRING"
		startedAcquisition = true
	end

	if state == "ACQUIRING" then
		-- Reuse the candidate already discovered during this update.
		-- Only perform another full search on subsequent updates.
		local best = if startedAcquisition
			then currentCandidate
			else TargetDetector.GetBestCandidate()

		if not best then
			clearTarget()
			return publish()
		end

		if not sameTarget(currentCandidate, best) then
			currentCandidate = best
			acquisitionElapsed = 0
		else
			currentCandidate = best
		end

		acquisitionElapsed += dt

		if acquisitionElapsed >= Constants.ACQUISITION_DURATION_SECONDS then
			state = "LOCKED"
			lostElapsed = 0
		end

		return publish()
	end

	if state == "LOCKED" or state == "TEMPORARILY_OCCLUDED" then
		local previous = currentCandidate
		if not previous then
			enterLostState()
			return publish()
		end

		local refreshed = TargetDetector.GetCandidateForModel(previous.model)
		if not refreshed then
			enterLostState()
			return publish()
		end

		currentCandidate = refreshed

		if isOccluded(refreshed) then
			state = "TEMPORARILY_OCCLUDED"
			lostElapsed += dt
			if lostElapsed >= Constants.OCCLUSION_GRACE_SECONDS then
				enterLostState()
			end
		else
			state = "LOCKED"
			lostElapsed = 0
		end

		return publish()
	end

	return makeSnapshot()
end

return TargetLockController
