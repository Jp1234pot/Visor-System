--!strict

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local SharedFolder = script.Parent.Parent:WaitForChild("Shared")
local Types = require(SharedFolder:WaitForChild("Types"))
local VisorTypes = require(SharedFolder:WaitForChild("VisorTypes"))
local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local VisorConfigs = require(SharedFolder:WaitForChild("VisorConfigs"))
local ScanValidation = require(SharedFolder:WaitForChild("ScanValidation"))
local SnapshotSerializer = require(SharedFolder:WaitForChild("SnapshotSerializer"))
local VisorShell = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("VisorShell"))
local TargetDetector = require(script.Parent:WaitForChild("TargetDetector"))
local TargetPropertyCollector = require(script.Parent:WaitForChild("TargetPropertyCollector"))
local DataAvailabilityController = require(script.Parent:WaitForChild("DataAvailabilityController"))
local ModeEligibilityFilter = require(script.Parent:WaitForChild("ModeEligibilityFilter"))
local EncounterRecordStore = require(script.Parent:WaitForChild("EncounterRecordStore"))

type TargetCandidate = Types.TargetCandidate
type ScanMode = VisorTypes.ScanMode
type ScanState = "STANDBY" | "TARGET_ACQUIRED" | "ANALYZING" | "ARCHIVED"
type ScanResult = VisorTypes.SnapshotRecord
type TargetProperties = Types.TargetProperties

export type ScanSnapshot = {
	state: ScanState,
	mode: ScanMode?,
	targetModel: Model?,
	targetKey: string?,
	displayName: string?,
	progress: number,
	result: ScanResult?,
	reason: string?,
}

type ScanListener = (snapshot: ScanSnapshot) -> ()

local ScanCoordinator = {}

local state: ScanState = "STANDBY"
local activeMode: ScanMode? = nil
local activeCandidate: TargetCandidate? = nil
local elapsedSeconds = 0
local result: ScanResult? = nil
local lastReason: string? = nil
local isStarted = false
local listeners: { [ScanListener]: boolean } = {}

local function getScanDuration(): number
	local configured = VisorConfigs.Constants.SCAN_DURATION_SECONDS
	if type(configured) ~= "number" or configured <= 0 then
		return 2
	end
	return configured
end

local function makeSnapshot(): ScanSnapshot
	local duration = getScanDuration()
	local progress = 0

	if state == "ANALYZING" then
		progress = math.clamp(elapsedSeconds / duration, 0, 1)
	elseif state == "ARCHIVED" then
		progress = 1
	end

	local candidate = activeCandidate
	return table.freeze({
		state = state,
		mode = activeMode,
		targetModel = candidate and candidate.model or nil,
		targetKey = candidate and candidate.targetKey or nil,
		displayName = candidate and candidate.displayName or nil,
		progress = progress,
		result = result,
		reason = lastReason,
	})
end

local function publish(): ScanSnapshot
	local snapshot = makeSnapshot()
	local listenersSnapshot: { ScanListener } = {}

	for listener in pairs(listeners) do
		table.insert(listenersSnapshot, listener)
	end

	for _, listener in ipairs(listenersSnapshot) do
		if listeners[listener] then
			task.spawn(function()
				local ok, err = pcall(listener, snapshot)
				if not ok then
					warn("[VisorSystem] ScanCoordinator listener failed:", err)
				end
			end)
		end
	end

	return snapshot
end

local function reset(reason: string?): ()
	state = "STANDBY"
	activeMode = nil
	activeCandidate = nil
	elapsedSeconds = 0
	result = nil
	lastReason = reason
end

