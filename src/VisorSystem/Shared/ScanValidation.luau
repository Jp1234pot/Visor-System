--!strict

local ScanValidation = {}

function ScanValidation.IsWithinRange(distance: number, maximumDistance: number): boolean
	if distance ~= distance or maximumDistance ~= maximumDistance then
		return false
	end
	if distance == math.huge or maximumDistance == math.huge then
		return false
	end
	return distance >= 0 and maximumDistance > 0 and distance <= maximumDistance
end

function ScanValidation.IsWithinCone(alignmentDot: number, halfAngleDegrees: number): boolean
	if alignmentDot ~= alignmentDot or halfAngleDegrees ~= halfAngleDegrees then
		return false
	end
	if alignmentDot == math.huge or alignmentDot == -math.huge
		or halfAngleDegrees == math.huge or halfAngleDegrees == -math.huge then
		return false
	end
	if alignmentDot < -1 or alignmentDot > 1
		or halfAngleDegrees < 0 or halfAngleDegrees > 180 then
		return false
	end

	local minimumAlignment = math.cos(math.rad(halfAngleDegrees))
	return alignmentDot >= minimumAlignment
end

return table.freeze(ScanValidation)
