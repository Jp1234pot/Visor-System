--!strict

local Players = game:GetService("Players")

local VisorSystemFolder = script.Parent.Parent
local SharedFolder = VisorSystemFolder:WaitForChild("Shared")
local CoreFolder = VisorSystemFolder:WaitForChild("Core")
local TargetingFolder = VisorSystemFolder:WaitForChild("Targeting")

local Types = require(SharedFolder:WaitForChild("Types"))
local VisorConfigs = require(SharedFolder:WaitForChild("VisorConfigs"))
local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local LifecycleManager = require(CoreFolder:WaitForChild("LifecycleManager"))
local TargetLockController = require(TargetingFolder:WaitForChild("TargetLockController"))
local ScanCoordinator = require(TargetingFolder:WaitForChild("ScanCoordinator"))
local CursorGuidanceController = require(TargetingFolder:WaitForChild("CursorGuidanceController"))
local GuidanceMarkerRenderer = require(script.Parent:WaitForChild("GuidanceMarkerRenderer"))
local VisorShell = require(CoreFolder:WaitForChild("VisorShell"))

type TargetSnapshot = Types.TargetSnapshot

local SCOPE = VisorConfig.Lifecycle.VisorScope

local function getActiveModeConfig(): Types.VisorConfig
	local mode = VisorShell.GetMode()
	if mode == "X_RAY" then
		return VisorConfigs.Visors.XRay
	elseif mode == "THERMAL" then
		return VisorConfigs.Visors.Thermal
	end
	return VisorConfigs.Visors.Scan
end

local ReticleController = {}

local screenGui: ScreenGui? = nil
local reticle: Frame? = nil
local targetLabel: TextLabel? = nil
local stateLabel: TextLabel? = nil
local distanceLabel: TextLabel? = nil
local scanStatusLabel: TextLabel? = nil

local isRunning = false
local isVisible = false


local function createFrame(
	parent: Instance,
	name: string,
	size: UDim2,
	position: UDim2,
	color: Color3
): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.Size = size
	frame.Position = position
	frame.BackgroundColor3 = color
	frame.BorderSizePixel = 0
	frame.Parent = parent
	return frame
end

local function createText(
	parent: Instance,
	name: string,
	size: UDim2,
	position: UDim2,
	textSize: number,
	color: Color3
): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.Size = size
	label.Position = position
	label.Font = Enum.Font.Code
	label.TextSize = textSize
	label.TextColor3 = color
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.TextStrokeTransparency = 0.65
	label.Parent = parent
	return label
end

local function buildGui(playerGui: PlayerGui)
	local gui = Instance.new("ScreenGui")
	gui.Name = "VisorReticleGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 30
	gui.Enabled = false
	gui.Parent = playerGui

	local container = Instance.new("Frame")
	container.Name = "ReticleRoot"
	container.Size = UDim2.fromScale(1, 1)
	container.BackgroundTransparency = 1
	container.Parent = gui

	local color = getActiveModeConfig().reticleColor

	local center = createFrame(
		container,
		"Reticle",
		UDim2.fromOffset(34, 34),
		UDim2.new(0.5, -17, 0.5, -17),
		color
	)
	center.BackgroundTransparency = 1

	local thickness = 2
	local length = 10

	createFrame(center, "Top", UDim2.fromOffset(thickness, length), UDim2.new(0.5, -1, 0, 0), color)
	createFrame(center, "Bottom", UDim2.fromOffset(thickness, length), UDim2.new(0.5, -1, 1, -length), color)
	createFrame(center, "Left", UDim2.fromOffset(length, thickness), UDim2.new(0, 0, 0.5, -1), color)
	createFrame(center, "Right", UDim2.fromOffset(length, thickness), UDim2.new(1, -length, 0.5, -1), color)
	createFrame(center, "Center", UDim2.fromOffset(3, 3), UDim2.new(0.5, -1.5, 0.5, -1.5), color)

	GuidanceMarkerRenderer.Create(container)

	local target = createText(
		container,
		"TargetName",
		UDim2.fromOffset(260, 22),
		UDim2.new(0.5, -130, 0.5, 25),
		14,
		color
	)
	target.Text = "NO TARGET"

	local state = createText(
		container,
		"LockState",
		UDim2.fromOffset(220, 18),
		UDim2.new(0.5, -110, 0.5, 47),
		11,
		color
	)
	state.Text = "SEARCHING"

	local distance = createText(
		container,
		"Distance",
		UDim2.fromOffset(220, 18),
		UDim2.new(0.5, -110, 0.5, 64),
		11,
		color
	)
	local scanStatus = createText(
		container,
		"ScanStatus",
		UDim2.fromOffset(280, 18),
		UDim2.new(0.5, -140, 0.5, 83),
		11,
		color
	)
	scanStatus.Text = ""

	screenGui = gui
	reticle = center
	targetLabel = target
	stateLabel = state
	distanceLabel = distance
	scanStatusLabel = scanStatus

	LifecycleManager.TrackInstance(gui, SCOPE)
end

local function ensureGui(): boolean
	local player = Players.LocalPlayer
	if not player then
		return false
	end

	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		local okWait, waited = pcall(function()
			return player:WaitForChild("PlayerGui", 5)
		end)

		if okWait and typeof(waited) == "Instance" and waited:IsA("PlayerGui") then
			playerGui = waited
		else
			return false
		end
	end

	if screenGui and screenGui.Parent == playerGui then
		return true
	end

	ReticleController.Destroy()
	buildGui(playerGui)
	return true
