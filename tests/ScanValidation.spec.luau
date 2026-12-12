--!strict

local ScanValidation = require("../src/VisorSystem/Shared/ScanValidation")

return function()
	local maximumDistance = 140
	assert(ScanValidation.IsWithinRange(0, maximumDistance), "zero distance is within mathematical range")
	assert(ScanValidation.IsWithinRange(maximumDistance, maximumDistance), "range boundary is inclusive")
	assert(ScanValidation.IsWithinRange(12.5, maximumDistance), "ordinary in-range distance")
	assert(not ScanValidation.IsWithinRange(maximumDistance + 0.01, maximumDistance), "out-of-range distance")
	assert(not ScanValidation.IsWithinRange(-1, maximumDistance), "negative distance")
	assert(not ScanValidation.IsWithinRange(1, 0), "non-positive maximum range")
	assert(not ScanValidation.IsWithinRange(0 / 0, maximumDistance), "NaN distance")
	assert(not ScanValidation.IsWithinRange(math.huge, maximumDistance), "infinite distance")

	local halfAngle = 6
	local boundaryDot = math.cos(math.rad(halfAngle))
	assert(ScanValidation.IsWithinCone(1, halfAngle), "centerline is inside cone")
	assert(ScanValidation.IsWithinCone(boundaryDot, halfAngle), "cone boundary is inclusive")
	assert(not ScanValidation.IsWithinCone(boundaryDot - 0.0001, halfAngle), "outside cone")
	assert(ScanValidation.IsWithinCone(1, 0), "zero-degree cone accepts exact alignment")
	assert(not ScanValidation.IsWithinCone(0.999, 0), "zero-degree cone rejects offset alignment")
	assert(ScanValidation.IsWithinCone(-1, 180), "180-degree cone includes opposite direction")
	assert(not ScanValidation.IsWithinCone(1, -1), "negative cone angle")
	assert(not ScanValidation.IsWithinCone(1, 181), "cone angle above 180 degrees")
	assert(not ScanValidation.IsWithinCone(0 / 0, halfAngle), "NaN alignment")
	assert(not ScanValidation.IsWithinCone(1.01, halfAngle), "alignment above valid dot-product range")
	assert(not ScanValidation.IsWithinCone(-1.01, halfAngle), "alignment below valid dot-product range")
	assert(not ScanValidation.IsWithinCone(1, 0 / 0), "NaN cone angle")
end
