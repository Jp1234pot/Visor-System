--!strict

local Workspace = game:GetService("Workspace")

local VisorSystemFolder = script.Parent.Parent
local SharedFolder = VisorSystemFolder:WaitForChild("Shared")
local CoreFolder = VisorSystemFolder:WaitForChild("Core")
local TargetingFolder = VisorSystemFolder:WaitForChild("Targeting")

local VisorConfig = require(SharedFolder:WaitForChild("VisorConfig"))
local VisorShell = require(CoreFolder:WaitForChild("VisorShell"))
local VisorPresentationManager = require(CoreFolder:WaitForChild("VisorPresentationManager"))
local LifecycleManager = require(CoreFolder:WaitForChild("LifecycleManager"))
local TargetDetector = require(TargetingFolder:WaitForChild("TargetDetector"))
local ModeEligibilityFilter = require(TargetingFolder:WaitForChild("ModeEligibilityFilter"))
local EncounterRecordStore = require(TargetingFolder:WaitForChild("EncounterRecordStore"))

type EncounterRecord = EncounterRecordStore.EncounterRecord

local XRayEncounterController = {}

local SCOPE = VisorConfig.Lifecycle.VisorScope
local MAX_VISIBLE_RECORDS = 4
local PANEL_WIDTH = 286
local ROW_HEIGHT = 43

local root: Frame? = nil
local emptyLabel: TextLabel? = nil
local rows: { Frame } = {}
local rowNames: { TextLabel } = {}
local rowDetails: { TextLabel } = {}
local isStarted = false
local isPresentationActive = false
local isXRayMode = false

local PANEL_COLOR = Color3.fromRGB(12, 24, 34)
local ACCENT_COLOR = Color3.fromRGB(115, 205, 235)
local TEXT_COLOR = Color3.fromRGB(190, 225, 238)
local MUTED_COLOR = Color3.fromRGB(115, 157, 174)

local function createLabel(parent: Instance, name: string, size: UDim2, position: UDim2, textSize: number): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.Size = size
	label.Position = position
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.Code
	label.TextSize = textSize
	label.TextColor3 = TEXT_COLOR
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.Parent = parent
	return label
end

local function buildGui(parentLayer: Frame): boolean
	local panel = Instance.new("Frame")
	panel.Name = "XRayEncounterPanel"
	panel.AnchorPoint = Vector2.new(0, 0)
	panel.Position = UDim2.fromOffset(18, 108)
	panel.Size = UDim2.fromOffset(PANEL_WIDTH, 28 + ROW_HEIGHT * MAX_VISIBLE_RECORDS)
	panel.BackgroundColor3 = PANEL_COLOR
	panel.BackgroundTransparency = 0.2
	panel.BorderSizePixel = 0
	panel.Visible = false
	panel.Parent = parentLayer
	root = panel
	LifecycleManager.TrackInstance(panel, SCOPE)

	local stroke = Instance.new("UIStroke")
	stroke.Color = ACCENT_COLOR
	stroke.Transparency = 0.55
	stroke.Thickness = 1
	stroke.Parent = panel

	local title = createLabel(panel, "Header", UDim2.new(1, -18, 0, 22), UDim2.fromOffset(9, 3), 12)
	title.Text = "SESSION ENCOUNTERS"

	local noRecords = createLabel(panel, "EmptyState", UDim2.new(1, -18, 0, 24), UDim2.fromOffset(9, 25), 11)
	noRecords.Text = "NO MATCHING SCANS IN VIEW"
	noRecords.TextColor3 = MUTED_COLOR

	local newRows: { Frame } = {}
	local newNames: { TextLabel } = {}
	local newDetails: { TextLabel } = {}

	for index = 1, MAX_VISIBLE_RECORDS do
		local row = Instance.new("Frame")
		row.Name = "EncounterRow" .. tostring(index)
		row.Size = UDim2.new(1, -16, 0, ROW_HEIGHT - 2)
		row.Position = UDim2.fromOffset(8, 25 + (index - 1) * ROW_HEIGHT)
		row.BackgroundTransparency = 1
		row.Visible = false
		row.Parent = panel

		local divider = Instance.new("Frame")
		divider.Name = "Divider"
		divider.Size = UDim2.new(1, 0, 0, 1)
		divider.Position = UDim2.new(0, 0, 1, -1)
		divider.BackgroundColor3 = ACCENT_COLOR
		divider.BackgroundTransparency = 0.82
		divider.BorderSizePixel = 0
		divider.Parent = row

		local nameLabel = createLabel(row, "TargetName", UDim2.new(1, 0, 0, 18), UDim2.fromOffset(0, 0), 12)
		nameLabel.TextColor3 = ACCENT_COLOR
		local detailLabel = createLabel(row, "Observation", UDim2.new(1, 0, 0, 18), UDim2.fromOffset(0, 17), 10)
		detailLabel.TextColor3 = MUTED_COLOR

		table.insert(newRows, row)
		table.insert(newNames, nameLabel)
		table.insert(newDetails, detailLabel)
	end

	emptyLabel = noRecords
	rows = newRows
	rowNames = newNames
	rowDetails = newDetails
	return true
