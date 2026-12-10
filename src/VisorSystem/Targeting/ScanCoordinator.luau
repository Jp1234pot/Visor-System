--!strict

local SharedFolder = script.Parent.Parent:WaitForChild("Shared")
local Types = require(SharedFolder:WaitForChild("Types"))
local VisorTypes = require(SharedFolder:WaitForChild("VisorTypes"))
local VisorConfigs = require(SharedFolder:WaitForChild("VisorConfigs"))
local VisorShell = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("VisorShell"))
local TargetDetector = require(script.Parent:WaitForChild("TargetDetector"))
local ModeEligibilityFilter = require(script.Parent:WaitForChild("ModeEligibilityFilter"))
local DataAvailabilityController = require(script.Parent:WaitForChild("DataAvailabilityController"))

type TargetCandidate = Types.TargetCandidate
type ScanMode = VisorTypes.ScanMode
type ScanState = "STANDBY" | "TARGET_ACQUIRED" | "ANALYZING" | "ARCHIVED"
type ScanResult = VisorTypes.SnapshotRecord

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
local unsubscribeModeChanged: (() -> ())? = nil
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

local function resolveCurrentCandidate(): TargetCandidate?
	local candidate = activeCandidate
	local mode = activeMode
	if not candidate or not mode then
		return nil
	end

	local ok, refreshed = pcall(function()
		return TargetDetector.GetCandidateForModel(candidate.model, nil, mode)
	end)

	if not ok or not refreshed then
		return nil
	end

	if ModeEligibilityFilter.Evaluate(refreshed, mode) ~= "ELIGIBLE" then
		return nil
	end

	return refreshed
end

function ScanCoordinator.Start(): boolean
	if isStarted then
		return false
	end

	isStarted = true
	local unsubscribe = VisorShell.OnModeChanged(function(newMode: ScanMode)
		if activeMode ~= nil and newMode ~= activeMode
			and (state == "TARGET_ACQUIRED" or state == "ANALYZING") then
			ScanCoordinator.Cancel("MODE_CHANGED")
		end
	end)

	if type(unsubscribe) == "function" then
		unsubscribeModeChanged = unsubscribe
	end

	return true
end

function ScanCoordinator.BeginScan(model: Model): boolean
	if not isStarted or typeof(model) ~= "Instance" or not model:IsA("Model") then
		return false
	end

	if state ~= "STANDBY" and state ~= "ARCHIVED" then
		return false
	end

	local mode = VisorShell.GetMode()
	local candidate = TargetDetector.GetCandidateForModel(model, nil, mode)
	if not candidate or ModeEligibilityFilter.Evaluate(candidate, mode) ~= "ELIGIBLE" then
		return false
	end

	activeMode = mode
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

	local refreshed = resolveCurrentCandidate()
	if not refreshed then
		ScanCoordinator.Cancel("TARGET_UNAVAILABLE")
		return makeSnapshot()
	end
	activeCandidate = refreshed

	local dt = if deltaTime == deltaTime and deltaTime > 0 then math.min(deltaTime, 0.25) else 0
	elapsedSeconds += dt

	if elapsedSeconds >= getScanDuration() then
		local mode = activeMode
		if mode == nil then
			ScanCoordinator.Cancel("MODE_UNAVAILABLE")
			return makeSnapshot()
		end

		result = DataAvailabilityController.Collect(refreshed, mode)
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

	local unsubscribe = unsubscribeModeChanged
	unsubscribeModeChanged = nil
	if unsubscribe then
		pcall(unsubscribe)
	end

	table.clear(listeners)
end

return ScanCoordinator
