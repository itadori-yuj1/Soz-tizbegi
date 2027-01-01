-- Бабл хода над столом. Сервер (TableBubbles) рассылает всем: чей ход, сколько букв набрано,
-- какое слово отправлено и принято ли оно. Здесь только показ:
--   * в лобби бабл стоит над табличкой стола, внутри неё же: размер, сдвиг от края экрана,
--     скрытие за ближним столом и стриминг считает TableSigns;
--   * за своим столом таблички скрыты, поэтому бабл стоит сбоку от головы того, чей ход:
--     лицо, имена и верхний ряд остаются открытыми. В свой ход его нет: слово и так в поле ввода;
--   * слово держится Config.BUBBLE_WORD_TIME / BUBBLE_ERROR_TIME и плавно исчезает. Если следующий
--     ход начался раньше, «...» появится, когда слово отвисит своё.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Rules = require(Shared:WaitForChild("KazakhRules"))
local Trove = require(Shared:WaitForChild("Trove"))
local StudKit = require(script.Parent.StudKit)
local TableSigns = require(script.Parent.TableSigns)

local TableBubble = {}

local make = StudKit.make
local WHITE = Color3.new(1, 1, 1)
local INK = Color3.fromRGB(24, 28, 36)
local OK, BAD = Color3.fromRGB(70, 196, 84), Color3.fromRGB(232, 62, 74)
local FADE = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local POP = TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local HOP = TweenInfo.new(0.32, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
local TILE_MAX = 0.86 -- высота плитки в долях высоты бабла
local GAP = 1.08 -- шаг плиток
local TILT = 4 -- плитки чуть наклонены через одну, градусы

-- Бабл у головы за своим столом, px холста. На ПК крупнее: там и голова больше
local OWN_W, OWN_H = 250, 44
local OWN_WIDE = 1.5
local OWN_SIDE = 1.5 -- от центра головы, стады

local player = Players.LocalPlayer
local playerGui = nil
local scale = 1
local inMatch = false
local tables = {} -- [id] = { last, holdUntil, view, host, hold = Trove }

-- ===== рисунок =====

-- Бабл внутри parent с пропорцией aspect (ширина / высота). Размеры в долях: parent растёт и сжимается.
-- align: 0 — от левого края, 0.5 — по центру
function TableBubble.view(parent, aspect, align)
	local trove = Trove.new()
	local root = trove:Add(make("Frame", { Name = "Bubble", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, parent))
	local stage = trove:Extend() -- то, что показано сейчас
	local counter = nil
	local view = { root = root }

	-- группа шириной w (в высотах бабла), появляется с лёгким «прыжком»
	local function group(w)
		stage:Clean()
		counter = nil
		local g = stage:Add(make("Frame", {
			Name = "Group",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(align, 0.5),
			Position = UDim2.fromScale(align, 0.5),
			Size = UDim2.fromScale(w / aspect, 1),
		}, root))
		local pop = make("UIScale", { Name = "Pop", Scale = 0.7 }, g)
		local tween = stage:Add(TweenService:Create(pop, POP, { Scale = 1 }), "Cancel")
		tween:Play()
		return g
	end

	local function tile(g, x, w, h, groupW, color)
		local t = make("Frame", {
			Name = "Tile",
			BackgroundColor3 = color,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(x / groupW, 0.5),
			Size = UDim2.fromScale(w / groupW, h),
		}, g)
		make("UICorner", { CornerRadius = UDim.new(0.2, 0) }, t)
		StudKit.stroke(t, INK, 1.5)
		return t
	end

	-- «...» и, когда буквы уже есть, их число
	function view.typing(n)
		if counter and n > 0 then
			counter.Text = ("%d әріп"):format(n)
			return
		end
		local h = 0.62
		local pillW, textW = h * 1.9, n > 0 and 1.9 or 0
		local w = pillW + textW
		local g = group(w)
		local pill = tile(g, 0, pillW, h, w, WHITE)
		for i = 1, 3 do
			local x = 0.5 + (i - 2) * 0.26
			local dot = make("Frame", {
				Name = "Dot",
				BackgroundColor3 = INK,
				BorderSizePixel = 0,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(x, 0.6),
				Size = UDim2.fromScale(0.24 / 1.9, 0.24),
			}, pill)
			make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, dot)
			local hop = stage:Add(TweenService:Create(dot, HOP, { Position = UDim2.fromScale(x, 0.36) }), "Cancel")
			stage:Add(task.delay((i - 1) * 0.14, hop.Play, hop))
		end
		if n > 0 then
			counter = StudKit.text(g, {
				Name = "Count",
				Text = ("%d әріп"):format(n),
				Max = 60,
				AlignX = Enum.TextXAlignment.Left,
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.fromScale((pillW + 0.14) / w, 0.5),
				Size = UDim2.fromScale((textW - 0.14) / w, 0.56),
			})
		end
	end

	-- word = nil: сервер не показал буквы (не прошли фильтр), тогда точки по числу n
	function view.word(word, ok, n)
		local letters = word and Rules.chars(Rules.upper(word)) or table.create(math.max(n, 1), "•")
		local h = math.min(TILE_MAX, (aspect - 0.1) / (#letters * GAP))
		local w = #letters * h * GAP
		local g = group(w)
		for i, letter in letters do
			local t = tile(g, (i - 1) * h * GAP + h * (GAP - 1) / 2, h, h, w, ok and OK or BAD)
			t.Rotation = i % 2 == 0 and TILT or -TILT
			StudKit.text(t, {
				Name = "Letter",
				Text = letter,
				Stroke = INK,
				Thickness = 1.5,
				Max = 80,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(0.9, 0.84),
			})
		end
	end

	-- Плавно гасим всё, что есть на экране
	function view.fade()
		counter = nil
		for _, d in root:GetDescendants() do
			local goal = d:IsA("TextLabel") and { TextTransparency = 1 }
				or d:IsA("UIStroke") and { Transparency = 1 }
				or d:IsA("Frame") and d.BackgroundTransparency < 1 and { BackgroundTransparency = 1 }
			if goal then
				stage:Add(TweenService:Create(d, FADE, goal), "Cancel"):Play()
			end
		end
		stage:Add(task.delay(FADE.Time, function()
			stage:Clean()
		end))
	end

	function view.alive()
		return root:IsDescendantOf(game)
	end

	function view.destroy()
		trove:Destroy()
	end

	return view
end

-- ===== место =====

-- Голова того, чей ход: игрок по UserId, иначе ближайший к нам бот
local function headOf(who)
	if who then
		local p = Players:GetPlayerByUserId(who)
		return p and p.Character and p.Character:FindFirstChild("Head")
	end
	local me = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local folder = workspace:FindFirstChild("SozBots")
	local best, bestDistance = nil, 20
	for _, model in me and folder and folder:GetChildren() or {} do
		local head = model:FindFirstChild("Head")
		local distance = head and (head.Position - me.Position).Magnitude
		if distance and distance < bestDistance then
			best, bestDistance = head, distance
		end
	end
	return best
end

local function dropView(t)
	if t.view then
		t.view.destroy()
		t.view = nil
	end
	if t.gui then
		t.gui:Destroy()
		t.gui = nil
	end
end

-- Где сейчас рисовать бабл этого стола. nil — нигде: своя очередь ходить, чужая партия или стол не догружен
local function viewFor(id, t)
	if inMatch then
		local head = player:GetAttribute("TableId") == id and t.last.who ~= player.UserId and headOf(t.last.who)
		if not head then
			dropView(t)
			return nil
		end
		if not t.gui then
			dropView(t)
			t.gui = make("BillboardGui", {
				Name = "TableBubble",
				ResetOnSpawn = false,
				AlwaysOnTop = true,
				LightInfluence = 0,
				Size = UDim2.fromOffset(OWN_W * scale, OWN_H * scale),
				StudsOffset = Vector3.new(OWN_SIDE, 0.4, 0),
				SizeOffset = Vector2.new(0.5, 0),
			}, playerGui)
			t.view = TableBubble.view(t.gui, OWN_W / OWN_H, 0)
		end
		t.gui.Adornee = head
		return t.view
	end
	if t.gui or t.view and not t.view.alive() then
		dropView(t)
	end
	if not t.view then
		local host, aspect = TableSigns.openBubble(id)
		t.view = host and TableBubble.view(host, aspect, 0.5)
	end
	return t.view
end

-- ===== состояние =====

local function showTyping(id, t)
	local view = viewFor(id, t)
	if view then
		view.typing(t.last.n or 0)
	end
end

local function apply(p)
	local id = p.id
	local t = tables[id]
	if not t then
		t = { holdUntil = 0, hold = Trove.new() }
		tables[id] = t
	end
	local before = t.last
	t.last = p
	if p.state == "none" then
		t.hold:Clean()
		t.holdUntil = 0
		dropView(t)
		TableSigns.closeBubble(id)
	elseif p.state == "pause" then
		t.hold:Clean()
		t.holdUntil = 0
		if t.view then
			t.view.fade()
		end
	elseif p.state == "typing" then
		local passed = before and before.who ~= p.who
		if passed and inMatch then
			-- за своим столом камера уже ушла к следующему игроку, слово осталось в верхнем ряду HUD
			-- или было своим и бабла не занимало
			t.hold:Clean()
			t.holdUntil = 0
		end
		if os.clock() >= t.holdUntil then
			if passed then
				dropView(t) -- ход перешёл: бабл переезжает к другому игроку
			end
			showTyping(id, t)
		end
	else
		local time = p.ok and Config.BUBBLE_WORD_TIME or Config.BUBBLE_ERROR_TIME
		t.hold:Clean()
		t.holdUntil = os.clock() + time
		local view = viewFor(id, t)
		if view then
			view.word(p.word, p.ok, p.n or 1)
		end
		t.hold:Add(task.delay(time, function()
			t.holdUntil = 0
			if t.last.state == "typing" then
				dropView(t)
				showTyping(id, t)
			elseif t.view then
				t.view.fade()
			end
		end))
	end
end

-- Партия началась или закончилась: бабл своего стола переезжает к голове соперника и обратно к табличке
function TableBubble.setInMatch(value)
	if inMatch == value then
		return
	end
	inMatch = value
	for id, t in tables do
		dropView(t)
		if t.last.state == "typing" and os.clock() >= t.holdUntil then
			showTyping(id, t)
		end
	end
end

function TableBubble.layout(m)
	scale = m.scale * (m.compact and 1 or OWN_WIDE)
	for _, t in tables do
		if t.gui then
			t.gui.Size = UDim2.fromOffset(OWN_W * scale, OWN_H * scale)
		end
	end
end

-- ===== свой набор =====

-- Отправляем только число букв и не чаще Config.TYPING_INTERVAL. Последнее число уходит всегда.
local typingRemote = nil
local typed = { turn = nil, n = 0, sent = 0, at = -math.huge, waiting = false }
function TableBubble.typed(turnId, n)
	if turnId ~= typed.turn then
		typed.turn, typed.sent = turnId, 0
	end
	typed.n = n
	if not turnId or typed.waiting or n == typed.sent then
		return
	end
	typed.waiting = true
	task.delay(math.max(typed.at + Config.TYPING_INTERVAL - os.clock(), 0), function()
		typed.waiting = false
		if typed.turn and typed.n ~= typed.sent then
			typed.sent, typed.at = typed.n, os.clock()
			typingRemote:FireServer(typed.turn, typed.n)
		end
	end)
end

-- remotes: { bubble, typing }
function TableBubble.start(gui, remotes)
	playerGui = gui
	typingRemote = remotes.typing
	remotes.bubble.OnClientEvent:Connect(apply)
end

return TableBubble
