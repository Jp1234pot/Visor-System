--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local PRESERVED_RUN_COUNTER_KEY: string = "SessionRunCounter"

export type Stage1Modules = {
	VisorConfig: any,
	VisorTypes: any,
	ScanIdentity: any,
	SnapshotSerializer: any,
	SessionRunCounter: any,
	LifecycleManager: any,
	CameraModeDetector: any,
	CameraPresentationController: any,
	VisorShell: any,
	VisorActivation: any,
	VisorPresentationManager: any,
	VisorTransitionController: any,
	ReticleController: any,
	XRayVisualController: any,
	XRaySilhouetteController: any,
	XRayEncounterController: any,
	ThermalVisualController: any,
	ThermalHeatController: any,
	CandidateDiscoveryService: any,
	ScanCoordinator: any,
	EncounterRecordStore: any,
	ScanInputController: any,
}

local SystemBootstrap = {}

local isInitialized: boolean = false
local isRunning: boolean = false
local isInitializing: boolean = false
local isRestarting: boolean = false
local isShutdown: boolean = false
local hasRecordedInitialRun: boolean = false
local hasRegisteredPreservedRunCounter: boolean = false
local presentationActive: boolean = false
local generationToken: number = 0
local unsubscribePresentation: (() -> ())? = nil
local unsubscribeModeChanged: (() -> ())? = nil
local runtimeUpdateConnection: RBXScriptConnection? = nil
local runtimeUpdateAccumulator = 0
local cachedModules: Stage1Modules? = nil

local UPDATE_INTERVAL_SECONDS = 0.1

local function findVisorRoot(): Instance?
	local current: Instance? = script
	while current ~= nil do
		if current.Name == "VisorSystem" then
			return current
		end
		current = current.Parent
	end

	local localPlayer = Players.LocalPlayer
	if localPlayer then
		local playerScripts = localPlayer:FindFirstChildOfClass("PlayerScripts")
		if playerScripts then
			local found = playerScripts:FindFirstChild("VisorSystem", true)
			if found then
				return found
			end
		end
	end

	local starterPlayer = game:FindFirstChild("StarterPlayer")
	if starterPlayer then
		local starterPlayerScripts = starterPlayer:FindFirstChild("StarterPlayerScripts")
		if starterPlayerScripts then
			local found = starterPlayerScripts:FindFirstChild("VisorSystem", true)
			if found then
				return found
			end
		end
	end

	return nil
end

local function getChildModule(folder: Instance?, childName: string): Instance?
	if not folder then
		return nil
	end
	local direct = folder:FindFirstChild(childName)
	if direct ~= nil then
		return direct
	end
	local okWait, waited = pcall(function()
		return folder:WaitForChild(childName, 3)
	end)
	if okWait and waited ~= nil then
		return waited
	end
	return nil
end

local function resolveModule(folder: Instance?, folderLabel: string, moduleName: string): any
	local child = getChildModule(folder, moduleName)
	if child == nil or not child:IsA("ModuleScript") then
		error(
			string.format(
				"SystemBootstrap failed to resolve required ModuleScript '%s' in '%s'",
				moduleName,
				folderLabel
			),
			2
		)
	end
	return require(child)
end

