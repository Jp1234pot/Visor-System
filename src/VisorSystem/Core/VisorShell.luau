--!strict

local SharedFolder = script.Parent.Parent:WaitForChild("Shared")
local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local VisorTypes = require(SharedFolder:WaitForChild("VisorTypes"))
local VisorRules = require(SharedFolder:WaitForChild("VisorRules"))
local VisorPresentationManager = require(script.Parent:WaitForChild("VisorPresentationManager"))

export type ScanModeName = VisorTypes.ScanMode
export type ModeChangedListener = VisorTypes.ModeChangedCallback

local VALID_MODES: { [string]: ScanModeName } = {
	SCAN = "SCAN",
	X_RAY = "X_RAY",
	THERMAL = "THERMAL",
}

local function resolveDefaultMode(): ScanModeName
	local shellCfg = (VisorConfig :: any).Shell
	local configured = if type(shellCfg) == "table" and type(shellCfg.DefaultModeName) == "string"
		then shellCfg.DefaultModeName
		else "SCAN"
	return VisorRules.ResolveDefaultMode(configured, VisorConfig.Capabilities.ScanAvailable) :: ScanModeName
end

local VisorShell = {}

local mainFrame: Frame? = nil
local currentMode: ScanModeName = resolveDefaultMode()
local isMounted = false
local modeChangedListeners: { [ModeChangedListener]: boolean } = {}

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

local function createShellFrame(parent: Frame, startVisible: boolean): Frame
	local frame = Instance.new("Frame")
	frame.Name = "VisorMainFrame"
	frame.Size = UDim2.fromScale(1, 1)
	frame.Position = UDim2.fromScale(0, 0)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Visible = startVisible
	frame:SetAttribute("ActiveScanMode", currentMode)
	frame.Parent = parent
	return frame
end

function VisorShell.Mount(_self: any?): boolean
	local shellLayer = VisorPresentationManager.GetLayer("Shell")
	if not shellLayer then
		return false
	end

	if isMounted and mainFrame ~= nil and mainFrame.Parent == shellLayer then
		return true
	end

	local staleFrame = mainFrame
	mainFrame = nil
	isMounted = false
	if staleFrame then
		pcall(function()
			staleFrame:Destroy()
		end)
	end

	local ok, frame = pcall(createShellFrame, shellLayer, resolveStartVisible())
	if not ok then
		return false
	end

	mainFrame = frame
	isMounted = true
	return true
end

function VisorShell.SetFrameVisible(_selfOrVisible: any, maybeVisible: any): ()
	local visibleArg = if type(_selfOrVisible) == "boolean" then _selfOrVisible else maybeVisible
	if type(visibleArg) ~= "boolean" or not isMounted or mainFrame == nil then
		return
	end

	pcall(function()
		(mainFrame :: Frame).Visible = visibleArg
	end)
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

function VisorShell.IsModeAvailable(modeName: string): boolean
	return VisorShell.GetModeAvailability(modeName) == "AVAILABLE"
end

function VisorShell.GetModeAvailability(modeName: string): string
	if not normalizeMode(modeName) then return "UNAVAILABLE" end
	return VisorRules.GetModeAvailability(modeName, VisorConfig.Capabilities.ScanAvailable)
end

function VisorShell.SetMode(_selfOrMode: any, maybeMode: any): boolean
	local rawMode = if type(_selfOrMode) == "string" then _selfOrMode else maybeMode
	local resolvedMode = normalizeMode(rawMode)
	if not resolvedMode then return false end
	local acceptedMode, accepted = VisorRules.ResolveModeTransition(currentMode, resolvedMode, VisorConfig.Capabilities.ScanAvailable)
	if not accepted or acceptedMode ~= resolvedMode then return false end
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
	local frameToDestroy = mainFrame
	mainFrame = nil
	isMounted = false
	table.clear(modeChangedListeners)

	if frameToDestroy ~= nil then
		pcall(function()
			frameToDestroy:Destroy()
		end)
	end
end

return VisorShell
