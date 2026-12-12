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
-- Cleanup callbacks persist across cleanup passes until explicitly unregistered.
local scopeCleanupCallbacks: { [string]: { [() -> ()]: boolean } } = {}
local pendingCleanupCallbacks: { [string]: { [() -> ()]: boolean } } = {}
local activeCleanupScopes: { [string]: boolean } = {}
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
	-- If this scope is currently being cleaned, new resources enter
	-- a separate bucket and wait for its next cleanup pass.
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

local function disconnectSafely(scopeName: string, conn: RBXScriptConnection): ()
	local okConnected, isConnected = pcall(function()
		return conn.Connected
	end)
	if okConnected and isConnected == false then
		return
	end
	local ok, err = pcall(function()
		conn:Disconnect()
	end)
	if not ok then
		warn(
			string.format(
				"[LifecycleManager] [connection] Failed to disconnect in scope '%s': %s",
				scopeName,
				tostring(err)
			)
		)
	end
end

local function cancelThreadSafely(scopeName: string, co: thread): ()
	local okStatus, status = pcall(coroutine.status, co)
	if not okStatus then
		warn(
			string.format(
				"[LifecycleManager] [thread] Failed to inspect status in scope '%s': %s",
				scopeName,
				tostring(status)
			)
		)
		return
	end
	if status == "dead" then
		return
	end
	if coroutine.running() == co then
		return
	end
	if status == "suspended" or status == "normal" then
		local ok, err = pcall(task.cancel, co)
		if not ok then
			warn(
				string.format(
					"[LifecycleManager] [thread] Failed to cancel in scope '%s': %s",
					scopeName,
					tostring(err)
				)
			)
		end
	end
end

local function cleanupTweenSafely(scopeName: string, tween: Tween): ()
	local okCancel, cancelErr = pcall(function()
		tween:Cancel()
	end)
	if not okCancel then
		warn(
			string.format(
				"[LifecycleManager] [tween] Failed to cancel in scope '%s': %s",
				scopeName,
				tostring(cancelErr)
			)
		)
	end

	local okDestroy, destroyErr = pcall(function()
		tween:Destroy()
	end)
	if not okDestroy then
		warn(
			string.format(
				"[LifecycleManager] [tween] Failed to destroy in scope '%s': %s",
				scopeName,
				tostring(destroyErr)
			)
		)
	end
end

local function cleanupInstanceSafely(scopeName: string, inst: Instance): ()
	local ok, err = pcall(function()
		inst:Destroy()
	end)
	if not ok then
		warn(
			string.format(
				"[LifecycleManager] [instance] Failed to destroy in scope '%s': %s",
				scopeName,
				tostring(err)
			)
		)
	end
end

local function getOrCreateCleanupSet(
	registry: { [string]: { [() -> ()]: boolean } },
	scopeName: string
): { [() -> ()]: boolean }
	local callbacks = registry[scopeName]

	if not callbacks then
		callbacks = {}
		registry[scopeName] = callbacks
	end

	return callbacks
end

local function promotePendingCleanupCallbacks(scopeName: string): ()
	local pending = pendingCleanupCallbacks[scopeName]
	if not pending then
		return
	end

	local snapshot: { () -> () } = {}
	for callback in pairs(pending) do
		table.insert(snapshot, callback)
	end

	if #snapshot == 0 then
		if next(pending) == nil then
			pendingCleanupCallbacks[scopeName] = nil
		end
		return
	end

	local target = getOrCreateCleanupSet(scopeCleanupCallbacks, scopeName)

	for _, callback in ipairs(snapshot) do
		local ok, err = pcall(function()
			target[callback] = true
		end)
		if ok then
			pending[callback] = nil
		else
			warn(
				string.format(
					"[LifecycleManager] [pendingCallback] Failed to promote in scope '%s': %s",
					scopeName,
					tostring(err)
				)
			)
		end
	end

	if next(pending) == nil then
		pendingCleanupCallbacks[scopeName] = nil
	end
