--!strict

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local SharedFolder = script.Parent.Parent:WaitForChild("Shared")
local Types = require(SharedFolder:WaitForChild("Types"))
local VisorConfigs = require(SharedFolder:WaitForChild("VisorConfigs"))
local ScanIdentity = require(SharedFolder:WaitForChild("ScanIdentity"))

type TargetCandidate = Types.TargetCandidate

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

local function resolveModel(taggedInstance: Instance): (Model?, BasePart?)
	if taggedInstance:IsA("Model") then
		local model = taggedInstance
		local focusPart = model.PrimaryPart
			or model:FindFirstChild("HumanoidRootPart", true) :: BasePart?
			or model:FindFirstChildWhichIsA("BasePart", true)

		if focusPart and focusPart:IsA("BasePart") then
			return model, focusPart
		end

		return nil, nil
	end

	if taggedInstance:IsA("BasePart") then
		local model = taggedInstance:FindFirstAncestorOfClass("Model")
		if model then
			return model, taggedInstance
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

	return visible and viewportPoint.Z > 0 and insideViewport,
		screenPosition,
		centerDelta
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

	-- Spatial fallback identities remain tentative and are never exposed as mergeable keys.
	local targetKey = if identity.canMerge
		and not identity.isTentative
		and identity.id ~= ""
		then identity.id
		else nil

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
	}
end

local function isLocalCharacterModel(model: Model): boolean
	local localPlayer = Players.LocalPlayer
	local character = if localPlayer then localPlayer.Character else nil
	return character ~= nil and model:IsDescendantOf(character)
end

function TargetDetector.GetCandidates(camera: Camera?): { TargetCandidate }
	local activeCamera = camera or Workspace.CurrentCamera
	if not activeCamera then
		return {}
	end

	local origin = activeCamera.CFrame.Position
	local candidates: { TargetCandidate } = {}
	local seenModels: { [Model]: boolean } = {}

	for _, taggedInstance in ipairs(CollectionService:GetTagged(Constants.TARGET_TAG)) do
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

				if candidate then
					table.insert(candidates, candidate)
				end
			end
		end
	end

	table.sort(candidates, function(
		a: TargetCandidate,
		b: TargetCandidate
	): boolean
		if a.centerDelta == b.centerDelta then
			return a.distanceStuds < b.distanceStuds
		end

		return a.centerDelta < b.centerDelta
	end)

	return candidates
end

-- Retrieves a locked target even when it moves outside the viewport.
-- New acquisition continues to use GetCandidates().
function TargetDetector.GetCandidateForModel(
	model: Model,
	camera: Camera?
): TargetCandidate?
	local activeCamera = camera or Workspace.CurrentCamera
	if not activeCamera or isLocalCharacterModel(model) then
		return nil
	end

	for _, taggedInstance in ipairs(CollectionService:GetTagged(Constants.TARGET_TAG)) do
		local taggedModel, focusPart = resolveModel(taggedInstance)

		if taggedModel == model and focusPart then
			return makeCandidate(
				model,
				focusPart,
				activeCamera,
				activeCamera.CFrame.Position,
				false
			)
		end
	end

	return nil
end

function TargetDetector.GetBestCandidate(camera: Camera?): TargetCandidate?
	local candidates = TargetDetector.GetCandidates(camera)
	return candidates[1]
end

return TargetDetector
