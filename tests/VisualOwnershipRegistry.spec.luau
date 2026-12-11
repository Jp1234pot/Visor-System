--!strict
local RegistryModule = require("../src/VisorSystem/Shared/VisualOwnershipRegistry")
return function()
	local registry = RegistryModule.new()
	local part = { Color = "original", Transparency = 0.2 }
	assert(registry:Set(part, "Color", "THERMAL", "hot"), "capture")
	assert(not registry:Set(part, "Color", "X_RAY", "blue"), "exclusive owner")
	registry:ReleaseOwner("X_RAY")
	assert(part.Color == "hot", "non-owner cannot restore")
	registry:ReleaseOwner("THERMAL")
	assert(part.Color == "original", "owner restores original")
	assert(registry:Set(part, "Transparency", "X_RAY", 0.75), "second property")
	part.Transparency = 0.1
	registry:ReleaseOwner("X_RAY")
	assert(part.Transparency == 0.1, "external mutation is preserved")
	assert(registry:Count("X_RAY") == 0, "released records")
	assert(registry:Set(part, "Color", "THERMAL", "warm"), "reacquire")
	registry:ReleaseInstance(part, "THERMAL")
	assert(part.Color == "original", "instance cleanup")
end
