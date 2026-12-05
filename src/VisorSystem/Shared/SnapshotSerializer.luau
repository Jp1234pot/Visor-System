--!strict

local SharedFolder = script.Parent
local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local VisorTypes = require(SharedFolder:WaitForChild("VisorTypes"))

type NodeOutcome = {
	kind: "NIL" | "OMITTED" | "VALUE",
	value: VisorTypes.SnapshotValue,
}

local SnapshotSerializer = {}

local function safeRawGet(tbl: { [any]: any }, key: unknown): (boolean, unknown)
	return pcall(rawget, tbl, key)
end

local function safeNext(tbl: { [any]: any }, key: unknown): (boolean, unknown, unknown)
	local ok, nextKey, nextVal = pcall(next, tbl, key)
	if not ok then
		return false, nil, nil
	end
	return true, nextKey, nextVal
end

local function deepFreezeValue(
	value: VisorTypes.SnapshotValue,
	seenFrozen: { [table]: boolean }
): (VisorTypes.SnapshotValue, boolean)
	if type(value) ~= "table" then
		return value, true
	end

	local tbl = value :: { [any]: any }
	if seenFrozen[tbl] then
		return value, table.isfrozen(tbl)
	end
	seenFrozen[tbl] = true

	local allFrozen = true
	local currentKey: unknown = nil
	while true do
		local okNext, k, v = safeNext(tbl, currentKey)
		if not okNext then
			allFrozen = false
			break
		end
		if k == nil then
			break
		end
		currentKey = k

		if type(v) == "table" then
			local _, childFrozen = deepFreezeValue(v :: VisorTypes.SnapshotValue, seenFrozen)
			if not childFrozen then
				allFrozen = false
			end
		end
	end

	if not table.isfrozen(tbl) then
		local okFreeze = pcall(table.freeze, tbl)
		if not okFreeze then
			allFrozen = false
		end
	end

	if not table.isfrozen(tbl) then
		allFrozen = false
	end

	return value, allFrozen
end

local function buildInstanceDescriptor(inst: Instance): { [string]: VisorTypes.SnapshotValue }
	local descriptor: { [string]: VisorTypes.SnapshotValue } = {}

	local okClass, className = pcall(function()
		return inst.ClassName
	end)
	descriptor.className = if okClass and type(className) == "string" then className else "Instance"

	local okPath, fullName = pcall(function()
		return inst:GetFullName()
	end)
	if okPath and type(fullName) == "string" then
		descriptor.path = fullName
	end

	return descriptor
end

local function omittedResult(flags: { hadSpecial: boolean }): NodeOutcome
	flags.hadSpecial = true
	local marker = VisorConfig.Serialization.UnsupportedValueMarker
	if type(marker) == "string" and #marker > 0 then
		return {
			kind = "VALUE",
			value = marker,
		}
	end
	return {
		kind = "OMITTED",
		value = nil,
	}
end