end

local function flushBucketResources(scopeName: string, bucket: ScopeBucket): ()
	for conn in pairs(bucket.connections) do
		bucket.connections[conn] = nil
		disconnectSafely(scopeName, conn)
	end

	for co in pairs(bucket.threads) do
		bucket.threads[co] = nil
		cancelThreadSafely(scopeName, co)
	end

	for tween in pairs(bucket.tweens) do
		bucket.tweens[tween] = nil
		cleanupTweenSafely(scopeName, tween)
	end

	for inst in pairs(bucket.instances) do
		bucket.instances[inst] = nil
		cleanupInstanceSafely(scopeName, inst)
	end
end

local function runCleanupCallbacksSnapshot(scopeName: string): ()
	local callbacks = scopeCleanupCallbacks[scopeName]
	if not callbacks then
		return
	end

	local snapshot: { () -> () } = {}
	for callback in pairs(callbacks) do
		table.insert(snapshot, callback)
	end

	for _, callback in ipairs(snapshot) do
		local currentSet = scopeCleanupCallbacks[scopeName]
		if currentSet and currentSet[callback] then
			local ok, err = pcall(callback)
			if not ok then
				warn(
					string.format(
						"[LifecycleManager] [cleanupCallback] Failed in scope '%s': %s",
						scopeName,
						tostring(err)
					)
				)
			end
		end
	end
end

local function finalizeScopeCleanupPass(scopeName: string): ()
	local okPromote, promoteErr = pcall(promotePendingCleanupCallbacks, scopeName)

	if not okPromote then
		warn(
			string.format(
				"[LifecycleManager] [finalization] Failed to promote pending callbacks in scope '%s': %s",
				scopeName,
				tostring(promoteErr)
			)
		)
	end

	-- Keep the scope active until pending callback promotion finishes.
	activeCleanupScopes[scopeName] = nil
end

local function executeScopeCleanupPass(scopeName: string): ()
	if activeCleanupScopes[scopeName] then
		return
	end

	activeCleanupScopes[scopeName] = true

	local bucket = scopeBuckets[scopeName]
	if bucket then
		scopeBuckets[scopeName] = nil
	end

	local unexpectedError: unknown = nil
	local ok = xpcall(function()
		if bucket then
			flushBucketResources(scopeName, bucket)
		end
		runCleanupCallbacksSnapshot(scopeName)
	end, function(err: unknown)
		unexpectedError = err
		return err
	end)

	finalizeScopeCleanupPass(scopeName)

	if not ok then
		warn(
			string.format(
				"[LifecycleManager] [cleanupPass] Unexpected error in scope '%s': %s",
				scopeName,
				tostring(unexpectedError)
			)
		)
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

function LifecycleManager.UntrackConnection(
	_selfOrConn: any,
	connOrScope: RBXScriptConnection | VisorTypes.LifecycleScope?,
	maybeScope: VisorTypes.LifecycleScope?
): ()
	local conn: RBXScriptConnection?
	local scopeArg: VisorTypes.LifecycleScope?
	if typeof(_selfOrConn) == "RBXScriptConnection" then
		conn = _selfOrConn
		scopeArg = connOrScope :: VisorTypes.LifecycleScope?
	else
		conn = if typeof(connOrScope) == "RBXScriptConnection" then connOrScope else nil
		scopeArg = maybeScope
	end
	if conn == nil then return end
	if scopeArg ~= nil then
		local bucket = scopeBuckets[normalizeScope(scopeArg)]
		if bucket then bucket.connections[conn] = nil end
	else
		removeFromAllBuckets("connection", conn)
	end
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

