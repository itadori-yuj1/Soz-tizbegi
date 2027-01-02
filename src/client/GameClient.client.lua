-- Клиент: лобби (столы, магазин) -> партия -> результат. Плюс «Жаттығу» (партия с ботом).
-- Связывает RemoteEvent'ы с MatchHud, клавиатурой, звуками, камерой и магазином.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AvatarEditorService = game:GetService("AvatarEditorService")
local GroupService = game:GetService("GroupService")
local GuiService = game:GetService("GuiService")
local SocialService = game:GetService("SocialService")
local TextChatService = game:GetService("TextChatService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Icon = require(ReplicatedStorage.Shared:WaitForChild("TopbarPlus"))
local AudioBus = require(script.Parent.AudioBus)
local Keyboard = require(script.Parent.Keyboard)
local MatchHud = require(script.Parent.MatchHud)
local DuelHud = require(script.Parent.DuelHud)
local KeySoundPlayer = require(script.Parent.KeySoundPlayer)
local TableCamera = require(script.Parent.TableCamera)
local ProfileUi = require(script.Parent.ProfileUi)
local ProfileViewer = require(script.Parent.ProfileViewer)
local StreakBadges = require(script.Parent.StreakBadges)
local ShopUi = require(script.Parent.ShopUi)
local PassUi = require(script.Parent.PassUi)
local RewardsUi = require(script.Parent.RewardsUi)
local RatingUi = require(script.Parent.RatingUi)
local StudKit = require(script.Parent.StudKit)
local LobbyBar = require(script.Parent.LobbyBar)
local AdminPanel = require(script.Parent.AdminPanel)
local SettingsUi = require(script.Parent.SettingsUi)
local TableSigns = require(script.Parent.TableSigns)
local TableBubble = require(script.Parent.TableBubble)
local TierReveal = require(script.Parent.TierReveal)

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("SozRemotes")
local tableState = remotes:WaitForChild("TableState")
local submitWord = remotes:WaitForChild("SubmitWord")
local joinPractice = remotes:WaitForChild("JoinPractice")
local leaveMatch = remotes:WaitForChild("LeaveMatch")
local profileUpdate = remotes:WaitForChild("ProfileUpdate")
local requestProfile = remotes:WaitForChild("RequestProfile")
local buyPack = remotes:WaitForChild("BuyPack")
local equipPack = remotes:WaitForChild("EquipPack")
local requestState = remotes:WaitForChild("RequestState")
local useBoost = remotes:WaitForChild("UseBoost")
local pickLetter = remotes:WaitForChild("PickLetter")
local dailyReward = remotes:WaitForChild("DailyReward")
local leaderboard = remotes:WaitForChild("Leaderboard")
local adminCash = remotes:WaitForChild("AdminCash")

local gui = Instance.new("ScreenGui")
gui.Name = "SozTizbegi"
gui.ResetOnSpawn = false
gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets -- не под топбаром, вырезом камеры и полоской «домой»
gui.ClipToDeviceSafeArea = false -- фон окон и клавиатуры может заходить в поля, кнопки — нет
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling -- слои холста: HUD 1, клавиатура 2, лобби 3, окна 10, баннер 15, магазин 20
gui.DisplayOrder = 5 -- выше TouchGui (0): иначе джойстик и прыжок рисуются поверх окон магазина и меню
gui.Parent = player:WaitForChild("PlayerGui")

-- На телефоне играют горизонтально, в любую из двух сторон.
-- То же стоит выставить в Studio: StarterGui -> ScreenOrientation = LandscapeSensor.
player.PlayerGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor

-- Окружение матча: на время партии убираем сенсорные кнопки Roblox (прыжок лежит под клавиатурой),
-- запрещаем прыжок (встать со стула = выйти из матча) и прячем окно чата (перекрывает строку хода).
-- Сервер тоже ставит JumpPower = 0, это вторая линия защиты.
local function setMatchChrome(inMatch)
	pcall(function()
		GuiService.TouchControlsEnabled = not inMatch
	end)
	pcall(function()
		local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if hum then
			hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, not inMatch)
		end
	end)
	pcall(function()
		local window = TextChatService:FindFirstChildOfClass("ChatWindowConfiguration")
		local bar = TextChatService:FindFirstChildOfClass("ChatInputBarConfiguration")
		if window then
			window.Enabled = not inMatch
		end
		if bar then
			bar.Enabled = not inMatch
		end
	end)
