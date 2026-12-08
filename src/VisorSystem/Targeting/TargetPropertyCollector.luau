--!strict

local Players = game:GetService("Players")

local TargetPropertyCollector = {}

local MOVEMENT_THRESHOLD = 0.5

function TargetPropertyCollector.Collect(
	model: Model,
	focusPart: BasePart
): {
	hasHealth: boolean,
	health: number?,
	maxHealth: number?,
	isAlive: boolean?,

	isMoving: boolean?,
	velocity: Vector3?,

	isAnchored: boolean?,
	hasHumanoid: boolean,
	isPlayer: boolean,
	isNPC: boolean?,
}
	local humanoid = model:FindFirstChildWhichIsA("Humanoid", true)
	local player = Players:GetPlayerFromCharacter(model)

	local velocity = focusPart.AssemblyLinearVelocity
	local hasHumanoid = humanoid ~= nil
	local hasHealth = humanoid ~= nil

	local health: number? = nil
	local maxHealth: number? = nil
	local isAlive: boolean? = nil

	if humanoid then
		health = humanoid.Health
		maxHealth = humanoid.MaxHealth
		isAlive = humanoid.Health > 0
	end

	local isPlayer = player ~= nil

	return {
		hasHealth = hasHealth,
		health = health,
		maxHealth = maxHealth,
		isAlive = isAlive,

		isMoving = velocity.Magnitude > MOVEMENT_THRESHOLD,
		velocity = velocity,

		isAnchored = focusPart.Anchored,
		hasHumanoid = hasHumanoid,
		isPlayer = isPlayer,
		isNPC = if hasHumanoid then not isPlayer else nil,
	}
end

return TargetPropertyCollector
