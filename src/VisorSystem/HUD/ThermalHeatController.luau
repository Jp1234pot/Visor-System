--!strict

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

local VisorSystemFolder = script.Parent.Parent
local SharedFolder = VisorSystemFolder:WaitForChild("Shared")
local TargetingFolder = VisorSystemFolder:WaitForChild("Targeting")
local CoreFolder = VisorSystemFolder:WaitForChild("Core")

local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local VisorRules = require(SharedFolder:WaitForChild("VisorRules"))
local VisualOwnershipRegistry = require(SharedFolder:WaitForChild("VisualOwnershipRegistry"))
local VisorShell = require(CoreFolder:WaitForChild("VisorShell"))
local LifecycleManager = require(CoreFolder:WaitForChild("LifecycleManager"))
local TargetDetector = require(TargetingFolder:WaitForChild("TargetDetector"))
local ModeEligibilityFilter = require(TargetingFolder:WaitForChild("ModeEligibilityFilter"))

local ThermalHeatController = {}

local SCOPE = VisorConfig.Lifecycle.VisorScope
local OWNER = "THERMAL"
local MAX_HEAT_HIGHLIGHTS = 24
local MAX_PART_OVERRIDES_PER_TARGET = 16
local MAX_HOTSPOT_OVERLAYS_PER_TARGET = 8
local MAX_WASHOUT_ZONES = 32
local REFRESH_INTERVAL = 0.25

local UNMEASURED_COLOR = Color3.fromRGB(150, 155, 165)
local COLD_COLOR = Color3.fromRGB(34, 25, 104)
local WARM_COLOR = Color3.fromRGB(255, 112, 24)
local HOT_COLOR = Color3.fromRGB(255, 246, 224)
local OUTLINE_MIX = 0.36

local ownership = VisualOwnershipRegistry.new()
local activeHighlights: { [Model]: Highlight } = {}
local highlightPool: { Highlight } = {}
local modelWatchers: { [Model]: { RBXScriptConnection } } = {}
local isStarted = false
local isPresentationActive = false
local isThermalMode = false
local refreshAccumulator = 0
local refresh: ((boolean?) -> ())? = nil
local colorCorrection: ColorCorrectionEffect? = nil
local bloom: BloomEffect? = nil
local overlayAddedConnection: RBXScriptConnection? = nil
local overlayRemovedConnection: RBXScriptConnection? = nil
local washoutAddedConnection: RBXScriptConnection? = nil
local washoutRemovedConnection: RBXScriptConnection? = nil

type HeatCandidate = {
	model: Model,
	distanceStuds: number,
}

local function heatColor(value: any): Color3
	local segment, alpha = VisorRules.GetHeatRampPosition(value)
	if segment == "COLD_TO_WARM" then
		return COLD_COLOR:Lerp(WARM_COLOR, alpha)
	end
	return WARM_COLOR:Lerp(HOT_COLOR, alpha)
end

local function isActive(): boolean
	return isStarted and isPresentationActive and isThermalMode
end

local function ensureEffects(): ()
	if not colorCorrection or colorCorrection.Parent == nil then
		local effect = Instance.new("ColorCorrectionEffect")
		effect.Name = "VisorThermalColorCorrection"
		effect.Brightness = -0.16
		effect.Contrast = 0.18
		effect.Saturation = -0.62
		effect.TintColor = Color3.fromRGB(150, 132, 224)
		effect.Enabled = false
		effect.Parent = Lighting
		colorCorrection = effect
		LifecycleManager.TrackInstance(effect, SCOPE)
	end
	if not bloom or bloom.Parent == nil then
		local effect = Instance.new("BloomEffect")
		effect.Name = "VisorThermalWashout"
		effect.Intensity = 0
		effect.Size = 28
		effect.Threshold = 1.15
		effect.Enabled = false
		effect.Parent = Lighting
		bloom = effect
		LifecycleManager.TrackInstance(effect, SCOPE)
	end
end