end

local function formatAge(timestamp: number): string
	local elapsed = math.max(0, os.time() - timestamp)
	if elapsed < 60 then
		return tostring(elapsed) .. "S AGO"
	elseif elapsed < 3600 then
		return tostring(math.floor(elapsed / 60)) .. "M AGO"
	elseif elapsed < 86400 then
		return tostring(math.floor(elapsed / 3600)) .. "H AGO"
	end
	return tostring(math.floor(elapsed / 86400)) .. "D AGO"
end

local function formatHealth(record: EncounterRecord): string
	local observation = record.latestObservation
	local health = observation.health
	local maxHealth = observation.maxHealth

	if health.status == "AVAILABLE" and maxHealth.status == "AVAILABLE"
		and type(health.value) == "number" and type(maxHealth.value) == "number" then
		return string.format(
			"HEALTH AT SCAN  %d / %d",
			math.floor(health.value + 0.5),
			math.floor(maxHealth.value + 0.5)
		)
	elseif health.status == "UNAVAILABLE" then
		return "HEALTH UNAVAILABLE AT SCAN"
	end

	return "HEALTH UNKNOWN AT SCAN"
end

local function updatePanel(): ()
	local panel = root
	if not panel or panel.Parent == nil then
		return
	end

	local active = isStarted and isPresentationActive and isXRayMode
	panel.Visible = active
	if not active then
		return
	end

	local camera = Workspace.CurrentCamera
	local candidates = if camera then TargetDetector.GetAllCandidates(camera) else {}
	local matches: { { record: EncounterRecord, distance: number } } = {}
	local seen: { [string]: boolean } = {}

	for _, candidate in ipairs(candidates) do
		if ModeEligibilityFilter.Evaluate(candidate, "X_RAY") == "ELIGIBLE" then
			local key = candidate.targetKey
			if key and not seen[key] then
				seen[key] = true
				local record = EncounterRecordStore.GetRecord(key)
				if record then
					table.insert(matches, { record = record, distance = candidate.distanceStuds })
				end
			end
		end
	end

	table.sort(matches, function(a, b)
		return a.distance < b.distance
	end)

	local visibleCount = math.min(#matches, MAX_VISIBLE_RECORDS)
	if emptyLabel then
		emptyLabel.Visible = visibleCount == 0
	end

	for index = 1, MAX_VISIBLE_RECORDS do
		local item = matches[index]
		local row = rows[index]
		local nameLabel = rowNames[index]
		local detailLabel = rowDetails[index]

		if item then
			local record = item.record
			row.Visible = true
			nameLabel.Text = string.upper(record.displayName)
			detailLabel.Text = formatHealth(record) .. "  |  " .. formatAge(record.latestObservation.observedAtUnix)
		else
			row.Visible = false
			nameLabel.Text = ""
			detailLabel.Text = ""
		end
	end
end

function XRayEncounterController.Start(): boolean
	if isStarted then
		return false
	end

	local parentLayer = VisorPresentationManager.GetLayer("HUD")
	if not parentLayer then
		return false
	end

	local ok, mounted = pcall(buildGui, parentLayer)
	if not ok or not mounted then
		local failedRoot = root
		root = nil
		if failedRoot then
			failedRoot:Destroy()
		end
		return false
	end

	isStarted = true
	isXRayMode = VisorShell.GetMode() == "X_RAY"
	updatePanel()
	return true
end

function XRayEncounterController.SetPresentationActive(active: boolean): ()
	isPresentationActive = active
	updatePanel()
end

function XRayEncounterController.OnModeChanged(newMode: VisorShell.ScanModeName, _previousMode: VisorShell.ScanModeName): ()
	isXRayMode = newMode == "X_RAY"
	updatePanel()
end

function XRayEncounterController.Update(_deltaTime: number): ()
	if isStarted and isPresentationActive and isXRayMode then
		updatePanel()
	end
end

function XRayEncounterController.Stop(): ()
	isPresentationActive = false
	if root then
		root.Visible = false
	end
end

function XRayEncounterController.Destroy(): ()
	XRayEncounterController.Stop()
	local panel = root
	root = nil
	emptyLabel = nil
	table.clear(rows)
	table.clear(rowNames)
	table.clear(rowDetails)
	isStarted = false
	isXRayMode = false
	if panel then
		panel:Destroy()
	end
end

return XRayEncounterController
