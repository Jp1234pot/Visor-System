--!strict

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local VisorSystemFolder = script.Parent.Parent
local SharedFolder = VisorSystemFolder:WaitForChild("Shared")
local TargetingFolder = VisorSystemFolder:WaitForChild("Targeting")
local CoreFolder = VisorSystemFolder:WaitForChild("Core")

local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local CandidateDiscoveryService = require(TargetingFolder:WaitForChild("CandidateDiscoveryService"))
local LifecycleManager = require(CoreFolder:WaitForChild("LifecycleManager"))
local VisorShell = require(CoreFolder:WaitForChild("VisorShell"))

local ThermalHeatController = {}

local SCOPE = VisorConfig.Lifecycle.VisorScope
local FILL_COLOR = Color3.fromRGB(255, 145, 32)
local OUTLINE_COLOR = Color3.fromRGB(255, 224, 86)
local FILL_TRANSPARENCY = 0.24
local OUTLINE_TRANSPARENCY = 0.02

local highlights: { [Model]: Highlight } = {}
local isStarted = false
local isPresentationActive = false
local isThermalMode = false

local function resolveModel(candidate: Instance): Model?
	if candidate:IsA("Model") then
		return candidate
	end
	return candidate:FindFirstAncestorOfClass("Model")
end

local function isLocalCharacter(model: Model): boolean
	local player = Players.LocalPlayer
	local character = if player then player.Character else nil
	return character ~= nil and (model == character or model:IsDescendantOf(character))
end

local function hasHeatSignature(model: Model): boolean
	local ok, value = pcall(function()
		return model:GetAttribute("HasHeatSignature")
	end)
	return ok and value == true
end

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

local function updateHighlights(): ()
	local desired: { [Model]: boolean } = {}

	if isStarted and isPresentationActive and isThermalMode then
		for _, candidate in ipairs(CandidateDiscoveryService.GetCandidates()) do
			local model = resolveModel(candidate)
			if model
				and model:IsDescendantOf(Workspace)
				and not isLocalCharacter(model)
				and hasHeatSignature(model) then
				desired[model] = true
			end
		end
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
		if not desired[model] then
			table.insert(staleModels, model)
		end
	end
	for _, model in ipairs(staleModels) do
		destroyHighlight(model)
	end
end

function ThermalHeatController.Start(): boolean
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