local function loadOrderedModules(): Stage1Modules
	local visorRoot = findVisorRoot()
	if not visorRoot then
		error("SystemBootstrap failed to locate 'VisorSystem' root container", 2)
	end

	local sharedFolder = visorRoot:FindFirstChild("Shared")
	if not sharedFolder then
		error("SystemBootstrap failed to locate 'VisorSystem/Shared' folder", 2)
	end

	local coreFolder = visorRoot:FindFirstChild("Core")
	if not coreFolder then
		error("SystemBootstrap failed to locate 'VisorSystem/Core' folder", 2)
	end

	local hudFolder = visorRoot:FindFirstChild("HUD")
	if not hudFolder then
		error("SystemBootstrap failed to locate 'VisorSystem/HUD' folder", 2)
	end

	local targetingFolder = visorRoot:FindFirstChild("Targeting")
	if not targetingFolder then
		error("SystemBootstrap failed to locate 'VisorSystem/Targeting' folder", 2)
	end

	local visorConfig = resolveModule(sharedFolder, "VisorSystem/Shared", "VisorConfig")
	local visorTypes = resolveModule(sharedFolder, "VisorSystem/Shared", "VisorTypes")
	local lifecycleManager = resolveModule(coreFolder, "VisorSystem/Core", "LifecycleManager")
	local sessionRunCounter = resolveModule(coreFolder, "VisorSystem/Core", "SessionRunCounter")
	local scanIdentity = resolveModule(sharedFolder, "VisorSystem/Shared", "ScanIdentity")
	local snapshotSerializer = resolveModule(sharedFolder, "VisorSystem/Shared", "SnapshotSerializer")
	local visorShell = resolveModule(coreFolder, "VisorSystem/Core", "VisorShell")
	local visorActivation = resolveModule(coreFolder, "VisorSystem/Core", "VisorActivation")
	local visorPresentationManager = resolveModule(coreFolder, "VisorSystem/Core", "VisorPresentationManager")
	local visorTransitionController = resolveModule(coreFolder, "VisorSystem/Core", "VisorTransitionController")
	local cameraModeDetector = resolveModule(coreFolder, "VisorSystem/Core", "CameraModeDetector")
	local cameraPresentationController = resolveModule(coreFolder, "VisorSystem/Core", "CameraPresentationController")
	local reticleController = resolveModule(hudFolder, "VisorSystem/HUD", "ReticleController")
	local xRayVisualController = resolveModule(hudFolder, "VisorSystem/HUD", "XRayVisualController")
	local xRaySilhouetteController = resolveModule(hudFolder, "VisorSystem/HUD", "XRaySilhouetteController")
	local xRayEncounterController = resolveModule(hudFolder, "VisorSystem/HUD", "XRayEncounterController")
	local thermalVisualController = resolveModule(hudFolder, "VisorSystem/HUD", "ThermalVisualController")
	local thermalHeatController = resolveModule(hudFolder, "VisorSystem/HUD", "ThermalHeatController")
	local candidateDiscoveryService = resolveModule(
		targetingFolder,
		"VisorSystem/Targeting",
		"CandidateDiscoveryService"
	)
	local encounterRecordStore = resolveModule(
		targetingFolder,
		"VisorSystem/Targeting",
		"EncounterRecordStore"
	)
	local scanCoordinator = resolveModule(
		targetingFolder,
		"VisorSystem/Targeting",
		"ScanCoordinator"
	)
	local scanInputController = resolveModule(
		targetingFolder,
		"VisorSystem/Targeting",
		"ScanInputController"
	)

	return {
		VisorConfig = visorConfig,
		VisorTypes = visorTypes,
		ScanIdentity = scanIdentity,
		SnapshotSerializer = snapshotSerializer,
		SessionRunCounter = sessionRunCounter,
		LifecycleManager = lifecycleManager,
		CameraModeDetector = cameraModeDetector,
		CameraPresentationController = cameraPresentationController,
		VisorShell = visorShell,
		VisorActivation = visorActivation,
		VisorPresentationManager = visorPresentationManager,
		VisorTransitionController = visorTransitionController,
		ReticleController = reticleController,
		XRayVisualController = xRayVisualController,
		XRaySilhouetteController = xRaySilhouetteController,
		XRayEncounterController = xRayEncounterController,
		ThermalVisualController = thermalVisualController,
		ThermalHeatController = thermalHeatController,
		CandidateDiscoveryService = candidateDiscoveryService,
		ScanCoordinator = scanCoordinator,
		EncounterRecordStore = encounterRecordStore,
		ScanInputController = scanInputController,
	}
end

local function disconnectRuntimeUpdateLoop(): ()
	local connection = runtimeUpdateConnection
	runtimeUpdateConnection = nil
	runtimeUpdateAccumulator = 0
	if connection ~= nil then
		connection:Disconnect()
	end
end

local function disconnectModeChangedSubscription(): ()
	local unsub = unsubscribeModeChanged
	unsubscribeModeChanged = nil
	if unsub ~= nil then
		pcall(unsub)
	end
end

local function disconnectPresentationSubscription(): ()
	local unsub = unsubscribePresentation
	unsubscribePresentation = nil
	if unsub ~= nil then
		pcall(unsub)
	end
