-- Клиент: лобби (столы, магазин) -> партия -> результат. Плюс «Жаттығу» (партия с ботом).
-- Связывает RemoteEvent'ы с MatchHud, клавиатурой, звуками, камерой и магазином.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local TextChatService = game:GetService("TextChatService")

local Keyboard = require(script.Parent.Keyboard)
local MatchHud = require(script.Parent.MatchHud)
local DuelHud = require(script.Parent.DuelHud)
local KeySoundPlayer = require(script.Parent.KeySoundPlayer)
local TableCamera = require(script.Parent.TableCamera)
local ProfileUi = require(script.Parent.ProfileUi)
local StreakBadges = require(script.Parent.StreakBadges)
local ShopUi = require(script.Parent.ShopUi)
local StudKit = require(script.Parent.StudKit)
local LobbyBar = require(script.Parent.LobbyBar)
local TableSigns = require(script.Parent.TableSigns)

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
local hud = MatchHud.new(screen.canvas) -- стол с людьми, меню и окно результата
local duel = DuelHud.new(screen.canvas) -- партия с ботом
local keyboard = Keyboard.new(screen.canvas) -- ввод показывает HUD партии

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
local lobbyBar, shop, profileUi
local lastProfile = nil
local waitingAlone = false -- сидит за столом один, соперника ещё нет
local endShownAt = -math.huge
local RESULT_HOLD = 6 -- с: столько результат партии за столом не закрывается сам
local LOBBY_BANNER_TOP = 8 -- в лобби баннер стоит под полосой кнопок Roblox, а не в ней

local function refreshLobbyUi()
	local inLobby = (mode == nil) and not inGame
	lobbyBar:setVisible(inLobby)
	hud:setBannerTop(inLobby and LOBBY_BANNER_TOP or nil, inLobby and lobbyBar:topRight() or nil)
	hud:setBotOffer(waitingAlone and mode == "table" and not inGame)
	TableSigns.setHidden(inGame or mode == "practice")
	StreakBadges.setHidden(inGame or mode == "practice")
end

keyboard.Changed:Connect(function(text)
	if mode == "practice" then
		duel:setInput(text)
	else
		hud:setInput(text)
	end
end)

-- «Тазарту»: поле пустое, красная ошибка про старое слово больше не нужна
keyboard.Cleared:Connect(function()
	if mode == "practice" then
		duel:onCleared()
	else
		hud:onCleared()
	end
end)

-- Ракурс партии с ботом. Камере нужна открытая часть экрана: в ход игрока низ закрыт клавиатурой.
local function duelShot(name)
	if name == "EndCam" then
		TableCamera.setCovered(0, 0)
	else
		TableCamera.setCovered(duel:covered())
	end
	TableCamera.shot(name)
end

-- Магазин: клиент только просит, сервер решает
shop = ShopUi.new(screen.canvas, {
	buyCoins = function(id)
		buyPack:FireServer(id, "coins")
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
})

profileUi = ProfileUi.new(screen.canvas, { id = player.UserId, name = player.Name, displayName = player.DisplayName })

profileUpdate.OnClientEvent:Connect(function(profile)
	lastProfile = profile
	shop:setProfile(profile)
	profileUi:setProfile(profile)
	KeySoundPlayer.SetPack(profile.equipped)
	lobbyBar:setCoins(profile.coins)
end)

local function backToLobby()
	mode = nil
	inGame = false
	practiceEnded = false
	waitingAlone = false
	currentTurnId = nil
	setMatchChrome(false)
	TableCamera.release()
	hud:hideOverlay()
	hud:hideHUD()
	hud:setBanner(nil)
	duel:hide()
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
	TableSigns.setSafeArea(GuiService:GetGuiInset().Y, gui.AbsolutePosition.X + lobbyBar.right * screen.metrics.scale)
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
})

