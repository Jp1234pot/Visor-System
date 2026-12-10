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
local CursorGuidanceController = require(TargetingFolder:WaitForChild("CursorGuidanceController"))
local VisorShell = require(CoreFolder:WaitForChild("VisorShell"))

type TargetSnapshot = Types.TargetSnapshot

local SCOPE = VisorConfig.Lifecycle.VisorScope
local ACTIVE_CONFIG = VisorConfigs.Visors.Combat

local ReticleController = {}

local screenGui: ScreenGui? = nil
local reticle: Frame? = nil
local targetLabel: TextLabel? = nil
local stateLabel: TextLabel? = nil
local distanceLabel: TextLabel? = nil
local guidanceIndicator: Frame? = nil
local guidancePosition = Vector2.new(0, 0)
local guidanceInitialized = false

local isRunning = false
local isVisible = false

local runGeneration = 0
local updateThread: thread? = nil

local UPDATE_INTERVAL_SECONDS = 0.1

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

	local color = ACTIVE_CONFIG.reticleColor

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

	local guidance = createFrame(
		container,
		"EligibleTargetGuidance",
		UDim2.fromOffset(18, 18),
		UDim2.new(0.5, -9, 0.5, -9),
		Color3.fromRGB(130, 250, 220)
	)
	guidance.BackgroundTransparency = 1
	guidance.Visible = false
	local guidanceStroke = Instance.new("UIStroke")
	guidanceStroke.Color = Color3.fromRGB(130, 250, 220)
	guidanceStroke.Thickness = 1.5
	guidanceStroke.Parent = guidance
	local guidanceCorner = Instance.new("UICorner")
	guidanceCorner.CornerRadius = UDim.new(1, 0)
	guidanceCorner.Parent = guidance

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

	screenGui = gui
	reticle = center
	guidanceIndicator = guidance
	guidancePosition = Vector2.new(0, 0)
	guidanceInitialized = false
	targetLabel = target
	stateLabel = state
	distanceLabel = distance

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

local function renderSnapshot(snapshot: TargetSnapshot)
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
		local stateText = snapshot.state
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
		stateLabel.Text = stateText
	end

	if distanceLabel then
		distanceLabel.Text = if snapshot.distanceStuds ~= nil
			then string.format("%d STUDS", math.floor(snapshot.distanceStuds + 0.5))
			else ""
	end

	local color = ACTIVE_CONFIG.reticleColor
	if snapshot.state == "LOCKED" then
		color = ACTIVE_CONFIG.bracketColor
	elseif snapshot.state == "TEMPORARILY_OCCLUDED" or snapshot.state == "LOST" then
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

	runGeneration += 1
	local thisGeneration = runGeneration

	local thread = task.spawn(function()
		while isRunning and runGeneration == thisGeneration do
			local deltaTime = task.wait(UPDATE_INTERVAL_SECONDS)

			-- Stop this scheduler if it has been superseded.
			if not isRunning or runGeneration ~= thisGeneration then
				break
			end

			-- Avoid target detection, raycasting, and HUD updates
			-- while the visor is not being presented.
			if isVisible then
				local snapshot = TargetLockController.Update(
					deltaTime,
					ACTIVE_CONFIG
				)
				renderSnapshot(snapshot)

				-- Visual-only guidance: no camera writes, scan selection, or scan start.
				local modeName = VisorShell.GetMode()
				local guidanceMode = if modeName == "X_RAY"
					then "X_RAY"
					elseif modeName == "THERMAL"
					then "THERMAL"
					else "SCAN"
				local guidance = CursorGuidanceController.GetGuidance(guidanceMode)
				local indicator = guidanceIndicator
				if indicator then
					if guidance.targetPosition then
						local targetPosition = guidance.targetPosition
						if not guidanceInitialized then
							guidancePosition = targetPosition
							guidanceInitialized = true
						else
							local alpha = 1 - math.exp(-10 * math.max(deltaTime, 0))
							guidancePosition = guidancePosition:Lerp(targetPosition, alpha)
						end
						indicator.Position = UDim2.fromOffset(
							guidancePosition.X - indicator.AbsoluteSize.X * 0.5,
							guidancePosition.Y - indicator.AbsoluteSize.Y * 0.5
						)
						indicator.Visible = true
					else
						guidanceInitialized = false
						indicator.Visible = false
					end
				end
			end
		end

		if runGeneration == thisGeneration then
			updateThread = nil
		end
	end)

	updateThread = thread
	LifecycleManager.TrackThread(thread, SCOPE)

	return true
end

function ReticleController.Stop()
	isRunning = false
	runGeneration += 1
	updateThread = nil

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
	guidanceIndicator = nil
	guidanceInitialized = false
	if gui then
		gui:Destroy()
	end
end

return ReticleController
