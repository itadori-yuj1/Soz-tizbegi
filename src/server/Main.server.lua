-- Точка входа сервера: создаёт RemoteEvent'ы, грузит словарь, запускает тренировочные партии.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Dictionary = require(script.Parent.Dictionary)
local TableGame = require(script.Parent.TableGame)
local TableService = require(script.Parent.TableService)
local DataService = require(script.Parent.DataService)
local ShopService = require(script.Parent.ShopService)
local PublicProfile = require(script.Parent.PublicProfile)
local DailyRewards = require(script.Parent.DailyRewards)
local Leaderboard = require(script.Parent.Leaderboard)
local AdminCash = require(script.Parent.AdminCash)
local AudioSettings = require(script.Parent.AudioSettings)
local Bot = require(script.Parent.BotAI)

-- Remotes
local remotes = Instance.new("Folder")
remotes.Name = "SozRemotes"
remotes.Parent = ReplicatedStorage

local function makeRemote(name, class)
	local r = Instance.new(class or "RemoteEvent")
	r.Name = name
	r.Parent = remotes
	return r
end

local tableState = makeRemote("TableState") -- сервер -> клиент
local submitWord = makeRemote("SubmitWord") -- клиент -> сервер
local joinPractice = makeRemote("JoinPractice") -- клиент -> сервер
local leaveMatch = makeRemote("LeaveMatch") -- клиент -> сервер («Шығу»)
local profileUpdate = makeRemote("ProfileUpdate") -- сервер -> клиент (доллары, паки)
local requestProfile = makeRemote("RequestProfile") -- клиент -> сервер
local requestState = makeRemote("RequestState") -- клиент -> сервер: прислать полный снимок партии
local buyPack = makeRemote("BuyPack") -- клиент -> сервер (packId, "cash"|"robux")
local equipPack = makeRemote("EquipPack") -- клиент -> сервер (packId)
local pickLetter = makeRemote("PickLetter") -- клиент -> сервер (turnId, letter): первая буква партии
local useBoost = makeRemote("UseBoost") -- клиент -> сервер (turnId, "hint"|"time"): «Көмек» и «+15 сек»
local typing = makeRemote("Typing") -- клиент -> сервер (turnId, n): сколько букв набрано, без самого слова
local tableBubble = makeRemote("TableBubble") -- сервер -> все клиенты: бабл хода над столом (TableBubbles)
local viewProfile = makeRemote("ViewProfile", "RemoteFunction") -- клиент -> сервер (UserId): публичный профиль другого игрока
local dailyReward = makeRemote("DailyReward", "RemoteFunction") -- клиент -> сервер (true — взять): ежедневная награда
local leaderboard = makeRemote("Leaderboard", "RemoteFunction") -- клиент -> сервер: рейтинг игроков сервера
local adminCash = makeRemote("AdminCash") -- клиент -> сервер (сумма): выдача cash, права проверяет AdminCash
local audioSettings = makeRemote("AudioSettings") -- громкость: клиент -> сервер (изменённые каналы), сервер -> клиент (сохранённые)

-- Словарь
local dict = Dictionary.new(ServerStorage:WaitForChild("WordData"))
print(("[Сөз Тізбегі] слов в словаре: %d"):format(dict.total))

-- Партии
local gameOf = {} -- [Player] = TableGame (и тренировочные, и за столами)
local tables = TableService.new(dict, tableState, gameOf, tableBubble)

-- Профиль и магазин (обработчик синхронизации ставим до загрузки профилей)
ShopService.init({
	profileUpdate = profileUpdate,
	requestProfile = requestProfile,
	buyPack = buyPack,
	equipPack = equipPack,
})
DataService.init()
PublicProfile.init(viewProfile)
DailyRewards.init(dailyReward)
Leaderboard.init(leaderboard)
AdminCash.init(adminCash)
AudioSettings.init(audioSettings)

-- Простейший лимит: не больше 6 отправок слова в секунду
local submitLog = {}
local function allowSubmit(player)
	local now = os.clock()
	local e = submitLog[player]
	if not e or now - e.t >= 1 then
		submitLog[player] = { t = now, n = 1 }
		return true
	end
	e.n += 1
	return e.n <= 6
