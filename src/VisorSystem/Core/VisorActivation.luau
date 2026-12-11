--!strict

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local VisorSystemFolder = script.Parent.Parent
local SharedFolder = VisorSystemFolder:WaitForChild("Shared")
local CoreFolder = script.Parent

local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local VisorTypes = require(SharedFolder:WaitForChild("VisorTypes"))
local LifecycleManager = require(CoreFolder:WaitForChild("LifecycleManager"))

local VISOR_SCOPE: VisorTypes.LifecycleScope = VisorConfig.Lifecycle.VisorScope
local ENTER_DURATION_SECONDS: number = 0.5
local EXIT_DURATION_SECONDS: number = 0.2
local PALE_BLUE_COLOR: Color3 = Color3.fromRGB(145, 210, 255)
local PEAK_OVERLAY_TRANSPARENCY: number = 0.55
local ACTIVATION_DISPLAY_ORDER: number = 25

local VisorActivation = {}

local activationGui: ScreenGui? = nil
local overlayFrame: Frame? = nil
local activeTween: Tween? = nil
local activeTweenConnection: RBXScriptConnection? = nil
local sequenceThread: thread? = nil
local isEntered: boolean = false
local isDestroyed: boolean = false
local sequenceGeneration: number = 0

local function destroyTrackedTween(tween: Tween): ()
	LifecycleManager.UntrackTween(tween, VISOR_SCOPE)
	pcall(function() tween:Destroy() end)
end

local function cancelActiveTween(): ()
	local connection = activeTweenConnection
	activeTweenConnection = nil
	if connection then
		connection:Disconnect()
		LifecycleManager.UntrackConnection(connection, VISOR_SCOPE)
	end
	local tween = activeTween
	activeTween = nil
	if tween ~= nil then
		pcall(function() tween:Cancel() end)
		destroyTrackedTween(tween)
	end
end

local function cancelSequenceThread(): ()
	sequenceGeneration += 1
	local co = sequenceThread
	sequenceThread = nil
	if co ~= nil and type(co) == "thread" then
		LifecycleManager.UntrackThread(co, VISOR_SCOPE)
		local okStatus, status = pcall(coroutine.status, co)
		if okStatus and status ~= "dead" and coroutine.running() ~= co then
			pcall(task.cancel, co)
		end
	end
end

local function getPlayerGui(): PlayerGui?
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return nil
	end

	local playerGui = localPlayer:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		local okWait, waitedGui = pcall(function()
			return localPlayer:WaitForChild("PlayerGui", 5)
		end)
		if okWait and typeof(waitedGui) == "Instance" and waitedGui:IsA("PlayerGui") then
			playerGui = waitedGui
		end
	end

	return playerGui
end

local function isGuiUsableForPlayer(gui: ScreenGui?, playerGui: PlayerGui): boolean
	if gui == nil then
		return false
	end

	local okCheck, usable = pcall(function()
		if typeof(gui) ~= "Instance" or not gui:IsA("ScreenGui") then
			return false
		end
		if gui.Parent ~= playerGui then
			return false
		end
		if not gui:IsDescendantOf(playerGui) then
			return false
		end
		local _ = gui.Enabled
		return true
	end)

	return okCheck and usable == true
end

local function isFrameUsableInGui(frame: Frame?, gui: ScreenGui): boolean
	if frame == nil then
		return false
	end

	local okCheck, usable = pcall(function()
		if typeof(frame) ~= "Instance" or not frame:IsA("Frame") then
			return false
		end
		if frame.Parent ~= gui then
			return false
		end
		if not frame:IsDescendantOf(gui) then
			return false
		end
		local _ = frame.Visible
		return true
	end)

	return okCheck and usable == true
end

local function discardStaleInstance(inst: Instance?): ()
	if inst == nil then
		return
	end
	pcall(function()
		inst:Destroy()
	end)
end

