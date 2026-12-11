--!strict

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local SharedFolder = script.Parent.Parent:WaitForChild("Shared")
local Types = require(SharedFolder:WaitForChild("Types"))
local VisorTypes = require(SharedFolder:WaitForChild("VisorTypes"))
local VisorConfigs = require(SharedFolder:WaitForChild("VisorConfigs"))
local ScanIdentity = require(SharedFolder:WaitForChild("ScanIdentity"))
local TargetPropertyCollector = require(
	script.Parent:WaitForChild("TargetPropertyCollector")
)
local ModeEligibilityFilter = require(script.Parent:WaitForChild("ModeEligibilityFilter"))
local CandidateDiscoveryService = require(
	script.Parent:WaitForChild("CandidateDiscoveryService")
)

type TargetCandidate = Types.TargetCandidate
type ScanMode = VisorTypes.ScanMode

local Constants = VisorConfigs.Constants

local TargetDetector = {}

local function readBooleanAttribute(
	inst: Instance,
	attributeName: string,
	fallback: boolean
): boolean
	local ok, value = pcall(function()
		return inst:GetAttribute(attributeName)
	end)

	if ok and type(value) == "boolean" then
		return value
	end

	return fallback
end

local function readDisplayName(model: Model): string
	local ok, value = pcall(function()
		return model:GetAttribute("DisplayName")
	end)

	if ok and type(value) == "string" and #value > 0 then
		return value
	end

	return model.Name
end

local function resolveFocusPart(model: Model): BasePart?
	local primaryPart = model.PrimaryPart
	if primaryPart then
		return primaryPart
	end

	local rootPart = model:FindFirstChild("HumanoidRootPart", true)
	if rootPart and rootPart:IsA("BasePart") then
		return rootPart
	end

	return model:FindFirstChildWhichIsA("BasePart", true)
end

local function resolveModel(taggedInstance: Instance): (Model?, BasePart?)
	if taggedInstance:IsA("Model") then
		local model = taggedInstance
		local focusPart = resolveFocusPart(model)

		return model, focusPart
	end

	local targetPart: BasePart? = nil

	if taggedInstance:IsA("BasePart") then
		targetPart = taggedInstance

	elseif taggedInstance:IsA("Attachment") then
		local parent = taggedInstance.Parent

		if parent and parent:IsA("BasePart") then
			targetPart = parent
		end

	elseif taggedInstance:IsA("BillboardGui") then
		local adornee = taggedInstance.Adornee

		if adornee and adornee:IsA("BasePart") then
			targetPart = adornee

		elseif adornee and adornee:IsA("Attachment") then
			local parent = adornee.Parent

			if parent and parent:IsA("BasePart") then
				targetPart = parent
			end
		end

		if not targetPart then
			local parent = taggedInstance.Parent

			if parent and parent:IsA("BasePart") then
				targetPart = parent
			end
		end
	end

	if targetPart then
		local model = targetPart:FindFirstAncestorOfClass("Model")

		if model then
			-- Resolve all tags under a Model to one preferred focus part.
			return model, resolveFocusPart(model) or targetPart
		end
	end

	return nil, nil
end

local function projectPosition(
	camera: Camera,
	worldPosition: Vector3
): (boolean, Vector2, number)
	local viewportPoint, visible = camera:WorldToViewportPoint(worldPosition)
	local screenPosition = Vector2.new(viewportPoint.X, viewportPoint.Y)
	local viewportSize = camera.ViewportSize
	local centerDelta = (screenPosition - viewportSize * 0.5).Magnitude
	local insideViewport = viewportPoint.X >= 0
		and viewportPoint.Y >= 0
		and viewportPoint.X <= viewportSize.X
		and viewportPoint.Y <= viewportSize.Y

	return visible and viewportPoint.Z > 0 and insideViewport, screenPosition, centerDelta
end

local function isLocalCharacterModel(model: Model): boolean
	local localPlayer = Players.LocalPlayer
	local character = if localPlayer then localPlayer.Character else nil
	return character ~= nil and (model == character or model:IsDescendantOf(character))
end