end

local function isTokenValid(expectedToken: number, allowDuringStartup: boolean): boolean
	if expectedToken ~= generationToken or isShutdown then
		return false
	end
	if isRunning then
		return true
	end
	return allowDuringStartup and isInitializing
end

local function expectedTokenMismatchOrShutdown(token: number): boolean
	return token ~= generationToken or isShutdown
end

local function canContinuePreservingCleanup(token: number): boolean
	return token == generationToken and not isShutdown
end

local function applyPresentationState(
	active: boolean,
	modules: Stage1Modules?,
	expectedToken: number,
	allowDuringStartup: boolean
): ()
	if not isTokenValid(expectedToken, allowDuringStartup) or not modules then return end
	if presentationActive == active then return end

	type PresentationOperation = { name: string, apply: (boolean) -> () }
	local operations: { PresentationOperation } = {
		{ name = "VisorTransitionController", apply = function(v: boolean) modules.VisorTransitionController.SetPresentationActive(v) end },
		{ name = "VisorShell", apply = function(v: boolean) modules.VisorShell.SetFrameVisible(v) end },
		{ name = "VisorPresentationManager", apply = function(v: boolean) modules.VisorPresentationManager.SetVisible(v) end },
		{ name = "ReticleController", apply = function(v: boolean) modules.ReticleController.SetVisible(v) end },
		{ name = "XRayVisualController", apply = function(v: boolean) modules.XRayVisualController.SetPresentationActive(v) end },
		{ name = "XRaySilhouetteController", apply = function(v: boolean) modules.XRaySilhouetteController.SetPresentationActive(v) end },
		{ name = "XRayEncounterController", apply = function(v: boolean) modules.XRayEncounterController.SetPresentationActive(v) end },
		{ name = "ThermalVisualController", apply = function(v: boolean) modules.ThermalVisualController.SetPresentationActive(v) end },
		{ name = "ThermalHeatController", apply = function(v: boolean) modules.ThermalHeatController.SetPresentationActive(v) end },
		{ name = "ScanInputController", apply = function(v: boolean) modules.ScanInputController.SetEnabled(v) end },
	}
	local previousState = presentationActive
	local applied: { PresentationOperation } = {}
	for _, operation in ipairs(operations) do
		if not isTokenValid(expectedToken, allowDuringStartup) then break end
		local ok, err = pcall(operation.apply, active)
		if not ok then
			warn(string.format("[SystemBootstrap] Presentation update failed in %s: %s", operation.name, tostring(err)))
			local failedRollbackOk, failedRollbackErr = pcall(operation.apply, previousState)
			if not failedRollbackOk then
				warn(string.format("[SystemBootstrap] Failed-operation rollback failed in %s: %s", operation.name, tostring(failedRollbackErr)))
			end
			for index = #applied, 1, -1 do
				local rollback = applied[index]
				local rollbackOk, rollbackErr = pcall(rollback.apply, previousState)
				if not rollbackOk then
					warn(string.format("[SystemBootstrap] Presentation rollback failed in %s: %s", rollback.name, tostring(rollbackErr)))
				end
			end
			return
		end
		table.insert(applied, operation)
	end
	if not isTokenValid(expectedToken, allowDuringStartup) then
		for index = #applied, 1, -1 do pcall(applied[index].apply, previousState) end
		return
	end
	if not active then
		local okCancel, cancelErr = pcall(function() modules.ScanCoordinator.Cancel("VISOR_INACTIVE") end)
		if not okCancel then
			warn("[SystemBootstrap] Scan cancellation failed during presentation shutdown:", cancelErr)
			for index = #applied, 1, -1 do pcall(applied[index].apply, previousState) end
			return
		end
	end
	presentationActive = active
end

