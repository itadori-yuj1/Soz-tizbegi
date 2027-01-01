-- Лобби со столами. Столы стоят в плейсе (Workspace.Lobby) и помечены тегами CollectionService:
--   * модель стола: тег LobbyTable, атрибут Mode (режим, пока только "chain" и ни на что не влияет);
--   * каждый Seat стола: тег SeatSlot, атрибут Slot (номер места, 1..N). Число мест = число таких Seat;
--   * центр стола (для камеры) = pivot модели, он должен быть на уровне пола.
-- Если в Workspace нет ни одного LobbyTable, столы строятся кодом по Config.LOBBY_LAYOUT
-- в Workspace.SozLobby. Работает только один из двух путей, поэтому дублей не бывает.
--
-- Правила старта: >= 2 игроков за столом -> отсчёт (3 с, если стол полный; иначе 8 с).
-- Любое изменение состава перезапускает отсчёт. Во время партии пустые места закрыты.
--
-- «Жаттығу»: seatForPractice сажает игрока за свободный стол и закрывает остальные места.
-- Если игрок уже сидит за столом один («Ботпен ойнау»), партия идёт за этим же столом без пересадки.
-- Напротив садится персонаж бота (BotCharacter). Сама партия принадлежит Main, стол её не видит
-- (tbl.game = nil). После партии игрок остаётся за столом до «Қайта ойнау» / «Лобби», но не дольше
-- END_HOLD. Стол освобождается, как только игрок встал: «Лобби», «Шығу», смерть или выход из игры.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Rules = require(ReplicatedStorage.Shared:WaitForChild("KazakhRules"))
local TableGame = require(script.Parent.TableGame)
local DataService = require(script.Parent.DataService)
local MatchTiers = require(script.Parent.MatchTiers)
local BotCharacter = require(script.Parent.BotCharacter)
local TableBubbles = require(script.Parent.TableBubbles)

local TAG_TABLE = "LobbyTable"
local TAG_SEAT = "SeatSlot"

-- Куда ставить игрока, который встал со стула (см. exitCFrame)
local EXIT_DISTANCE = 3.5 -- от стула: дальше спинки и дальше касания Seat
local EXIT_CHECKS = 4 -- сколько раз проверить, что игрок не остался на стуле (раз в 0.25 с)
local EXIT_ANGLES = { 0, 45, -45, 90, -90 } -- 0 = прямо от стола, за спинку; остальные запасные
local PRACTICE_SIT_TIMEOUT = 1.5 -- сколько ждём, что движок посадит игрока на стул тренировки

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

-- Свободное место рядом со стулом: под ним неподвижный пол примерно на уровне стула,
-- а в рост персонажа нет ничего твёрдого. nil, если такого места нет.
local function exitCFrame(seat, center, hum, root)
	local flat = Vector3.new(1, 0, 1)
	local away = (seat.Position - center) * flat
	away = away.Magnitude > 0.1 and away.Unit or -seat.CFrame.LookVector

	-- высота центра HumanoidRootPart над полом (у R6 HipHeight = 0, ноги считаем отдельно)
	local height = hum.HipHeight + root.Size.Y / 2
	local leg = hum.RigType == Enum.HumanoidRigType.R6 and hum.Parent:FindFirstChild("Left Leg")
	if leg then
		height += leg.Size.Y
	end

	local ray = RaycastParams.new()
	ray.FilterDescendantsInstances = { hum.Parent }
	ray.RespectCanCollide = true
	local overlap = OverlapParams.new()
	overlap.FilterDescendantsInstances = { hum.Parent }
	overlap.RespectCanCollide = true
	overlap.MaxParts = 1
	local body = Vector3.new(3, height + 1.5, 3)

	for _, angle in EXIT_ANGLES do
		local spot = seat.Position + CFrame.Angles(0, math.rad(angle), 0) * away * EXIT_DISTANCE
		local floor = workspace:Raycast(spot + Vector3.new(0, 4, 0), Vector3.new(0, -10, 0), ray)
		if floor and floor.Instance.Anchored and floor.Normal.Y > 0.7 and floor.Position.Y < seat.Position.Y + 1 then
			local feet = floor.Position + Vector3.new(0, 0.3, 0) -- зазор, чтобы сам пол не считался помехой
			if #workspace:GetPartBoundsInBox(CFrame.new(feet + Vector3.new(0, body.Y / 2, 0)), body, overlap) == 0 then
				local pos = floor.Position + Vector3.new(0, height + 0.1, 0)
				return CFrame.lookAt(pos, Vector3.new(center.X, pos.Y, center.Z))
			end
		end
	end
	return nil
