-- Таблички столов («0/2», «0/4») на стороне клиента. Текст пишет сервер (TableService), здесь только показ:
--   * табличка не вырастает больше MAX_SHARE ширины экрана, когда стол рядом;
--   * если табличка задела край экрана, полосу Roblox или плитки лобби, она сдвигается внутрь целиком;
--   * плашки у табличек нет, поэтому дальняя скрывается, пока её цифры попадают на цифры ближней;
--   * во время партии таблички скрыты: они рисуются поверх сцены и закрывали бы букву хода.
-- Свойства меняются только локально: сервер и сам плейс этих изменений не видят.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Trove = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Trove"))

local TableSigns = {}

local TAG_TABLE = "LobbyTable"
local MAX_SHARE = 0.3
local MARGIN = 8
local TEXT_ASPECT = 1.7 -- ширина цифр «0/4» относительно высоты таблички

local signs = {} -- [BillboardGui] = исходный Size
local hidden = false
-- px экрана: таблички держатся ниже полосы Roblox и правее плиток лобби
local safeTop, safeLeft = 0, 0

local trove = Trove.new() -- слежение за столами, весь срок жизни контроллера
local viewTrove = Trove.new() -- покадровый расчёт: чистится на время партии
local tableTroves = {} -- [Model] = Trove стола: чистится, когда стол удалили или выгрузил стриминг

local function release(model)
	local tableTrove = tableTroves[model]
	if tableTrove then
		tableTroves[model] = nil
		tableTrove:Destroy()
	end
end

local function adopt(model)
	release(model)
	local tableTrove = Trove.new()
	tableTroves[model] = tableTrove
	local own = {} -- таблички этого стола
	tableTrove:Add(function()
		for gui in own do
			signs[gui] = nil
		end
	end)
	-- в момент репликации модель может приехать раньше таблички
	local function add(gui)
		if gui:IsA("BillboardGui") and not signs[gui] then
			-- исходный размер храним на самой табличке: стриминг может выгрузить её и вернуть уже изменённой
			if not gui:GetAttribute("BaseSize") then
				gui:SetAttribute("BaseSize", gui.Size)
			end
			signs[gui] = gui:GetAttribute("BaseSize")
			own[gui] = true
			gui.Enabled = not hidden
		end
	end
	for _, d in model:GetDescendants() do
		add(d)
	end
	tableTrove:Connect(model.DescendantAdded, add)
end

-- Чистый расчёт: центр (x, y) и размер (w, h) в px экрана -> множитель размера и сдвиг в px
function TableSigns.fit(x, y, w, h, viewport, top, left)
	local k = math.min(1, viewport.X * MAX_SHARE / w)
	w, h = w * k, h * k
	local dx, dy = 0, 0
	-- двигаем, только пока табличка хотя бы частью на экране: чужие столы к краю не липнут
	if x + w / 2 > 0 and x - w / 2 < viewport.X and y + h / 2 > 0 and y - h / 2 < viewport.Y then
		dx = math.clamp(x, left + MARGIN + w / 2, math.max(left + MARGIN + w / 2, viewport.X - MARGIN - w / 2)) - x
		dy = math.clamp(y, top + MARGIN + h / 2, math.max(top + MARGIN + h / 2, viewport.Y - MARGIN - h / 2)) - y
	end
	return k, dx, dy
end

-- Чистый расчёт: list = { { x, y, w, h, z } } (центр и размер цифр в px, z — расстояние).
-- Возвращает { [номер] = true } для табличек, которые закрыты более близкими
function TableSigns.covered(list)
	local order, out = {}, {}
	for i in list do
		order[i] = i
	end
	table.sort(order, function(a, b)
		return list[a].z < list[b].z
	end)
	for n, i in order do
		local a = list[i]
		for k = 1, n - 1 do
			local b = list[order[k]]
			if not out[order[k]] and math.abs(a.x - b.x) < (a.w + b.w) / 2 and math.abs(a.y - b.y) < (a.h + b.h) / 2 then
				out[i] = true
				break
			end
		end
	end
	return out
end

local function update()
	local cam = workspace.CurrentCamera
	local viewport = cam.ViewportSize
	local perStud = viewport.Y / (2 * math.tan(math.rad(cam.FieldOfView) / 2)) -- px на стад на расстоянии 1
	local shown, rects = {}, {}
	for gui, base in signs do
		local part = gui.Adornee or gui.Parent
		if not part or not part:IsA("BasePart") then
			signs[gui] = nil -- табличку удалили (например, выгрузил стриминг)
			continue
		end
		local p = cam:WorldToViewportPoint(part.Position)
		if p.Z > 1 and (gui.MaxDistance <= 0 or p.Z <= gui.MaxDistance) then
			local w = base.X.Scale * perStud / p.Z + base.X.Offset
			local h = base.Y.Scale * perStud / p.Z + base.Y.Offset
			local k, dx, dy = TableSigns.fit(p.X, p.Y, w, h, viewport, safeTop, safeLeft)
			local size = UDim2.new(base.X.Scale * k, base.X.Offset * k, base.Y.Scale * k, base.Y.Offset * k)
			local offset = Vector2.new(dx / (w * k), -dy / (h * k))
			if gui.Size ~= size then
				gui.Size = size
			end
			if gui.SizeOffset ~= offset then
				gui.SizeOffset = offset
			end
			table.insert(shown, gui)
			table.insert(rects, { x = p.X + dx, y = p.Y + dy, w = math.min(w, h * TEXT_ASPECT) * k, h = h * k, z = p.Z })
		end
	end
	local covered = TableSigns.covered(rects)
	for i, gui in shown do
		local visible = not covered[i]
		if gui.Enabled ~= visible then
			gui.Enabled = visible
		end
	end
end

local function refreshView()
	viewTrove:Clean()
	if not hidden then
		viewTrove:Connect(RunService.RenderStepped, update)
	end
end

function TableSigns.start()
	for _, model in CollectionService:GetTagged(TAG_TABLE) do
		adopt(model)
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(TAG_TABLE), adopt)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(TAG_TABLE), release)
	refreshView()
end

-- Снять контроллер целиком: все подключения отключаются, таблички остаются как есть
function TableSigns.destroy()
	viewTrove:Destroy()
	trove:Destroy()
	for model in tableTroves do
		release(model)
	end
end

-- top: нижний край полосы Roblox, left: правый край плиток лобби, px экрана
function TableSigns.setSafeArea(top, left)
	safeTop, safeLeft = top, left
end

-- Вызывается при каждой смене экрана, в том числе в начале и в конце партии
function TableSigns.setHidden(value)
	if hidden == value then
		return
	end
	hidden = value
	refreshView()
	for gui in signs do
		gui.Enabled = not value
	end
end

return TableSigns