local function makeCandidate(
	model: Model,
	focusPart: BasePart,
	camera: Camera,
	origin: Vector3,
	requireOnScreen: boolean
): TargetCandidate?
	if not model:IsDescendantOf(Workspace)
		or not focusPart:IsDescendantOf(model) then
		return nil
	end

	local worldPosition = focusPart.Position
	local distanceStuds = (worldPosition - origin).Magnitude

	if distanceStuds > Constants.MAX_ACQUISITION_DISTANCE_STUDS then
		return nil
	end

	local onScreen, screenPosition, centerDelta =
		projectPosition(camera, worldPosition)

	if requireOnScreen and not onScreen then
		return nil
	end

	local identity = ScanIdentity.Resolve(model, {
		position = worldPosition,
		tag = Constants.TARGET_TAG,
	})

	local targetKey = if identity.canMerge
		and not identity.isTentative
		and identity.id ~= ""
		then identity.id
		else nil

	local properties = TargetPropertyCollector.Collect(model, focusPart)

	return {
		targetKey = targetKey,
		model = model,
		focusPart = focusPart,
		displayName = readDisplayName(model),
		distanceStuds = distanceStuds,
		screenPos = screenPosition,
		centerDelta = centerDelta,
		isScannable = readBooleanAttribute(
			model,
			"Scannable",
			Constants.DEFAULT_SCANNABLE
		),
		isScanned = readBooleanAttribute(
			model,
			"Scanned",
			Constants.DEFAULT_SCANNED
		),
		hasHeatSignature = readBooleanAttribute(
			model,
			"HasHeatSignature",
			Constants.DEFAULT_HEAT_SIGNATURE
		),
		properties = properties,
	}
end

function TargetDetector.GetAllCandidates(camera: Camera?): { TargetCandidate }
	local activeCamera = camera or Workspace.CurrentCamera
	if not activeCamera then
		return {}
	end

	local origin = activeCamera.CFrame.Position
	local result: { TargetCandidate } = {}
	local seenModels: { [Model]: boolean } = {}

	for _, taggedInstance in ipairs(CandidateDiscoveryService.GetCandidates()) do
		local model, focusPart = resolveModel(taggedInstance)
		if model and focusPart and not seenModels[model] and not isLocalCharacterModel(model) then
			seenModels[model] = true
			local candidate = makeCandidate(
				model,
				focusPart,
				activeCamera,
				origin,
				false
			)
			if candidate then
				table.insert(result, candidate)
			end
		end
	end

	return result
end

function TargetDetector.GetBestCandidate(camera: Camera?, mode: ScanMode?): TargetCandidate?
	local activeCamera = camera or Workspace.CurrentCamera
	if not activeCamera then
		return nil
	end

	local origin = activeCamera.CFrame.Position
	local bestCandidate: TargetCandidate? = nil
	local bestCenterDelta = math.huge
	local bestDistance = math.huge
	local seenModels: { [Model]: boolean } = {}

	for _, taggedInstance in ipairs(CandidateDiscoveryService.GetCandidates()) do
		local model, focusPart = resolveModel(taggedInstance)

		if model and focusPart and not seenModels[model] then
			seenModels[model] = true
			if not isLocalCharacterModel(model) then
				local candidate = makeCandidate(
					model,
					focusPart,
					activeCamera,
					origin,
					true
				)

				if candidate and (mode == nil or ModeEligibilityFilter.Evaluate(candidate, mode) == "ELIGIBLE") then
					local isBetter = candidate.centerDelta < bestCenterDelta
						or (
							candidate.centerDelta == bestCenterDelta
							and candidate.distanceStuds < bestDistance
						)

					if isBetter then
						bestCandidate = candidate
						bestCenterDelta = candidate.centerDelta
						bestDistance = candidate.distanceStuds
					end
				end
			end
		end
	end

	return bestCandidate
end

function TargetDetector.GetCandidateForModel(
	model: Model?,
	camera: Camera?,
	mode: ScanMode?
): TargetCandidate?
	if not model or not model:IsA("Model") then
		return nil
	end

	local activeCamera = camera or Workspace.CurrentCamera
	if not activeCamera then
		return nil
	end

	if isLocalCharacterModel(model) then
		return nil
	end

	for _, taggedInstance in ipairs(CandidateDiscoveryService.GetCandidates()) do
		local resolvedModel, focusPart = resolveModel(taggedInstance)

		if resolvedModel == model and focusPart then
			local candidate = makeCandidate(
				model,
				focusPart,
				activeCamera,
				activeCamera.CFrame.Position,
				false
			)
			if candidate and (mode == nil or ModeEligibilityFilter.Evaluate(candidate, mode) == "ELIGIBLE") then
				return candidate
			end
			return nil
		end
	end

	return nil
end

return TargetDetector
