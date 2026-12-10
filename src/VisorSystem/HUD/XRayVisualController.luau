--!strict

local TweenService = game:GetService("TweenService")

local VisorSystemFolder = script.Parent.Parent
local SharedFolder = VisorSystemFolder:WaitForChild("Shared")
local CoreFolder = VisorSystemFolder:WaitForChild("Core")

local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local VisorShell = require(CoreFolder:WaitForChild("VisorShell"))
local VisorPresentationManager = require(CoreFolder:WaitForChild("VisorPresentationManager"))
local LifecycleManager = require(CoreFolder:WaitForChild("LifecycleManager"))

local XRayVisualController = {}

local SCOPE = VisorConfig.Lifecycle.VisorScope
local RETICLE_COLOR = Color3.fromRGB(120, 220, 235)
local OUTER_DIAMETER = 112
local INNER_DIAMETER = 56
local PIP_SIZE = 8
local MAX_PIP_RADIUS = 24.5

local random = Random.new()

local staticRoot: Frame? = nil
local dynamicRoot: Frame? = nil
local pip: Frame? = nil
local activeTween: Tween? = nil
local activeConnection: RBXScriptConnection? = nil

local isStarted = false
local isPresentationActive = false
local isXRayMode = false
local dwellRemaining = 0
local generation = 0

local function disconnectTweenConnection(): ()
	local connection = activeConnection
	activeConnection = nil
	if connection then
		connection:Disconnect()
	end
end

local function cancelPipMotion(): ()
	generation += 1
	disconnectTweenConnection()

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
end

local function makeRing(parent: Frame, name: string, diameter: number, transparency: number): Frame
	local ring = Instance.new("Frame")
	ring.Name = name
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.fromOffset(diameter, diameter)
	ring.BackgroundTransparency = 1
	ring.BorderSizePixel = 0
	ring.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = ring

	local stroke = Instance.new("UIStroke")
	stroke.Color = RETICLE_COLOR
	stroke.Thickness = 1.25
	stroke.Transparency = transparency
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = ring

	return ring
end

local function buildStaticFrame(layer: Frame): Frame
	local root = Instance.new("Frame")
	root.Name = "XRayStaticReticle"
	root.Size = UDim2.fromScale(1, 1)
	root.Position = UDim2.fromScale(0, 0)
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.Parent = layer

	makeRing(root, "OuterRing", OUTER_DIAMETER, 0.18)
	makeRing(root, "InnerRing", INNER_DIAMETER, 0.08)

	local tickCount = 12
	local tickRadius = OUTER_DIAMETER * 0.5
	for index = 0, tickCount - 1 do
		local angle = (math.pi * 2 * index) / tickCount
		local isMajor = index % 3 == 0
		local tickLength = if isMajor then 9 else 5
		local tick = Instance.new("Frame")
		tick.Name = string.format("Tick%02d", index + 1)
		tick.AnchorPoint = Vector2.new(0.5, 0.5)
		tick.Position = UDim2.new(
			0.5,
			math.cos(angle) * tickRadius,
			0.5,
			math.sin(angle) * tickRadius
		)
		tick.Size = UDim2.fromOffset(1.5, tickLength)
		tick.Rotation = math.deg(angle) + 90
		tick.BackgroundColor3 = RETICLE_COLOR
		tick.BackgroundTransparency = if isMajor then 0.12 else 0.3
		tick.BorderSizePixel = 0
		tick.Parent = root
	end

	LifecycleManager.TrackInstance(root, SCOPE)
	return root
end

local function buildDynamicReticle(layer: Frame): (Frame, Frame)
	local root = Instance.new("Frame")
	root.Name = "XRayDynamicReticle"
	root.Size = UDim2.fromScale(1, 1)
	root.Position = UDim2.fromScale(0, 0)
	root.BackgroundTransparency = 1
	root.BorderSizePixel = 0
	root.Parent = layer

	local diamond = Instance.new("Frame")
	diamond.Name = "ScanningPip"
	diamond.AnchorPoint = Vector2.new(0.5, 0.5)
	diamond.Position = UDim2.new(0.5, 0, 0.5, 0)
	diamond.Size = UDim2.fromOffset(PIP_SIZE, PIP_SIZE)
	diamond.Rotation = 45
	diamond.BackgroundColor3 = RETICLE_COLOR
	diamond.BackgroundTransparency = 0.04
	diamond.BorderSizePixel = 0
	diamond.Parent = root

	local stroke = Instance.new("UIStroke")
	stroke.Color = RETICLE_COLOR
	stroke.Thickness = 0.8
	stroke.Transparency = 0.12
	stroke.Parent = diamond

	LifecycleManager.TrackInstance(root, SCOPE)
	return root, diamond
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
		and currentDynamic and currentDynamic.Parent == dynamicLayer
		and pip and pip.Parent == currentDynamic then
		return true
	end

	cancelPipMotion()
	staticRoot = nil
	dynamicRoot = nil
	pip = nil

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

	local okStatic, createdStatic = pcall(buildStaticFrame, staticLayer)
	if not okStatic then
		local partialStatic = staticLayer:FindFirstChild("XRayStaticReticle")
		if partialStatic then
			pcall(function()
				partialStatic:Destroy()
			end)
		end
		return false
	end

	local okDynamic, createdDynamic, createdPip = pcall(buildDynamicReticle, dynamicLayer)
	if not okDynamic then
		pcall(function()
			createdStatic:Destroy()
		end)
		local partialDynamic = dynamicLayer:FindFirstChild("XRayDynamicReticle")
		if partialDynamic then
			pcall(function()
				partialDynamic:Destroy()
			end)
		end
		return false
	end

	staticRoot = createdStatic
	dynamicRoot = createdDynamic
	pip = createdPip
	return true
