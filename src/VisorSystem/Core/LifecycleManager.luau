--!strict

local VisorSystemFolder = script.Parent.Parent
local SharedFolder = VisorSystemFolder:WaitForChild("Shared")
local VisorTypes = require(SharedFolder:WaitForChild("VisorTypes"))

type ScopeBucket = {
	connections: { [RBXScriptConnection]: boolean },
	threads: { [thread]: boolean },
	tweens: { [Tween]: boolean },
	instances: { [Instance]: boolean },
}

local LifecycleManager = {}

local ALLOWED_SCOPES: { [string]: boolean } = {
	Default = true,
	Bootstrap = true,
	Character = true,
	Camera = true,
	Visor = true,
}

local scopeBuckets: { [string]: ScopeBucket } = {}
local preservedRegistry: { [string]: unknown } = {}

local function createEmptyBucket(): ScopeBucket
	return {
		connections = {},
		threads = {},
		tweens = {},
		instances = {},
	}
end

local function normalizeScope(scope: VisorTypes.LifecycleScope?): string
	if type(scope) == "string" and ALLOWED_SCOPES[scope] then
		return scope
	end
	return "Default"
end

local function getOrCreateBucket(scopeName: string): ScopeBucket
	local bucket = scopeBuckets[scopeName]
	if not bucket then
		bucket = createEmptyBucket()
		scopeBuckets[scopeName] = bucket
	end
	return bucket
end

local function removeFromAllBuckets(kind: "connection" | "thread" | "tween" | "instance", item: any): ()
	for _, bucket in pairs(scopeBuckets) do
		if kind == "connection" then
			bucket.connections[item :: RBXScriptConnection] = nil
		elseif kind == "thread" then
			bucket.threads[item :: thread] = nil
		elseif kind == "tween" then
			bucket.tweens[item :: Tween] = nil
		elseif kind == "instance" then
			bucket.instances[item :: Instance] = nil
		end
	end
end

local function disconnectSafely(conn: RBXScriptConnection): ()
	local okConnected, isConnected = pcall(function()
		return conn.Connected
	end)
	if okConnected and isConnected == false then
		return
	end
	pcall(function()
		conn:Disconnect()
	end)
end

local function cancelThreadSafely(co: thread): ()
	local okStatus, status = pcall(coroutine.status, co)
	if not okStatus or status == "dead" then
		return
	end
	if coroutine.running() == co then
		return
	end
	if status == "suspended" or status == "normal" then
		pcall(task.cancel, co)
	end
end

local function cleanupTweenSafely(tween: Tween): ()
	pcall(function()
		tween:Cancel()
	end)
	pcall(function()
		tween:Destroy()
	end)
end

local function cleanupInstanceSafely(inst: Instance): ()
	pcall(function()
		inst:Destroy()
	end)
end

local function flushBucket(bucket: ScopeBucket): ()
	for conn in pairs(bucket.connections) do
		bucket.connections[conn] = nil
		disconnectSafely(conn)
	end

	for co in pairs(bucket.threads) do
		bucket.threads[co] = nil
		cancelThreadSafely(co)
	end

	for tween in pairs(bucket.tweens) do
		bucket.tweens[tween] = nil
		cleanupTweenSafely(tween)
	end

	for inst in pairs(bucket.instances) do
		bucket.instances[inst] = nil
		cleanupInstanceSafely(inst)
	end
end

function LifecycleManager.TrackConnection(
	_selfOrConn: any,
	connOrScope: RBXScriptConnection | VisorTypes.LifecycleScope?,
	maybeScope: VisorTypes.LifecycleScope?
): RBXScriptConnection
	local conn: RBXScriptConnection
	local scopeArg: VisorTypes.LifecycleScope?

	if typeof(_selfOrConn) == "RBXScriptConnection" then
		conn = _selfOrConn
		scopeArg = connOrScope :: VisorTypes.LifecycleScope?
	else
		conn = connOrScope :: RBXScriptConnection
		scopeArg = maybeScope
	end

	if typeof(conn) ~= "RBXScriptConnection" then
		error("LifecycleManager.TrackConnection expected an RBXScriptConnection", 2)
	end

	removeFromAllBuckets("connection", conn)
	local bucket = getOrCreateBucket(normalizeScope(scopeArg))
	bucket.connections[conn] = true
	return conn
end

function LifecycleManager.TrackThread(
	_selfOrThread: any,
	threadOrScope: thread | VisorTypes.LifecycleScope?,
	maybeScope: VisorTypes.LifecycleScope?
): thread
	local co: thread
	local scopeArg: VisorTypes.LifecycleScope?

	if type(_selfOrThread) == "thread" then
		co = _selfOrThread
		scopeArg = threadOrScope :: VisorTypes.LifecycleScope?
	else
		co = threadOrScope :: thread
		scopeArg = maybeScope
	end

	if type(co) ~= "thread" then
		error("LifecycleManager.TrackThread expected a thread", 2)
	end

	removeFromAllBuckets("thread", co)
	local bucket = getOrCreateBucket(normalizeScope(scopeArg))
	bucket.threads[co] = true
	return co
