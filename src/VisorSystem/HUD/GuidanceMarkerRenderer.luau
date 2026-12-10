--!strict

local CursorGuidanceController = require(script.Parent.Parent:WaitForChild("Targeting"):WaitForChild("CursorGuidanceController"))

type GuidanceSnapshot = CursorGuidanceController.GuidanceSnapshot

local GuidanceMarkerRenderer = {}

local MAX_VISIBLE_MARKERS = 12
local MAX_EDGE_ARROWS = 4
local DIM_TRANSPARENCY = 0.58
local PRIMARY_TRANSPARENCY = 0.05

type MarkerView = { root: Frame, strokes: { Frame } }
type ArrowView = TextLabel

local markers: { MarkerView } = {}
local arrows: { ArrowView } = {}

local function makeBracket(parent: Instance, index: number): MarkerView
	local root = Instance.new("Frame")
	root.Name = "ScanTargetMarker" .. index
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromOffset(24, 24)
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Visible = false
	root.Parent = parent

	local strokes = {}
	local thickness, length = 1.5, 7
	local specs = {
		{ UDim2.fromOffset(length, thickness), UDim2.fromOffset(0, 0) },
		{ UDim2.fromOffset(thickness, length), UDim2.fromOffset(0, 0) },
		{ UDim2.fromOffset(length, thickness), UDim2.new(1, -length, 0, 0) },
		{ UDim2.fromOffset(thickness, length), UDim2.new(1, -thickness, 0, 0) },
		{ UDim2.fromOffset(length, thickness), UDim2.new(0, 0, 1, -thickness) },
		{ UDim2.fromOffset(thickness, length), UDim2.new(0, 0, 1, -length) },
		{ UDim2.fromOffset(length, thickness), UDim2.new(1, -length, 1, -thickness) },
		{ UDim2.fromOffset(thickness, length), UDim2.new(1, -thickness, 1, -length) },
	}
	for i, spec in ipairs(specs) do
		local segment = Instance.new("Frame")
		segment.Name = "Corner" .. i
		segment.Size = spec[1]
		segment.Position = spec[2]
		segment.BorderSizePixel = 0
		segment.BackgroundColor3 = Color3.fromRGB(130, 250, 220)
		segment.Parent = root
		table.insert(strokes, segment)
	end
	return { root = root, strokes = strokes }
end

function GuidanceMarkerRenderer.Create(parent: Instance)
	GuidanceMarkerRenderer.Destroy()
	for index = 1, MAX_VISIBLE_MARKERS do
		table.insert(markers, makeBracket(parent, index))
	end
	for index = 1, MAX_EDGE_ARROWS do
		local arrow = Instance.new("TextLabel")
		arrow.Name = "ScanTargetEdgeArrow" .. index
		arrow.BackgroundTransparency = 1
		arrow.Size = UDim2.fromOffset(24, 24)
		arrow.AnchorPoint = Vector2.new(0.5, 0.5)
		arrow.Font = Enum.Font.Code
		arrow.Text = "▲"
		arrow.TextSize = 18
		arrow.TextColor3 = Color3.fromRGB(130, 250, 220)
		arrow.TextStrokeTransparency = 0.65
		arrow.Visible = false
		arrow.Parent = parent
		table.insert(arrows, arrow)
	end
end

function GuidanceMarkerRenderer.Update(snapshot: GuidanceSnapshot)
	for index, view in ipairs(markers) do
		local item = snapshot.markers[index]
		if item and item.model:IsDescendantOf(workspace) then
			local primary = item.isPrimary
			local size = if primary then 38 else 24
			view.root.Size = UDim2.fromOffset(size, size)
			view.root.Position = UDim2.fromOffset(item.position.X, item.position.Y)
			view.root.Visible = true
			for _, segment in ipairs(view.strokes) do
				segment.BackgroundTransparency = if primary then PRIMARY_TRANSPARENCY else DIM_TRANSPARENCY
				segment.BackgroundColor3 = if primary
					then Color3.fromRGB(130, 250, 220)
					else Color3.fromRGB(165, 205, 205)
			end
		else
			view.root.Visible = false
		end
	end

	for index, arrow in ipairs(arrows) do
		local item = snapshot.edgeArrows[index]
		if item and item.model:IsDescendantOf(workspace) then
			arrow.Position = UDim2.fromOffset(item.position.X, item.position.Y)
			arrow.Rotation = math.deg(item.angle)
			arrow.TextTransparency = if item.isPrimary then PRIMARY_TRANSPARENCY else DIM_TRANSPARENCY
			arrow.TextSize = if item.isPrimary then 22 else 17
			arrow.Visible = true
		else
			arrow.Visible = false
		end
	end
end

function GuidanceMarkerRenderer.Destroy()
	for _, view in ipairs(markers) do
		view.root:Destroy()
	end
	for _, arrow in ipairs(arrows) do
		arrow:Destroy()
	end
	table.clear(markers)
	table.clear(arrows)
end

return GuidanceMarkerRenderer
