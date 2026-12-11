--!strict

local Workspace = game:GetService("Workspace")

local VisorSystemFolder = script.Parent.Parent
local SharedFolder = VisorSystemFolder:WaitForChild("Shared")
local CoreFolder = VisorSystemFolder:WaitForChild("Core")
local TargetingFolder = VisorSystemFolder:WaitForChild("Targeting")

local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local VisorShell = require(CoreFolder:WaitForChild("VisorShell"))
local LifecycleManager = require(CoreFolder:WaitForChild("LifecycleManager"))
local TargetDetector = require(TargetingFolder:WaitForChild("TargetDetector"))
local ModeEligibilityFilter = require(TargetingFolder:WaitForChild("ModeEligibilityFilter"))

local XRaySilhouetteController = {}

local SCOPE = VisorConfig.Lifecycle.VisorScope
local MAX_SILHOUETTES = 12
local FILL_COLOR = Color3.fromRGB(55, 155, 205)
local OUTLINE_COLOR = Color3.fromRGB(150, 225, 250)
local FILL_TRANSPARENCY = 0.88
local OUTLINE_TRANSPARENCY = 0.08

type SilhouetteRecord = {
	highlight: Highlight,
	distanceStuds: number,
}

local silhouettes: { [Model]: SilhouetteRecord } = {}
local isStarted = false
local isPresentationActive = false
local isXRayMode = false

local function destroySilhouette(model: Model): ()
	local record = silhouettes[model]
	silhouettes[model] = nil
	if record then
		pcall(function()
			record.highlight:Destroy()
		end)
	end
end

local function clearSilhouettes(): ()
	local models: { Model } = {}
	for model in pairs(silhouettes) do
		table.insert(models, model)
	end
	for _, model in ipairs(models) do
		destroySilhouette(model)
	end
end

local function createSilhouette(model: Model, distanceStuds: number): Highlight
	local highlight = Instance.new("Highlight")
	highlight.Name = "VisorXRaySilhouette"
	highlight.Adornee = model
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.FillColor = FILL_COLOR
	highlight.OutlineColor = OUTLINE_COLOR
	highlight.FillTransparency = FILL_TRANSPARENCY
	highlight.OutlineTransparency = OUTLINE_TRANSPARENCY
	highlight.Enabled = true
	highlight.Parent = model

	LifecycleManager.TrackInstance(highlight, SCOPE)
	silhouettes[model] = {
		highlight = highlight,
		distanceStuds = distanceStuds,
	}
	return highlight
end

local function collectDesiredModels(): { [Model]: number }
	local desired: { [Model]: number } = {}
	local camera = Workspace.CurrentCamera
	if not camera then
		return desired
	end

	for _, candidate in ipairs(TargetDetector.GetAllCandidates(camera)) do
		if ModeEligibilityFilter.Evaluate(candidate, "X_RAY") == "ELIGIBLE"
			and candidate.model:IsDescendantOf(Workspace) then
			local previousDistance = desired[candidate.model]
			if previousDistance == nil or candidate.distanceStuds < previousDistance then
				desired[candidate.model] = candidate.distanceStuds
			end
		end
	end

	return desired
end

local function updateSilhouettes(): ()
	local desired = if isStarted and isPresentationActive and isXRayMode
		then collectDesiredModels()
		else {}

	local ordered: { { model: Model, distanceStuds: number } } = {}
	for model, distanceStuds in pairs(desired) do
		table.insert(ordered, {
			model = model,
			distanceStuds = distanceStuds,
		})
	end

	table.sort(ordered, function(a, b)
		return a.distanceStuds < b.distanceStuds
	end)

	local selected: { [Model]: number } = {}
	for index, item in ipairs(ordered) do
		if index > MAX_SILHOUETTES then
			break
		end
		selected[item.model] = item.distanceStuds
	end

	for model, distanceStuds in pairs(selected) do
		local existing = silhouettes[model]
		if not existing or existing.highlight.Parent ~= model then
			destroySilhouette(model)
			createSilhouette(model, distanceStuds)
		else
			existing.distanceStuds = distanceStuds
		end
	end

	local staleModels: { Model } = {}
	for model in pairs(silhouettes) do
		if selected[model] == nil or not model:IsDescendantOf(Workspace) then
			table.insert(staleModels, model)
		end
	end
	for _, model in ipairs(staleModels) do
		destroySilhouette(model)
	end
end

function XRaySilhouetteController.Start(): boolean
	isStarted = true
	isXRayMode = VisorShell.GetMode() == "X_RAY"
	updateSilhouettes()
	return true
end

function XRaySilhouetteController.SetPresentationActive(active: boolean): ()
	isPresentationActive = active
	updateSilhouettes()
end

function XRaySilhouetteController.OnModeChanged(
	newMode: VisorShell.ScanModeName,
	_previousMode: VisorShell.ScanModeName
): ()
	isXRayMode = newMode == "X_RAY"
	updateSilhouettes()
end

function XRaySilhouetteController.Update(_deltaTime: number): ()
	if isStarted and isPresentationActive and isXRayMode then
		updateSilhouettes()
	end
end

function XRaySilhouetteController.Stop(): ()
	isPresentationActive = false
	clearSilhouettes()
end

function XRaySilhouetteController.Destroy(): ()
	XRaySilhouetteController.Stop()
	isStarted = false
	isXRayMode = false
end

return XRaySilhouetteController
