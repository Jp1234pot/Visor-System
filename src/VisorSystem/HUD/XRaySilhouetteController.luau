--!strict

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

local VisorSystemFolder = script.Parent.Parent
local SharedFolder = VisorSystemFolder:WaitForChild("Shared")
local CoreFolder = VisorSystemFolder:WaitForChild("Core")
local TargetingFolder = VisorSystemFolder:WaitForChild("Targeting")

local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local VisualOwnershipRegistry = require(SharedFolder:WaitForChild("VisualOwnershipRegistry"))
local VisorShell = require(CoreFolder:WaitForChild("VisorShell"))
local LifecycleManager = require(CoreFolder:WaitForChild("LifecycleManager"))
local TargetDetector = require(TargetingFolder:WaitForChild("TargetDetector"))
local ModeEligibilityFilter = require(TargetingFolder:WaitForChild("ModeEligibilityFilter"))

local XRaySilhouetteController = {}

local SCOPE = VisorConfig.Lifecycle.VisorScope
local OWNER = "X_RAY"
local MAX_SILHOUETTES = 12
local MAX_PENETRABLE_PARTS = 96
local REFRESH_INTERVAL = 0.25
local PENETRABLE_EFFECTIVE_TRANSPARENCY = 0.75

local FILL_COLOR = Color3.fromRGB(55, 155, 205)
local OUTLINE_COLOR = Color3.fromRGB(150, 225, 250)
local FILL_TRANSPARENCY = 0.88
local OUTLINE_TRANSPARENCY = 0.08

local ownership = VisualOwnershipRegistry.new()
local silhouettes: { [Model]: Highlight } = {}
local highlightPool: { Highlight } = {}
local modelWatchers: { [Model]: { RBXScriptConnection } } = {}
local penetrableParts: { [BasePart]: boolean } = {}
local isStarted = false
local isPresentationActive = false
local isXRayMode = false
local refreshAccumulator = 0
local refresh: ((boolean?) -> ())? = nil
local colorCorrection: ColorCorrectionEffect? = nil
local tagAddedConnection: RBXScriptConnection? = nil
local tagRemovedConnection: RBXScriptConnection? = nil

type CandidateRecord = {
	model: Model,
	distanceStuds: number,
}

local function isActive(): boolean
	return isStarted and isPresentationActive and isXRayMode
end

local function ensureEffect(): ()
	if colorCorrection and colorCorrection.Parent then return end
	local effect = Instance.new("ColorCorrectionEffect")
	effect.Name = "VisorXRayColorCorrection"
	effect.Brightness = -0.04
	effect.Contrast = 0.32
	effect.Saturation = -1
	effect.TintColor = Color3.fromRGB(176, 196, 218)
	effect.Enabled = false
	effect.Parent = Lighting
	colorCorrection = effect
	LifecycleManager.TrackInstance(effect, SCOPE)
end

local function syncEffect(): ()
	ensureEffect()
	local effect = colorCorrection
	if effect then effect.Enabled = isActive() end
end

local function disconnectModelWatcher(model: Model): ()
	local connections = modelWatchers[model]
	modelWatchers[model] = nil
	if connections then
		for _, connection in ipairs(connections) do connection:Disconnect() end
	end
end

local function watchModel(model: Model): ()
	if modelWatchers[model] then return end
	local connections: { RBXScriptConnection } = {}
	for _, attributeName in ipairs({ "Spectral", "XRayEligible" }) do
		table.insert(connections, model:GetAttributeChangedSignal(attributeName):Connect(function()
			-- A Spectral toggle immediately refreshes both eligibility and Highlight ownership.
			if refresh then refresh(true) end
		end))
	end
	modelWatchers[model] = connections
end

local function acquireHighlight(model: Model): Highlight?
	local highlight = table.remove(highlightPool)
	if not highlight then
		local count = 0
		for _ in pairs(silhouettes) do count += 1 end
		if count >= MAX_SILHOUETTES then return nil end
		highlight = Instance.new("Highlight")
		highlight.Name = "VisorXRaySilhouette"
		highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		highlight.FillColor = FILL_COLOR
		highlight.OutlineColor = OUTLINE_COLOR
		highlight.FillTransparency = FILL_TRANSPARENCY
		highlight.OutlineTransparency = OUTLINE_TRANSPARENCY
		highlight.Parent = Workspace
		LifecycleManager.TrackInstance(highlight, SCOPE)
	end
	highlight.Adornee = model
	highlight.Enabled = true
	silhouettes[model] = highlight
	return highlight
end

local function releaseHighlight(model: Model): ()
	local highlight = silhouettes[model]
	silhouettes[model] = nil
	if highlight then
		highlight.Adornee = nil
		highlight.Enabled = false
		table.insert(highlightPool, highlight)
	end
end

local function clearHighlights(): ()
	local models: { Model } = {}
	for model in pairs(silhouettes) do table.insert(models, model) end
	for _, model in ipairs(models) do releaseHighlight(model) end
end

local function collectCandidates(): { CandidateRecord }
	local camera = Workspace.CurrentCamera
	if not camera then return {} end
	local candidates: { CandidateRecord } = {}
	for _, candidate in ipairs(TargetDetector.GetAllCandidates(camera)) do
		if ModeEligibilityFilter.Evaluate(candidate, "X_RAY") == "ELIGIBLE"
			and candidate.model:IsDescendantOf(Workspace) then
			table.insert(candidates, { model = candidate.model, distanceStuds = candidate.distanceStuds })
		end
	end
	table.sort(candidates, function(a, b)
		if a.distanceStuds == b.distanceStuds then return a.model.Name < b.model.Name end
		return a.distanceStuds < b.distanceStuds
	end)
	return candidates
