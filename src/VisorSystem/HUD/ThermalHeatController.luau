--!strict

local Workspace = game:GetService("Workspace")

local VisorSystemFolder = script.Parent.Parent
local SharedFolder = VisorSystemFolder:WaitForChild("Shared")
local TargetingFolder = VisorSystemFolder:WaitForChild("Targeting")
local CoreFolder = VisorSystemFolder:WaitForChild("Core")

local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local VisorShell = require(CoreFolder:WaitForChild("VisorShell"))
local LifecycleManager = require(CoreFolder:WaitForChild("LifecycleManager"))
local TargetDetector = require(TargetingFolder:WaitForChild("TargetDetector"))
local ModeEligibilityFilter = require(TargetingFolder:WaitForChild("ModeEligibilityFilter"))

local ThermalHeatController = {}

local SCOPE = VisorConfig.Lifecycle.VisorScope
local MAX_HEAT_HIGHLIGHTS = 24
local FILL_COLOR = Color3.fromRGB(255, 145, 32)
local OUTLINE_COLOR = Color3.fromRGB(255, 224, 86)
local FILL_TRANSPARENCY = 0.24
local OUTLINE_TRANSPARENCY = 0.02

local highlights: { [Model]: Highlight } = {}
local isStarted = false
local isPresentationActive = false
local isThermalMode = false

type HeatCandidate = {
	model: Model,
	distanceStuds: number,
}

local function destroyHighlight(model: Model): ()
	local highlight = highlights[model]
	highlights[model] = nil
	if highlight then
		pcall(function()
			highlight:Destroy()
		end)
	end
end

local function createHighlight(model: Model): Highlight
	local highlight = Instance.new("Highlight")
	highlight.Name = "VisorThermalHeatHighlight"
	highlight.Adornee = model
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.FillColor = FILL_COLOR
	highlight.OutlineColor = OUTLINE_COLOR
	highlight.FillTransparency = FILL_TRANSPARENCY
	highlight.OutlineTransparency = OUTLINE_TRANSPARENCY
	highlight.Enabled = true
	highlight.Parent = model
	LifecycleManager.TrackInstance(highlight, SCOPE)
	highlights[model] = highlight
	return highlight
end

local function clearHighlights(): ()
	local models: { Model } = {}
	for model in pairs(highlights) do
		table.insert(models, model)
	end
	for _, model in ipairs(models) do
		destroyHighlight(model)
	end
end

local function collectDesiredModels(): { [Model]: boolean }
	local camera = Workspace.CurrentCamera
	if not camera then
		return {}
	end

	local eligible: { HeatCandidate } = {}
	for _, candidate in ipairs(TargetDetector.GetAllCandidates(camera)) do
		if ModeEligibilityFilter.Evaluate(candidate, "THERMAL") == "ELIGIBLE" then
			table.insert(eligible, {
				model = candidate.model,
				distanceStuds = candidate.distanceStuds,
			})
		end
	end

	table.sort(eligible, function(a, b)
		if a.distanceStuds == b.distanceStuds then
			return a.model.Name < b.model.Name
		end
		return a.distanceStuds < b.distanceStuds
	end)

	local desired: { [Model]: boolean } = {}
	for index, candidate in ipairs(eligible) do
		if index > MAX_HEAT_HIGHLIGHTS then
			break
		end
		desired[candidate.model] = true
	end

	return desired
end

local function updateHighlights(): ()
	local desired: { [Model]: boolean } = {}
	if isStarted and isPresentationActive and isThermalMode then
		desired = collectDesiredModels()
	end

	for model in pairs(desired) do
		local existing = highlights[model]
		if not existing or existing.Parent ~= model then
			destroyHighlight(model)
			createHighlight(model)
		end
	end

	local staleModels: { Model } = {}
	for model in pairs(highlights) do
		if desired[model] ~= true or not model:IsDescendantOf(Workspace) then
			table.insert(staleModels, model)
		end
	end
	for _, model in ipairs(staleModels) do
		destroyHighlight(model)
	end
end

function ThermalHeatController.Start(): boolean
	if isStarted then
		return false
	end
	isStarted = true
	isThermalMode = VisorShell.GetMode() == "THERMAL"
	updateHighlights()
	return true
end

function ThermalHeatController.SetPresentationActive(active: boolean): ()
	isPresentationActive = active
	updateHighlights()
end

function ThermalHeatController.OnModeChanged(
	newMode: string,
	_previousMode: string
): ()
	isThermalMode = newMode == "THERMAL"
	updateHighlights()
end

function ThermalHeatController.Update(_deltaTime: number): ()
	if isStarted and isPresentationActive and isThermalMode then
		updateHighlights()
	end
end

function ThermalHeatController.Stop(): ()
	isPresentationActive = false
	clearHighlights()
end

function ThermalHeatController.Destroy(): ()
	ThermalHeatController.Stop()
	isStarted = false
	isThermalMode = false
end

return ThermalHeatController