function LifecycleManager.UntrackThread(
	_selfOrThread: any,
	threadOrScope: thread | VisorTypes.LifecycleScope?,
	maybeScope: VisorTypes.LifecycleScope?
): ()
	local co: thread?
	local scopeArg: VisorTypes.LifecycleScope?

	if type(_selfOrThread) == "thread" then
		co = _selfOrThread
		scopeArg = threadOrScope :: VisorTypes.LifecycleScope?
	else
		co = if type(threadOrScope) == "thread" then threadOrScope else nil
		scopeArg = maybeScope
	end

	if type(co) ~= "thread" then
		return
	end

	if scopeArg ~= nil then
		local bucket = scopeBuckets[normalizeScope(scopeArg)]
		if bucket then
			bucket.threads[co] = nil
		end
	else
		for _, bucket in pairs(scopeBuckets) do
			bucket.threads[co] = nil
		end
	end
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

function LifecycleManager.UntrackTween(
	_selfOrTween: any,
	tweenOrScope: Tween | VisorTypes.LifecycleScope?,
	maybeScope: VisorTypes.LifecycleScope?
): ()
	local tween: Tween?
	local scopeArg: VisorTypes.LifecycleScope?
	if typeof(_selfOrTween) == "Instance" and (_selfOrTween :: Instance):IsA("Tween") then
		tween = _selfOrTween :: Tween
		scopeArg = tweenOrScope :: VisorTypes.LifecycleScope?
	else
		tween = if typeof(tweenOrScope) == "Instance" and (tweenOrScope :: Instance):IsA("Tween")
			then tweenOrScope :: Tween
			else nil
		scopeArg = maybeScope
	end
	if tween == nil then return end
	if scopeArg ~= nil then
		local bucket = scopeBuckets[normalizeScope(scopeArg)]
		if bucket then bucket.tweens[tween] = nil end
	else
		removeFromAllBuckets("tween", tween)
	end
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

function LifecycleManager.OnScopeCleanup(
	_selfOrScope: any,
	scopeOrCallback: any,
	maybeCallback: (() -> ())?
): () -> ()
	local scope: VisorTypes.LifecycleScope?
	local callback: (() -> ())?

	if _selfOrScope == LifecycleManager then
		-- Colon call: LifecycleManager:OnScopeCleanup(scope, callback)
		scope = scopeOrCallback
		callback = maybeCallback
	else
		-- Dot call: LifecycleManager.OnScopeCleanup(scope, callback)
		scope = _selfOrScope
		callback = scopeOrCallback
	end

	if type(callback) ~= "function" then
		return function() end
	end

	local scopeName = normalizeScope(scope)
	local targetRegistry = if activeCleanupScopes[scopeName]
		then pendingCleanupCallbacks
		else scopeCleanupCallbacks

	local callbacks = getOrCreateCleanupSet(targetRegistry, scopeName)
	callbacks[callback] = true

	return function()
		local currentCallbacks = scopeCleanupCallbacks[scopeName]
		if currentCallbacks then
			currentCallbacks[callback] = nil
		end

		local currentPending = pendingCleanupCallbacks[scopeName]
		if currentPending then
			currentPending[callback] = nil
		end
	end
end

function LifecycleManager.CleanupScope(_selfOrScope: any, maybeScope: any): ()
	local rawScope = if type(_selfOrScope) == "string" then _selfOrScope else maybeScope
	local scopeName = normalizeScope(rawScope :: VisorTypes.LifecycleScope?)
	executeScopeCleanupPass(scopeName)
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

	local function collectScopes(registry: { [string]: any }): ()
		for scopeName in pairs(registry) do
			if not seenScopes[scopeName] then
				seenScopes[scopeName] = true
				table.insert(scopesToClean, scopeName)
			end
		end
	end

	collectScopes(scopeBuckets)
	collectScopes(scopeCleanupCallbacks)
	collectScopes(pendingCleanupCallbacks)

	for _, scopeName in ipairs(scopesToClean) do
		if not activeCleanupScopes[scopeName] then
			executeScopeCleanupPass(scopeName)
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