local function ensureInitialShellAndActivationHidden(modules: Stage1Modules): ()
	presentationActive = false
	if modules.VisorPresentationManager.Start() ~= true then
		error("SystemBootstrap failed to start VisorPresentationManager", 2)
	end
	modules.VisorPresentationManager.SetVisible(false)
	if modules.VisorTransitionController.Start() ~= true then
		error("SystemBootstrap failed to start VisorTransitionController", 2)
	end
	modules.VisorTransitionController.SetPresentationActive(false)

	local mounted = modules.VisorShell.Mount()
	if mounted == false then
		error("SystemBootstrap failed to mount VisorShell", 2)
	end
	modules.VisorShell.SetFrameVisible(false)
	modules.VisorActivation.Reset()

	if modules.ReticleController.Start() ~= true then
		error("SystemBootstrap failed to start ReticleController", 2)
	end

	modules.ReticleController.SetVisible(false)
	if modules.XRayVisualController.Start() ~= true then
		error("SystemBootstrap failed to start XRayVisualController", 2)
	end
	modules.XRayVisualController.SetPresentationActive(false)
	if modules.XRaySilhouetteController.Start() ~= true then
		error("SystemBootstrap failed to start XRaySilhouetteController", 2)
	end
	modules.XRaySilhouetteController.SetPresentationActive(false)
	if modules.XRayEncounterController.Start() ~= true then
		error("SystemBootstrap failed to start XRayEncounterController", 2)
	end
	modules.XRayEncounterController.SetPresentationActive(false)
	if modules.ThermalVisualController.Start() ~= true then
		error("SystemBootstrap failed to start ThermalVisualController", 2)
	end
	modules.ThermalVisualController.SetPresentationActive(false)
	if modules.ThermalHeatController.Start() ~= true then
		error("SystemBootstrap failed to start ThermalHeatController", 2)
	end
	modules.ThermalHeatController.SetPresentationActive(false)
end

local function bindPresentationCallback(modules: Stage1Modules, expectedToken: number): ()
	disconnectPresentationSubscription()
	local unsub = modules.CameraPresentationController.OnPresentationChanged(function(active: boolean)
		applyPresentationState(active, modules, expectedToken, true)
	end)
	if type(unsub) == "function" then
		unsubscribePresentation = unsub
	end
end

local function bindModeChangedCallback(modules: Stage1Modules): ()
	disconnectModeChangedSubscription()
	local unsub = modules.VisorShell.OnModeChanged(function(newMode, previousMode)
		local inputOk, inputError = pcall(function()
			modules.ScanInputController.OnModeChanged(newMode, previousMode)
		end)
		if not inputOk then
			warn("[VisorSystem] ScanInputController mode-change handler failed:", inputError)
		end

		local scanOk, scanError = pcall(function()
			modules.ScanCoordinator.OnModeChanged(newMode, previousMode)
		end)
		if not scanOk then
			warn("[VisorSystem] ScanCoordinator mode-change handler failed:", scanError)
		end

		local reticleOk, reticleError = pcall(function()
			modules.ReticleController.OnModeChanged(newMode, previousMode)
		end)
		if not reticleOk then
			warn("[VisorSystem] ReticleController mode-change handler failed:", reticleError)
		end

		local xRayOk, xRayError = pcall(function()
			modules.XRayVisualController.OnModeChanged(newMode, previousMode)
		end)
		if not xRayOk then
			warn("[VisorSystem] XRayVisualController mode-change handler failed:", xRayError)
		end

		local xRaySilhouetteOk, xRaySilhouetteError = pcall(function()
			modules.XRaySilhouetteController.OnModeChanged(newMode, previousMode)
		end)
		if not xRaySilhouetteOk then
			warn("[VisorSystem] XRaySilhouetteController mode-change handler failed:", xRaySilhouetteError)
		end

		local xRayEncounterOk, xRayEncounterError = pcall(function()
			modules.XRayEncounterController.OnModeChanged(newMode, previousMode)
		end)
		if not xRayEncounterOk then
			warn("[VisorSystem] XRayEncounterController mode-change handler failed:", xRayEncounterError)
		end

		local thermalVisualOk, thermalVisualError = pcall(function()
			modules.ThermalVisualController.OnModeChanged(newMode, previousMode)
		end)
		if not thermalVisualOk then
			warn("[VisorSystem] ThermalVisualController mode-change handler failed:", thermalVisualError)
		end

		local thermalHeatOk, thermalHeatError = pcall(function()
			modules.ThermalHeatController.OnModeChanged(newMode, previousMode)
		end)
		if not thermalHeatOk then
			warn("[VisorSystem] ThermalHeatController mode-change handler failed:", thermalHeatError)
		end

		local transitionOk, transitionError = pcall(function()
			modules.VisorTransitionController.OnModeChanged(newMode, previousMode)
		end)
		if not transitionOk then
			warn("[VisorSystem] VisorTransitionController mode-change handler failed:", transitionError)
		end
	end)
	if type(unsub) == "function" then
		unsubscribeModeChanged = unsub
	end
