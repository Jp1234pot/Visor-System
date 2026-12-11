--!strict

local VisorSystemFolder = script.Parent.Parent
local SharedFolder = VisorSystemFolder:WaitForChild("Shared")
local CoreFolder = VisorSystemFolder:WaitForChild("Core")

local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local VisorShell = require(CoreFolder:WaitForChild("VisorShell"))
local VisorPresentationManager = require(CoreFolder:WaitForChild("VisorPresentationManager"))
local LifecycleManager = require(CoreFolder:WaitForChild("LifecycleManager"))

local ThermalVisualController = {}

local SCOPE = VisorConfig.Lifecycle.VisorScope
local RETICLE_COLOR = Color3.fromRGB(255, 154, 48)
local OUTER_WIDTH = 104
local OUTER_HEIGHT = 88
local OUTER_HALF_WIDTH = OUTER_WIDTH * 0.5
local OUTER_TOP = -OUTER_HEIGHT * 0.5
local OUTER_BOTTOM = OUTER_HEIGHT * 0.5
local OUTER_THICKNESS = 1.6
local INNER_RADIUS = 18
local INNER_THICKNESS = 1.35
local PRONG_THICKNESS = 1.25

local staticRoot: Frame? = nil
local dynamicRoot: Frame? = nil
local isStarted = false
local isPresentationActive = false
local isThermalMode = false

local function makeSegment(
	parent: Frame,
	name: string,
	startPoint: Vector2,
	endPoint: Vector2,
	thickness: number,
	transparency: number
): Frame
	local delta = endPoint - startPoint
	local midpoint = (startPoint + endPoint) * 0.5
	local segment = Instance.new("Frame")
	segment.Name = name
	segment.AnchorPoint = Vector2.new(0.5, 0.5)
	segment.Position = UDim2.new(0.5, midpoint.X, 0.5, midpoint.Y)
	segment.Size = UDim2.fromOffset(delta.Magnitude, thickness)
	segment.Rotation = math.deg(math.atan2(delta.Y, delta.X))
	segment.BackgroundColor3 = RETICLE_COLOR
	segment.BackgroundTransparency = transparency
	segment.BorderSizePixel = 0
	segment.Parent = parent
	return segment
end

local function buildOuterFrame(layer: Frame): Frame
	local root = Instance.new("Frame")
	root.Name = "ThermalStaticReticle"
	root.Size = UDim2.fromScale(1, 1)
	root.Position = UDim2.fromScale(0, 0)
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.Parent = layer

	local topLeft = Vector2.new(-OUTER_HALF_WIDTH, OUTER_TOP)
	local topRight = Vector2.new(OUTER_HALF_WIDTH, OUTER_TOP)
	local bottom = Vector2.new(0, OUTER_BOTTOM)

	makeSegment(root, "UpperLeftFrame", topLeft, bottom, OUTER_THICKNESS, 0.12)
	makeSegment(root, "UpperRightFrame", bottom, topRight, OUTER_THICKNESS, 0.12)
	makeSegment(root, "TopFrame", topRight, topLeft, OUTER_THICKNESS, 0.12)

	-- Small inward-facing registration marks keep the triangle legible without adding target boxes.
	for index, point in ipairs({ topLeft, topRight, bottom }) do
		local direction = (Vector2.zero - point).Unit
		makeSegment(
			root,
			"RegistrationMark" .. index,
			point + direction * 5,
			point + direction * 11,
			1.1,
			0.28
		)
	end

	LifecycleManager.TrackInstance(root, SCOPE)
	return root
end

