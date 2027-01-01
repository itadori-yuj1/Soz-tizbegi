-- Таблички столов («0/2», «0/4») на стороне клиента. Текст пишет сервер (TableService), здесь только показ:
--   * табличка не вырастает больше MAX_SHARE ширины экрана, когда стол рядом;
--   * если табличка задела край экрана, полосу Roblox или плитки лобби, она сдвигается внутрь целиком;
--   * плашки у табличек нет, поэтому дальняя скрывается, пока её цифры попадают на цифры ближней;
--   * во время партии таблички скрыты: они рисуются поверх сцены и закрывали бы букву хода;
--   * над столом, где идёт партия, табличка выше обычной: верх занимает бабл хода (TableBubble).
-- Свойства меняются только локально: сервер и сам плейс этих изменений не видят.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Trove = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Trove"))

local TableSigns = {}

local TAG_TABLE = "LobbyTable"
local MAX_SHARE = 0.3
local MARGIN = 8
local TEXT_ASPECT = 1.7 -- ширина цифр «0/4» относительно высоты таблички
local BUBBLE_GROW = 1.8 -- во столько раз больше табличка с баблом
local BUBBLE_PART = 0.58 -- какую часть её высоты занимает бабл, остальное — надпись стола
local BUBBLE_ASPECT = 4.6 -- ширина бабла / высота. Своя: пропорция таблички меняется с расстоянием
local BUBBLE_MIN = 0.6 -- сильнее бабл не уменьшаем
local LABEL_ASPECT = 3.6 -- ширина надписи «2/2 · Ө» или «Жаттығу» относительно её высоты
local GAP = 2 -- px между баблом и ником
-- Где Roblox рисует ник: центр над серединой головы (стады и px), высота и ширина буквы в px
local NAME_STUDS, NAME_PX, NAME_H, NAME_CHAR = 2, 5, 18, 9
local NAME_DISTANCE = 14 -- от стола до головы, стады: дальше это уже не сидящие за ним
local STREAK_TOP, STREAK_PX = 3.9, 18 -- верх огонька серии над серединой головы (StreakBadges): стады и px

local signs = {} -- [BillboardGui] = исходный Size
local bubbles = {} -- [BillboardGui] = { slot = Frame для бабла, label = надпись стола }
local hidden = false
-- px экрана: таблички держатся ниже полосы Roblox и правее плиток лобби
local safeTop, safeLeft = 0, 0
local stripLeft = math.huge -- правее этой точки в полосе Roblox кнопок нет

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
			bubbles[gui] = nil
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

-- Чистый расчёт: куда по высоте встаёт бабл (центр x, y, размер w, h), чтобы не закрыть names = { { x, y, w, h } }.
-- Поднимаем над ними; до top не хватает места — уменьшаем, но не сильнее BUBBLE_MIN; и так тесно — ставим под ники.
-- Возвращает y, множитель размера и удалось ли остаться сверху
function TableSigns.clear(x, y, w, h, names, top)
	local function move(from, side)
		for _ = 1, #names do
			local hit = nil
			for _, n in names do
				if math.abs(x - n.x) < (w + n.w) / 2 and math.abs(from - n.y) < (h + n.h) / 2 then
					hit = n
				end
			end
			if not hit then
				break
			end
			from = hit.y + side * ((hit.h + h) / 2 + GAP)
		end
		return from
	end
	local up = move(y, -1)
	local room = up + h / 2 - top
	if room >= h then
		return up, 1, true
	elseif room >= h * BUBBLE_MIN then
		return top + room / 2, room / h, true
	end
	return move(y, 1), 1, false
end

-- Ники (и огоньки серии) тех, кто у стола, px экрана. Свой ник Roblox не показывает
local function namesNear(cam, perStud, at)
	local names, flames = {}, {}
	local function add(character, text, streak)
		local head = character and character:FindFirstChild("Head")
		if not head or (head.Position - at).Magnitude > NAME_DISTANCE then
			return
		end
		local p = cam:WorldToViewportPoint(head.Position)
		if p.Z > 1 then
			local stud = perStud / p.Z
			local y = p.Y - NAME_STUDS * stud - NAME_PX
			table.insert(names, { x = p.X, y = y, w = utf8.len(text) * NAME_CHAR, h = NAME_H })
			if streak > 0 then
				local size = p.Y - STREAK_TOP * stud - STREAK_PX
				table.insert(flames, { x = p.X, y = (size + y) / 2, w = y - size, h = y - size })
			end
		end
	end
	for _, other in Players:GetPlayers() do
		if other ~= Players.LocalPlayer then
			add(other.Character, other.DisplayName, other:GetAttribute("Streak") or 0)
		end
	end
	local bots = workspace:FindFirstChild("SozBots")
	for _, model in bots and bots:GetChildren() or {} do
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		add(model, humanoid and humanoid.DisplayName or "", 0)
	end
	return names, flames
end