local function zonePosition(zone: Instance): Vector3?
	if zone:IsA("BasePart") then
		return zone.Position
	end
	if zone:IsA("Model") then
		local ok, pivot = pcall(function()
			return zone:GetPivot()
		end)
		if ok then
			return pivot.Position
		end
	end
	return nil
end

local function resolveWashoutLevel(): number
	local camera = Workspace.CurrentCamera
	if not camera then
		return 0
	end

	local highestLevel = 0
	local examined = 0
	for _, zone in ipairs(CollectionService:GetTagged("ThermalWashoutZone")) do
		examined += 1
		if examined > MAX_WASHOUT_ZONES then
			break
		end
		if zone:IsDescendantOf(Workspace) then
			local position = zonePosition(zone)
			local radiusValue = zone:GetAttribute("WashoutRadius")
			local radius = if type(radiusValue) == "number" and radiusValue > 0
				then math.clamp(radiusValue, 1, 300)
				else 80
			if position and (position - camera.CFrame.Position).Magnitude <= radius then
				local level = zone:GetAttribute("WashoutLevel")
				if level == "SEVERE" then
					return 2
				elseif level == "MODERATE" then
					highestLevel = math.max(highestLevel, 1)
				end
			end
		end
	end
	return highestLevel
end

local function syncEffects(): ()
	ensureEffects()
	local correction = colorCorrection
	local bloomEffect = bloom
	if not correction or not bloomEffect then
		return
	end

	local active = isActive()
	correction.Enabled = active
	bloomEffect.Enabled = active
	if not active then
		bloomEffect.Intensity = 0
		correction.Brightness = -0.16
		correction.Contrast = 0.18
		return
	end

	local washout = resolveWashoutLevel()
	if washout == 2 then
		correction.Brightness = 0.22
		correction.Contrast = -0.24
		bloomEffect.Intensity = 0.72
	elseif washout == 1 then
		correction.Brightness = 0.06
		correction.Contrast = -0.08
		bloomEffect.Intensity = 0.28
	else
		correction.Brightness = -0.16
		correction.Contrast = 0.18
		bloomEffect.Intensity = 0
	end
end

local function acquireHighlight(model: Model): Highlight?
	local highlight = table.remove(highlightPool)
	if not highlight and #highlightPool + (function()
		local count = 0
		for _ in pairs(activeHighlights) do count += 1 end
		return count
	end)() < MAX_HEAT_HIGHLIGHTS then
		highlight = Instance.new("Highlight")
		highlight.Name = "VisorThermalHeatHighlight"
		highlight.DepthMode = Enum.HighlightDepthMode.Occluded
		highlight.FillTransparency = 0.86
		highlight.OutlineTransparency = 0.04
		highlight.Parent = Workspace
		LifecycleManager.TrackInstance(highlight, SCOPE)
	end
	if not highlight then
		return nil
	end
	highlight.Adornee = model
	highlight.Enabled = true
	activeHighlights[model] = highlight
	return highlight
end

local function releaseHighlight(model: Model): ()
	local highlight = activeHighlights[model]
	activeHighlights[model] = nil
	if highlight then
		highlight.Adornee = nil
		highlight.Enabled = false
		table.insert(highlightPool, highlight)
	end
end

local function clearHighlights(): ()
	local models: { Model } = {}
	for model in pairs(activeHighlights) do table.insert(models, model) end
	for _, model in ipairs(models) do releaseHighlight(model) end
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
	for _, attributeName in ipairs({ "Spectral", "HasHeatSignature", "HeatLevel" }) do
		table.insert(connections, model:GetAttributeChangedSignal(attributeName):Connect(function()
			if refresh then refresh(true) end
		end))
	end
	table.insert(connections, model.DescendantAdded:Connect(function()
		if refresh then refresh(true) end
	end))
	table.insert(connections, model.DescendantRemoving:Connect(function(descendant: Instance)
		ownership:ReleaseInstance(descendant, OWNER)
	end))
	modelWatchers[model] = connections
end