local function buildInnerMotif(layer: Frame): Frame
	local root = Instance.new("Frame")
	root.Name = "ThermalCoreReticle"
	root.Size = UDim2.fromScale(1, 1)
	root.Position = UDim2.fromScale(0, 0)
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.Parent = layer

	local vertices: { Vector2 } = {}
	for index = 0, 5 do
		local angle = math.rad(-90 + index * 60)
		table.insert(
			vertices,
			Vector2.new(math.cos(angle) * INNER_RADIUS, math.sin(angle) * INNER_RADIUS)
		)
	end

	for index = 1, 6 do
		local nextIndex = if index == 6 then 1 else index + 1
		makeSegment(
			root,
			"HexagonEdge" .. index,
			vertices[index],
			vertices[nextIndex],
			INNER_THICKNESS,
			0.08
		)
	end

	-- Three evenly spaced spokes form the tri-prong center.
	for index = 1, 6, 2 do
		makeSegment(
			root,
			"Prong" .. index,
			Vector2.zero,
			vertices[index] * 0.72,
			PRONG_THICKNESS,
			0.04
		)
	end

	local hub = Instance.new("Frame")
	hub.Name = "CoreHub"
	hub.AnchorPoint = Vector2.new(0.5, 0.5)
	hub.Position = UDim2.fromScale(0.5, 0.5)
	hub.Size = UDim2.fromOffset(4, 4)
	hub.BackgroundColor3 = RETICLE_COLOR
	hub.BackgroundTransparency = 0.02
	hub.BorderSizePixel = 0
	hub.Parent = root

	local hubCorner = Instance.new("UICorner")
	hubCorner.CornerRadius = UDim.new(1, 0)
	hubCorner.Parent = hub

	LifecycleManager.TrackInstance(root, SCOPE)
	return root
end

local function ensureReticle(): boolean
	local staticLayer = VisorPresentationManager.GetLayer("StaticFrame")
	local dynamicLayer = VisorPresentationManager.GetLayer("DynamicReticle")
	if not staticLayer or not dynamicLayer then
		return false
	end

	local currentStatic = staticRoot
	local currentDynamic = dynamicRoot
	if currentStatic and currentStatic.Parent == staticLayer
		and currentDynamic and currentDynamic.Parent == dynamicLayer then
		return true
	end

	staticRoot = nil
	dynamicRoot = nil

	if currentStatic then
		pcall(function()
			currentStatic:Destroy()
		end)
	end
	if currentDynamic then
		pcall(function()
			currentDynamic:Destroy()
		end)
	end

	local okStatic, createdStatic = pcall(buildOuterFrame, staticLayer)
	if not okStatic then
		local partial = staticLayer:FindFirstChild("ThermalStaticReticle")
		if partial then
			pcall(function()
				partial:Destroy()
			end)
		end
		return false
	end

	local okDynamic, createdDynamic = pcall(buildInnerMotif, dynamicLayer)
	if not okDynamic then
		pcall(function()
			createdStatic:Destroy()
		end)
		local partial = dynamicLayer:FindFirstChild("ThermalCoreReticle")
		if partial then
			pcall(function()
				partial:Destroy()
			end)
		end
		return false
	end

	staticRoot = createdStatic
	dynamicRoot = createdDynamic
	return true
end

local function isVisible(): boolean
	return isStarted and isPresentationActive and isThermalMode
end

local function syncVisibility(): ()
	local visible = isVisible()
	local outerFrame = staticRoot
	local innerFrame = dynamicRoot

	if outerFrame then
		pcall(function()
			outerFrame.Visible = visible
		end)
	end
	if innerFrame then
		pcall(function()
			innerFrame.Visible = visible
		end)
	end
end

function ThermalVisualController.Start(): boolean
	if not ensureReticle() then
		return false
	end

	isStarted = true
	isThermalMode = VisorShell.GetMode() == "THERMAL"
	syncVisibility()
	return true
end

function ThermalVisualController.SetPresentationActive(active: boolean): ()
	isPresentationActive = active
	syncVisibility()
end

function ThermalVisualController.OnModeChanged(
	newMode: VisorShell.ScanModeName,
	_previousMode: VisorShell.ScanModeName
): ()
	isThermalMode = newMode == "THERMAL"
	syncVisibility()
end

function ThermalVisualController.Update(_deltaTime: number): ()
	-- The Thermal reticle is deliberately stationary; heat visualization is owned separately.
end

function ThermalVisualController.Stop(): ()
	isPresentationActive = false
	syncVisibility()
end

function ThermalVisualController.Destroy(): ()
	ThermalVisualController.Stop()
	isStarted = false

	local outerFrame = staticRoot
	local innerFrame = dynamicRoot
	staticRoot = nil
	dynamicRoot = nil

	if outerFrame then
		pcall(function()
			outerFrame:Destroy()
		end)
	end
	if innerFrame then
		pcall(function()
			innerFrame:Destroy()
		end)
	end
end

return ThermalVisualController
