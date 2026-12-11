--!strict

local Types = require(script.Parent.Parent:WaitForChild("Shared"):WaitForChild("Types"))

type TargetProperties = Types.TargetProperties
export type FieldStatus = "AVAILABLE" | "UNAVAILABLE" | "UNKNOWN"
export type ObservedField = {
	status: FieldStatus,
	value: number | boolean?,
}
export type EncounterObservation = {
	observedAtUnix: number,
	hasHumanoid: ObservedField,
	health: ObservedField,
	maxHealth: ObservedField,
	isAlive: ObservedField,
	isPlayer: ObservedField,
	isNPC: ObservedField,
}
export type EncounterRecord = {
	schemaVersion: number,
	identityKey: string,
	identitySource: "EXPLICIT_ID" | "REGISTRY_KEY",
	displayName: string,
	firstObservedAtUnix: number,
	lastObservedAtUnix: number,
	scanCount: number,
	latestObservation: EncounterObservation,
}

local EncounterRecordStore = {}
local records: { [string]: EncounterRecord } = {}
local MAX_RECORDS = 128

local function finiteNumber(value: unknown): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function numberField(value: number?): ObservedField
	if finiteNumber(value) then
		return { status = "AVAILABLE", value = value }
	end
	return { status = "UNKNOWN" }
end

local function booleanField(value: boolean?): ObservedField
	if type(value) == "boolean" then
		return { status = "AVAILABLE", value = value }
	end
	return { status = "UNKNOWN" }
end

local function makeObservation(properties: TargetProperties, observedAtUnix: number): EncounterObservation
	local hasHumanoid = properties.hasHumanoid
	local health: ObservedField
	local maxHealth: ObservedField
	local isAlive: ObservedField

	if hasHumanoid == false then
		health = { status = "UNAVAILABLE" }
		maxHealth = { status = "UNAVAILABLE" }
		isAlive = { status = "UNAVAILABLE" }
	elseif hasHumanoid == true then
		health = numberField(properties.health)
		maxHealth = numberField(properties.maxHealth)
		isAlive = booleanField(properties.isAlive)
	else
		health = { status = "UNKNOWN" }
		maxHealth = { status = "UNKNOWN" }
		isAlive = { status = "UNKNOWN" }
	end

	return {
		observedAtUnix = observedAtUnix,
		hasHumanoid = booleanField(hasHumanoid),
		health = health,
		maxHealth = maxHealth,
		isAlive = isAlive,
		isPlayer = booleanField(properties.isPlayer),
		isNPC = if hasHumanoid == false
			then { status = "UNAVAILABLE" }
			else booleanField(properties.isNPC),
	}
end

local function countRecords(): number
	local count = 0
	for _ in pairs(records) do
		count += 1
	end
	return count
end

local function evictOldestIfNeeded(): ()
	if countRecords() < MAX_RECORDS then
		return
	end

	local oldestKey: string? = nil
	local oldestTime = math.huge
	for key, record in pairs(records) do
		if record.lastObservedAtUnix < oldestTime then
			oldestTime = record.lastObservedAtUnix
			oldestKey = key
		end
	end
	if oldestKey then
		records[oldestKey] = nil
	end
end

function EncounterRecordStore.RecordCompletedScan(
	identityKey: string?,
	displayName: string,
	properties: TargetProperties,
	observedAtUnix: number?
): boolean
	if type(identityKey) ~= "string" or #identityKey == 0 then
		return false
	end

	local identitySource: "EXPLICIT_ID" | "REGISTRY_KEY"
	if string.sub(identityKey, 1, 3) == "id:" then
		identitySource = "EXPLICIT_ID"
	elseif string.sub(identityKey, 1, 4) == "reg:" then
		identitySource = "REGISTRY_KEY"
	else
		return false
	end

	local timestamp = if finiteNumber(observedAtUnix) then observedAtUnix :: number else os.time()
	local previous = records[identityKey]
	local observation = makeObservation(properties, timestamp)

	if previous then
		records[identityKey] = {
			schemaVersion = 1,
			identityKey = identityKey,
			identitySource = identitySource,
			displayName = if #displayName > 0 then displayName else previous.displayName,
			firstObservedAtUnix = previous.firstObservedAtUnix,
			lastObservedAtUnix = timestamp,
			scanCount = previous.scanCount + 1,
			latestObservation = observation,
		}
	else
		evictOldestIfNeeded()
		records[identityKey] = {
			schemaVersion = 1,
			identityKey = identityKey,
			identitySource = identitySource,
			displayName = if #displayName > 0 then displayName else "UNKNOWN",
			firstObservedAtUnix = timestamp,
			lastObservedAtUnix = timestamp,
			scanCount = 1,
			latestObservation = observation,
		}
	end

	return true
end

function EncounterRecordStore.GetRecord(identityKey: string?): EncounterRecord?
	if type(identityKey) ~= "string" then
		return nil
	end
	return records[identityKey]
end

function EncounterRecordStore.GetRecordCount(): number
	return countRecords()
end

function EncounterRecordStore.Clear(): ()
	table.clear(records)
end

return EncounterRecordStore
