-- Лобби со столами. Столы стоят в плейсе (Workspace.Lobby) и помечены тегами CollectionService:
--   * модель стола: тег LobbyTable, атрибут Mode (режим, пока только "chain" и ни на что не влияет);
--   * каждый Seat стола: тег SeatSlot, атрибут Slot (номер места, 1..N). Число мест = число таких Seat;
--   * центр стола (для камеры) = pivot модели, он должен быть на уровне пола.
-- Если в Workspace нет ни одного LobbyTable, столы строятся кодом по Config.LOBBY_LAYOUT
-- в Workspace.SozLobby. Работает только один из двух путей, поэтому дублей не бывает.
--
-- Правила старта: >= 2 игроков за столом -> отсчёт (3 с, если стол полный; иначе 8 с).
-- Любое изменение состава перезапускает отсчёт. Во время партии пустые места закрыты.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local TableGame = require(script.Parent.TableGame)
local DataService = require(script.Parent.DataService)

local TAG_TABLE = "LobbyTable"
local TAG_SEAT = "SeatSlot"

local TableService = {}
TableService.__index = TableService

-- Пока идёт партия, прыжок отключён: на телефоне кнопка прыжка лежит под клавиатурой,
-- а встать со стула = выйти из матча. Выход только через «Шығу» (unseat ставит Sit = false).
local function setJumpLocked(hum, locked)
	if not hum or not hum.Parent then
		return
	end
	if locked then
		if hum:GetAttribute("SozJumpPower") == nil then
			hum:SetAttribute("SozJumpPower", hum.JumpPower)
			hum:SetAttribute("SozJumpHeight", hum.JumpHeight)
		end
		hum.JumpPower = 0
		hum.JumpHeight = 0
	else
		local p, h = hum:GetAttribute("SozJumpPower"), hum:GetAttribute("SozJumpHeight")
		if p ~= nil then
			hum.JumpPower = p
			hum.JumpHeight = h
			hum:SetAttribute("SozJumpPower", nil)
			hum:SetAttribute("SozJumpHeight", nil)
		end
	end
end

local function humanoidOf(player)
	local char = player and player.Character
	return char and char:FindFirstChildOfClass("Humanoid")
end

local function playerFromSeat(seat)
	local hum = seat.Occupant
	if not hum then
		return nil
	end
	return Players:GetPlayerFromCharacter(hum.Parent)
end

function TableService.new(dict, remote, gameOf)
	local self = setmetatable({
		dict = dict,
		remote = remote,
		gameOf = gameOf, -- общий реестр [Player] = TableGame (его ведёт и Main)
		seatedAt = {}, -- [Player] = tbl
		tables = {},
	}, TableService)
	self:_build()
	return self
end

function TableService:isSeated(player)
	return self.seatedAt[player] ~= nil
end

-- Поднять игрока со стула (кнопка «Шығу»). Остальное сделает _onSeat.
function TableService:unseat(player)
	local tbl = self.seatedAt[player]
	if not tbl then
		return
	end
	for _, seat in tbl.seats do
		if tbl.seatPlayer[seat] == player then
			local hum = seat.Occupant
			if hum then
				hum.Sit = false
			end
		end
	end
end

-- ===== построение лобби =====

-- Табличка «сидит/мест» над столом. Возвращает TextLabel.
local function makeSign(model, center)
	local signPart = Instance.new("Part")
	signPart.Name = "Sign"
	signPart.Size = Vector3.new(1, 1, 1)
	signPart.CFrame = CFrame.new(center + Vector3.new(0, 9, 0))
	signPart.Anchored = true
	signPart.Transparency = 1
	signPart.CanCollide = false
	signPart.Parent = model
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromScale(10, 3)
	gui.AlwaysOnTop = true
	gui.MaxDistance = 90
	gui.Parent = signPart
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = Color3.fromRGB(28, 28, 36)
	label.BackgroundTransparency = 0.25
	label.TextColor3 = Color3.fromRGB(255, 200, 60)
	label.Font = Enum.Font.Arimo
	label.TextScaled = true
	label.Parent = gui
	return label
end