end

local screen = StudKit.screen(gui)
local hud = MatchHud.new(screen.canvas) -- баннер, меню и окно результата
local duel = DuelHud.new(screen.canvas) -- экран партии: и с людьми, и с ботом
local keyboard = Keyboard.new(screen.canvas) -- ввод показывает HUD партии
local tierReveal = TierReveal.new(screen.canvas) -- тир партии за столом с людьми

local REJECT_TEXT = {
	format = "Тек қазақ әріптері",
	letter = "Басқа әріптен басталуы керек",
	unknown = "Сөздікте жоқ",
	used = "Бұл сөз қолданылды",
	limit = "Әрекеттер таусылды",
}

-- Синхронизация с сервером: turnId текущего хода (отправляется вместе со словом)
-- и seq последнего общего события партии (по пропуску просим полный снимок).
local currentTurnId = nil
local lastSeq = nil
local lastStateRequest = -math.huge
local function requestStateSoon()
	if os.clock() - lastStateRequest >= 1 then
		lastStateRequest = os.clock()
		requestState:FireServer()
	end
end

-- mode: nil (лобби) | "practice" | "table"
local mode = nil
local lastLevel = "easy"
local inGame = false
local practiceEnded = false -- партия с ботом закончилась, игрок ещё за столом с экраном результата
local lobbyBar
local gear -- шестерёнка в полосе Roblox
local lastProfile = nil
local adminPanel = nil -- есть только у админа
local waitingAlone = false -- сидит за столом один, соперника ещё нет
local endShownAt = -math.huge
local RESULT_HOLD = 6 -- с: столько результат партии за столом не закрывается сам
local LOBBY_BANNER_TOP = 8 -- в лобби баннер стоит под полосой кнопок Roblox, а не в ней

local function refreshLobbyUi()
	local inLobby = (mode == nil) and not inGame
	lobbyBar:setVisible(inLobby)
	AudioBus.setLobbyMusic(inLobby)
	if gear.isEnabled ~= inLobby then
		gear:setEnabled(inLobby) -- в партии на её месте карточки хода
	end
	if inLobby then
		hud:setBannerTop(LOBBY_BANNER_TOP, lobbyBar:topInsets())
	else
		hud:setBannerTop(nil)
	end
	hud:setBotOffer(waitingAlone and mode == "table" and not inGame)
	TableSigns.setHidden(inGame or mode == "practice")
	StreakBadges.setHidden(inGame or mode == "practice")
	TableBubble.setInMatch(inGame or mode == "practice")
	ProfileViewer.setEnabled(inLobby) -- за столом кнопки нет: случайное касание не мешает вводу
end

keyboard.Changed:Connect(function(text)
	duel:setInput(text)
	TableBubble.typed(currentTurnId, keyboard:typed()) -- остальным уходит только число букв
end)

-- «Тазарту»: поле пустое, красная ошибка про старое слово больше не нужна
keyboard.Cleared:Connect(function()
	duel:onCleared()
end)

-- Ракурс партии. Камере нужна открытая часть экрана: в ход игрока низ закрыт клавиатурой.
-- rival: UserId соперника, чей ход (у бота nil)
local function duelShot(name, rival)
	if name == "EndCam" then
		TableCamera.setCovered(0, 0)
	else
		TableCamera.setCovered(duel:covered())
	end
	TableCamera.shot(name, rival)
end

-- Имена соперников уже есть на карточках: над головой они попадали бы под верхний статус.
-- Меняется только у этого игрока и только на время партии.
local hiddenNames = {} -- [Humanoid] = прежний DisplayDistanceType
local function hideName(hum)
	if hum and hiddenNames[hum] == nil then
		hiddenNames[hum] = hum.DisplayDistanceType
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end
end

local function hideRivalNames(p)
	for _, seat in p.seats do
		local rival = seat.userId and seat.userId ~= player.UserId and Players:GetPlayerByUserId(seat.userId)
		hideName(rival and rival.Character and rival.Character:FindFirstChildOfClass("Humanoid"))
	end
	local botSeat = p.bot and p.bot.seat
	local folder = botSeat and workspace:FindFirstChild("SozBots")
	for _, model in folder and folder:GetChildren() or {} do
		if (model:GetPivot().Position - botSeat).Magnitude < 5 then
			hideName(model:FindFirstChildOfClass("Humanoid"))
		end
	end
