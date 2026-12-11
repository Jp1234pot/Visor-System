--!strict

local Players = game:GetService("Players")

local VisorSystemFolder = script.Parent.Parent
local SharedFolder = VisorSystemFolder:WaitForChild("Shared")
local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local LifecycleManager = require(script.Parent:WaitForChild("LifecycleManager"))

export type LayerName = "Shell" | "HUD" | "StaticFrame" | "DynamicReticle" | "Effects" | "WorldOverlay"

local VisorPresentationManager = {}

local DISPLAY_ORDER = 30
local SCOPE = VisorConfig.Lifecycle.VisorScope

local LAYER_ORDER: { [LayerName]: number } = {
	Shell = 1,
	HUD = 2,
	StaticFrame = 3,
	DynamicReticle = 4,
	Effects = 5,
	WorldOverlay = 6,
}

local screenGui: ScreenGui? = nil
local root: Frame? = nil
local layers: { [LayerName]: Frame } = {}
local isStarted = false
local isVisible = false

local function getPlayerGui(): PlayerGui?
	local player = Players.LocalPlayer
	if not player then
		return nil
	end

	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		local okWait, waited = pcall(function()
			return player:WaitForChild("PlayerGui", 5)
		end)
		if okWait and typeof(waited) == "Instance" and waited:IsA("PlayerGui") then
			playerGui = waited
		end
	end

	return playerGui
end

local function clearReferences(): ()
	screenGui = nil
	root = nil
	table.clear(layers)
	isStarted = false
end

local function isUsable(gui: ScreenGui?, playerGui: PlayerGui): boolean
	local rootFrame = root
	if not gui or not rootFrame then
		return false
	end

	local ok, usable = pcall(function()
		if not gui:IsA("ScreenGui")
			or gui.Parent ~= playerGui
			or gui:FindFirstChild("PresentationRoot") ~= rootFrame then
			return false
		end

		for name in pairs(LAYER_ORDER) do
			local layer = layers[name]
			if layer == nil or layer.Parent ~= rootFrame or not layer:IsDescendantOf(rootFrame) then
				return false
			end
		end
		return true
	end)
	return ok and usable == true
end

local function createLayer(parent: Frame, name: LayerName): Frame
	local layer = Instance.new("Frame")
	layer.Name = name
	layer.Size = UDim2.fromScale(1, 1)
	layer.Position = UDim2.fromScale(0, 0)
	layer.BackgroundTransparency = 1
	layer.BorderSizePixel = 0
	layer.ZIndex = LAYER_ORDER[name]
	layer.Parent = parent
	return layer
end

local function mount(playerGui: PlayerGui): boolean
	local gui = Instance.new("ScreenGui")
	gui.Name = "VisorPresentationGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = DISPLAY_ORDER
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Enabled = isVisible
	gui.Parent = playerGui
	screenGui = gui

	local presentationRoot = Instance.new("Frame")
	presentationRoot.Name = "PresentationRoot"
	presentationRoot.Size = UDim2.fromScale(1, 1)
	presentationRoot.Position = UDim2.fromScale(0, 0)
	presentationRoot.BackgroundTransparency = 1
	presentationRoot.BorderSizePixel = 0
	presentationRoot.Parent = gui

	root = presentationRoot
	for name in pairs(LAYER_ORDER) do
		layers[name] = createLayer(presentationRoot, name)
	end

	LifecycleManager.TrackInstance(gui, SCOPE)
	return true
end

function VisorPresentationManager.Start(): boolean
	local playerGui = getPlayerGui()
	if not playerGui then
		return false
	end

	local existingGui = screenGui
	if existingGui and isUsable(existingGui, playerGui) then
		isStarted = true
		existingGui.Enabled = isVisible
		return true
	end

	local staleGui = screenGui
	clearReferences()
	if staleGui then
		pcall(function()
			staleGui:Destroy()
		end)
	end

	local ok, mounted = pcall(mount, playerGui)
	if not ok or not mounted then
		local failedGui = screenGui
		clearReferences()
		if failedGui then
			pcall(function()
				failedGui:Destroy()
			end)
		end
		return false
	end

	isStarted = true
	return true
end

function VisorPresentationManager.SetVisible(visible: boolean): ()
	isVisible = visible
	local gui = screenGui
	if gui then
		pcall(function()
			gui.Enabled = visible
		end)
	end
end

function VisorPresentationManager.GetLayer(name: LayerName): Frame?
	if not isStarted then
		return nil
	end

	local layer = layers[name]
	local rootFrame = root
	if not layer or not rootFrame then
		return nil
	end

	local ok, usable = pcall(function()
		return layer:IsA("Frame")
			and layer.Parent == rootFrame
			and layer:IsDescendantOf(rootFrame)
	end)
	if not ok or not usable then
		return nil
	end

	return layer
end

function VisorPresentationManager.Stop(): ()
	VisorPresentationManager.SetVisible(false)
	isStarted = false
end

function VisorPresentationManager.Destroy(): ()
	local gui = screenGui
	clearReferences()
	isVisible = false
	if gui then
		pcall(function()
			gui:Destroy()
		end)
	end
end

return VisorPresentationManager