-- Табличка с баблом: p — точка таблички на экране, w, h — её размер вместе с баблом.
-- Возвращает, как fit, множитель размера и сдвиг центра таблички в px
local function placeBubble(gui, p, w, h, names, flames, viewport)
	local label = bubbles[gui].label
	local lift = h * (1 - 1 / BUBBLE_GROW) / 2 -- растёт вверх, низ остаётся над головами
	local labelH = h * (1 - BUBBLE_PART)
	local labelY = p.Y - lift + (h - labelH) / 2
	-- вплотную к столу всё это не помещается: остаётся один бабл, иначе надпись ложится на ники
	local tight = p.Y - lift - h / 2 < safeTop + MARGIN
	for _, n in names do
		tight = tight
			or math.abs(p.X - n.x) < (labelH * LABEL_ASPECT + n.w) / 2 and math.abs(labelY - n.y) < (labelH + n.h) / 2
	end
	local share = tight and BUBBLE_PART or 1
	local y = p.Y - lift - h * (1 - share) / 2 -- центр того, что видно
	local k, dx, dy = TableSigns.fit(p.X, y, w, h * share, viewport, safeTop, safeLeft)
	local bubbleW, bubbleH = h * BUBBLE_PART * BUBBLE_ASPECT * k, h * BUBBLE_PART * k
	local x = p.X + dx
	local from = y + dy - (h * share * k - bubbleH) / 2 -- центр бабла
	-- в полосу Roblox поднимаемся, только если иначе закрыли бы ник, и только правее её кнопок
	local top = x - bubbleW / 2 > stripLeft and GAP or safeTop + GAP
	local all = table.clone(names)
	table.move(flames, 1, #flames, #all + 1, all)
	local to, k2, above = TableSigns.clear(x, from, bubbleW, bubbleH, all, top)
	if not above and #flames > 0 then
		to, k2 = TableSigns.clear(x, from, bubbleW, bubbleH, names, top) -- тесно: ник важнее огонька
	end
	local showLabel = not tight and to == from -- сдвинутый бабл увёл бы надпись на ник
	if label.Visible ~= showLabel then
		label.Visible = showLabel
	end
	k *= k2
	return k, dx, to + h * k * (1 - BUBBLE_PART) / 2 - p.Y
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
			bubbles[gui] = nil
			continue
		end
		local p = cam:WorldToViewportPoint(part.Position)
		if p.Z > 1 and (gui.MaxDistance <= 0 or p.Z <= gui.MaxDistance) then
			local grow = bubbles[gui] and BUBBLE_GROW or 1
			local w = (base.X.Scale * perStud / p.Z + base.X.Offset) * grow
			local h = (base.Y.Scale * perStud / p.Z + base.Y.Offset) * grow
			local k, dx, dy
			if grow == 1 then
				k, dx, dy = TableSigns.fit(p.X, p.Y, w, h, viewport, safeTop, safeLeft)
			else
				local names, flames = namesNear(cam, perStud, part.Position)
				k, dx, dy = placeBubble(gui, p, w, h, names, flames, viewport)
			end
			local size = UDim2.new(
				base.X.Scale * k * grow,
				base.X.Offset * k * grow,
				base.Y.Scale * k * grow,
				base.Y.Offset * k * grow
			)
			local offset = Vector2.new(dx / (w * k), -dy / (h * k))
			if gui.Size ~= size then
				gui.Size = size
			end
			if gui.SizeOffset ~= offset then
				gui.SizeOffset = offset
			end
			table.insert(shown, gui)
			local textW = grow > 1 and w or math.min(w, h * TEXT_ASPECT)
			table.insert(rects, { x = p.X + dx, y = p.Y + dy, w = textW * k, h = h * k, z = p.Z })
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

local function signOf(id)
	for _, model in CollectionService:GetTagged(TAG_TABLE) do
		if model:GetAttribute("TableId") == id then
			for gui in signs do
				if gui:IsDescendantOf(model) then
					return gui
				end
			end
		end
	end
	return nil
end

-- Место для бабла на табличке стола: рамка и её пропорция. nil, если стол сейчас не загружен
function TableSigns.openBubble(id)
	local gui = signOf(id)
	local label = gui and gui:FindFirstChildWhichIsA("TextLabel")
	if not label then
		return nil
	end
	local slot = bubbles[gui] and bubbles[gui].slot
	if not slot or not slot.Parent then
		slot = Instance.new("Frame")
		slot.Name = "BubbleSlot"
		slot.BackgroundTransparency = 1
		slot.AnchorPoint = Vector2.new(0.5, 0)
		slot.Position = UDim2.fromScale(0.5, 0)
		slot.Size = UDim2.fromScale(1, BUBBLE_PART)
		local aspect = Instance.new("UIAspectRatioConstraint")
		aspect.AspectRatio = BUBBLE_ASPECT
		aspect.AspectType = Enum.AspectType.ScaleWithParentSize
		aspect.DominantAxis = Enum.DominantAxis.Height
		aspect.Parent = slot
		slot.Parent = gui
		bubbles[gui] = { slot = slot, label = label }
		label.Position = UDim2.fromScale(0, BUBBLE_PART)
		label.Size = UDim2.fromScale(1, 1 - BUBBLE_PART)
	end
	return slot, BUBBLE_ASPECT
end

-- Партия за столом закончилась: табличка снова обычная
function TableSigns.closeBubble(id)
	local gui = signOf(id)
	if gui and bubbles[gui] then
		local label = bubbles[gui].label
		bubbles[gui].slot:Destroy()
		bubbles[gui] = nil
		label.Visible = true
		label.Position = UDim2.new()
		label.Size = UDim2.fromScale(1, 1)
	end
end

-- top: нижний край полосы Roblox, left: правый край плиток лобби, strip: правый край кнопок в полосе, px экрана
function TableSigns.setSafeArea(top, left, strip)
	safeTop, safeLeft, stripLeft = top, left, strip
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