local function heatForPart(_model: Model, part: BasePart, modelHeat: number?): number?
	local partHeat = part:GetAttribute("HeatLevel")
	local baseHeat: number?
	if type(partHeat) == "number" then
		baseHeat = VisorRules.ClampUnit(partHeat, modelHeat or 0.5)
	else
		baseHeat = modelHeat
	end
	if baseHeat == nil then return nil end
	local weight = part:GetAttribute("HeatWeight")
	local safeWeight = if type(weight) == "number" then VisorRules.ClampUnit(weight, 1) else 1
	return VisorRules.ClampUnit(baseHeat * safeWeight, baseHeat)
end

local function applyPartVisuals(model: Model): ()
	local rawHeat = model:GetAttribute("HeatLevel")
	local modelHeat = if type(rawHeat) == "number" then VisorRules.ClampUnit(rawHeat, 0.5) else nil
	local partCount = 0
	local overlayCount = 0

	for _, descendant in ipairs(model:GetDescendants()) do
		if descendant:IsA("BasePart") and partCount < MAX_PART_OVERRIDES_PER_TARGET then
			partCount += 1
			local part = descendant
			local partHeat = heatForPart(model, part, modelHeat)
			local tint = if partHeat ~= nil then heatColor(partHeat) else UNMEASURED_COLOR
			ownership:Set(part, "Color", OWNER, tint)

			local surface = part:FindFirstChildOfClass("SurfaceAppearance")
			if surface then
				local okStrength, originalStrength = pcall(function()
					return surface.EmissiveStrength
				end)
				if okStrength and type(originalStrength) == "number" and originalStrength > 0 then
					ownership:Set(surface, "EmissiveTint", OWNER, tint)
				end
			end

			for _, overlay in ipairs(part:GetChildren()) do
				if overlayCount >= MAX_HOTSPOT_OVERLAYS_PER_TARGET then break end
				if (overlay:IsA("Decal") or overlay:IsA("Texture"))
					and CollectionService:HasTag(overlay, "ThermalHotspotOverlay") then
					overlayCount += 1
					ownership:Set(overlay, "Color3", OWNER, tint)
					local overlayTransparency = if partHeat ~= nil then 1 - partHeat * 0.82 else 0.55
					ownership:Set(overlay, "Transparency", OWNER, overlayTransparency)
				end
			end
		end
	end
end

local function syncWatchers(candidates: { HeatCandidate }): ()
	local desired: { [Model]: boolean } = {}
	for _, candidate in ipairs(candidates) do desired[candidate.model] = true end
	for model in pairs(desired) do watchModel(model) end
	local stale: { Model } = {}
	for model in pairs(modelWatchers) do
		if not desired[model] then table.insert(stale, model) end
	end
	for _, model in ipairs(stale) do disconnectModelWatcher(model) end
end

local function collectCandidates(): { HeatCandidate }
	local camera = Workspace.CurrentCamera
	if not camera then return {} end
	local result: { HeatCandidate } = {}
	for _, candidate in ipairs(TargetDetector.GetAllCandidates(camera)) do
		if ModeEligibilityFilter.Evaluate(candidate, "THERMAL") == "ELIGIBLE" then
			table.insert(result, { model = candidate.model, distanceStuds = candidate.distanceStuds })
		end
	end
	table.sort(result, function(a, b)
		if a.distanceStuds == b.distanceStuds then return a.model.Name < b.model.Name end
		return a.distanceStuds < b.distanceStuds
	end)
	return result
end

