--!strict

local SharedFolder = script.Parent
local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local VisorTypes = require(SharedFolder:WaitForChild("VisorTypes"))

export type IdentityContext = {
	position: Vector3?,
	tag: string?,
}

local ScanIdentity = {}

local function normalizeNonEmptyString(value: unknown): string?
	if type(value) == "string" then
		local trimmed = string.match(value, "^%s*(.-)%s*$")
		if trimmed and #trimmed > 0 then
			return trimmed
		end
	elseif type(value) == "number" then
		if value == value and math.abs(value) ~= math.huge then
			return tostring(value)
		end
	end
	return nil
end

local function readAttributeSafe(inst: Instance, attrName: string): string?
	local ok, rawValue = pcall(function()
		return inst:GetAttribute(attrName)
	end)
	if not ok then
		return nil
	end
	return normalizeNonEmptyString(rawValue)
end

local function readRawField(tbl: { [unknown]: unknown }, key: unknown): unknown
	local ok, value = pcall(rawget, tbl, key)
	if not ok then
		return nil
	end
	return value
end

local function extractPosition(candidate: unknown, context: IdentityContext?): Vector3?
	if context and typeof(context.position) == "Vector3" then
		return context.position
	end

	if typeof(candidate) == "Instance" then
		if candidate:IsA("BasePart") then
			return candidate.Position
		elseif candidate:IsA("Model") then
			local ok, pivot = pcall(function()
				return candidate:GetPivot()
			end)
			if ok and typeof(pivot) == "CFrame" then
				return pivot.Position
			end
		end
	end

	return nil
end

local function quantizeAxis(coord: number, bucketSize: number): number
	local safeBucket = if bucketSize > 0 then bucketSize else 4.0
	return math.floor(coord / safeBucket)
end

-- Spatial bucket keys only group nearby coordinates tentatively; matching keys never prove identical object identity.
local function buildTentativeSpatialKey(pos: Vector3, bucketSize: number, tag: string?): string
	local bx = quantizeAxis(pos.X, bucketSize)
	local by = quantizeAxis(pos.Y, bucketSize)
	local bz = quantizeAxis(pos.Z, bucketSize)
	local prefix = if tag and #tag > 0 then tag else "spatial"
	return string.format("tentative:%s:%d:%d:%d", prefix, bx, by, bz)
end

function ScanIdentity.Resolve(candidate: unknown, context: IdentityContext?): VisorTypes.IdentityRecord
	local idCfg = VisorConfig.Identity

	if typeof(candidate) == "Instance" then
		for _, attrName in ipairs(idCfg.ExplicitIdAttributes) do
			local explicitId = readAttributeSafe(candidate, attrName)
			if explicitId then
				return {
					id = "id:" .. explicitId,
					source = "EXPLICIT_ID",
					isTentative = false,
					canMerge = true,
				}
			end
		end

		local registryKey = readAttributeSafe(candidate, idCfg.RegistryKeyAttribute)
		if registryKey then
			return {
				id = "reg:" .. registryKey,
				source = "REGISTRY_KEY",
				isTentative = false,
				canMerge = true,
			}
		end
	elseif type(candidate) == "table" then
		local tbl = candidate :: { [unknown]: unknown }
		for _, keyName in ipairs(idCfg.ExplicitIdAttributes) do
			local explicitId = normalizeNonEmptyString(readRawField(tbl, keyName))
			if explicitId then
				return {
					id = "id:" .. explicitId,
					source = "EXPLICIT_ID",
					isTentative = false,
					canMerge = true,
				}
			end
		end

		local registryKey = normalizeNonEmptyString(readRawField(tbl, idCfg.RegistryKeyAttribute))
		if registryKey then
			return {
				id = "reg:" .. registryKey,
				source = "REGISTRY_KEY",
				isTentative = false,
				canMerge = true,
			}
		end
	end

	if idCfg.AllowTentativeSpatialFallback then
		local pos = extractPosition(candidate, context)
		if pos then
			local contextTag = if context then normalizeNonEmptyString(context.tag) else nil
			-- Never merge records based solely on matching spatial keys.
			return {
				id = buildTentativeSpatialKey(pos, idCfg.SpatialBucketSize, contextTag),
				source = "SPATIAL_TENTATIVE",
				isTentative = true,
				canMerge = false,
			}
		end
	end

	return {
		id = "",
		source = "UNRESOLVED",
		isTentative = true,
		canMerge = false,
	}
end

return ScanIdentity