end

local function restoreNames()
	for hum, was in hiddenNames do
		hum.DisplayDistanceType = was
	end
	table.clear(hiddenNames)
end

-- Магазин и инвентарь: клиент только просит, сервер решает
local shop, inventory
local passUi = PassUi.new(screen.canvas)
local packActions = {
	buyCash = function(id)
		buyPack:FireServer(id, "cash")
	end,
	buyRobux = function(id)
		buyPack:FireServer(id, "robux")
	end,
	equip = function(id)
		equipPack:FireServer(id)
	end,
	preview = function(id)
		KeySoundPlayer.Preview(id)
	end,
	openShop = function()
		inventory:close()
		shop:open("sounds")
	end,
	openPass = function()
		shop:close()
		passUi:open()
	end,
}
shop = ShopUi.new(screen.canvas, packActions)
inventory = ShopUi.new(screen.canvas, packActions, true)
local me = { id = player.UserId, name = player.Name, displayName = player.DisplayName }
local profileUi = ProfileUi.new(screen.canvas, me)
local ratingUi = RatingUi.new(screen.canvas)
local settingsUi = SettingsUi.new(screen.canvas, {
	onClosed = function()
		gear:deselect() -- закрыли крестиком или началась партия
	end,
	onSample = KeySoundPlayer.PlaySample,
})
AudioBus.start(remotes:WaitForChild("AudioSettings"), function()
	settingsUi:refresh()
end)

-- Ежедневная награда: один запрос при входе, дальше только по нажатию и при смене суток
local rewardsUi
local dailyBusy = false
local function askDaily(claim)
	if dailyBusy then
		return
	end
	dailyBusy = true
	rewardsUi:setWaiting()
	task.spawn(function()
		local ok, state = pcall(dailyReward.InvokeServer, dailyReward, claim)
		dailyBusy = false
		state = ok and state or nil
		rewardsUi:setState(state)
		lobbyBar:setBadge("Daily", state and state.canClaim and 1 or nil)
		if state and not state.canClaim then
			task.delay(state.left + 2, askDaily, false)
		end
	end)
end
rewardsUi = RewardsUi.new(screen.canvas, {
	claim = function()
		askDaily(true)
	end,
	refresh = function()
		askDaily(false)
	end,
	favorite = function()
		AvatarEditorService:PromptSetFavorite(game.PlaceId, Enum.AvatarItemType.Asset, true)
	end,
	-- только по нажатию «Қосылу» и только в нашу группу: пока Config.GROUP_ID = 0, окно Roblox не открывается
	joinGroup = function()
		if Config.GROUP_ID > 0 then
			pcall(GroupService.PromptJoinAsync, GroupService, Config.GROUP_ID)
		end
	end,
})

-- Отказ игрока ничего не меняет: кнопку можно нажать ещё раз
AvatarEditorService.PromptSetFavoriteCompleted:Connect(function(result)
	if result == Enum.AvatarPromptResult.Success then
		rewardsUi:setFavorite(true)
	elseif result == Enum.AvatarPromptResult.Failed then
		rewardsUi:setFavorite(false)
	end
end)

-- Окна лобби: открыто не больше одного, в партии все закрыты
local windows = { shop, inventory, passUi, profileUi, rewardsUi, ratingUi, settingsUi }
local function closeWindows()
	for _, window in windows do
		window:close()
	end
end
local function windowOpen()
	for _, window in windows do
		if window:isOpen() then
			return true
		end
	end
	return false
end

-- Шестерёнка (TopbarPlus): выбрана, пока открыто окно «Баптаулар». Она видна и поверх затемнения других окон,
-- поэтому сначала закрываем их
gear = Icon.new():setName("Settings"):setImage(StudKit.ICONS.gear):setImageScale(0.8):align("Right")
gear.toggled:Connect(function(selected, source)
	if source == "User" then
		KeySoundPlayer.PlayClick()
	end
	if selected then
		closeWindows()
		hud:hideOverlay()
		settingsUi:open()
	else
		settingsUi:close()
	end
end)