-- Единственное место, где считается раскладка: сразу и при каждом изменении экрана
screen.onLayout(function(m)
	lobbyBar:layout(m)
	shop:layout(m)
	profileUi:layout(m)
	local keyboardTop = keyboard:layout(m) -- поле ввода отсчитывается от верха клавиатуры
	hud:layout(m, keyboardTop)
	duel:layout(m, keyboardTop)
	if mode == "practice" and inGame then
		TableCamera.setCovered(duel:covered())
	end
	refreshLobbyUi()
	updateSignsArea()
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

keyboard.Submitted:Connect(function(text)
	if currentTurnId then
		submitWord:FireServer(currentTurnId, text)
	end
end)

-- Имя бота уже есть на его карточке: над головой оно попадало бы под верхний статус.
-- Меняется только у этого игрока, остальные в лобби имя видят.
local function hideBotName(seatPosition)
	local folder = workspace:FindFirstChild("SozBots")
	for _, model in folder and folder:GetChildren() or {} do
		local hum = model:FindFirstChildOfClass("Humanoid")
		if hum and (model:GetPivot().Position - seatPosition).Magnitude < 5 then
			hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		end
	end
end

-- Общая подготовка экрана к партии (и по событию start, и по снимку state)
local function enterMatch(p)
	inGame = true
	practiceEnded = false
	waitingAlone = false
	setMatchChrome(true)
	shop:close()
	profileUi:close()
	hud:hideOverlay()
	hud:setBanner(nil)
	keyboard:clear()
	keyboard:setEnabled(false)
	refreshLobbyUi()
	if p.bot then
		if p.center and p.bot.seat then
			TableCamera.duel({ center = p.center, botSeat = p.bot.seat })
			hideBotName(p.bot.seat)
		end
	else
		keyboard:setShown(true)
		if p.center then
			TableCamera.focus(p.center)
		end
	end
end

-- Чей ход: клавиатура выезжает только на свой, камера меняет ракурс вместе с ней
local function duelTurn(mine)
	keyboard:setShown(mine, true)
	duelShot(mine and "PlayerTurnCam" or "BotTurnCam")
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
			shop:close()
			profileUi:close()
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
		if p.bot then
			mode = "practice"
			keyboard:setShown(false, true)
			enterMatch(p)
			duel:onStart(p)
			duelShot("SeatCam")
		else
			enterMatch(p)
			hud:onStart(p.startWord, p.seats)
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
		if p.bot then
			duel:applyState(p, mine)
			duelTurn(mine)
		else
			hud:applyState(p)
		end
		keyboard:setEnabled(mine)
	elseif p.type == "turn" then
		currentTurnId = p.turnId
		keyboard:clear() -- новый ход: никаких букв от прошлого хода
		local mine = p.whoId == player.UserId
		if mode == "practice" then
			duel:onTurn(p, mine)
			duelTurn(mine)
		else
			hud:onTurn(p)
		end
		keyboard:setEnabled(mine)
	elseif p.type == "time" then
		if mode == "practice" and p.turnId == currentTurnId then
			duel:onTime(p)
		end
	elseif p.type == "hint" then
		if mode == "practice" and p.turnId == currentTurnId then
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
		if mode == "practice" then
			duel:onWord(p.word, mine)
		else
			hud:onWord(p.by, p.word, mine)
		end
		if mine then
			KeySoundPlayer.PlayWordAccepted(utf8.len(p.word) or 0)
		end
	elseif p.type == "reject" then
		if p.turnId ~= currentTurnId then
			return -- ответ на слово прошлого хода
		end
		keyboard:resolve(false) -- слово остаётся в поле для правки
		KeySoundPlayer.PlayWordRejected()
		local message = REJECT_TEXT[p.reason] or "Қате"
		if mode == "practice" then
			duel:onReject(message)
		else
			hud:onReject(message)
		end
	elseif p.type == "timeout" then
		keyboard:setEnabled(false)
		if mode == "practice" then
			duel:onTimeout(p.whoIndex, p.lives)
		else
			hud:onTimeout(p.whoIndex, p.who, p.lives)
		end
	elseif p.type == "eliminated" then
		if mode ~= "practice" then
			hud:onEliminated(p.whoIndex)
		end
	elseif p.type == "end" then
		inGame = false
		currentTurnId = nil
		lastSeq = nil
		keyboard:clear()
		keyboard:setEnabled(false)
		keyboard:setShown(false, mode == "practice")
		if mode == "practice" then
			-- игрок ещё сидит за столом: прыжок и джойстик вернутся вместе с «Лобби»
			practiceEnded = true
			duel:hide()
			duelShot("EndCam")
		else
			setMatchChrome(false)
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
			info.nextIn = p.nextIn -- за столом следующая партия стартует сама
		end
		hud:showEnd(info)
		endShownAt = os.clock()
		refreshLobbyUi()
	end
end)

refreshLobbyUi()
requestProfile:FireServer() -- получить монеты и выбранный пак