end

function TableService.new(dict, remote, gameOf, bubbleRemote)
	local self = setmetatable({
		dict = dict,
		remote = remote,
		bubbleRemote = bubbleRemote, -- бабл хода над столом, для всех клиентов
		gameOf = gameOf, -- общий реестр [Player] = TableGame (его ведёт и Main)
		seatedAt = {}, -- [Player] = tbl
		practiceSeat = setmetatable({}, { __mode = "k" }), -- [Player] = стул прошлой тренировки
		tables = {},
	}, TableService)
	self:_build()
	Players.PlayerAdded:Connect(function(player)
		for _, tbl in self.tables do
			tbl.bubble:replay(player)
		end
	end)
	task.spawn(BotCharacter.prepare)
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

-- ===== тренировка за столом =====

function TableService:_isFree(tbl)
	if tbl.state ~= "idle" then
		return false
	end
	for _, seat in tbl.seats do
		if tbl.seatPlayer[seat] or seat.Occupant then
			return false
		end
	end
	return true
end

-- Ближайший к точке свободный стол. nil, если свободных осталось слишком мало (PRACTICE_KEEP_FREE).
function TableService:_freeTableFor(position)
	local best, bestDistance
	local free = 0
	for _, tbl in self.tables do
		if self:_isFree(tbl) then
			free += 1
			local distance = (tbl.center - position).Magnitude
			if not best or distance < bestDistance then
				best, bestDistance = tbl, distance
			end
		end
	end
	return free > Config.PRACTICE_KEEP_FREE and best or nil
end

-- Игрок сидит за столом один, партии и отсчёта нет: отсюда можно начать партию с ботом
function TableService:isWaitingAlone(player)
	local tbl = self.seatedAt[player]
	return tbl ~= nil and tbl.state == "idle" and not tbl.practice and #self:_seated(tbl) == 1
end

-- Держит стол за игроком: остальные места закрыты
function TableService:_reserve(tbl, seat, player)
	tbl.practice = player
	tbl.state = "playing"
	tbl.token += 1
	for _, s in tbl.seats do
		s.Disabled = s ~= seat
	end
	self.practiceSeat[player] = seat
	self:_updateSign(tbl)
end

-- Сажает бота напротив игрока. Возвращает { center, botSeat } или nil, если игрок за это время встал
function TableService:_seatBot(tbl, seat, player, hum)
	setJumpLocked(hum, true)

	local botSeat = seat
	for _, s in tbl.seats do
		if (s.Position - seat.Position).Magnitude > (botSeat.Position - seat.Position).Magnitude then
			botSeat = s
		end
	end
	tbl.view = { center = tbl.center, botSeat = botSeat.Position }
	botSeat.Disabled = false -- занятый ботом стул для игроков закрыт и так
	local bot = BotCharacter.spawn(botSeat, Config.BOT_MATCH.NAME, player.Character)
	if tbl.practice ~= player then
		if bot then
			bot:Destroy() -- пока собирали бота, игрок встал
		end
		return nil
	end
	tbl.bot = bot
	botSeat.Disabled = bot == nil
	return tbl.view
end

