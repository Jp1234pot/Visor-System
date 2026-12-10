--!strict

local CollectionService = game:GetService("CollectionService")

local SharedFolder = script.Parent.Parent:WaitForChild("Shared")
local VisorConfigs = require(SharedFolder:WaitForChild("VisorConfigs"))

local CandidateDiscoveryService = {}

type CandidateSet = { [Instance]: boolean }

local targetTag: string = VisorConfigs.Constants.TARGET_TAG
local candidates: CandidateSet = {}
local connections: { RBXScriptConnection } = {}
local isStarted = false

local function addCandidate(instance: Instance): ()
	candidates[instance] = true
end

local function removeCandidate(instance: Instance): ()
	candidates[instance] = nil
end

function CandidateDiscoveryService.Start(): boolean
	if isStarted then
		return false
	end

	isStarted = true

	-- Connect first so additions/removals during the initial snapshot are not missed.
	table.insert(
		connections,
		CollectionService:GetInstanceAddedSignal(targetTag):Connect(addCandidate)
	)
	table.insert(
		connections,
		CollectionService:GetInstanceRemovedSignal(targetTag):Connect(removeCandidate)
	)

	for _, instance in ipairs(CollectionService:GetTagged(targetTag)) do
		addCandidate(instance)
	end

	return true
end

function CandidateDiscoveryService.GetCandidates(): { Instance }
	local result: { Instance } = {}

	for instance in pairs(candidates) do
		table.insert(result, instance)
	end

	return result
end

function CandidateDiscoveryService.GetCandidateCount(): number
	local count = 0

	for _ in pairs(candidates) do
		count += 1
	end

	return count
end

function CandidateDiscoveryService.Stop(): ()
	if not isStarted then
		return
	end

	isStarted = false

	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end

	table.clear(connections)
	table.clear(candidates)
end

return CandidateDiscoveryService
