--!strict

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local SharedFolder = script.Parent.Parent:WaitForChild("Shared")
local VisorTypes = require(SharedFolder:WaitForChild("VisorTypes"))
local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local VisorConfigs = require(SharedFolder:WaitForChild("VisorConfigs"))
local ScanValidation = require(SharedFolder:WaitForChild("ScanValidation"))
local VisorShell = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("VisorShell"))
local TargetDetector = require(script.Parent:WaitForChild("TargetDetector"))
local ScanCoordinator = require(script.Parent:WaitForChild("ScanCoordinator"))

type ScanMode = VisorTypes.ScanMode

local ScanInputController = {}

local ACTION_NAME = "VisorSystem_HoldToScan"
local TOUCH_GUI_NAME = "VisorSystemTouchControls"
local MAX_RAY_DISTANCE = VisorConfigs.Constants.MAX_ACQUISITION_DISTANCE_STUDS
local SCAN_FOV_HALF_ANGLE_DEGREES = VisorConfigs.Constants.SCAN_FOV_HALF_ANGLE_DEGREES
local ACTION_PRIORITY = Enum.ContextActionPriority.High.Value

local isStarted = false
local isEnabled = false
local isBound = false
local isInputHeld = false

local touchGui: ScreenGui? = nil
local touchButton: TextButton? = nil
local activeTouchInput: InputObject? = nil
local touchConnections: { RBXScriptConnection } = {}

local function resolveTargetAtReticle(): Model?
	local camera = Workspace.CurrentCamera
	if not camera then
		return nil
	end

	local ray = camera:ViewportPointToRay(
		camera.ViewportSize.X * 0.5,
		camera.ViewportSize.Y * 0.5
	)

	if not ScanValidation.IsWithinCone(ray.Direction:Dot(camera.CFrame.LookVector), SCAN_FOV_HALF_ANGLE_DEGREES) then
		return nil
	end

	local raycastParams = RaycastParams.new()
	raycastParams.FilterType = Enum.RaycastFilterType.Exclude
	raycastParams.IgnoreWater = true

	local exclusions: { Instance } = {}
	local localPlayer = Players.LocalPlayer
	local character = if localPlayer then localPlayer.Character else nil
	if character then
		table.insert(exclusions, character)
	end
	raycastParams.FilterDescendantsInstances = exclusions

	local hit = Workspace:Raycast(
		ray.Origin,
		ray.Direction * MAX_RAY_DISTANCE,
		raycastParams
	)
	if not hit then
		return nil
	end

	local current: Instance? = hit.Instance
	while current ~= nil and current ~= Workspace do
		if current:IsA("Model") then
			local candidate = TargetDetector.GetCandidateForModel(current, camera, "SCAN")
			if candidate then
				local targetOffset = candidate.focusPart.Position - camera.CFrame.Position
				if ScanValidation.IsWithinRange(targetOffset.Magnitude, MAX_RAY_DISTANCE)
					and targetOffset.Magnitude > 0
					and ScanValidation.IsWithinCone(
						camera.CFrame.LookVector:Dot(targetOffset.Unit),
						SCAN_FOV_HALF_ANGLE_DEGREES
					) then
					return candidate.model
				end
			end
		end
		current = current.Parent
	end

	return nil
end

local function releaseHeldInput(reason: string): ()
	if not isInputHeld then
		return
	end

	isInputHeld = false
	local snapshot = ScanCoordinator.GetSnapshot()
	if snapshot.state == "TARGET_ACQUIRED" or snapshot.state == "ANALYZING" then
		ScanCoordinator.Cancel(reason)
	end
end

local function onScanAction(
	_actionName: string,
	inputState: Enum.UserInputState,
	_inputObject: InputObject
): Enum.ContextActionResult
	if not isStarted or not isEnabled or not VisorConfig.Capabilities.ScanAvailable
		or VisorShell.GetMode() ~= "SCAN" then
		return Enum.ContextActionResult.Pass
	end

	if inputState == Enum.UserInputState.Begin then
		if isInputHeld then
			return Enum.ContextActionResult.Sink
		end

		local targetModel = resolveTargetAtReticle()
		if not targetModel then
			return Enum.ContextActionResult.Pass
		end

		if ScanCoordinator.BeginScan(targetModel) then
			isInputHeld = true
			return Enum.ContextActionResult.Sink
		end

		return Enum.ContextActionResult.Pass
	end

	if inputState == Enum.UserInputState.End or inputState == Enum.UserInputState.Cancel then
		if isInputHeld then
			releaseHeldInput("INPUT_RELEASED")
			return Enum.ContextActionResult.Sink
		end
	end

	return Enum.ContextActionResult.Pass