local function ensureOverlayFrame(): Frame?
	if isDestroyed then
		return nil
	end

	local playerGui = getPlayerGui()
	if not playerGui then
		return nil
	end

	local gui = activationGui
	if not isGuiUsableForPlayer(gui, playerGui) then
		local staleGui = activationGui
		local staleFrame = overlayFrame
		activationGui = nil
		overlayFrame = nil
		discardStaleInstance(staleFrame)
		discardStaleInstance(staleGui)

		local newGui = Instance.new("ScreenGui")
		newGui.Name = "VisorActivationGui"
		newGui.ResetOnSpawn = false
		newGui.IgnoreGuiInset = true
		newGui.DisplayOrder = ACTIVATION_DISPLAY_ORDER
		newGui.Enabled = true
		newGui.Parent = playerGui
		activationGui = newGui
		LifecycleManager.TrackInstance(newGui, VISOR_SCOPE)
		gui = newGui
	else
		pcall(function()
			local existingGui = gui :: ScreenGui
			existingGui.DisplayOrder = ACTIVATION_DISPLAY_ORDER
			existingGui.Enabled = true
		end)
	end

	local activeGui = activationGui :: ScreenGui
	local frame = overlayFrame
	if not isFrameUsableInGui(frame, activeGui) then
		local staleFrame = overlayFrame
		overlayFrame = nil
		discardStaleInstance(staleFrame)

		local newFrame = Instance.new("Frame")
		newFrame.Name = "VisorActivationPaleBlueOverlay"
		newFrame.Size = UDim2.fromScale(1, 1)
		newFrame.Position = UDim2.fromScale(0, 0)
		newFrame.BackgroundColor3 = PALE_BLUE_COLOR
		newFrame.BackgroundTransparency = 1
		newFrame.BorderSizePixel = 0
		newFrame.Visible = false
		newFrame.ZIndex = 50
		newFrame.Parent = activeGui
		overlayFrame = newFrame
		LifecycleManager.TrackInstance(newFrame, VISOR_SCOPE)
		frame = newFrame
	end

	return overlayFrame
end

local function hideOverlayImmediate(): ()
	cancelActiveTween()
	cancelSequenceThread()

	if overlayFrame ~= nil then
		pcall(function()
			local frame = overlayFrame :: Frame
			frame.BackgroundTransparency = 1
			frame.Visible = false
		end)
	end
end