refresh = function(force: boolean?): ()
	if not isStarted then return end
	local candidates = collectCandidates()
	syncWatchers(candidates)

	local selected: { [Model]: boolean } = {}
	if isActive() then
		for index, candidate in ipairs(candidates) do
			if index > MAX_HEAT_HIGHLIGHTS then break end
			selected[candidate.model] = true
		end
	end

	local stale: { Model } = {}
	for model in pairs(activeHighlights) do
		if not selected[model] or not model:IsDescendantOf(Workspace) then table.insert(stale, model) end
	end
	for _, model in ipairs(stale) do
		releaseHighlight(model)
		for _, descendant in ipairs(model:GetDescendants()) do
			ownership:ReleaseInstance(descendant, OWNER)
		end
	end

	for model in pairs(selected) do
		local highlight = activeHighlights[model] or acquireHighlight(model)
		if highlight then
			local rawHeat = model:GetAttribute("HeatLevel")
			local modelHeat = if type(rawHeat) == "number" then VisorRules.ClampUnit(rawHeat, 0.5) else nil
			local measuredColor = if modelHeat ~= nil then heatColor(modelHeat) else UNMEASURED_COLOR
			highlight.FillColor = measuredColor
			highlight.OutlineColor = if modelHeat ~= nil
				then measuredColor:Lerp(Color3.new(1, 1, 1), OUTLINE_MIX)
				else UNMEASURED_COLOR:Lerp(Color3.new(1, 1, 1), 0.12)
			highlight.FillTransparency = if modelHeat ~= nil then 0.86 else 0.94
			highlight.OutlineTransparency = if modelHeat ~= nil then 0.04 else 0.35
			applyPartVisuals(model)
		end
	end

	if not isActive() then
		ownership:ReleaseOwner(OWNER)
	end
	syncEffects()
	if force then refreshAccumulator = 0 end
end

function ThermalHeatController.Start(): boolean
	if isStarted then return false end
	isStarted = true
	isThermalMode = VisorShell.GetMode() == "THERMAL"
	overlayAddedConnection = CollectionService:GetInstanceAddedSignal("ThermalHotspotOverlay"):Connect(function()
		if refresh then refresh(true) end
	end)
	overlayRemovedConnection = CollectionService:GetInstanceRemovedSignal("ThermalHotspotOverlay"):Connect(function(instance: Instance)
		ownership:ReleaseInstance(instance, OWNER)
		if refresh then refresh(true) end
	end)
	washoutAddedConnection = CollectionService:GetInstanceAddedSignal("ThermalWashoutZone"):Connect(function()
		if refresh then refresh(true) end
	end)
	washoutRemovedConnection = CollectionService:GetInstanceRemovedSignal("ThermalWashoutZone"):Connect(function()
		if refresh then refresh(true) end
	end)
	refresh(true)
	return true
end

function ThermalHeatController.SetPresentationActive(active: boolean): ()
	isPresentationActive = active
	refresh(true)
end

function ThermalHeatController.OnModeChanged(newMode: string, _previousMode: string): ()
	isThermalMode = newMode == "THERMAL"
	refresh(true)
end

function ThermalHeatController.Update(deltaTime: number): ()
	if not isStarted then return end
	refreshAccumulator += math.max(0, deltaTime)
	if refreshAccumulator < REFRESH_INTERVAL then return end
	refreshAccumulator = 0
	refresh(false)
end

function ThermalHeatController.Stop(): ()
	isPresentationActive = false
	isThermalMode = false
	ownership:ReleaseOwner(OWNER)
	clearHighlights()
	local watchedModels: { Model } = {}
	for model in pairs(modelWatchers) do table.insert(watchedModels, model) end
	for _, model in ipairs(watchedModels) do disconnectModelWatcher(model) end
	for _, highlight in ipairs(highlightPool) do
		pcall(function() highlight:Destroy() end)
	end
	table.clear(highlightPool)
	for _, highlight in pairs(activeHighlights) do
		pcall(function() highlight:Destroy() end)
	end
	table.clear(activeHighlights)
	if overlayAddedConnection then overlayAddedConnection:Disconnect(); overlayAddedConnection = nil end
	if overlayRemovedConnection then overlayRemovedConnection:Disconnect(); overlayRemovedConnection = nil end
	if washoutAddedConnection then washoutAddedConnection:Disconnect(); washoutAddedConnection = nil end
	if washoutRemovedConnection then washoutRemovedConnection:Disconnect(); washoutRemovedConnection = nil end
	if colorCorrection then colorCorrection:Destroy(); colorCorrection = nil end
	if bloom then bloom:Destroy(); bloom = nil end
end

function ThermalHeatController.Destroy(): ()
	ThermalHeatController.Stop()
	isStarted = false
	refreshAccumulator = 0
end

return ThermalHeatController