end

local function collectPenetrableParts(): { [BasePart]: boolean }
	local desired: { [BasePart]: boolean } = {}
	local count = 0
	for _, tagged in ipairs(CollectionService:GetTagged("XRayPenetrable")) do
		if tagged:IsA("BasePart") then
			local part = tagged
			if part:IsDescendantOf(Workspace) and part.Transparency < 1 then
				desired[part] = true
				count += 1
			end
		elseif tagged:IsA("Model") and tagged:IsDescendantOf(Workspace) then
			for _, descendant in ipairs(tagged:GetDescendants()) do
				if descendant:IsA("BasePart") and descendant.Transparency < 1 then
					desired[descendant] = true
					count += 1
					if count >= MAX_PENETRABLE_PARTS then return desired end
				end
			end
		end
		if count >= MAX_PENETRABLE_PARTS then break end
	end
	return desired
end

local function transparencyModifierFor(part: BasePart): number?
	local originalTransparency = part.Transparency
	if originalTransparency >= 1 or originalTransparency >= PENETRABLE_EFFECTIVE_TRANSPARENCY then
		return nil
	end
	local modifier = (PENETRABLE_EFFECTIVE_TRANSPARENCY - originalTransparency) / (1 - originalTransparency)
	return math.clamp(modifier, 0, 1)
end

local function syncPenetrableSurfaces(): ()
	local desired = if isActive() then collectPenetrableParts() else {}
	for part in pairs(desired) do
		local modifier = transparencyModifierFor(part)
		if modifier ~= nil then
			ownership:Set(part, "LocalTransparencyModifier", OWNER, modifier)
		else
			ownership:ReleaseInstance(part, OWNER)
		end
	end
	local stale: { BasePart } = {}
	for part in pairs(penetrableParts) do
		if not desired[part] or not part:IsDescendantOf(Workspace) then table.insert(stale, part) end
	end
	for _, part in ipairs(stale) do
		ownership:ReleaseInstance(part, OWNER)
		penetrableParts[part] = nil
	end
	for part in pairs(desired) do penetrableParts[part] = true end
end

local function syncWatchers(candidates: { CandidateRecord }): ()
	local desired: { [Model]: boolean } = {}
	for _, candidate in ipairs(candidates) do desired[candidate.model] = true end
	for model in pairs(desired) do watchModel(model) end
	local stale: { Model } = {}
	for model in pairs(modelWatchers) do
		if not desired[model] then table.insert(stale, model) end
	end
	for _, model in ipairs(stale) do disconnectModelWatcher(model) end
end

refresh = function(force: boolean?): ()
	if not isStarted then return end
	local candidates = collectCandidates()
	syncWatchers(candidates)

	local selected: { [Model]: boolean } = {}
	if isActive() then
		for index, candidate in ipairs(candidates) do
			if index > MAX_SILHOUETTES then break end
			selected[candidate.model] = true
		end
	end

	local stale: { Model } = {}
	for model in pairs(silhouettes) do
		if not selected[model] or not model:IsDescendantOf(Workspace) then table.insert(stale, model) end
	end
	for _, model in ipairs(stale) do releaseHighlight(model) end
	for model in pairs(selected) do
		if not silhouettes[model] then acquireHighlight(model) end
	end

	syncPenetrableSurfaces()
	syncEffect()
	if force then refreshAccumulator = 0 end
end

function XRaySilhouetteController.Start(): boolean
	if isStarted then return false end
	isStarted = true
	isXRayMode = VisorShell.GetMode() == "X_RAY"
	tagAddedConnection = CollectionService:GetInstanceAddedSignal("XRayPenetrable"):Connect(function()
		if refresh then refresh(true) end
	end)
	tagRemovedConnection = CollectionService:GetInstanceRemovedSignal("XRayPenetrable"):Connect(function()
		if refresh then refresh(true) end
	end)
	refresh(true)
	return true
end

function XRaySilhouetteController.SetPresentationActive(active: boolean): ()
	isPresentationActive = active
	refresh(true)
end

function XRaySilhouetteController.OnModeChanged(newMode: VisorShell.ScanModeName, _previousMode: VisorShell.ScanModeName): ()
	isXRayMode = newMode == "X_RAY"
	refresh(true)
end

function XRaySilhouetteController.Update(deltaTime: number): ()
	if not isStarted then return end
	refreshAccumulator += math.max(0, deltaTime)
	if refreshAccumulator < REFRESH_INTERVAL then return end
	refreshAccumulator = 0
	refresh(false)
end

function XRaySilhouetteController.Stop(): ()
	isPresentationActive = false
	isXRayMode = false
	ownership:ReleaseOwner(OWNER)
	table.clear(penetrableParts)
	clearHighlights()
	local watchedModels: { Model } = {}
	for model in pairs(modelWatchers) do table.insert(watchedModels, model) end
	for _, model in ipairs(watchedModels) do disconnectModelWatcher(model) end
	for _, highlight in ipairs(highlightPool) do pcall(function() highlight:Destroy() end) end
	table.clear(highlightPool)
	for _, highlight in pairs(silhouettes) do pcall(function() highlight:Destroy() end) end
	table.clear(silhouettes)
	if tagAddedConnection then tagAddedConnection:Disconnect(); tagAddedConnection = nil end
	if tagRemovedConnection then tagRemovedConnection:Disconnect(); tagRemovedConnection = nil end
	if colorCorrection then colorCorrection:Destroy(); colorCorrection = nil end
end

function XRaySilhouetteController.Destroy(): ()
	XRaySilhouetteController.Stop()
	isStarted = false
	refreshAccumulator = 0
end

return XRaySilhouetteController
