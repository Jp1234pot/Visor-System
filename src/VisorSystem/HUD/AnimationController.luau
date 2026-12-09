--!strict

local TweenService = game:GetService("TweenService")

local VisorSystemFolder = script.Parent.Parent
local SharedFolder = VisorSystemFolder:WaitForChild("Shared")
local CoreFolder = VisorSystemFolder:WaitForChild("Core")

local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local LifecycleManager = require(CoreFolder:WaitForChild("LifecycleManager"))

local SCOPE = VisorConfig.Lifecycle.VisorScope

local AnimationController = {}

local activeTweens: { [string]: Tween } = {}

function AnimationController.Play(
	key: string,
	instance: Instance,
	tweenInfo: TweenInfo,
	goals: { [string]: any }
): Tween?
	if type(key) ~= "string" or key == "" then
		return nil
	end

	if typeof(instance) ~= "Instance" or instance.Parent == nil then
		return nil
	end

	local previous = activeTweens[key]
	if previous then
		activeTweens[key] = nil
		previous:Cancel()
		previous:Destroy()
	end

	local ok, tweenOrError = pcall(function()
		return TweenService:Create(instance, tweenInfo, goals)
	end)

	if not ok then
		warn("[VisorSystem] Could not create animation:", tweenOrError)
		return nil
	end

	local tween = tweenOrError :: Tween
	activeTweens[key] = tween
	LifecycleManager.TrackTween(tween, SCOPE)

	local connection: RBXScriptConnection
	connection = tween.Completed:Connect(function()
		if activeTweens[key] == tween then
			activeTweens[key] = nil
		end

		connection:Disconnect()
		tween:Destroy()
	end)

	LifecycleManager.TrackConnection(connection, SCOPE)

	tween:Play()
	return tween
end

function AnimationController.Cancel(key: string)
	local tween = activeTweens[key]
	if not tween then
		return
	end

	activeTweens[key] = nil
	tween:Cancel()
	tween:Destroy()
end

function AnimationController.CancelAll()
	for key, tween in pairs(activeTweens) do
		activeTweens[key] = nil
		tween:Cancel()
		tween:Destroy()
	end
end

return AnimationController