local function resolveCurrentCandidate(): (TargetCandidate?, string?)
	local previousCandidate = activeCandidate
	if not previousCandidate or activeMode ~= "SCAN" then return nil, "NO_ACTIVE_SCAN" end
	local camera = Workspace.CurrentCamera
	if not camera then return nil, "CAMERA_UNAVAILABLE" end

	-- Re-resolve through the live discovery set so removing the tag invalidates the scan.
	local candidate = TargetDetector.GetCandidateForModel(previousCandidate.model, camera, nil)
	if not candidate then return nil, "DISCOVERY_LOST" end
	if not candidate.model:IsDescendantOf(Workspace)
		or not candidate.focusPart:IsDescendantOf(candidate.model) then
		return nil, "TARGET_UNAVAILABLE"
	end
	if ModeEligibilityFilter.Evaluate(candidate, "SCAN") ~= "ELIGIBLE" then
		return nil, "TARGET_INELIGIBLE"
	end

	local origin = camera.CFrame.Position
	local offset = candidate.focusPart.Position - origin
	local distance = offset.Magnitude
	if not ScanValidation.IsWithinRange(distance, VisorConfigs.Constants.MAX_ACQUISITION_DISTANCE_STUDS) or distance == 0 then
		return nil, "OUT_OF_RANGE"
	end
	local direction = offset.Unit
	if not ScanValidation.IsWithinCone(
		camera.CFrame.LookVector:Dot(direction),
		VisorConfigs.Constants.SCAN_FOV_HALF_ANGLE_DEGREES
	) then
		return nil, "OUTSIDE_SCAN_FOV"
	end

	local raycastParams = RaycastParams.new()
	raycastParams.FilterType = Enum.RaycastFilterType.Exclude
	raycastParams.IgnoreWater = true
	local exclusions: { Instance } = {}
	local localPlayer = Players.LocalPlayer
	local character = if localPlayer then localPlayer.Character else nil
	if character then table.insert(exclusions, character) end
	raycastParams.FilterDescendantsInstances = exclusions
	local hit = Workspace:Raycast(origin, offset, raycastParams)
	if not hit or not hit.Instance:IsDescendantOf(candidate.model) then
		return nil, "LINE_OF_SIGHT_BLOCKED"
	end
	return candidate, nil
end

local function makeBaseScanResult(
	candidate: TargetCandidate,
	properties: TargetProperties
): ScanResult
	local velocity = properties.velocity
	local velocityValue = if typeof(velocity) == "Vector3"
		then {
			x = velocity.X,
			y = velocity.Y,
			z = velocity.Z,
		}
		else nil

	return SnapshotSerializer.Serialize({
		schemaVersion = 1,
		recordType = "SCAN_RESULT",
		observationScope = "CLIENT_VISIBLE",
		mode = "SCAN",
		targetKey = candidate.targetKey,
		displayName = candidate.displayName,
		observations = {
			hasHumanoid = properties.hasHumanoid,
			health = properties.health,
			maxHealth = properties.maxHealth,
			isAlive = properties.isAlive,
			isMoving = properties.isMoving,
			velocity = velocityValue,
			isPlayer = properties.isPlayer,
			isNPC = properties.isNPC,
		},
	})
end

function ScanCoordinator.Start(): boolean
	if isStarted then
		return false
	end

	reset(nil)
	isStarted = true
	return true
end

function ScanCoordinator.OnModeChanged(newMode: ScanMode, _previousMode: ScanMode): ()
	if not isStarted then
		return
	end

	if newMode ~= "SCAN"
		and (state == "TARGET_ACQUIRED" or state == "ANALYZING") then
		ScanCoordinator.Cancel("MODE_CHANGED")
	end
end

function ScanCoordinator.BeginScan(model: Model): boolean
	if not isStarted or typeof(model) ~= "Instance" or not model:IsA("Model") then
		return false
	end

	if not VisorConfig.Capabilities.ScanAvailable or VisorShell.GetMode() ~= "SCAN" then
		return false
	end

	if state ~= "STANDBY" and state ~= "ARCHIVED" then
		return false
	end

	local okCandidate, candidate = pcall(function()
		return TargetDetector.GetCandidateForModel(model, nil, "SCAN")
	end)
	if not okCandidate or not candidate
		or ModeEligibilityFilter.Evaluate(candidate, "SCAN") ~= "ELIGIBLE" then
		return false
	end

	activeMode = "SCAN"
	activeCandidate = candidate
	elapsedSeconds = 0
	result = nil
	lastReason = nil
	state = "TARGET_ACQUIRED"
	publish()
	return true
end