local function runEnterFlashSequence(frame: Frame, gen: number): ()
	local fadeInSeconds = ENTER_DURATION_SECONDS * 0.35
	local fadeOutSeconds = math.max(0.05, ENTER_DURATION_SECONDS - fadeInSeconds)

	local fadeInInfo = TweenInfo.new(fadeInSeconds, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
	local fadeInTween = TweenService:Create(frame, fadeInInfo, {
		BackgroundTransparency = PEAK_OVERLAY_TRANSPARENCY,
	})
	activeTween = fadeInTween
	LifecycleManager.TrackTween(fadeInTween, VISOR_SCOPE)

	local okPlayIn = pcall(function()
		fadeInTween:Play()
	end)
	if okPlayIn then fadeInTween.Completed:Wait() end
	destroyTrackedTween(fadeInTween)
	if activeTween == fadeInTween then activeTween = nil end

	if isDestroyed or not isEntered or sequenceGeneration ~= gen then
		local runningThread = coroutine.running()
		LifecycleManager.UntrackThread(runningThread, VISOR_SCOPE)
		if sequenceThread == runningThread then sequenceThread = nil end
		return
	end

	local fadeOutInfo = TweenInfo.new(fadeOutSeconds, Enum.EasingStyle.Sine, Enum.EasingDirection.In)
	local fadeOutTween = TweenService:Create(frame, fadeOutInfo, {
		BackgroundTransparency = 1,
	})
	activeTween = fadeOutTween
	LifecycleManager.TrackTween(fadeOutTween, VISOR_SCOPE)

	local okPlayOut = pcall(function()
		fadeOutTween:Play()
	end)
	if okPlayOut then fadeOutTween.Completed:Wait() end
	destroyTrackedTween(fadeOutTween)

	if sequenceGeneration == gen then
		sequenceThread = nil
		activeTween = nil
		if not isDestroyed then
			pcall(function()
				frame.BackgroundTransparency = 1
				frame.Visible = false
			end)
		end
	end
	local runningThread = coroutine.running()
	LifecycleManager.UntrackThread(runningThread, VISOR_SCOPE)
	if sequenceThread == runningThread then sequenceThread = nil end
end

function VisorActivation.PlayEnter(_self: any?): ()
	if isDestroyed then
		return
	end

	-- Play once per actual first-person entry; remain guarded until Reset() or PlayExit() clears entry state.
	if isEntered then
		return
	end

	isEntered = true
	cancelActiveTween()
	cancelSequenceThread()

	local frame = ensureOverlayFrame()
	if not frame then
		isEntered = false
		return
	end

	pcall(function()
		frame.BackgroundColor3 = PALE_BLUE_COLOR
		frame.BackgroundTransparency = 1
		frame.Visible = true
	end)

	local gen = sequenceGeneration
	local co = task.spawn(function()
		local ok, err = xpcall(function()
			runEnterFlashSequence(frame, gen)
		end, debug.traceback)
		if not ok then
			warn("[VisorActivation] Enter flash sequence failed:", err)
			if sequenceGeneration == gen then
				cancelActiveTween()
				pcall(function()
					frame.BackgroundTransparency = 1
					frame.Visible = false
				end)
			end
		end
		local runningThread = coroutine.running()
		LifecycleManager.UntrackThread(runningThread, VISOR_SCOPE)
		if sequenceThread == runningThread then sequenceThread = nil end
	end)
	sequenceThread = co
	LifecycleManager.TrackThread(co, VISOR_SCOPE)
end

function VisorActivation.PlayExit(_self: any?): ()
	if isDestroyed then
		return
	end

	isEntered = false
	cancelSequenceThread()
	cancelActiveTween()

	local frame = overlayFrame
	if not frame then
		return
	end

	local okParent, parent = pcall(function()
		return frame.Parent
	end)
	if not okParent or parent == nil then
		pcall(function()
			frame.BackgroundTransparency = 1
			frame.Visible = false
		end)
		return
	end

	local exitInfo = TweenInfo.new(EXIT_DURATION_SECONDS, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
	local fadeOutTween = TweenService:Create(frame, exitInfo, {
		BackgroundTransparency = 1,
	})
	activeTween = fadeOutTween
	LifecycleManager.TrackTween(fadeOutTween, VISOR_SCOPE)

	local completedConn: RBXScriptConnection? = nil
	completedConn = fadeOutTween.Completed:Connect(function()
		if completedConn then
			completedConn:Disconnect()
			LifecycleManager.UntrackConnection(completedConn, VISOR_SCOPE)
			if activeTweenConnection == completedConn then activeTweenConnection = nil end
			completedConn = nil
		end
		destroyTrackedTween(fadeOutTween)
		if activeTween == fadeOutTween then activeTween = nil end
		if not isEntered and overlayFrame == frame then
			pcall(function()
				frame.BackgroundTransparency = 1
				frame.Visible = false
			end)
		end
	end)
	if completedConn then
		activeTweenConnection = completedConn
		LifecycleManager.TrackConnection(completedConn, VISOR_SCOPE)
	end

	local okPlay = pcall(function()
		fadeOutTween:Play()
	end)
	if not okPlay then
		if completedConn then
			completedConn:Disconnect()
			LifecycleManager.UntrackConnection(completedConn, VISOR_SCOPE)
			if activeTweenConnection == completedConn then activeTweenConnection = nil end
			completedConn = nil
		end
		destroyTrackedTween(fadeOutTween)
		if activeTween == fadeOutTween then activeTween = nil end
		pcall(function()
			frame.BackgroundTransparency = 1
			frame.Visible = false
		end)
	end
end

function VisorActivation.Reset(_self: any?): ()
	isEntered = false
	hideOverlayImmediate()
end

function VisorActivation.Destroy(_self: any?): ()
	if isDestroyed and activationGui == nil and overlayFrame == nil and activeTween == nil and sequenceThread == nil then
		return
	end

	isDestroyed = true
	isEntered = false
	hideOverlayImmediate()

	local frame = overlayFrame
	local gui = activationGui
	overlayFrame = nil
	activationGui = nil

	if frame ~= nil then
		pcall(function()
			frame:Destroy()
		end)
	end

	if gui ~= nil then
		pcall(function()
			gui:Destroy()
		end)
	end
end

return VisorActivation