end

local function destroyTouchButton(): ()
	for _, connection in ipairs(touchConnections) do
		connection:Disconnect()
	end
	table.clear(touchConnections)

	activeTouchInput = nil
	touchButton = nil

	local gui = touchGui
	touchGui = nil
	if gui then
		gui:Destroy()
	end
end

local function createTouchButton(): ()
	if not UserInputService.TouchEnabled then
		return
	end

	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return
	end

	local playerGuiInstance = localPlayer:WaitForChild("PlayerGui", 5)
	if not playerGuiInstance or not playerGuiInstance:IsA("PlayerGui") then
		warn("[VisorSystem] Could not create the mobile SCAN button: PlayerGui unavailable")
		return
	end

	destroyTouchButton()

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = TOUCH_GUI_NAME
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = false
	screenGui.DisplayOrder = 20
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local button = Instance.new("TextButton")
	button.Name = "ScanButton"
	button.AnchorPoint = Vector2.new(1, 1)
	button.Position = UDim2.new(1, -24, 1, -190)
	button.Size = UDim2.fromOffset(76, 38)
	button.BackgroundColor3 = Color3.fromRGB(70, 70, 70)
	button.BorderColor3 = Color3.fromRGB(20, 20, 20)
	button.BorderSizePixel = 2
	button.AutoButtonColor = true
	button.Active = true
	button.Selectable = false
	button.Font = Enum.Font.Legacy
	button.Text = "SCAN"
	button.TextColor3 = Color3.fromRGB(255, 255, 255)
	button.TextSize = 16
	button.TextStrokeTransparency = 0.75
	button.ZIndex = 21
	button.Parent = screenGui

	screenGui.Parent = playerGuiInstance

	touchGui = screenGui
	touchButton = button

	table.insert(touchConnections, button.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType ~= Enum.UserInputType.Touch or activeTouchInput ~= nil then
			return
		end

		local result = onScanAction(ACTION_NAME, Enum.UserInputState.Begin, input)
		if result == Enum.ContextActionResult.Sink then
			activeTouchInput = input
		end
	end))

	table.insert(touchConnections, UserInputService.InputEnded:Connect(function(input: InputObject)
		if activeTouchInput ~= input then
			return
		end

		activeTouchInput = nil
		onScanAction(ACTION_NAME, Enum.UserInputState.End, input)
	end))

	table.insert(touchConnections, UserInputService.WindowFocusReleased:Connect(function()
		activeTouchInput = nil
		releaseHeldInput("WINDOW_FOCUS_LOST")
	end))
end

local function bindAction(): ()
	if isBound then
		return
	end

	-- Keep keyboard/gamepad bindings, but disable the large default ContextActionService touch button.
	ContextActionService:BindActionAtPriority(
		ACTION_NAME,
		onScanAction,
		false,
		ACTION_PRIORITY,
		Enum.KeyCode.E,
		Enum.KeyCode.ButtonR2
	)
	isBound = true

	-- Mobile uses a compact, manually positioned legacy-style TextButton instead.
	createTouchButton()
end

local function unbindAction(): ()
	if not isBound then
		return
	end

	ContextActionService:UnbindAction(ACTION_NAME)
	destroyTouchButton()
	isBound = false
end

function ScanInputController.Start(): boolean
	if isStarted then
		return false
	end

	isStarted = true
	return true
end

function ScanInputController.SetEnabled(enabled: boolean): ()
	if not isStarted or isEnabled == enabled then
		return
	end

	isEnabled = enabled and VisorConfig.Capabilities.ScanAvailable
	if isEnabled then
		if VisorShell.GetMode() == "SCAN" then
			bindAction()
		end
	else
		releaseHeldInput("VISOR_INACTIVE")
		unbindAction()
	end
end

function ScanInputController.OnModeChanged(newMode: ScanMode, _previousMode: ScanMode): ()
	if not isStarted then
		return
	end

	if newMode ~= "SCAN" then
		releaseHeldInput("MODE_CHANGED")
		unbindAction()
	elseif isEnabled then
		bindAction()
	end
end

function ScanInputController.Stop(): ()
	if not isStarted then
		return
	end

	ScanInputController.SetEnabled(false)
	isStarted = false
end

return ScanInputController