function ScanCoordinator.Update(deltaTime: number): ScanSnapshot
	if not isStarted then
		return makeSnapshot()
	end

	if state == "TARGET_ACQUIRED" then
		state = "ANALYZING"
		elapsedSeconds = 0
		return publish()
	end

	if state ~= "ANALYZING" then
		return makeSnapshot()
	end

	if VisorShell.GetMode() ~= "SCAN" then
		ScanCoordinator.Cancel("MODE_CHANGED")
		return makeSnapshot()
	end

	local okResolve, refreshed, invalidReason = pcall(resolveCurrentCandidate)
	if not okResolve or not refreshed then
		local reason = if okResolve then invalidReason else "TARGET_VALIDATION_FAILED"
		ScanCoordinator.Cancel(reason or "TARGET_UNAVAILABLE")
		return makeSnapshot()
	end
	activeCandidate = refreshed

	local dt = if deltaTime == deltaTime and deltaTime > 0 then math.min(deltaTime, 0.25) else 0
	elapsedSeconds += dt

	if elapsedSeconds >= getScanDuration() then
		local okProperties, latestProperties = pcall(function()
			return TargetPropertyCollector.Collect(refreshed.model, refreshed.focusPart)
		end)
		if not okProperties then
			ScanCoordinator.Cancel("DATA_COLLECTION_FAILED")
			return makeSnapshot()
		end

		local okBaseResult, baseResult = pcall(function()
			return makeBaseScanResult(refreshed, latestProperties)
		end)
		if not okBaseResult then
			ScanCoordinator.Cancel("SNAPSHOT_SERIALIZATION_FAILED")
			return makeSnapshot()
		end

		-- Client Intelligence is optional enrichment. A failure here must not
		-- discard an otherwise valid baseline SCAN result.
		local okEnrichment, enrichment = pcall(function()
			return DataAvailabilityController.Collect(refreshed, "SCAN")
		end)
		local clientIntelligence = if okEnrichment
			then { status = "COLLECTED", data = enrichment.data }
			else { status = "COLLECTION_FAILED" }

		local okResult, completedResult = pcall(function()
			return SnapshotSerializer.Serialize({
				schemaVersion = 1,
				recordType = "SCAN_RESULT",
				observationScope = "CLIENT_VISIBLE",
				mode = "SCAN",
				targetKey = refreshed.targetKey,
				displayName = refreshed.displayName,
				baseScanRecord = baseResult.data,
				clientIntelligence = clientIntelligence,
			})
		end)
		if not okResult then
			ScanCoordinator.Cancel("SNAPSHOT_SERIALIZATION_FAILED")
			return makeSnapshot()
		end

		result = completedResult
		if refreshed.targetKey ~= nil then
			local okRecord, recorded = pcall(function()
				return EncounterRecordStore.RecordCompletedScan(
					refreshed.targetKey,
					refreshed.displayName,
					latestProperties,
					os.time()
				)
			end)
			if not okRecord then
				warn("[VisorSystem] Encounter record creation failed:", recorded)
			elseif not recorded then
				warn("[VisorSystem] Completed scan has no merge-safe identity; encounter record was not created")
			end
		end
		state = "ARCHIVED"
		elapsedSeconds = getScanDuration()
		lastReason = nil
	end

	return publish()
end

function ScanCoordinator.Cancel(reason: string?): ScanSnapshot
	if state == "STANDBY" or state == "ARCHIVED" then
		if state == "STANDBY" and reason ~= nil then
			lastReason = reason
		end
		return makeSnapshot()
	end

	reset(reason or "CANCELLED")
	return publish()
end

function ScanCoordinator.GetSnapshot(): ScanSnapshot
	return makeSnapshot()
end

function ScanCoordinator.Subscribe(listener: ScanListener): () -> ()
	if type(listener) ~= "function" then
		return function() end
	end

	listeners[listener] = true
	local connected = true

	task.spawn(function()
		if listeners[listener] then
			local ok, err = pcall(listener, makeSnapshot())
			if not ok then
				warn("[VisorSystem] ScanCoordinator listener failed:", err)
			end
		end
	end)

	return function()
		if not connected then
			return
		end
		connected = false
		listeners[listener] = nil
	end
end

function ScanCoordinator.Stop(): ()
	if not isStarted then
		return
	end

	isStarted = false
	reset("STOPPED")
	publish()
	table.clear(listeners)
end

return ScanCoordinator