end

local function updateModuleSafely(moduleName: string, updateFn: any, deltaTime: number): ()
	local ok, err = pcall(updateFn, deltaTime)
	if not ok then
		warn(string.format("[VisorSystem] %s update failed: %s", moduleName, tostring(err)))
	end
end

local function startRuntimeUpdateLoop(modules: Stage1Modules, expectedToken: number): ()
	disconnectRuntimeUpdateLoop()
	runtimeUpdateConnection = RunService.Heartbeat:Connect(function(deltaTime: number)
		if not isTokenValid(expectedToken, true) then
			disconnectRuntimeUpdateLoop()
			return
		end

		if not presentationActive then
			runtimeUpdateAccumulator = 0
			return
		end

		runtimeUpdateAccumulator += math.max(0, deltaTime)
		if runtimeUpdateAccumulator < UPDATE_INTERVAL_SECONDS then
			return
		end

		local updateDeltaTime = runtimeUpdateAccumulator
		runtimeUpdateAccumulator %= UPDATE_INTERVAL_SECONDS
		updateModuleSafely("ScanCoordinator", modules.ScanCoordinator.Update, updateDeltaTime)
		updateModuleSafely("ReticleController", modules.ReticleController.Update, updateDeltaTime)
		updateModuleSafely("XRayVisualController", modules.XRayVisualController.Update, updateDeltaTime)
		updateModuleSafely("XRaySilhouetteController", modules.XRaySilhouetteController.Update, updateDeltaTime)
		updateModuleSafely("XRayEncounterController", modules.XRayEncounterController.Update, updateDeltaTime)
		updateModuleSafely("ThermalVisualController", modules.ThermalVisualController.Update, updateDeltaTime)
		updateModuleSafely("ThermalHeatController", modules.ThermalHeatController.Update, updateDeltaTime)
	end)
	modules.LifecycleManager.TrackConnection(runtimeUpdateConnection, modules.VisorConfig.Lifecycle.BootstrapScope)
end

local function registerPreservedRunCounter(modules: Stage1Modules): ()
	hasRegisteredPreservedRunCounter = false
	if type(modules.LifecycleManager.RegisterPreserved) ~= "function" then
		error("SystemBootstrap requires LifecycleManager.RegisterPreserved", 2)
	end
	modules.LifecycleManager.RegisterPreserved(PRESERVED_RUN_COUNTER_KEY, modules.SessionRunCounter)
	hasRegisteredPreservedRunCounter = true
end

