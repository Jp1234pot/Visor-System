--!strict
local suites = {
	require("./VisorRules.spec"),
	require("./VisualOwnershipRegistry.spec"),
	require("./ScanValidation.spec"),
}
for index, runSuite in ipairs(suites) do
	assert(type(runSuite) == "function", "invalid suite")
	runSuite()
	print(string.format("PASS suite %d", index))
end
print(string.format("Passed %d behavioral test suites.", #suites))