end

local function isVisible(): boolean
	return isStarted and isPresentationActive and isXRayMode
end

local function syncVisibility(): ()
	local visible = isVisible()
	local staticFrame = staticRoot
	local dynamicFrame = dynamicRoot

	if staticFrame then
		pcall(function()
			staticFrame.Visible = visible
		end)
	end
	if dynamicFrame then
		pcall(function()
			dynamicFrame.Visible = visible
		end)
	end

	if not visible then
		cancelPipMotion()
	else
		dwellRemaining = math.min(dwellRemaining, 0.12)
	end
end

local function chooseNextOffset(current: Vector2): Vector2
	local currentRadius = current.Magnitude
	local angle = random:NextNumber(0, math.pi * 2)
	local radius: number

	if currentRadius >= 17 and random:NextNumber() < 0.38 then
		local currentAngle = math.atan2(current.Y, current.X)
		angle = currentAngle + random:NextNumber(-0.42, 0.42)
		radius = random:NextNumber(22.2, MAX_PIP_RADIUS)
	else
		radius = math.sqrt(random:NextNumber()) * 22.5
	end

	return Vector2.new(math.cos(angle) * radius, math.sin(angle) * radius)
end

local function beginPipMotion(): ()
	if not isVisible() or activeTween ~= nil then
		return
	end

	local diamond = pip
	if not diamond or not diamond.Parent then
		return
	end

	local currentOffset = Vector2.new(diamond.Position.X.Offset, diamond.Position.Y.Offset)
	local nextOffset = chooseNextOffset(currentOffset)
	local distance = (nextOffset - currentOffset).Magnitude
	local duration = math.clamp(0.22 + distance / 52, 0.24, 0.72)

	generation += 1
	local token = generation
	local tween = TweenService:Create(
		diamond,
		TweenInfo.new(duration, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
		{
			Position = UDim2.new(0.5, nextOffset.X, 0.5, nextOffset.Y),
		}
	)

	activeTween = tween
	LifecycleManager.TrackTween(tween, SCOPE)

	local connection = tween.Completed:Connect(function(playbackState: Enum.PlaybackState)
		if activeTween == tween then
			activeTween = nil
		end
		disconnectTweenConnection()
		pcall(function()
			tween:Destroy()
		end)

		if token ~= generation or playbackState ~= Enum.PlaybackState.Completed then
			return
		end

		if isVisible() then
			dwellRemaining = random:NextNumber(0.16, 0.62)
		end
	end)

	activeConnection = connection
	LifecycleManager.TrackConnection(connection, SCOPE)
	tween:Play()
end

function XRayVisualController.Start(): boolean
	if not ensureReticle() then
		return false
	end

	isStarted = true
	isXRayMode = VisorShell.GetMode() == "X_RAY"
	dwellRemaining = 0.12
	syncVisibility()
	return true
end

function XRayVisualController.SetPresentationActive(active: boolean): ()
	isPresentationActive = active
	syncVisibility()
end

function XRayVisualController.OnModeChanged(newMode: VisorShell.ScanModeName, _previousMode: VisorShell.ScanModeName): ()
	isXRayMode = newMode == "X_RAY"
	if isXRayMode then
		dwellRemaining = 0.12
	end
	syncVisibility()
end

function XRayVisualController.Update(deltaTime: number): ()
	if not isVisible() then
		return
	end

	if activeTween ~= nil then
		return
	end

	dwellRemaining -= math.max(0, deltaTime)
	if dwellRemaining <= 0 then
		beginPipMotion()
	end
end

function XRayVisualController.Stop(): ()
	isPresentationActive = false
	cancelPipMotion()
	syncVisibility()
end

function XRayVisualController.Destroy(): ()
	XRayVisualController.Stop()
	isStarted = false

	local staticFrame = staticRoot
	local dynamicFrame = dynamicRoot
	staticRoot = nil
	dynamicRoot = nil
	pip = nil

	if staticFrame then
		pcall(function()
			staticFrame:Destroy()
		end)
	end
	if dynamicFrame then
		pcall(function()
			dynamicFrame:Destroy()
		end)
	end
end

return XRayVisualController