-- Переносит игрока на стул свободного стола и держит стол за ним. Ждёт посадки (до PRACTICE_SIT_TIMEOUT).
-- Кто уже ждёт за столом один, остаётся на своём месте.
-- Напротив сажает бота. Возвращает { center, botSeat } для камеры или nil: тогда партия идёт без стола.
function TableService:seatForPractice(player)
	local hum = humanoidOf(player)
	local root = hum and hum.RootPart
	if not root or hum.Health <= 0 then
		return nil
	end
	if self:isWaitingAlone(player) then
		local own = self.seatedAt[player]
		for _, s in own.seats do
			if own.seatPlayer[s] == player then
				self:_reserve(own, s, player)
				return self:_seatBot(own, s, player, hum)
			end
		end
	end
	if hum.SeatPart then
		return nil
	end
	for _, tbl in self.tables do
		if tbl.practice == player then
			return nil -- прошлая посадка ещё не закончилась
		end
	end
	local tbl = self:_freeTableFor(root.Position)
	if not tbl then
		return nil
	end

	-- На только что оставленный стул движок несколько секунд не сажает: берём другой
	local seat
	for _, s in tbl.seats do
		if not s.Disabled and (not seat or seat == self.practiceSeat[player]) then
			seat = s
		end
	end
	if not seat then
		return nil
	end

	self:_reserve(tbl, seat, player)
	seat:Sit(hum)
	local deadline = os.clock() + PRACTICE_SIT_TIMEOUT
	repeat
		task.wait(0.1) -- минимум одна пауза: клиент успевает увидеть персонажа на стуле до камеры
	until tbl.seatPlayer[seat] == player or tbl.practice ~= player or os.clock() > deadline

	if tbl.seatPlayer[seat] ~= player then
		if tbl.practice == player then
			self:_endPractice(tbl)
			self:_updateSign(tbl)
		end
		return nil
	end
	return self:_seatBot(tbl, seat, player, hum)
end

-- Стол, за которым игрок сидит в тренировке (для повторной партии без пересадки), или nil
function TableService:practiceView(player)
	local tbl = self.seatedAt[player]
	if tbl and tbl.practice == player then
		tbl.token += 1 -- отменяет ожидание holdPractice
		return tbl.view
	end
	return nil
end

-- Освободить стол: поднимаем игрока, остальное сделает _onSeat
function TableService:releasePractice(player)
	local tbl = self.seatedAt[player]
	if tbl and tbl.practice == player then
		self:unseat(player)
	end
end

-- Партия закончилась: ждём решения игрока на экране результата, но стол не держим вечно
function TableService:holdPractice(player)
	local tbl = self.seatedAt[player]
	if not tbl or tbl.practice ~= player then
		return
	end
	tbl.bubble:clear()
	tbl.token += 1
	local token = tbl.token
	task.delay(Config.BOT_MATCH.END_HOLD, function()
		if tbl.token == token then
			self:releasePractice(player)
		end
	end)
end

-- Партия с ботом принадлежит Main, но её ходы видны над этим же столом
function TableService:watchPractice(player, game)
	local tbl = self.seatedAt[player]
	if tbl and tbl.practice == player then
		self:_watch(tbl, game)
	end
end

function TableService:_endPractice(tbl)
	tbl.bubble:clear()
	if tbl.bot then
		tbl.bot:Destroy()
		tbl.bot = nil
	end
	tbl.view = nil
	tbl.practice = nil
	tbl.state = "idle"
	for _, seat in tbl.seats do
		seat.Disabled = false
	end
end

-- ===== построение лобби =====

-- Вид таблички: белый полупрозрачный текст с тонкой обводкой, без плашки
local function styleSign(label)
	label.BackgroundTransparency = 1
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextTransparency = 0.25
	label.TextStrokeColor3 = Color3.fromRGB(20, 24, 30)
	label.TextStrokeTransparency = 0.6
