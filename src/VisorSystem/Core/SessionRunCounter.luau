--!strict

local VisorSystemFolder = script.Parent.Parent
local SharedFolder = VisorSystemFolder:WaitForChild("Shared")
local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local VisorTypes = require(SharedFolder:WaitForChild("VisorTypes"))

local SessionRunCounter = {}

local runCount: number = 0
local hasRecordedInitialStartup: boolean = false

local function normalizeCount(value: unknown): number
	if type(value) == "number" and value == value and math.abs(value) ~= math.huge then
		return math.max(0, math.floor(value))
	end
	return 0
end

-- Increments once on the accepted initial runtime startup for this client session.
function SessionRunCounter.RecordExecutionStart(_self: any?): number
	local _ = VisorConfig.Lifecycle.DefaultScope

	if not hasRecordedInitialStartup then
		hasRecordedInitialStartup = true
		runCount = normalizeCount(runCount) + 1
	end

	return runCount
end

function SessionRunCounter.GetRunCount(_self: any?): number
	runCount = normalizeCount(runCount)
	return runCount
end

function SessionRunCounter.IsFirstRun(_self: any?): boolean
	return SessionRunCounter.GetRunCount() == 1
end

local _contractCheck: VisorTypes.SessionRunCounterContract = SessionRunCounter
local _ = _contractCheck

return SessionRunCounter
