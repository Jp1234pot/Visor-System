--!strict

local SharedFolder = script.Parent.Parent:WaitForChild("Shared")
local Types = require(SharedFolder:WaitForChild("Types"))
local VisorTypes = require(SharedFolder:WaitForChild("VisorTypes"))
local VisorConfigs = require(SharedFolder:WaitForChild("VisorConfigs"))
local SnapshotSerializer = require(SharedFolder:WaitForChild("SnapshotSerializer"))
local ModeEligibilityFilter = require(script.Parent:WaitForChild("ModeEligibilityFilter"))

type TargetCandidate = Types.TargetCandidate
type ScanMode = VisorTypes.ScanMode

export type AvailabilityStatus = "AVAILABLE" | "UNAVAILABLE" | "UNKNOWN"
export type AvailableField = {
	status: AvailabilityStatus,
	value: any?,
	source: string?,
}

local DataAvailabilityController = {}

local function vector3Value(value: Vector3): { x: number, y: number, z: number }
	return {
		x = value.X,
		y = value.Y,
		z = value.Z,
	}
end

local function color3Value(value: Color3): { r: number, g: number, b: number }
	return {
		r = value.R,
		g = value.G,
		b = value.B,
	}
end

local function normalizeValue(value: unknown): any?
	if value == nil then
		return nil
	end

	if type(value) == "string" or type(value) == "boolean" then
		return value
	end
	if type(value) == "number" then
		if value == math.huge then
			return "INFINITE"
		elseif value ~= value or value == -math.huge then
			return nil
		end
		return value
	end

	local valueType = typeof(value)
	if valueType == "Vector3" then
		return vector3Value(value :: Vector3)
	elseif valueType == "Color3" then
		return color3Value(value :: Color3)
	elseif valueType == "EnumItem" then
		return tostring(value)
	elseif valueType == "Instance" then
		local instance = value :: Instance
		local ok, descriptor = pcall(function()
			return {
				name = instance.Name,
				className = instance.ClassName,
			}
		end)
		return if ok then descriptor else nil
	end

	return nil
end

local function fieldFromValue(value: unknown, source: string?): AvailableField
	if value == nil then
		return { status = "UNAVAILABLE", source = source }
	end

	local normalized = normalizeValue(value)
	if normalized == nil then
		return { status = "UNKNOWN", source = source }
	end

	return {
		status = "AVAILABLE",
		value = normalized,
		source = source,
	}
end

local function readProperty(instance: Instance, propertyName: string): AvailableField
	local ok, value = pcall(function()
		return (instance :: any)[propertyName]
	end)

	if not ok then
		return { status = "UNKNOWN" }
	end

	local source = if propertyName == "AssemblyMass" or propertyName == "AssemblyLinearVelocity"
		then "LOCAL_PHYSICS_OBSERVATION"
		else "CLIENT_PROPERTY"
	return fieldFromValue(value, source)
end

local function readAttribute(instance: Instance, attributeName: string): AvailableField
	local ok, value = pcall(function()
		return instance:GetAttribute(attributeName)
	end)

	if not ok then
		return { status = "UNKNOWN" }
	end

	return fieldFromValue(value, "CLIENT_ATTRIBUTE")
end

function DataAvailabilityController.Collect(
	candidate: TargetCandidate,
	mode: ScanMode
): VisorTypes.SnapshotRecord
	local fields: { [string]: AvailableField } = {}

	fields.displayName = fieldFromValue(candidate.displayName)
	fields.position = readProperty(candidate.focusPart, "Position")
	fields.modeEligibility = fieldFromValue(ModeEligibilityFilter.Evaluate(candidate, mode))

	if mode == "SCAN" then
		fields.hasHumanoid = fieldFromValue(candidate.properties.hasHumanoid)
		fields.health = fieldFromValue(candidate.properties.health)
		fields.maxHealth = fieldFromValue(candidate.properties.maxHealth)
		fields.isAlive = fieldFromValue(candidate.properties.isAlive)
		fields.isMoving = fieldFromValue(
			candidate.properties.isMoving,
			"DERIVED_FROM_LOCAL_PHYSICS_OBSERVATION"
		)
		fields.velocity = readProperty(candidate.focusPart, "AssemblyLinearVelocity")
		fields.isPlayer = fieldFromValue(candidate.properties.isPlayer)
		fields.isNPC = fieldFromValue(candidate.properties.isNPC)
	elseif mode == "X_RAY" then
		fields.assemblyMass = readProperty(candidate.focusPart, "AssemblyMass")
		fields.assemblyRootPart = readProperty(candidate.focusPart, "AssemblyRootPart")
		fields.material = readProperty(candidate.focusPart, "Material")
		fields.isAnchored = fieldFromValue(candidate.properties.isAnchored)
		fields.velocity = readProperty(candidate.focusPart, "AssemblyLinearVelocity")
		fields.canCollide = readProperty(candidate.focusPart, "CanCollide")
		fields.canTouch = readProperty(candidate.focusPart, "CanTouch")
		fields.canQuery = readProperty(candidate.focusPart, "CanQuery")
		fields.transparency = readProperty(candidate.focusPart, "Transparency")
	elseif mode == "THERMAL" then
		fields.hasHeatSignature = readAttribute(candidate.model, "HasHeatSignature")
		fields.material = readProperty(candidate.focusPart, "Material")
		fields.color = readProperty(candidate.focusPart, "Color")
		fields.transparency = readProperty(candidate.focusPart, "Transparency")
		fields.isAnchored = fieldFromValue(candidate.properties.isAnchored)
	end

	local payload = {
		schemaVersion = 1,
		observationScope = "CLIENT_VISIBLE",
		mode = mode,
		targetKey = candidate.targetKey,
		displayName = candidate.displayName,
		fields = fields,
	}

	return SnapshotSerializer.Serialize(payload)
end

return DataAvailabilityController