local function rollbackPreservingSessionCounter(modules: Stage1Modules?, token: number): ()
	if not canContinuePreservingCleanup(token) then
		return
	end
	isRunning = false
	isInitialized = false
	presentationActive = false
	disconnectPresentationSubscription()
	disconnectModeChangedSubscription()
	disconnectRuntimeUpdateLoop()
	if not canContinuePreservingCleanup(token) then
		return
	end

	if modules then
		pcall(function()
			modules.ScanInputController.Stop()
		end)
		pcall(function()
			modules.ScanCoordinator.Stop()
		end)
		pcall(function()
			modules.CandidateDiscoveryService.Stop()
		end)
		pcall(function()
			modules.CameraPresentationController.Stop()
		end)
		if not canContinuePreservingCleanup(token) then
			return
		end
		pcall(function()
			modules.CameraModeDetector.Stop()
		end)
		if not canContinuePreservingCleanup(token) then
			return
		end
		pcall(function()
			modules.VisorActivation.Reset()
		end)
		pcall(function()
			modules.VisorTransitionController.Stop()
		end)
		pcall(function()
			modules.XRayVisualController.Stop()
		end)
		pcall(function()
			modules.XRaySilhouetteController.Stop()
		end)
		pcall(function()
			modules.XRayEncounterController.Stop()
		end)
		pcall(function()
			modules.ThermalVisualController.Stop()
		end)
		pcall(function()
			modules.ThermalHeatController.Stop()
		end)
		if not canContinuePreservingCleanup(token) then
			return
		end
		pcall(function()
			modules.VisorShell.SetFrameVisible(false)
		end)
		if not canContinuePreservingCleanup(token) then
			return
		end
		pcall(function()
			modules.ReticleController.Destroy()
		end)
		pcall(function()
			modules.XRayVisualController.Destroy()
		end)
		pcall(function()
			modules.XRaySilhouetteController.Destroy()
		end)
		pcall(function()
			modules.XRayEncounterController.Destroy()
		end)
		pcall(function()
			modules.ThermalVisualController.Destroy()
		end)
		pcall(function()
			modules.ThermalHeatController.Destroy()
		end)
		if not canContinuePreservingCleanup(token) then
			return
		end
		pcall(function()
			modules.VisorShell.Destroy()
		end)
		pcall(function()
			modules.VisorTransitionController.Destroy()
		end)
		if not canContinuePreservingCleanup(token) then
			return
		end
		pcall(function()
			modules.VisorPresentationManager.Destroy()
		end)
		if not canContinuePreservingCleanup(token) then
			return
		end
		pcall(function()
			modules.LifecycleManager.CleanupAll(true)
		end)
	end
end

local function rollbackFailedInitialization(modules: Stage1Modules?, token: number): ()
	if not canContinuePreservingCleanup(token) then
		isRunning = false
		isInitialized = false
		presentationActive = false
		return
	end
	rollbackPreservingSessionCounter(modules, token)
end

local function rollbackFailedRestart(modules: Stage1Modules?, token: number): ()
	if not canContinuePreservingCleanup(token) then
		isRunning = false
		isInitialized = false
		presentationActive = false
		return
	end
	rollbackPreservingSessionCounter(modules, token)
end

local function cleanupRestartRuntime(modules: Stage1Modules?, token: number): ()
	if not canContinuePreservingCleanup(token) then
		return
	end
	isRunning = false
	presentationActive = false
	disconnectPresentationSubscription()
	disconnectModeChangedSubscription()
	disconnectRuntimeUpdateLoop()
	if not canContinuePreservingCleanup(token) then
		return
	end

	if modules then
		pcall(function()
			modules.ScanInputController.Stop()
		end)
		pcall(function()
			modules.ScanCoordinator.Stop()
		end)
		pcall(function()
			modules.CandidateDiscoveryService.Stop()
		end)
		pcall(function()
			modules.CameraPresentationController.Stop()
		end)
		if not canContinuePreservingCleanup(token) then
			return
		end
		pcall(function()
			modules.CameraModeDetector.Stop()
		end)
		if not canContinuePreservingCleanup(token) then
			return
		end
		pcall(function()
			modules.VisorActivation.Reset()
		end)
		pcall(function()
			modules.VisorTransitionController.Stop()
		end)
		pcall(function()
			modules.XRayVisualController.Stop()
		end)
		pcall(function()
			modules.XRaySilhouetteController.Stop()
		end)
		pcall(function()
			modules.XRayEncounterController.Stop()
		end)
		pcall(function()
			modules.ThermalVisualController.Stop()
		end)
		pcall(function()
			modules.ThermalHeatController.Stop()
		end)
		if not canContinuePreservingCleanup(token) then
			return
		end
		pcall(function()
			modules.VisorShell.SetFrameVisible(false)
		end)
		if not canContinuePreservingCleanup(token) then
			return
		end
		pcall(function()
			modules.ReticleController.Destroy()
		end)
		pcall(function()
			modules.XRayVisualController.Destroy()
		end)
		pcall(function()
			modules.XRaySilhouetteController.Destroy()
		end)
		pcall(function()
			modules.XRayEncounterController.Destroy()
		end)
		pcall(function()
			modules.ThermalVisualController.Destroy()
		end)
		pcall(function()
			modules.ThermalHeatController.Destroy()
		end)
		if not canContinuePreservingCleanup(token) then
			return
		end
		pcall(function()
			modules.VisorShell.Destroy()
		end)
		pcall(function()
			modules.VisorTransitionController.Destroy()
		end)
		if not canContinuePreservingCleanup(token) then
			return
		end
		pcall(function()
			modules.VisorPresentationManager.Destroy()
		end)
		if not canContinuePreservingCleanup(token) then
			return
		end
		pcall(function()
			modules.LifecycleManager.CleanupAll(true)
		end)
	end