end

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
	self:_register(#self.tables + 1, model, seats, label, center)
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

	self:_register(index, model, seats, makeSign(model, center), center)
end

-- Общая часть для готовых и сгенерированных столов: состояние стола и подписка на стулья
function TableService:_register(index, model, seats, label, center)
	model:SetAttribute("TableId", index) -- по нему клиент находит табличку стола для бабла
	local tbl = {
		index = index,
		capacity = #seats,
		seats = seats,
		seatPlayer = {}, -- [Seat] = Player
		state = "idle", -- idle | countdown | playing
		token = 0,
		game = nil,
		letter = nil, -- буква текущего хода
		label = label,
		bubble = TableBubbles.new(self.bubbleRemote, index),
		center = center,
	}
	self.tables[index] = tbl
	styleSign(label) -- и для таблички, которая уже стояла в карте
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

function TableService:_updateSign(tbl, countdown)
	local text = ("%d/%d"):format(#self:_seated(tbl), tbl.capacity)
	if tbl.practice then
		text = "Жаттығу"
	elseif tbl.state == "playing" then
		text ..= tbl.letter and " · " .. Rules.upper(tbl.letter) or ""
	elseif countdown then
		text ..= "\n" .. tostring(countdown)
	end
	tbl.label.Text = text
end

-- Игрок встал: ставим его рядом со стулом. Иначе он остаётся стоять на Seat, и через
-- несколько секунд первое же движение сажает его обратно. Стул на это время выключен.
function TableService:_standAside(tbl, seat, hum)
	-- Занятый стул выключать нельзя: движок снимет крепление, но Humanoid.SeatPart останется прежним
	local function close()
		if not seat.Occupant then
			seat.Disabled = true
		end
	end
	close()
	task.spawn(function()
		if hum then
			-- Ждём, пока движок снимет SeatWeld: двигать приваренного к стулу персонажа нельзя.
			-- Sit = false повторяем: в том же кадре, в котором игрок сел, движок его игнорирует.
			local deadline = os.clock() + 1
			while (seat.Occupant == hum or hum.SeatPart == seat) and os.clock() < deadline do
				hum.Sit = false
				task.wait()
			end
			close()

			-- Физикой персонажа владеет клиент: при задержке сети он может вернуть старую позицию,
			-- поэтому проверяем несколько раз и переставляем, только если игрок всё ещё на стуле.
			for _ = 1, EXIT_CHECKS do
				local root = hum.RootPart
				if not root or hum.Health <= 0 or hum.SeatPart or not hum:IsDescendantOf(workspace) then
					break
				end
				if ((root.Position - seat.Position) * Vector3.new(1, 0, 1)).Magnitude < 2 then
					local cf = exitCFrame(seat, tbl.center, hum, root)
					if not cf then
						break
					end
					root.CFrame = cf
					root.AssemblyLinearVelocity = Vector3.zero
				end
				task.wait(0.25)
			end
		end
		-- во время партии пустые места закрыты, их откроет onEnd
		seat.Disabled = tbl.state == "playing" and not tbl.seatPlayer[seat]
	end)
end

function TableService:_onSeat(tbl, seat)
	local old = tbl.seatPlayer[seat]
	local new = playerFromSeat(seat)
	if old == new then
		return
	end

	-- За стол нельзя: тот, кто в тренировочной партии, и тот, чей профиль ещё не загружен
	-- (иначе награда за победу молча потеряется)
	-- Стол тренировки держим за одним игроком, его партия с ботом столу не принадлежит
	local foreign
	if tbl.practice then
		foreign = tbl.practice ~= new
	else
		foreign = self.gameOf[new] ~= nil and self.gameOf[new] ~= tbl.game
	end
	if new and (foreign or not DataService.isLoaded(new)) then
		self:_standAside(tbl, seat, seat.Occupant)
		if not DataService.isLoaded(new) then
			self.remote:FireClient(new, { type = "notice", text = "Профиль жүктелуде, сәл күтіңіз" })
		end
		return
	end

	tbl.seatPlayer[seat] = new
	if old then
		self.seatedAt[old] = nil
		old:SetAttribute("TableId", nil)
		setJumpLocked(humanoidOf(old), false)
		if tbl.game and self.gameOf[old] == tbl.game then
			self:leaveGame(old)
		end
		if tbl.practice == old then
			self:_endPractice(tbl)
		end
		self.remote:FireClient(old, { type = "lobbyLeft" })
		if not new then
			self:_standAside(tbl, seat, humanoidOf(old))
		end
	end
	if new then
		self.seatedAt[new] = tbl
		new:SetAttribute("TableId", tbl.index)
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

-- Игрок уходит из своей партии (с людьми или с ботом): «X», выход из игры, встал со стула.
-- Выход из начатой партии с людьми = поражение: иначе серию побед берегли бы кнопкой «Шығу».
function TableService:leaveGame(player)
	local g = self.gameOf[player]
	if not g then
		return
	end
	if not g.bot and g.running and g.acceptedWords >= Config.MIN_WORDS_FOR_RESULT then
		-- исход уже решён, а игрок ещё не выбыл: он победил или ничья, серию не трогаем
		local decided = g.exhausted or g:_aliveCount() <= 1
		for _, seat in g.seats do
			if seat.player == player and not (seat.alive and decided) then
				DataService.recordMatch(player, false, 0)
			end
		end
	end
	g:removePlayer(player)
	self.gameOf[player] = nil -- сразу: новая тренировка не ждёт конца старой партии
end

-- Обычные правила, но первая буква ждёт, пока клиенты покажут тир
local TABLE_RULES = setmetatable({ START_DELAY = Config.START_DELAY + Config.TIER_REVEAL }, { __index = Config })

-- Ход партии над столом: на табличке буква, в бабле набор и отправленное слово
function TableService:_watch(tbl, game)
	local bubble = tbl.bubble
	tbl.letter = nil
	game.onTurn = function(letter, seat)
		tbl.letter = letter
		self:_updateSign(tbl)
		bubble:turn(seat.player)
	end
	game.onTyping = function(n)
		bubble:typing(n)
	end
	game.onWord = function(word)
		bubble:accepted(word)
	end
	game.onReject = function(player, word)
		bubble:rejected(player, word, word ~= nil and self.dict:has(word))
	end
	game.onPause = function()
		bubble:pause()
	end
end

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

	local game = TableGame.new(self.dict, seats, self.remote, TABLE_RULES)
	local matchId, tier = MatchTiers.start(players)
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
	local drawn = {} -- [seat] = true: ничья уже записана (повтор при победе отсекает MatchTiers)
	game.rewardFn = function(seat, isWinner, info)
		-- seat.player пуст, если игрок вышел из партии досрочно: награды нет.
		-- Партия не засчитана (info.short, см. Config.MIN_WORDS_FOR_RESULT): никто ничего не получает.
		if not seat.player or (info and info.short) then
			return { cash = 0 }
		end
		-- Слова закончились, а в игре осталось несколько человек: победителя нет, долларов тоже, серия прежняя
		if game:_aliveCount() ~= 1 then
			if not drawn[seat] then
				drawn[seat] = true
				DataService.recordMatch(seat.player, nil, seat.accepted)
			end
			return { cash = 0 }
		end
		local cash = MatchTiers.award(matchId, seat.player, isWinner)
		if cash then
			DataService.recordMatch(seat.player, isWinner, seat.accepted)
		end
		return { cash = cash or 0 }
	end
	game.nextIn = Config.POST_GAME_DELAY
	self:_watch(tbl, game)
	game.onEnd = function(g)
		MatchTiers.close(matchId)
		tbl.bubble:clear()
		for _, p in players do
			if self.gameOf[p] == g then
				self.gameOf[p] = nil
			end
			setJumpLocked(humanoidOf(p), false)
		end
		tbl.game = nil
		tbl.state = "idle"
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

	self:_updateSign(tbl)
	task.spawn(game.runSafe, game) -- событие start уходит сразу, тир после него
	self:_notify(tbl, { type = "tier", tier = tier.MIN, reward = tier.CASH_WIN, time = Config.TIER_REVEAL })
end

return TableService