-- «Шақыру»: стандартное окно приглашения Roblox
local inviting = false
local function invite()
	if inviting then
		return
	end
	inviting = true
	local ok, can = pcall(SocialService.CanSendGameInviteAsync, SocialService, player)
	if ok and can then
		ok = pcall(SocialService.PromptGameInvite, SocialService, player)
	end
	if not (ok and can) and mode == nil then
		hud:setBanner("Шақыру қазір қолжетімсіз")
		task.wait(3)
		if mode == nil then
			hud:setBanner(nil)
		end
	end
	inviting = false
end

ProfileViewer.start({
	canvas = screen.canvas,
	playerGui = player.PlayerGui,
	remote = remotes:WaitForChild("ViewProfile"),
	canOpen = function()
		return mode == nil and not inGame and not windowOpen()
	end,
})
TableBubble.start({ bubble = remotes:WaitForChild("TableBubble"), typing = remotes:WaitForChild("Typing") }, function(p)
	duel:onRival(p) -- за своим столом ход рисует только экран партии
end)

profileUpdate.OnClientEvent:Connect(function(profile)
	lastProfile = profile
	shop:setProfile(profile)
	inventory:setProfile(profile)
	profileUi:setProfile(profile)
	rewardsUi:setProfile(profile)
	if adminPanel then
		adminPanel:setProfile(profile)
	end
	KeySoundPlayer.SetPack(profile.equipped)
	lobbyBar:setCash(profile.cash)
end)

local function backToLobby()
	mode = nil
	inGame = false
	practiceEnded = false
	waitingAlone = false
	currentTurnId = nil
	setMatchChrome(false)
	restoreNames()
	TableCamera.release()
	hud:hideOverlay()
	hud:setBanner(nil)
	duel:hide()
	tierReveal:hide()
	keyboard:setShown(false)
	refreshLobbyUi()
end

local function startPractice(level)
	lastLevel = level
	mode = "practice"
	practiceEnded = false
	hud:hideOverlay()
	hud:setBanner(nil)
	keyboard:clear()
	keyboard:setEnabled(false)
	refreshLobbyUi()
	joinPractice:FireServer(level)
end

-- Таблички столов держатся правее блока лобби, развёрнутого или свёрнутого
local function updateSignsArea()
	local m, left = screen.metrics, gui.AbsolutePosition.X
	TableSigns.setSafeArea(GuiService:GetGuiInset().Y, left + lobbyBar.right * m.scale, left + m.strip.x * m.scale)
end

-- Выбор уровня: из лобби («Жаттығу») или прямо за столом («Ботпен ойнау»)
local function openBotMenu()
	hud:showMenu(startPractice, function()
		hud:hideOverlay()
	end)
end
hud:setBotOfferHandler(openBotMenu)

lobbyBar = LobbyBar.new(screen.canvas, {
	onToggled = function()
		updateSignsArea()
		refreshLobbyUi() -- ширина баннера зависит от плиток
	end,
	onPractice = openBotMenu,
	onShop = function()
		shop:open()
	end,
	onProfile = function()
		requestProfile:FireServer() -- свежие числа с сервера, в том числе время в игре
		profileUi:open()
	end,
	onInventory = function()
		inventory:open()
	end,
	onDaily = function()
		requestProfile:FireServer() -- серия и достижения
		rewardsUi:open()
	end,
	onRating = function()
		ratingUi:open()
		local ok, rows = pcall(leaderboard.InvokeServer, leaderboard)
		ratingUi:setRows(ok and rows or nil)
	end,
	onInvite = invite,
})
askDaily(false)

-- Единственное место, где считается раскладка: сразу и при каждом изменении экрана
screen.onLayout(function(m)
	lobbyBar:layout(m)
	for _, window in windows do
		window:layout(m)
	end
	ProfileViewer.layout(m)
	local keyboardTop = keyboard:layout(m) -- поле ввода отсчитывается от верха клавиатуры
	hud:layout(m)
	duel:layout(m, keyboardTop)
	tierReveal:layout(m)
	if inGame then
		TableCamera.setCovered(duel:covered())
	end
	refreshLobbyUi()
	updateSignsArea()
end)

-- Админ-панель: сервер пишет сюда только админу. У остальных игроков нет ни плитки, ни окна
adminCash.OnClientEvent:Connect(function(message)
	if message.kind == "access" and not adminPanel then
		adminPanel = AdminPanel.new(screen.canvas, message.max, function(amount)
			adminCash:FireServer(amount)
		end)
		adminPanel:layout(screen.metrics)
		if lastProfile then
			adminPanel:setProfile(lastProfile)
		end
		table.insert(windows, adminPanel)
		lobbyBar:addAdmin(function()
			adminPanel:open()
		end)
	elseif message.kind == "result" and adminPanel then
		adminPanel:onResult(message)
	end
end)

