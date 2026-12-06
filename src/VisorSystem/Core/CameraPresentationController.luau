--!strict

local VisorSystemFolder = script.Parent.Parent
local SharedFolder = VisorSystemFolder:WaitForChild("Shared")
local CoreFolder = script.Parent

local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local VisorTypes = require(SharedFolder:WaitForChild("VisorTypes"))
local LifecycleManager = require(CoreFolder:WaitForChild("LifecycleManager"))
local CameraModeDetector = require(CoreFolder:WaitForChild("CameraModeDetector"))

export type PresentationChangedCallback = (active: boolean) -> ()

local PRESENTATION_SCOPE: VisorTypes.LifecycleScope = VisorConfig.Lifecycle.CameraScope

local CameraPresentationController = {}

local isRunning: boolean = false
local currentState: VisorTypes.CameraState = "THIRD_PERSON"
local entryPresentationActive: boolean = false
local unsubscribeDetector: VisorTypes.DisconnectFn? = nil
local ownedConnections: { RBXScriptConnection } = {}
local presentationSubscribers: { [number]: PresentationChangedCallback } = {}
local nextSubscriberId: number = 0

local function trackOwnedConnection(conn: RBXScriptConnection): RBXScriptConnection
	table.insert(ownedConnections, conn)
	LifecycleManager.TrackConnection(conn, PRESENTATION_SCOPE)
	return conn
end

local function releaseOwnedConnections(): ()
	for i = #ownedConnections, 1, -1 do
		local conn = ownedConnections[i]
		ownedConnections[i] = nil
		if conn and conn.Connected then
			pcall(function()
				conn:Disconnect()
			end)
		end
	end
end

local function emitPresentationChanged(active: boolean): ()
	local snapshot: { PresentationChangedCallback } = {}
	for _, callback in pairs(presentationSubscribers) do
		table.insert(snapshot, callback)
	end

	for _, callback in ipairs(snapshot) do
		pcall(callback, active)
	end
end

local function setPresentationActive(nextActive: boolean): ()
	if entryPresentationActive == nextActive then
		return
	end
	entryPresentationActive = nextActive
	emitPresentationChanged(entryPresentationActive)
end

local function clearPresentationSubscribers(): ()
	for id in pairs(presentationSubscribers) do
		presentationSubscribers[id] = nil
	end
end

local function coordinateEnterPresentation(): ()
	setPresentationActive(true)
end

local function coordinateExitPresentation(): ()
	setPresentationActive(false)
end

local function handleCameraStateTransition(newState: VisorTypes.CameraState, _prevState: VisorTypes.CameraState): ()
	if not isRunning then
		return
	end

	currentState = newState

	if newState == "ENTERING_FIRST_PERSON" then
		coordinateEnterPresentation()
	elseif newState == "FIRST_PERSON_ACTIVE" then
		-- Keep active state without replaying entry or emitting a duplicate notification.
		setPresentationActive(true)
	elseif newState == "LEAVING_FIRST_PERSON" then
		coordinateExitPresentation()
	elseif newState == "THIRD_PERSON" then
		setPresentationActive(false)
	end
end

function CameraPresentationController.OnPresentationChanged(
	_selfOrCb: any,
	maybeCb: any
): VisorTypes.DisconnectFn
	local callback: PresentationChangedCallback = if type(_selfOrCb) == "function"
		then _selfOrCb
		else maybeCb

	if type(callback) ~= "function" then
		return function() end
	end

	nextSubscriberId += 1
	local id = nextSubscriberId
	presentationSubscribers[id] = callback

	local active = true
	return function()
		if not active then
			return
		end
		active = false
		presentationSubscribers[id] = nil
	end
end

function CameraPresentationController.Start(_self: any?): ()
	if isRunning then
		return
	end

	isRunning = true
	entryPresentationActive = false
	currentState = CameraModeDetector.GetCameraState()
	local initialActive = (currentState == "ENTERING_FIRST_PERSON" or currentState == "FIRST_PERSON_ACTIVE")

	if unsubscribeDetector then
		pcall(unsubscribeDetector)
		unsubscribeDetector = nil
	end

	unsubscribeDetector = CameraModeDetector.OnStateChanged(
		function(newState: VisorTypes.CameraState, prevState: VisorTypes.CameraState)
			handleCameraStateTransition(newState, prevState)
		end
	)

	setPresentationActive(initialActive)
end

function CameraPresentationController.Stop(_self: any?): ()
	local hadActivePresentation = entryPresentationActive

	if not isRunning and unsubscribeDetector == nil and #ownedConnections == 0 then
		clearPresentationSubscribers()
		entryPresentationActive = false
		return
	end

	isRunning = false

	if unsubscribeDetector then
		local unsub = unsubscribeDetector
		unsubscribeDetector = nil
		pcall(unsub)
	end

	-- Clean up only resources tracked by this controller without calling CleanupScope on shared "Camera" scope.
	releaseOwnedConnections()
	entryPresentationActive = false
	currentState = CameraModeDetector.GetCameraState()

	if hadActivePresentation then
		emitPresentationChanged(false)
	end

	clearPresentationSubscribers()
end

function CameraPresentationController.GetState(_self: any?): VisorTypes.CameraState
	return currentState
end

local _ = trackOwnedConnection
local _contractCheck: VisorTypes.CameraPresentationControllerContract = CameraPresentationController
local _ = _contractCheck

return CameraPresentationController