function TableService:_build()
	local models = {}
	for _, model in CollectionService:GetTagged(TAG_TABLE) do
		if model:IsDescendantOf(workspace) then
			models[#models + 1] = model
		end
	end
	if #models > 0 then
		table.sort(models, function(a, b)
			return a.Name < b.Name
		end)
		for _, model in models do
			self:_adoptTable(model)
		end
		return
	end

	local folder = Instance.new("Folder")
	folder.Name = "SozLobby"
	folder.Parent = workspace

	for i, capacity in Config.LOBBY_LAYOUT do
		local col = (i - 1) % 3
		local row = math.floor((i - 1) / 3)
		local center = Vector3.new((col - 1) * 26, 0, -40 - row * 26)
		self:_buildTable(i, capacity, center, folder)
	end
end

-- Подключает стол, поставленный в Studio. Ничего не создаёт, кроме таблички, если её нет в модели.
function TableService:_adoptTable(model)
	if not model:IsA("Model") then
		warn(("[TableService] %s: тег %s должен стоять на Model, стол пропущен"):format(model:GetFullName(), TAG_TABLE))
		return
	end
	local seats = {}
	for _, d in model:GetDescendants() do
		if d:IsA("Seat") then
			if CollectionService:HasTag(d, TAG_SEAT) then
				seats[#seats + 1] = d
			else
				warn(("[TableService] %s: у стула нет тега %s, он не участвует в игре"):format(d:GetFullName(), TAG_SEAT))
			end
		end
	end
	if #seats < 2 then
		warn(("[TableService] %s: нужно минимум 2 места, найдено %d, стол пропущен"):format(model:GetFullName(), #seats))
		return
	end
	table.sort(seats, function(a, b)
		local sa, sb = tonumber(a:GetAttribute("Slot")) or math.huge, tonumber(b:GetAttribute("Slot")) or math.huge
		if sa ~= sb then
			return sa < sb
		end
		return a.Name < b.Name
	end)

	local center = model:GetPivot().Position
	local gui = model:FindFirstChildWhichIsA("BillboardGui", true)
	local label = gui and gui:FindFirstChildWhichIsA("TextLabel", true) or makeSign(model, center)
	self:_register(#self.tables + 1, seats, label, center)
end

function TableService:_buildTable(index, capacity, center, folder)
	local model = Instance.new("Model")
	model.Name = "Table" .. index
	model.Parent = folder

	local function part(name, size, cf, color, shape)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = cf
		p.Color = color
		p.Anchored = true
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		if shape then
			p.Shape = shape
		end
		p.Parent = model
		return p
	end

	local upright = CFrame.Angles(0, 0, math.pi / 2) -- цилиндр Roblox лежит вдоль X; ставим вертикально
	part("Top", Vector3.new(0.6, 8, 8), CFrame.new(center + Vector3.new(0, 3.3, 0)) * upright, Color3.fromRGB(139, 90, 43), Enum.PartType.Cylinder)
	part("Leg", Vector3.new(3, 1.4, 1.4), CFrame.new(center + Vector3.new(0, 1.5, 0)) * upright, Color3.fromRGB(110, 70, 30), Enum.PartType.Cylinder)

	local seats = {}
	for k = 1, capacity do
		local angle = (k - 1) / capacity * math.pi * 2
		local pos = center + Vector3.new(math.cos(angle) * 5.5, 1.2, math.sin(angle) * 5.5)
		local seat = Instance.new("Seat")
		seat.Name = "Seat" .. k
		seat.Size = Vector3.new(2.4, 0.6, 2.4)
		seat.CFrame = CFrame.lookAt(pos, Vector3.new(center.X, pos.Y, center.Z)) -- лицом к столу
		seat.Anchored = true
		seat.Color = Color3.fromRGB(180, 60, 60)
		seat.Parent = model
		seats[k] = seat
	end

	self:_register(index, seats, makeSign(model, center), center)
end

-- Общая часть для готовых и сгенерированных столов: состояние стола и подписка на стулья
function TableService:_register(index, seats, label, center)
	local tbl = {
		index = index,
		capacity = #seats,
		seats = seats,
		seatPlayer = {}, -- [Seat] = Player
		state = "idle", -- idle | countdown | playing
		token = 0,
		game = nil,
		lastWord = nil,
		label = label,
		center = center,
	}
	self.tables[index] = tbl
	self:_updateSign(tbl)

	for _, seat in seats do
		seat:GetPropertyChangedSignal("Occupant"):Connect(function()
			self:_onSeat(tbl, seat)
		end)
	end
end

-- ===== места и состав =====

function TableService:_seated(tbl)
	local out = {}
	for _, seat in tbl.seats do
		local p = tbl.seatPlayer[seat]
		if p then
			out[#out + 1] = p
		end
	end
	return out
end

function TableService:_notify(tbl, payload)
	for _, p in self:_seated(tbl) do
		self.remote:FireClient(p, payload)
	end
end

function TableService:_updateSign(tbl, countdown, word)
	if word ~= nil then
		tbl.lastWord = word
	end
	local text = ("%d/%d"):format(#self:_seated(tbl), tbl.capacity)
	if tbl.state == "playing" then
		text ..= "\n" .. (tbl.lastWord or "")
	elseif countdown then
		text ..= "\n" .. tostring(countdown)
	end
	tbl.label.Text = text
end

function TableService:_onSeat(tbl, seat)
	local old = tbl.seatPlayer[seat]
	local new = playerFromSeat(seat)
	if old == new then
		return
	end

	-- За стол нельзя: тот, кто в тренировочной партии, и тот, чей профиль ещё не загружен
	-- (иначе награда за победу молча потеряется)
	if new and ((self.gameOf[new] and self.gameOf[new] ~= tbl.game) or not DataService.isLoaded(new)) then
		local hum = seat.Occupant
		if hum then
			hum.Sit = false
		end
		if not DataService.isLoaded(new) then
			self.remote:FireClient(new, { type = "notice", text = "Профиль жүктелуде, сәл күтіңіз" })
		end
		return
	end

	tbl.seatPlayer[seat] = new
	if old then
		self.seatedAt[old] = nil
		setJumpLocked(humanoidOf(old), false)
		if tbl.game then
			tbl.game:removePlayer(old)
			-- сразу освобождаем: иначе до конца чужой партии нельзя начать тренировку
			if self.gameOf[old] == tbl.game then
				self.gameOf[old] = nil
			end
		end
		self.remote:FireClient(old, { type = "lobbyLeft" })
	end
	if new then
		self.seatedAt[new] = tbl
	end
	self:_refresh(tbl)
end

function TableService:_refresh(tbl)
	if tbl.state == "playing" then
		self:_updateSign(tbl)
		return
	end

	local n = #self:_seated(tbl)
	tbl.token += 1
	local token = tbl.token

	if n < 2 then
		tbl.state = "idle"
		self:_notify(tbl, { type = "lobby", seated = n, capacity = tbl.capacity })
		self:_updateSign(tbl)
		return
	end

	tbl.state = "countdown"
	local delay = (n == tbl.capacity) and Config.COUNTDOWN_FULL or Config.COUNTDOWN_PARTIAL
	task.spawn(function()
		for t = delay, 1, -1 do
			if tbl.token ~= token then
				return
			end
			self:_notify(tbl, { type = "lobby", seated = n, capacity = tbl.capacity, countdown = t })
			self:_updateSign(tbl, t)
			task.wait(1)
		end
		if tbl.token ~= token then
			return
		end
		self:_startGame(tbl)
	end)
end

-- ===== партия =====

function TableService:_startGame(tbl)
	local players = self:_seated(tbl)
	if #players < 2 then
		self:_refresh(tbl)
		return
	end

	local seats = {}
	for _, p in players do
		seats[#seats + 1] = { player = p, name = p.DisplayName, lives = Config.LIVES, alive = true }
	end

	local game = TableGame.new(self.dict, seats, self.remote)
	tbl.state = "playing"
	tbl.game = game
	for _, p in players do
		self.gameOf[p] = game
		setJumpLocked(humanoidOf(p), true)
	end
	for _, seat in tbl.seats do
		if not tbl.seatPlayer[seat] then
			seat.Disabled = true -- пока идёт партия, подсесть нельзя
		end
	end

	game.center = tbl.center
	game.rewardFn = function(seat, isWinner, info)
		-- seat.player пуст, если игрок вышел из партии досрочно: награды нет.
		-- Партия не засчитана (info.short, см. Config.MIN_WORDS_FOR_RESULT): никто ничего не получает.
		if not seat.player or (info and info.short) then
			return { coins = 0 }
		end
		local coins = isWinner and Config.COINS_WIN or Config.COINS_PLAY
		DataService.grantCoins(seat.player, coins)
		return { coins = coins }
	end
	game.nextIn = Config.POST_GAME_DELAY
	game.onWord = function(word)
		self:_updateSign(tbl, nil, word)
	end
	game.onEnd = function(g)
		for _, p in players do
			if self.gameOf[p] == g then
				self.gameOf[p] = nil
			end
			setJumpLocked(humanoidOf(p), false)
		end
		tbl.game = nil
		tbl.state = "idle"
		tbl.lastWord = nil
		for _, seat in tbl.seats do
			seat.Disabled = false
		end
		self:_updateSign(tbl)
		-- пауза, чтобы игроки увидели результат, затем снова отсчёт, если они остались за столом
		task.delay(Config.POST_GAME_DELAY, function()
			if tbl.state == "idle" then
				self:_refresh(tbl)
			end
		end)
	end

	self:_updateSign(tbl, nil, "")
	task.spawn(game.runSafe, game)
end

return TableService