end

submitWord.OnServerEvent:Connect(function(player, turnId, text)
	local g = gameOf[player]
	if g and allowSubmit(player) then
		g:submit(player, turnId, text)
	end
end)

-- Снимок партии для клиента, потерявшего состояние. Не чаще раза в STATE_REQUEST_COOLDOWN секунд.
local stateRequestAt = {}
requestState.OnServerEvent:Connect(function(player)
	local now = os.clock()
	if stateRequestAt[player] and now - stateRequestAt[player] < Config.STATE_REQUEST_COOLDOWN then
		return
	end
	stateRequestAt[player] = now
	local g = gameOf[player]
	if g and g.running and g:hasPlayer(player) then
		tableState:FireClient(player, g:stateFor(player))
	end
end)

pickLetter.OnServerEvent:Connect(function(player, turnId, letter)
	local g = gameOf[player]
	if g then
		g:pickLetter(player, turnId, letter)
	end
end)

typing.OnServerEvent:Connect(function(player, turnId, n)
	local g = gameOf[player]
	if g then
		g:typing(player, turnId, n)
	end
end)

useBoost.OnServerEvent:Connect(function(player, turnId, kind)
	local g = gameOf[player]
	if g then
		g:useBoost(player, turnId, kind)
	end
end)

-- Награда за партию с ботом: считается здесь по словам, которые принял сервер
local function botReward(player, level, seat, isWinner, info)
	if info.short then
		return { cash = 0, points = 0 }
	end
	local cfg = Config.BOT_MATCH
	return DataService.recordBotMatch(player, {
		won = isWinner,
		words = seat.accepted,
		points = seat.accepted * cfg.POINTS_WORD[level] + (isWinner and cfg.POINTS_WIN[level] or 0),
		cash = isWinner and cfg.CASH_WIN[level] or 0,
		cashPerDay = cfg.CASH_PER_DAY,
	})
end

joinPractice.OnServerEvent:Connect(function(player, level)
	if gameOf[player] then
		return
	end
	local view = tables:practiceView(player) -- «Қайта ойнау»: игрок и бот уже за столом
	-- «Ботпен ойнау» работает и за столом, но только пока игрок там один
	if not view and tables:isSeated(player) and not tables:isWaitingAlone(player) then
		return
	end
	if not DataService.isLoaded(player) then
		tableState:FireClient(player, { type = "notice", text = "Профиль жүктелуде, сәл күтіңіз" })
		return
	end
	if type(level) ~= "string" or not Bot.LEVELS[level] then
		level = "easy"
	end

	local rules = Config.BOT_MATCH
	local seats = {
		{ player = player, name = player.DisplayName, lives = rules.LIVES, alive = true },
		{ bot = level, name = rules.NAME, lives = rules.LIVES, alive = true },
	}
	local g = TableGame.new(dict, seats, tableState, rules)
	g.bot = { name = rules.NAME, level = level }
	local reward = nil -- итог считается один раз: повторный вызов вернёт то же и ничего не начислит
	g.rewardFn = function(seat, isWinner, info)
		reward = reward or botReward(player, level, seat, isWinner, info)
		return reward
	end
	g.onEnd = function(game_)
		-- чистим только свою партию: игрок мог уже выйти и начать новую
		if gameOf[player] == game_ then
			gameOf[player] = nil
			tables:holdPractice(player)
		end
	end
	gameOf[player] = g -- до посадки: она ждёт, повторное нажатие не должно начать вторую партию
	view = view or tables:seatForPractice(player)
	if gameOf[player] ~= g then
		-- пока сажали, игрок нажал «Шығу» или вышел из игры
		if view then
			tables:releasePractice(player)
		end
		return
	end
	if view then
		g.center = view.center
		g.bot.seat = view.botSeat
		tables:watchPractice(player, g)
	end
	task.spawn(g.runSafe, g)
end)

leaveMatch.OnServerEvent:Connect(function(player)
	tables:leaveGame(player)
	if tables:isSeated(player) then
		tables:unseat(player)
	end
end)

Players.PlayerRemoving:Connect(function(player)
	tables:leaveGame(player)
	submitLog[player] = nil
	stateRequestAt[player] = nil
end)
