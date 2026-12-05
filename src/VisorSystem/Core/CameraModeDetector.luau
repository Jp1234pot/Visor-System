--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local VisorSystemFolder = script.Parent.Parent
local SharedFolder = VisorSystemFolder:WaitForChild("Shared")
local CoreFolder = script.Parent

local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local VisorTypes = require(SharedFolder:WaitForChild("VisorTypes"))
local LifecycleManager = require(CoreFolder:WaitForChild("LifecycleManager"))

local SCOPE_NAME: VisorTypes.LifecycleScope = VisorConfig.Lifecycle.CameraScope

local CameraModeDetector = {}

local currentState: VisorTypes.CameraState = "THIRD_PERSON"
local subscribers: { [number]: VisorTypes.StateChangedCallback } = {}
local nextSubscriberId: number = 0

local isSuspended: boolean = false
local pendingTargetState: VisorTypes.CameraState? = nil
local pendingSinceClock: number = 0
local lastTransitionClock: number = -math.huge
local currentAnchorPos: Vector3? = nil

local function nowClock(): number
	return os.clock()
end

local function emitStateChanged(newState: VisorTypes.CameraState, prevState: VisorTypes.CameraState): ()
	for _, callback in pairs(subscribers) do
		pcall(callback, newState, prevState)
	end
end

local function commitState(nextState: VisorTypes.CameraState, atClock: number): ()
	if nextState == currentState then
		return
	end

	local prevState = currentState
	currentState = nextState
	lastTransitionClock = atClock
	pendingTargetState = nil
	pendingSinceClock = 0

	emitStateChanged(nextState, prevState)
end

local function clearPendingTransition(): ()
	pendingTargetState = nil
	pendingSinceClock = 0
end

local function getActiveCamera(): Camera?
	local okCam, cam = pcall(function()
		return Workspace.CurrentCamera
	end)
	if okCam and typeof(cam) == "Instance" and cam:IsA("Camera") then
		return cam
	end
	return nil
end

local function getCharacterAnchorPosition(player: Player?): Vector3?
	local activePlayer = player or Players.LocalPlayer
	if not activePlayer then
		return nil
	end

	local character = activePlayer.Character
	if not character or character.Parent == nil then
		return nil
	end

	local head = character:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		return head.Position
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root.Position
	end

	local okPivot, pivot = pcall(function()
		return character:GetPivot()
	end)
	if okPivot and typeof(pivot) == "CFrame" then
		return pivot.Position
	end

	return nil
end

local function isCameraSuspended(cam: Camera?, anchorPos: Vector3?): boolean
	local camCfg = VisorConfig.Camera

	if isSuspended then
		return true
	end

	if cam == nil then
		if camCfg.SuspendOnMissingCamera then
			return true
		end
	else
		local okType, camType = pcall(function()
			return cam.CameraType
		end)
		if okType and camCfg.SuspendOnScriptableCamera and camType == Enum.CameraType.Scriptable then
			return true
		end
	end

	if anchorPos == nil and camCfg.SuspendOnMissingCharacter then
		return true
	end

	return false
end

local function measureZoomDistance(cam: Camera, anchorPos: Vector3): number?
	local okCamCf, camCf = pcall(function()
		return cam.CFrame
	end)
	if not okCamCf or typeof(camCf) ~= "CFrame" then
		return nil
	end

	local okFocus, focusCf = pcall(function()
		return cam.Focus
	end)

	local referencePos = anchorPos
	if okFocus and typeof(focusCf) == "CFrame" then
		-- Blend head/character anchor with camera focus so offset camera views remain accurate without altering CFrame.
		referencePos = anchorPos:Lerp(focusCf.Position, 0.35)
	end

	return (camCf.Position - referencePos).Magnitude
end

local function evaluateDesiredState(distance: number?): VisorTypes.CameraState?
	if distance == nil then
		return nil
	end

	local camCfg = VisorConfig.Camera
	local enterDist = camCfg.FirstPersonEnterDistance
	local exitDist = math.max(camCfg.FirstPersonExitDistance, enterDist + 0.05)

	if currentState == "THIRD_PERSON" or currentState == "LEAVING_FIRST_PERSON" then
		if distance <= enterDist then
			return "ENTERING_FIRST_PERSON"
		end
		if currentState == "LEAVING_FIRST_PERSON" and distance >= exitDist then
			return "THIRD_PERSON"
		end
		return currentState
	end

	-- currentState is ENTERING_FIRST_PERSON or FIRST_PERSON_ACTIVE
	if distance >= exitDist then
		return "LEAVING_FIRST_PERSON"
	end
	if currentState == "ENTERING_FIRST_PERSON" and distance <= enterDist then
		return "FIRST_PERSON_ACTIVE"
	end
	return currentState