local function serializeNode(
	value: unknown,
	activeAncestors: { [table]: boolean },
	flags: { hadSpecial: boolean }
): NodeOutcome
	local valType = type(value)

	if value == nil then
		return {
			kind = "NIL",
			value = nil,
		}
	end

	if valType == "string" or valType == "boolean" then
		return {
			kind = "VALUE",
			value = value :: VisorTypes.SnapshotValue,
		}
	end

	if valType == "number" then
		local num = value :: number
		if num ~= num or math.abs(num) == math.huge then
			return omittedResult(flags)
		end
		return {
			kind = "VALUE",
			value = num,
		}
	end

	if typeof(value) == "Instance" then
		flags.hadSpecial = true
		local serCfg = VisorConfig.Serialization
		if serCfg.StripInstanceReferences and not serCfg.IncludeInstanceMetadata then
			return {
				kind = "OMITTED",
				value = nil,
			}
		end
		return {
			kind = "VALUE",
			value = buildInstanceDescriptor(value :: Instance),
		}
	end

	if valType == "table" then
		local tbl = value :: { [any]: any }
		if activeAncestors[tbl] then
			flags.hadSpecial = true
			return {
				kind = "VALUE",
				value = VisorConfig.Serialization.CyclicTableMarker,
			}
		end

		activeAncestors[tbl] = true

		local hasStringKey = false
		local hasNonArrayNumberKey = false
		local hasOtherNonStringKey = false
		local maxPositiveInt = 0
		local positiveIntCount = 0
		local existingPositiveIntKeys: { number } = {}

		local currentKey: unknown = nil
		while true do
			local okNext, k = safeNext(tbl, currentKey)
			if not okNext then
				flags.hadSpecial = true
				break
			end
			if k == nil then
				break
			end
			currentKey = k

			if type(k) == "string" then
				hasStringKey = true
			elseif type(k) == "number" then
				local numKey = k :: number
				if numKey >= 1 and math.floor(numKey) == numKey and math.abs(numKey) ~= math.huge then
					positiveIntCount += 1
					table.insert(existingPositiveIntKeys, numKey)
					if numKey > maxPositiveInt then
						maxPositiveInt = numKey
					end
				else
					hasNonArrayNumberKey = true
				end
			else
				hasOtherNonStringKey = true
			end
		end

		local isDenseArray = (not hasStringKey)
			and (not hasNonArrayNumberKey)
			and (not hasOtherNonStringKey)
			and (positiveIntCount > 0)
			and (maxPositiveInt == positiveIntCount)

		local result: VisorTypes.SnapshotValue

		if isDenseArray then
			-- Preserve array indices strictly: omit nil/omitted entries rather than shifting later indices.
			local arr: { VisorTypes.SnapshotValue } = {}
			for i = 1, maxPositiveInt do
				local okRaw, rawItem = safeRawGet(tbl, i)
				if okRaw then
					local itemOutcome = serializeNode(rawItem, activeAncestors, flags)
					if itemOutcome.kind == "VALUE" and itemOutcome.value ~= nil then
						arr[i] = itemOutcome.value
					end
				else
					flags.hadSpecial = true
				end
			end
			result = arr
		elseif positiveIntCount > 0 and not hasStringKey and not hasNonArrayNumberKey and not hasOtherNonStringKey then
			-- Sparse array: iterate only over existing positive integer keys rather than scanning 1..maxPositiveInt.
			local sparseDict: { [string]: VisorTypes.SnapshotValue } = {}
			flags.hadSpecial = true
			for _, numKey in ipairs(existingPositiveIntKeys) do
				local strKey = tostring(numKey)
				if sparseDict[strKey] ~= nil then
					continue
				end

				local okRaw, rawItem = safeRawGet(tbl, numKey)
				if okRaw and rawItem ~= nil then
					local itemOutcome = serializeNode(rawItem, activeAncestors, flags)
					if itemOutcome.kind == "VALUE" and itemOutcome.value ~= nil then
						sparseDict[strKey] = itemOutcome.value
					end
				elseif not okRaw then
					flags.hadSpecial = true
				end
			end
			result = sparseDict
		else
			-- Pass 1: serialize and write all genuine string keys first so they always take precedence over numeric-stringified keys.
			local dict: { [string]: VisorTypes.SnapshotValue } = {}
			local numericKeysToProcess: { number } = {}

			local iterKey: unknown = nil
			while true do
				local okNext, k = safeNext(tbl, iterKey)
				if not okNext then
					flags.hadSpecial = true
					break
				end
				if k == nil then
					break
				end
				iterKey = k

				if type(k) == "string" then
					local okRaw, rawVal = safeRawGet(tbl, k)
					if okRaw then
						local valOutcome = serializeNode(rawVal, activeAncestors, flags)
						if valOutcome.kind == "VALUE" and valOutcome.value ~= nil then
							dict[k] = valOutcome.value
						end
					else
						flags.hadSpecial = true
					end
				elseif type(k) == "number" then
					local numKey = k :: number
					if numKey >= 1 and math.floor(numKey) == numKey and math.abs(numKey) ~= math.huge then
						table.insert(numericKeysToProcess, numKey)
					else
						flags.hadSpecial = true
					end
				else
					-- Non-string/non-index keys are outside SnapshotDictionary's string-key contract.
					flags.hadSpecial = true
				end
			end

			-- Pass 2: handle positive integer keys without overwriting existing string keys.
			for _, numKey in ipairs(numericKeysToProcess) do
				flags.hadSpecial = true
				local strKey = tostring(numKey)
				if dict[strKey] ~= nil then
					-- Collision with an existing string key: preserve dict[strKey] and omit the conflicting numeric entry.
					continue
				end

				local okRaw, rawVal = safeRawGet(tbl, numKey)
				if okRaw and rawVal ~= nil then
					local valOutcome = serializeNode(rawVal, activeAncestors, flags)
					if valOutcome.kind == "VALUE" and valOutcome.value ~= nil then
						dict[strKey] = valOutcome.value
					end
				elseif not okRaw then
					flags.hadSpecial = true
				end
			end

			result = dict
		end

		activeAncestors[tbl] = nil
		return {
			kind = "VALUE",
			value = result,
		}
	end

	return omittedResult(flags)
end

local function resolveRootOutcome(outcome: NodeOutcome, flags: { hadSpecial: boolean }): VisorTypes.SnapshotValue
	if outcome.kind == "NIL" then
		-- why yo reading this shit? aint nothing here get yo unemployed ass outta here 
		return nil
	end

	if outcome.kind == "OMITTED" then
		-- When a root value is omitted (e.g., stripped Instance or empty UnsupportedValueMarker), return configured marker if non-empty or nil.
		flags.hadSpecial = true
		local marker = VisorConfig.Serialization.UnsupportedValueMarker
		if type(marker) == "string" and #marker > 0 then
			return marker
		end
		return nil
	end

	return outcome.value
end

function SnapshotSerializer.Serialize(value: unknown): VisorTypes.SnapshotRecord
	local flags = { hadSpecial = false }
	local outcome = serializeNode(value, {}, flags)
	local rootData = resolveRootOutcome(outcome, flags)

	local shouldFreeze = VisorConfig.Serialization.RecursiveFreeze
	local finalData: VisorTypes.SnapshotValue = rootData
	local allTablesFrozen = true

	if type(finalData) == "table" then
		if shouldFreeze then
			local frozenVal, frozenOk = deepFreezeValue(finalData, {})
			finalData = frozenVal
			allTablesFrozen = frozenOk
		else
			allTablesFrozen = table.isfrozen(finalData)
		end
	end

	return {
		data = finalData,
		isFrozen = if type(finalData) == "table" then allTablesFrozen else false,
		hadInstanceOrUnsupported = flags.hadSpecial,
	}
end

return SnapshotSerializer