end

local function cleanupShutdownRuntime(modules: Stage1Modules?): ()
	isRunning = false
	isInitialized = false
	hasRegisteredPreservedRunCounter = false
	presentationActive = false
	disconnectPresentationSubscription()
	disconnectModeChangedSubscription()
	disconnectRuntimeUpdateLoop()

	if modules then
		pcall(function()
			modules.ScanInputController.Stop()
		end)
		pcall(function()
			modules.ScanCoordinator.Stop()
		end)
		pcall(function()
			modules.CandidateDiscoveryService.Stop()
		end)
		pcall(function()
			modules.CameraPresentationController.Stop()
		end)
		pcall(function()
			modules.CameraModeDetector.Stop()
		end)
		pcall(function()
			modules.VisorActivation.Reset()
		end)
		pcall(function()
			modules.VisorActivation.Destroy()
		end)
		pcall(function()
			modules.VisorTransitionController.Stop()
		end)
		pcall(function()
			modules.XRayVisualController.Stop()
		end)
		pcall(function()
			modules.XRaySilhouetteController.Stop()
		end)
		pcall(function()
			modules.XRayEncounterController.Stop()
		end)
		pcall(function()
			modules.ThermalVisualController.Stop()
		end)
		pcall(function()
			modules.ThermalHeatController.Stop()
		end)
		pcall(function()
			modules.VisorShell.SetFrameVisible(false)
		end)
		pcall(function()
			modules.ReticleController.Destroy()
		end)
		pcall(function()
			modules.XRayVisualController.Destroy()
		end)
		pcall(function()
			modules.XRaySilhouetteController.Destroy()
		end)
		pcall(function()
			modules.XRayEncounterController.Destroy()
		end)
		pcall(function()
			modules.ThermalVisualController.Destroy()
		end)
		pcall(function()
			modules.ThermalHeatController.Destroy()
		end)
		pcall(function()
			modules.VisorShell.Destroy()
		end)
		pcall(function()
			modules.VisorTransitionController.Destroy()
		end)
		pcall(function()
			modules.VisorPresentationManager.Destroy()
		end)
		pcall(function()
			modules.EncounterRecordStore.Clear()
		end)
		pcall(function()
			modules.LifecycleManager.CleanupAll(false)
		end)
	end
end

local function bringUpRuntime(modules: Stage1Modules, token: number): ()
	if not isTokenValid(token, true) then
		error("SystemBootstrap aborted runtime bring-up because generation became invalid", 2)
	end
	registerPreservedRunCounter(modules)
	if not isTokenValid(token, true) then
		error("SystemBootstrap aborted runtime bring-up after preserved registration", 2)
	end

	local _ = modules.ScanIdentity
	local _ = modules.SnapshotSerializer

	if modules.CandidateDiscoveryService.Start() ~= true then
		error("SystemBootstrap failed to start CandidateDiscoveryService", 2)
	end
	if not isTokenValid(token, true) then
		error("SystemBootstrap aborted runtime bring-up after starting CandidateDiscoveryService", 2)
	end

	ensureInitialShellAndActivationHidden(modules)
	if not isTokenValid(token, true) then
		error("SystemBootstrap aborted runtime bring-up after shell/activation setup", 2)
	end

	if modules.ScanCoordinator.Start() ~= true then
		error("SystemBootstrap failed to start ScanCoordinator", 2)
	end
	if not isTokenValid(token, true) then
		error("SystemBootstrap aborted runtime bring-up after starting ScanCoordinator", 2)
	end

	if modules.ScanInputController.Start() ~= true then
		error("SystemBootstrap failed to start ScanInputController", 2)
	end
	if not isTokenValid(token, true) then
		error("SystemBootstrap aborted runtime bring-up after starting ScanInputController", 2)
	end

	modules.CameraModeDetector.Start()
	if not isTokenValid(token, true) then
		error("SystemBootstrap aborted runtime bring-up after starting CameraModeDetector", 2)
	end

	bindPresentationCallback(modules, token)
	bindModeChangedCallback(modules)
	modules.CameraPresentationController.Start()
	if not isTokenValid(token, true) then
		error("SystemBootstrap aborted runtime bring-up after starting CameraPresentationController", 2)
	end

	local initialState = modules.CameraPresentationController.GetState()
	if initialState == "ENTERING_FIRST_PERSON" or initialState == "FIRST_PERSON_ACTIVE" then
		applyPresentationState(true, modules, token, true)
	end

	startRuntimeUpdateLoop(modules, token)