end

local function stepDetection(): ()
	local t = nowClock()
	local camCfg = VisorConfig.Camera

	local cam = getActiveCamera()
	local anchorPos = getCharacterAnchorPosition(Players.LocalPlayer)

	local hadLargeDisplacement = false
	if anchorPos ~= nil and currentAnchorPos ~= nil then
		if (anchorPos - currentAnchorPos).Magnitude > 25 then
			hadLargeDisplacement = true
		end
	end
	currentAnchorPos = anchorPos

	if hadLargeDisplacement then
		clearPendingTransition()
		return
	end

	if isCameraSuspended(cam, anchorPos) then
		clearPendingTransition()
		return
	end

	if cam == nil or anchorPos == nil then
		clearPendingTransition()
		return
	end

	local distance = measureZoomDistance(cam, anchorPos)
	local desiredState = evaluateDesiredState(distance)
	if desiredState == nil or desiredState == currentState then
		clearPendingTransition()
		return
	end

	if pendingTargetState ~= desiredState then
		pendingTargetState = desiredState
		pendingSinceClock = t
		return
	end

	local requiredHold = if desiredState == "FIRST_PERSON_ACTIVE" or desiredState == "THIRD_PERSON"
		then camCfg.HysteresisHoldSeconds
		else camCfg.TransitionDebounceSeconds

	if (t - lastTransitionClock) < camCfg.TransitionDebounceSeconds then
		return
	end

	if (t - pendingSinceClock) >= requiredHold then
		commitState(desiredState, t)
	end
end

function CameraModeDetector.SetSuspended(_selfOrFlag: any, maybeFlag: any): ()
	local flag = if type(_selfOrFlag) == "boolean" then _selfOrFlag else maybeFlag
	if type(flag) == "boolean" then
		isSuspended = flag
		if isSuspended then
			clearPendingTransition()
		end
	end
end

function CameraModeDetector.GetCameraState(_self: any?): VisorTypes.CameraState
	return currentState
end

function CameraModeDetector.IsFirstPerson(_self: any?): boolean
	return currentState == "ENTERING_FIRST_PERSON" or currentState == "FIRST_PERSON_ACTIVE"
end

function CameraModeDetector.OnStateChanged(_selfOrCb: any, maybeCb: any): VisorTypes.DisconnectFn
	local callback: VisorTypes.StateChangedCallback = if type(_selfOrCb) == "function"
		then _selfOrCb
		else maybeCb

	if type(callback) ~= "function" then
		return function() end
	end

	nextSubscriberId += 1
	local id = nextSubscriberId
	subscribers[id] = callback

	local active = true
	return function()
		if not active then
			return
		end
		active = false
		subscribers[id] = nil
	end
end

local function bindLifecycle(): ()
	local heartbeatConn = RunService.Heartbeat:Connect(function()
		stepDetection()
	end)
	LifecycleManager.TrackConnection(heartbeatConn, SCOPE_NAME)

	local cameraChangedConn = Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		clearPendingTransition()
	end)
	LifecycleManager.TrackConnection(cameraChangedConn, SCOPE_NAME)

	local player = Players.LocalPlayer
	if player then
		local charAddedConn = player.CharacterAdded:Connect(function()
			clearPendingTransition()
			currentAnchorPos = nil
		end)
		LifecycleManager.TrackConnection(charAddedConn, SCOPE_NAME)

		local charRemovingConn = player.CharacterRemoving:Connect(function()
			clearPendingTransition()
			currentAnchorPos = nil
		end)
		LifecycleManager.TrackConnection(charRemovingConn, SCOPE_NAME)
	end
end

bindLifecycle()

local _contractCheck: VisorTypes.CameraModeDetectorContract = CameraModeDetector
local _ = _contractCheck

return CameraModeDetector
