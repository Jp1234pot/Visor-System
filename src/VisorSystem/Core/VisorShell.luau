--!strict

local Players = game:GetService("Players")

local VisorSystemFolder = script.Parent.Parent
local SharedFolder = VisorSystemFolder:WaitForChild("Shared")
local CoreFolder = script.Parent

local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local VisorTypes = require(SharedFolder:WaitForChild("VisorTypes"))
local LifecycleManager = require(CoreFolder:WaitForChild("LifecycleManager"))

export type ScanModeName = "SCAN" | "X_RAY" | "THERMAL"
export type ModeChangedListener = (newMode: ScanModeName, previousMode: ScanModeName) -> ()

local VISOR_SCOPE: VisorTypes.LifecycleScope = VisorConfig.Lifecycle.VisorScope

local VALID_MODES: { [string]: ScanModeName } = {
	SCAN = "SCAN",
	X_RAY = "X_RAY",
	THERMAL = "THERMAL",
}

local function resolveDefaultMode(): ScanModeName
	local shellCfg = (VisorConfig :: any).Shell
	if type(shellCfg) == "table" then
		local configured = VALID_MODES[shellCfg.DefaultModeName]
		if configured then
			return configured
		end
	end
	return "SCAN"
end

local VisorShell = {}

local screenGui: ScreenGui? = nil
local mainFrame: Frame? = nil
local currentMode: ScanModeName = resolveDefaultMode()
local isMounted: boolean = false
local modeChangedListeners: { [ModeChangedListener]: boolean } = {}

local function getPlayerGui(): PlayerGui?
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return nil
	end

	local gui = localPlayer:FindFirstChildOfClass("PlayerGui")
	if not gui then
		local okWait, waitedGui = pcall(function()
			return localPlayer:WaitForChild("PlayerGui", 5)
		end)
		if okWait and typeof(waitedGui) == "Instance" and waitedGui:IsA("PlayerGui") then
			gui = waitedGui
		end
	end

	return gui
end

local function normalizeMode(modeName: unknown): ScanModeName?
	if type(modeName) == "string" then
		return VALID_MODES[modeName]
	end
	return nil
end

local function resolveStartVisible(): boolean
	local shellCfg = (VisorConfig :: any).Shell
	if type(shellCfg) == "table" and type(shellCfg.StartVisible) == "boolean" then
		return shellCfg.StartVisible
	end
	return false
end

local function publishModeChanged(newMode: ScanModeName, previousMode: ScanModeName): ()
	local listeners: { ModeChangedListener } = {}
	for listener in pairs(modeChangedListeners) do
		table.insert(listeners, listener)
	end

	for _, listener in ipairs(listeners) do
		if modeChangedListeners[listener] then
			local ok, err = pcall(listener, newMode, previousMode)
			if not ok then
				warn("[VisorSystem] Mode-changed listener failed:", err)
			end
		end
	end
end

local function createMinimalShellHierarchy(parentGui: PlayerGui, startVisible: boolean): (ScreenGui, Frame)
	local gui = Instance.new("ScreenGui")
	gui.Name = "VisorSystemShellGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.Enabled = startVisible
	gui.Parent = parentGui

	local frame = Instance.new("Frame")
	frame.Name = "VisorMainFrame"
	frame.Size = UDim2.fromScale(1, 1)
	frame.Position = UDim2.fromScale(0, 0)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Visible = startVisible
	frame:SetAttribute("ActiveScanMode", currentMode)
	frame.Parent = gui

	return gui, frame
end

function VisorShell.Mount(_self: any?): boolean
	if isMounted and screenGui ~= nil and mainFrame ~= nil then
		return true
	end

	local playerGui = getPlayerGui()
	if not playerGui then
		return false
	end

	local startVisible = resolveStartVisible()
	local gui, frame = createMinimalShellHierarchy(playerGui, startVisible)

	screenGui = gui
	mainFrame = frame
	isMounted = true

	LifecycleManager.TrackInstance(gui, VISOR_SCOPE)

	return true
end

function VisorShell.SetFrameVisible(_selfOrVisible: any, maybeVisible: any): ()
	local visibleArg = if type(_selfOrVisible) == "boolean" then _selfOrVisible else maybeVisible
	if type(visibleArg) ~= "boolean" then
		return
	end

	if not isMounted or screenGui == nil or mainFrame == nil then
		return
	end

	screenGui.Enabled = visibleArg
	mainFrame.Visible = visibleArg
end

function VisorShell.OnModeChanged(_selfOrListener: any, maybeListener: any?): () -> ()
	local listener = if type(_selfOrListener) == "function" then _selfOrListener else maybeListener
	if type(listener) ~= "function" then
		return function() end
	end

	local typedListener = listener :: ModeChangedListener
	modeChangedListeners[typedListener] = true

	local connected = true
	return function()
		if not connected then
			return
		end
		connected = false
		modeChangedListeners[typedListener] = nil
	end
end

function VisorShell.SetMode(_selfOrMode: any, maybeMode: any): boolean
	local rawMode = if type(_selfOrMode) == "string" then _selfOrMode else maybeMode
	local resolvedMode = normalizeMode(rawMode)
	if not resolvedMode then
		return false
	end

	local previousMode = currentMode
	if resolvedMode == previousMode then
		return true
	end

	currentMode = resolvedMode
	if mainFrame ~= nil then
		pcall(function()
			(mainFrame :: Frame):SetAttribute("ActiveScanMode", currentMode)
		end)
	end

	-- Synchronous by design: scan owners clear state before SetMode returns.
	publishModeChanged(resolvedMode, previousMode)

	return true
end

function VisorShell.GetMode(_self: any?): ScanModeName
	return currentMode
end

function VisorShell.Destroy(_self: any?): ()
	local guiToDestroy = screenGui
	local frameToDestroy = mainFrame

	screenGui = nil
	mainFrame = nil
	isMounted = false
	table.clear(modeChangedListeners)

	if frameToDestroy ~= nil then
		pcall(function()
			frameToDestroy:Destroy()
		end)
	end

	if guiToDestroy ~= nil then
		pcall(function()
			guiToDestroy:Destroy()
		end)
	end
end

return VisorShell