TableSigns.start()
StreakBadges.start(player:WaitForChild("PlayerGui"))

-- «Шығу»: встать из-за стола / выйти из партии с ботом
local function leave()
	leaveMatch:FireServer()
	if mode == "practice" then
		backToLobby() -- не ждём ответа: партия с ботом принадлежит только этому игроку
	end
end
hud:setLeaveHandler(leave)
duel:setLeaveHandler(leave)

-- «Көмек» и «+15 сек»: клиент только просит, остаток и действие решает сервер
duel:setBoostHandler(function(kind)
	if currentTurnId then
		useBoost:FireServer(currentTurnId, kind)
	end
end)

duel:setPickHandler(function(letter)
	if currentTurnId then
		pickLetter:FireServer(currentTurnId, letter)
	end
end)

keyboard.Submitted:Connect(function(text)
	if currentTurnId then
		submitWord:FireServer(currentTurnId, text)
	end
end)

-- Общая подготовка экрана к партии (и по событию start, и по снимку state)
local function enterMatch(p)
	inGame = true
	practiceEnded = false
	waitingAlone = false
	setMatchChrome(true)
	closeWindows()
	ProfileViewer.close()
	hud:hideOverlay()
	hud:setBanner(nil)
	keyboard:setPrefix("")
	keyboard:setEnabled(false)
	refreshLobbyUi()
	hideRivalNames(p)
	-- без стола (для тренировки не нашлось свободного) камера остаётся обычной
	if p.center and (not p.bot or p.bot.seat) then
		TableCamera.duel({ center = p.center, botSeat = p.bot and p.bot.seat })
	end
end

-- Чей ход: клавиатура выезжает только на свой, камера меняет ракурс вместе с ней
local function duelTurn(p, mine)
	keyboard:setShown(mine, true)
	if mine then
		duelShot("PlayerTurnCam")
	else
		duelShot("BotTurnCam", p.whoId)
	end
end

-- Выбор первой буквы: клавиатуры нет, выбирающий виден так же, как в свой ход
local function duelPick(p)
	currentTurnId = p.turnId
	local mine = p.whoId == player.UserId
	tierReveal:hide()
	keyboard:setShown(false, true)
	duel:onPick(p, mine)
	duelShot(mine and "PlayerTurnCam" or "BotTurnCam", p.whoId)
end

-- true, если событие надо пропустить (дубль или старое)
local function checkSeq(p)
	if not p.seq then
		return false -- события лобби без номера
	end
	if p.type == "start" or p.type == "state" then
		lastSeq = p.seq
		return false
	end
	if lastSeq == nil then
		-- пропустили start (HUD появился позже): применяем событие и просим снимок
		lastSeq = p.seq
		requestStateSoon()
		return false
	end
	if p.seq <= lastSeq then
		return true
	end
	if p.seq > lastSeq + 1 then
		requestStateSoon() -- что-то пропустили: снимок поправит
	end
	lastSeq = p.seq
	return false
end

