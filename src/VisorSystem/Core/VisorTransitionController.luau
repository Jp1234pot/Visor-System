--!strict

local TweenService = game:GetService("TweenService")

local VisorSystemFolder = script.Parent.Parent
local SharedFolder = VisorSystemFolder:WaitForChild("Shared")
local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local VisorPresentationManager = require(script.Parent:WaitForChild("VisorPresentationManager"))
local VisorActivation = require(script.Parent:WaitForChild("VisorActivation"))
local LifecycleManager = require(script.Parent:WaitForChild("LifecycleManager"))

export type VisorMode = "SCAN" | "X_RAY" | "THERMAL"

local VisorTransitionController = {}

local SCOPE = VisorConfig.Lifecycle.VisorScope
local FADE_IN_DURATION = 0.075
local FADE_OUT_DURATION = 0.19
local PEAK_TRANSPARENCY = 0.34
local OVERLAY_Z_INDEX = 20

local MODE_COLORS: { [VisorMode]: Color3 } = {
	SCAN = Color3.fromRGB(145, 210, 255),
	X_RAY = Color3.fromRGB(120, 220, 235),
	THERMAL = Color3.fromRGB(255, 157, 72),
}

local overlay: Frame? = nil
local activeTween: Tween? = nil
local activeConnection: RBXScriptConnection? = nil
local isStarted = false
local isPresentationActive = false
local generation = 0

local function disconnectCompletion(): ()
	local connection = activeConnection
	activeConnection = nil
	if connection then
		connection:Disconnect()
	end
end

local function cancelTransition(): ()
	generation += 1
	disconnectCompletion()

	local tween = activeTween
	activeTween = nil
	if tween then
		pcall(function()
			tween:Cancel()
		end)
		pcall(function()
			tween:Destroy()
		end)
	end

	local frame = overlay
	if frame then
		pcall(function()
			frame.BackgroundTransparency = 1
			frame.Visible = false
		end)
	end
end

local function createOverlay(layer: Frame): Frame
	local frame = Instance.new("Frame")
	frame.Name = "VisorTransitionWash"
	frame.Size = UDim2.fromScale(1, 1)
	frame.Position = UDim2.fromScale(0, 0)
	frame.BackgroundColor3 = MODE_COLORS.SCAN
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.ZIndex = OVERLAY_Z_INDEX
	frame.Parent = layer
	LifecycleManager.TrackInstance(frame, SCOPE)
	return frame
end

local function ensureOverlay(): boolean
	local layer = VisorPresentationManager.GetLayer("Effects")
	if not layer then
		return false
	end

	local frame = overlay
	if frame and frame.Parent == layer then
		return true
	end

	cancelTransition()
	overlay = nil
	if frame then
		pcall(function()
			frame:Destroy()
		end)
	end

	local ok, created = pcall(createOverlay, layer)
	if not ok then
		return false
	end

	overlay = created
	return true
end

local function playFadeOut(frame: Frame, token: number): ()
	if token ~= generation or not isPresentationActive or overlay ~= frame then
		return
	end

	local tween = TweenService:Create(
		frame,
		TweenInfo.new(FADE_OUT_DURATION, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
		{ BackgroundTransparency = 1 }
	)
	activeTween = tween
	LifecycleManager.TrackTween(tween, SCOPE)

	local connection = tween.Completed:Connect(function(playbackState: Enum.PlaybackState)
		disconnectCompletion()
		if activeTween == tween then
			activeTween = nil
		end
		pcall(function()
			tween:Destroy()
		end)

		if playbackState ~= Enum.PlaybackState.Completed or token ~= generation then
			return
		end

		if overlay == frame then
			frame.BackgroundTransparency = 1
			frame.Visible = false
		end
	end)
	activeConnection = connection
	LifecycleManager.TrackConnection(connection, SCOPE)
	tween:Play()
end

local function playModeTransition(newMode: VisorMode): ()
	if not isStarted or not isPresentationActive then
		return
	end
	if not ensureOverlay() then
		return
	end

	local frame = overlay
	if not frame then
		return
	end

	cancelTransition()
	local token = generation
	frame.BackgroundColor3 = MODE_COLORS[newMode]
	frame.BackgroundTransparency = 1
	frame.Visible = true

	local tween = TweenService:Create(
		frame,
		TweenInfo.new(FADE_IN_DURATION, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
		{ BackgroundTransparency = PEAK_TRANSPARENCY }
	)
	activeTween = tween
	LifecycleManager.TrackTween(tween, SCOPE)

	local connection = tween.Completed:Connect(function(playbackState: Enum.PlaybackState)
		disconnectCompletion()
		if activeTween == tween then
			activeTween = nil
		end
		pcall(function()
			tween:Destroy()
		end)

		if playbackState ~= Enum.PlaybackState.Completed or token ~= generation then
			return
		end
		playFadeOut(frame, token)
	end)
	activeConnection = connection
	LifecycleManager.TrackConnection(connection, SCOPE)
	tween:Play()
end

function VisorTransitionController.Start(): boolean
	if not ensureOverlay() then
		return false
	end
	isStarted = true
	return true
end

function VisorTransitionController.SetPresentationActive(active: boolean): ()
	if isPresentationActive == active then
		return
	end

	isPresentationActive = active
	if active then
		VisorActivation.PlayEnter()
	else
		cancelTransition()
		VisorActivation.PlayExit()
	end
end

function VisorTransitionController.OnModeChanged(newMode: VisorMode, _previousMode: VisorMode): ()
	if MODE_COLORS[newMode] == nil then
		return
	end
	playModeTransition(newMode)
end

function VisorTransitionController.Stop(): ()
	isPresentationActive = false
	cancelTransition()
end

function VisorTransitionController.Destroy(): ()
	VisorTransitionController.Stop()
	isStarted = false
	local frame = overlay
	overlay = nil
	if frame then
		pcall(function()
			frame:Destroy()
		end)
	end
end

return VisorTransitionController