end

function LifecycleManager.TrackTween(
	_selfOrTween: any,
	tweenOrScope: Tween | VisorTypes.LifecycleScope?,
	maybeScope: VisorTypes.LifecycleScope?
): Tween
	local tween: Tween
	local scopeArg: VisorTypes.LifecycleScope?

	if typeof(_selfOrTween) == "Instance" and (_selfOrTween :: Instance):IsA("Tween") then
		tween = _selfOrTween :: Tween
		scopeArg = tweenOrScope :: VisorTypes.LifecycleScope?
	else
		tween = tweenOrScope :: Tween
		scopeArg = maybeScope
	end

	if typeof(tween) ~= "Instance" or not tween:IsA("Tween") then
		error("LifecycleManager.TrackTween expected a Tween", 2)
	end

	removeFromAllBuckets("tween", tween)
	local bucket = getOrCreateBucket(normalizeScope(scopeArg))
	bucket.tweens[tween] = true
	return tween
end

function LifecycleManager.TrackInstance(
	_selfOrInst: any,
	instOrScope: Instance | VisorTypes.LifecycleScope?,
	maybeScope: VisorTypes.LifecycleScope?
): Instance
	local inst: Instance
	local scopeArg: VisorTypes.LifecycleScope?

	if typeof(_selfOrInst) == "Instance" then
		inst = _selfOrInst
		scopeArg = instOrScope :: VisorTypes.LifecycleScope?
	else
		inst = instOrScope :: Instance
		scopeArg = maybeScope
	end

	if typeof(inst) ~= "Instance" then
		error("LifecycleManager.TrackInstance expected an Instance", 2)
	end

	removeFromAllBuckets("instance", inst)
	local bucket = getOrCreateBucket(normalizeScope(scopeArg))
	bucket.instances[inst] = true
	return inst
end

function LifecycleManager.RegisterPreserved(_selfOrName: any, nameOrRef: any, maybeRef: unknown): ()
	local name: string
	local moduleRef: unknown

	if type(_selfOrName) == "string" then
		name = _selfOrName
		moduleRef = nameOrRef
	else
		name = nameOrRef :: string
		moduleRef = maybeRef
	end

	if type(name) ~= "string" or #name == 0 then
		return
	end

	preservedRegistry[name] = moduleRef
end

function LifecycleManager.GetPreserved(_selfOrName: any, maybeName: any): unknown
	local name = if type(_selfOrName) == "string" then _selfOrName else maybeName
	if type(name) ~= "string" or #name == 0 then
		return nil
	end
	return preservedRegistry[name]
end

function LifecycleManager.CleanupScope(_selfOrScope: any, maybeScope: any): ()
	local rawScope = if type(_selfOrScope) == "string" then _selfOrScope else maybeScope
	local scopeName = normalizeScope(rawScope :: VisorTypes.LifecycleScope?)
	local bucket = scopeBuckets[scopeName]

	if bucket then
		scopeBuckets[scopeName] = nil
		flushBucket(scopeName, bucket)
	else
		runCleanupCallbacksForScope(scopeName)
	end
end

function LifecycleManager.CleanupAll(_selfOrPreserve: any, maybePreserve: any): ()
	local preserveFlag: boolean

	if type(_selfOrPreserve) == "boolean" then
		preserveFlag = _selfOrPreserve
	elseif type(maybePreserve) == "boolean" then
		preserveFlag = maybePreserve
	else
		preserveFlag = false
	end

	local scopesToClean: { string } = {}
	local seenScopes: { [string]: boolean } = {}

	for scopeName in pairs(scopeBuckets) do
		if not seenScopes[scopeName] then
			seenScopes[scopeName] = true
			table.insert(scopesToClean, scopeName)
		end
	end

	for scopeName in pairs(scopeCleanupCallbacks) do
		if not seenScopes[scopeName] then
			seenScopes[scopeName] = true
			table.insert(scopesToClean, scopeName)
		end
	end

	for _, scopeName in ipairs(scopesToClean) do
		local bucket = scopeBuckets[scopeName]

		if bucket then
			scopeBuckets[scopeName] = nil
			flushBucket(scopeName, bucket)
		else
			runCleanupCallbacksForScope(scopeName)
		end
	end

	if not preserveFlag then
		for key in pairs(preservedRegistry) do
			preservedRegistry[key] = nil
		end
	end
end

local _contractCheck: VisorTypes.LifecycleResourceTracker & VisorTypes.PreservedModuleRegistry = LifecycleManager
local _ = _contractCheck

return LifecycleManager