tableState.OnClientEvent:Connect(function(p)
	if checkSeq(p) then
		return
	end
	if p.type == "lobby" then
		if not inGame then
			mode = "table"
			waitingAlone = not p.countdown
			closeWindows()
			refreshLobbyUi()
			if p.countdown then
				hud:closeOverlay("Menu") -- подсел соперник: партия с людьми важнее
				hud:setBanner(("Ойын %d с кейін басталады (%d/%d)"):format(p.countdown, p.seated, p.capacity))
			else
				hud:setBanner(nil)
				-- соперник ушёл после партии: новой не будет, окно результата закрывало бы «Ботпен ойнау»
				task.delay(math.max(endShownAt + RESULT_HOLD - os.clock(), 0), function()
					if waitingAlone and mode == "table" then
						hud:closeOverlay("EndScreen")
						TableCamera.release() -- играть пока не с кем: обзор снова у игрока
					end
				end)
			end
		end
	elseif p.type == "lobbyLeft" then
		-- стол тренировки освободился сам: вышло время на экране результата или игрок встал
		if mode == "table" or (mode == "practice" and practiceEnded) then
			backToLobby()
		end
	elseif p.type == "start" then
		currentTurnId = nil
		mode = p.bot and "practice" or "table"
		keyboard:setShown(false, true)
		enterMatch(p)
		duel:onStart(p)
		duelShot("SeatCam")
	elseif p.type == "tier" then
		if inGame then
			tierReveal:play(p)
		end
	elseif p.type == "state" then
		if not p.running then
			return
		end
		if not inGame then
			mode = p.bot and "practice" or "table"
			enterMatch(p)
		end
		currentTurnId = p.turnId
		local mine = p.open and p.whoId == player.UserId
		keyboard:setPrefix(mine and p.letter or "")
		duel:applyState(p, mine)
		keyboard:setEnabled(mine)
		if p.options then
			duelPick(p)
		else
			duelTurn(p, mine)
		end
	elseif p.type == "pick" then
		duelPick(p)
	elseif p.type == "turn" then
		currentTurnId = p.turnId
		local mine = p.whoId == player.UserId
		keyboard:setPrefix(mine and p.letter or "") -- новый ход: никаких букв от прошлого хода
		duel:onTurn(p, mine)
		duelTurn(p, mine)
		keyboard:setEnabled(mine)
	elseif p.type == "time" then
		if p.turnId == currentTurnId then
			duel:onTime(p)
		end
	elseif p.type == "hint" then
		if p.turnId == currentTurnId then
			keyboard:setText(p.text) -- вместо прошлого, возможно неверного, слова
			duel:onHint(p)
		end
	elseif p.type == "notice" then
		hud:setBanner(p.text)
		if mode == "practice" and not inGame then
			mode = nil -- сервер отказал в тренировке: возвращаем кнопки лобби
			refreshLobbyUi()
		end
		task.delay(2.5, function()
			if not inGame then
				hud:setBanner(nil)
			end
		end)
	elseif p.type == "word" then
		keyboard:setEnabled(false) -- ход закрыт, следующий откроет событие turn
		if p.byId == player.UserId then
			keyboard:resolve(true)
		end
		local mine = p.byId == player.UserId -- по UserId: DisplayName не уникален, у бота byId = nil
		duel:onWord(p.word, mine, p.by)
		if mine then
			KeySoundPlayer.PlayWordAccepted(utf8.len(p.word) or 0)
		end
	elseif p.type == "reject" then
		if p.turnId ~= currentTurnId then
			return -- ответ на слово прошлого хода
		end
		keyboard:resolve(false) -- слово остаётся в поле для правки
		KeySoundPlayer.PlayWordRejected()
		duel:onReject(REJECT_TEXT[p.reason] or "Қате")
	elseif p.type == "timeout" then
		keyboard:setEnabled(false)
		duel:onTimeout(p.whoIndex, p.lives)
	elseif p.type == "eliminated" then
		duel:onEliminated(p.whoIndex)
	elseif p.type == "end" then
		inGame = false
		currentTurnId = nil
		lastSeq = nil
		keyboard:setPrefix("")
		keyboard:setEnabled(false)
		keyboard:setShown(false, true)
		duel:hide()
		tierReveal:hide()
		duelShot("EndCam")
		if mode == "practice" then
			-- игрок ещё сидит за столом: прыжок и джойстик вернутся вместе с «Лобби»
			practiceEnded = true
		else
			setMatchChrome(false)
			restoreNames()
		end
		local info = {
			won = p.winnerId ~= nil and p.winnerId == player.UserId,
			winner = p.winner,
			reward = p.reward,
			total = lastProfile, -- сервер присылает профиль раньше итога партии
			note = p.aborted and "ойын тоқтатылды" or (p.short and "ойын есептелмеді" or nil),
		}
		if mode == "practice" then
			info.buttons = {
				{ text = "Қайта ойнау", theme = "green", cb = function() startPractice(lastLevel) end },
				{ text = "Лобби", theme = "gray", cb = leave },
			}
		else
			info.streak = lastProfile and lastProfile.streak
			info.nextIn = p.nextIn -- за столом следующая партия стартует сама
		end
		hud:showEnd(info)
		endShownAt = os.clock()
		refreshLobbyUi()
	end
end)

refreshLobbyUi()
requestProfile:FireServer() -- получить баланс и выбранный пак