end

local function setTextColor(color: Color3)
	if targetLabel then
		targetLabel.TextColor3 = color
	end
	if stateLabel then
		stateLabel.TextColor3 = color
	end
	if distanceLabel then
		distanceLabel.TextColor3 = color
	end
	if reticle then
		for _, child in ipairs(reticle:GetChildren()) do
			if child:IsA("Frame") then
				child.BackgroundColor3 = color
			end
		end
	end
end

local function renderSnapshot(snapshot: TargetSnapshot, visorConfig: Types.VisorConfig, lockOnAllowed: boolean)
	local target = snapshot.targetModel
	local hasTarget = target ~= nil and snapshot.state ~= "IDLE" and snapshot.state ~= "LOST"

	if targetLabel then
		if target and hasTarget then
			targetLabel.Text = string.upper(snapshot.displayName or target.Name)
		else
			targetLabel.Text = "NO TARGET"
		end
	end

	if stateLabel then
		local stateText = if lockOnAllowed then snapshot.state else "LOCK DISABLED"
		if lockOnAllowed then
			if snapshot.state == "LOCKED" and not snapshot.onScreen then
				stateText = "LOCKED / OFFSCREEN"
			elseif snapshot.state == "TEMPORARILY_OCCLUDED" then
				stateText = "SIGNAL OBSTRUCTED"
			elseif snapshot.state == "ACQUIRING" then
				stateText = string.format("ACQUIRING %d%%", math.floor(snapshot.acquisitionProgress * 100 + 0.5))
			elseif snapshot.state == "LOST" then
				stateText = "TARGET LOST"
			elseif snapshot.state == "IDLE" then
				stateText = "SEARCHING"
			end
		end
		stateLabel.Text = stateText
	end

	if distanceLabel then
		distanceLabel.Text = if snapshot.distanceStuds ~= nil
			then string.format("%d STUDS", math.floor(snapshot.distanceStuds + 0.5))
			else ""
	end

	local color = visorConfig.reticleColor
	if snapshot.state == "LOCKED" and lockOnAllowed then
		color = visorConfig.bracketColor
	elseif lockOnAllowed and (snapshot.state == "TEMPORARILY_OCCLUDED" or snapshot.state == "LOST") then
		color = Color3.fromRGB(255, 105, 90)
	end

	setTextColor(color)
end

function ReticleController.SetVisible(visible: boolean)
	local wasVisible = isVisible
	isVisible = visible

	if screenGui then
		screenGui.Enabled = visible
	end

	-- Do not retain a target while the visor is hidden.
	if wasVisible and not visible then
		TargetLockController.Release()
	end
end

function ReticleController.Start(): boolean
	if isRunning then
		return true
	end

	if not ensureGui() then
		return false
	end

	isRunning = true
	ReticleController.SetVisible(isVisible)
	return true
end

local function renderScanStatus(): ()
	if not scanStatusLabel then
		return
	end

	if VisorShell.GetMode() ~= "SCAN" then
		scanStatusLabel.Text = ""
		return
	end

	local snapshot = ScanCoordinator.GetSnapshot()
	if snapshot.state == "TARGET_ACQUIRED" then
		scanStatusLabel.Text = "TARGET ACQUIRED"
	elseif snapshot.state == "ANALYZING" then
		scanStatusLabel.Text = string.format(
			"ANALYZING %d%%",
			math.floor(snapshot.progress * 100 + 0.5)
		)
	elseif snapshot.state == "ARCHIVED" then
		scanStatusLabel.Text = "SCAN ARCHIVED"
	elseif snapshot.reason ~= nil then
		scanStatusLabel.Text = "SCAN CANCELLED"
	else
		scanStatusLabel.Text = "HOLD E / SCAN BUTTON"
	end
end

function ReticleController.Update(deltaTime: number): ()
	if not isRunning or not isVisible then
		return
	end

	local visorConfig = getActiveModeConfig()
	local snapshot = TargetLockController.Update(deltaTime, visorConfig, VisorShell.GetMode())
	renderSnapshot(snapshot, visorConfig, visorConfig.allowsLockOn)
	renderScanStatus()

	-- Guidance remains a read-only presentation of the shell's current mode.
	local modeName = VisorShell.GetMode()
	local guidance = CursorGuidanceController.GetGuidance(modeName)
	GuidanceMarkerRenderer.Update(guidance)
end

function ReticleController.OnModeChanged(
	_newMode: VisorShell.ScanModeName,
	_previousMode: VisorShell.ScanModeName
): ()
	-- Clear any prior lock immediately; the next bootstrap tick refreshes guidance.
	TargetLockController.Release()
	GuidanceMarkerRenderer.Update({
		markers = {},
		edgeArrows = {},
		primaryPosition = nil,
	})
end

function ReticleController.Stop()
	isRunning = false
	TargetLockController.Release()
	ReticleController.SetVisible(false)
end

function ReticleController.Destroy()
	ReticleController.Stop()
	local gui = screenGui
	screenGui = nil
	reticle = nil
	targetLabel = nil
	stateLabel = nil
	distanceLabel = nil
	scanStatusLabel = nil
	GuidanceMarkerRenderer.Destroy()
	if gui then
		gui:Destroy()
	end
end

return ReticleController
