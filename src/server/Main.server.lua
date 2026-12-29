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
local Bot = require(script.Parent.BotAI)

-- Remotes
local remotes = Instance.new("Folder")
remotes.Name = "SozRemotes"
remotes.Parent = ReplicatedStorage

local function makeRemote(name)
	local r = Instance.new("RemoteEvent")
	r.Name = name
	r.Parent = remotes
	return r
end

local tableState = makeRemote("TableState") -- сервер -> клиент
local submitWord = makeRemote("SubmitWord") -- клиент -> сервер
local joinPractice = makeRemote("JoinPractice") -- клиент -> сервер
local leaveMatch = makeRemote("LeaveMatch") -- клиент -> сервер («Шығу»)
local profileUpdate = makeRemote("ProfileUpdate") -- сервер -> клиент (монеты, паки)
local requestProfile = makeRemote("RequestProfile") -- клиент -> сервер
local requestState = makeRemote("RequestState") -- клиент -> сервер: прислать полный снимок партии
local buyPack = makeRemote("BuyPack") -- клиент -> сервер (packId, "coins"|"robux")
local equipPack = makeRemote("EquipPack") -- клиент -> сервер (packId)

-- Словарь
local dict = Dictionary.new(ServerStorage:WaitForChild("WordData"))
print(("[Сөз Тізбегі] слов в словаре: %d"):format(dict.total))

-- Партии
local gameOf = {} -- [Player] = TableGame (и тренировочные, и за столами)
local tables = TableService.new(dict, tableState, gameOf)

-- Профиль и магазин (обработчик синхронизации ставим до загрузки профилей)
ShopService.init({
	profileUpdate = profileUpdate,
	requestProfile = requestProfile,
	buyPack = buyPack,
	equipPack = equipPack,
})
DataService.init()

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

joinPractice.OnServerEvent:Connect(function(player, level, botCount)
	if gameOf[player] or tables:isSeated(player) then
		return
	end
	if not DataService.isLoaded(player) then
		tableState:FireClient(player, { type = "notice", text = "Профиль жүктелуде, сәл күтіңіз" })
		return
	end
	if type(level) ~= "string" or not Bot.LEVELS[level] then
		level = "easy"
	end
	botCount = (type(botCount) == "number") and math.clamp(math.floor(botCount), 1, 3) or 1

	local seats = {
		{ player = player, name = player.DisplayName, lives = Config.LIVES, alive = true },
	}
	for i = 1, botCount do
		seats[#seats + 1] = { bot = level, name = "Бот " .. i, lives = Config.LIVES, alive = true }
	end

	local g = TableGame.new(dict, seats, tableState)
	g.onEnd = function(game_)
		-- чистим только свою партию: игрок мог уже выйти и начать новую
		if gameOf[player] == game_ then
			gameOf[player] = nil
			tables:releasePractice(player)
		end
	end
	gameOf[player] = g -- до посадки: она ждёт, повторное нажатие не должно начать вторую партию
	local center = tables:seatForPractice(player)
	if gameOf[player] ~= g then
		-- пока сажали, игрок нажал «Шығу» или вышел из игры
		if center then
			tables:releasePractice(player)
		end
		return
	end
	g.center = center
	task.spawn(g.runSafe, g)
end)

leaveMatch.OnServerEvent:Connect(function(player)
	local g = gameOf[player]
	if g then
		g:removePlayer(player)
		gameOf[player] = nil -- сразу: новая тренировка не ждёт конца старой партии
	end
	if tables:isSeated(player) then
		tables:unseat(player)
	end
end)

Players.PlayerRemoving:Connect(function(player)
	local g = gameOf[player]
	if g then
		g:removePlayer(player)
		gameOf[player] = nil
	end
	submitLog[player] = nil
	stateRequestAt[player] = nil
end)