end

function SystemBootstrap.Initialize(_self: any?): boolean
	if isShutdown then
		return false
	end
	if isInitialized or isRunning then
		return false
	end
	if isInitializing or isRestarting then
		return false
	end

	isInitializing = true
	generationToken += 1
	local myToken = generationToken

	local ok, err = pcall(function()
		local modules = cachedModules or loadOrderedModules()
		cachedModules = modules

		if not isTokenValid(myToken, true) then
			error("SystemBootstrap initialization invalidated before bring-up", 2)
		end

		bringUpRuntime(modules, myToken)

		if not isTokenValid(myToken, true) then
			error("SystemBootstrap initialization invalidated before recording execution start", 2)
		end

		if not hasRecordedInitialRun then
			modules.SessionRunCounter.RecordExecutionStart()
			hasRecordedInitialRun = true
		end

		if not isTokenValid(myToken, true) then
			error("SystemBootstrap initialization invalidated before commit", 2)
		end

		isInitialized = true
		isRunning = true
	end)

	isInitializing = false

	if not ok then
		warn(string.format("SystemBootstrap.Initialize failed: %s", tostring(err)))
		rollbackFailedInitialization(cachedModules, myToken)
		return false
	end

	return true
end

function SystemBootstrap.RestartSystem(_self: any?): boolean
	if isShutdown then
		return false
	end
	if isRestarting or isInitializing then
		return false
	end

	isRestarting = true
	isRunning = false
	generationToken += 1
	local myToken = generationToken

	local ok, err = pcall(function()
		local modules = cachedModules or loadOrderedModules()
		cachedModules = modules

		cleanupRestartRuntime(modules, myToken)
		if expectedTokenMismatchOrShutdown(myToken) then
			error("SystemBootstrap restart invalidated before bring-up", 2)
		end

		-- Keep isRestarting true for serialization while enabling isInitializing during runtime bring-up.
		isInitializing = true
		local bringOk, bringErr = pcall(function()
			bringUpRuntime(modules, myToken)
		end)
		isInitializing = false

		if not bringOk then
			error(tostring(bringErr), 2)
		end

		if expectedTokenMismatchOrShutdown(myToken) then
			error("SystemBootstrap restart invalidated before commit", 2)
		end

		isInitialized = true
		isRunning = true
	end)

	isInitializing = false
	isRestarting = false

	if not ok then
		warn(string.format("SystemBootstrap.RestartSystem failed: %s", tostring(err)))
		rollbackFailedRestart(cachedModules, myToken)
		return false
	end

	return true
end

function SystemBootstrap.Shutdown(_self: any?): ()
	if isShutdown and not isRunning and not isInitializing and not isRestarting and unsubscribePresentation == nil and unsubscribeModeChanged == nil and runtimeUpdateConnection == nil then
		return
	end

	isShutdown = true
	generationToken += 1
	isRunning = false
	isInitialized = false
	isInitializing = false
	isRestarting = false

	local modules = cachedModules
	if not modules then
		local okLoad, loaded = pcall(loadOrderedModules)
		if okLoad then
			modules = loaded
			cachedModules = loaded
		end
	end

	cleanupShutdownRuntime(modules)
end

function SystemBootstrap.IsInitialized(_self: any?): boolean
	return isInitialized
end

function SystemBootstrap.IsRunning(_self: any?): boolean
	return isRunning
end

local success = SystemBootstrap.Initialize()

if success then
	print("[VisorSystem] Initialization successful")
else
	warn("[VisorSystem] Initialization failed")
end
