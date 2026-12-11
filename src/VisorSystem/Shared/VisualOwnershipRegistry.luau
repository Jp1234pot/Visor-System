--!strict
local VisualOwnershipRegistry = {}
export type Registry = {
	Set: (self: Registry, instance: any, propertyName: string, owner: string, value: any) -> boolean,
	ReleaseInstance: (self: Registry, instance: any, owner: string) -> (),
	ReleaseOwner: (self: Registry, owner: string) -> (),
	GetOwner: (self: Registry, instance: any, propertyName: string) -> string?,
	Count: (self: Registry, owner: string) -> number,
}
type PropertyRecord = { owner: string, original: any, applied: any }
function VisualOwnershipRegistry.new(): Registry
	local records: { [any]: { [string]: PropertyRecord } } = {}
	local registry = {} :: any
	function registry.Set(_self: Registry, instance: any, propertyName: string, owner: string, value: any): boolean
		local properties = records[instance]
		local record = if properties then properties[propertyName] else nil
		if record then
			if record.owner ~= owner then return false end
			local okCurrent, current = pcall(function() return instance[propertyName] end)
			if not okCurrent or current ~= record.applied then
				properties[propertyName] = nil
				if next(properties) == nil then records[instance] = nil end
				return false
			end
			if current == value then return true end
			local okSet = pcall(function() instance[propertyName] = value end)
			if not okSet then return false end
			record.applied = value
			return true
		end
		local okOriginal, original = pcall(function() return instance[propertyName] end)
		if not okOriginal then return false end
		local okSet = pcall(function() instance[propertyName] = value end)
		if not okSet then return false end
		if not properties then properties = {}; records[instance] = properties end
		properties[propertyName] = { owner = owner, original = original, applied = value }
		return true
	end
	function registry.ReleaseInstance(_self: Registry, instance: any, owner: string): ()
		local properties = records[instance]
		if not properties then return end
		for propertyName, record in pairs(properties) do
			if record.owner == owner then
				local okCurrent, current = pcall(function() return instance[propertyName] end)
				if okCurrent and current == record.applied then
					pcall(function() instance[propertyName] = record.original end)
				end
				properties[propertyName] = nil
			end
		end
		if next(properties) == nil then records[instance] = nil end
	end
	function registry.ReleaseOwner(_self: Registry, owner: string): ()
		local instances: { any } = {}
		for instance in pairs(records) do table.insert(instances, instance) end
		for _, instance in ipairs(instances) do registry:ReleaseInstance(instance, owner) end
	end
	function registry.GetOwner(_self: Registry, instance: any, propertyName: string): string?
		local properties = records[instance]
		local record = if properties then properties[propertyName] else nil
		return if record then record.owner else nil
	end
	function registry.Count(_self: Registry, owner: string): number
		local count = 0
		for _, properties in pairs(records) do
			for _, record in pairs(properties) do if record.owner == owner then count += 1 end end
		end
		return count
	end
	return registry :: Registry
end
return table.freeze(VisualOwnershipRegistry)
