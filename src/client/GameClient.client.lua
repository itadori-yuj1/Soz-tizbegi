-- Клиент: лобби (столы, магазин) -> партия -> результат. Плюс «Жаттығу» (партия с ботом).
-- Связывает RemoteEvent'ы с MatchHud, клавиатурой, звуками, камерой и магазином.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local TextChatService = game:GetService("TextChatService")

local Keyboard = require(script.Parent.Keyboard)
local MatchHud = require(script.Parent.MatchHud)
local KeySoundPlayer = require(script.Parent.KeySoundPlayer)
local TableCamera = require(script.Parent.TableCamera)
local ShopUi = require(script.Parent.ShopUi)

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

local gui = Instance.new("ScreenGui")
gui.Name = "SozTizbegi"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false -- интерфейс начинается под топбаром Roblox
gui.Parent = player:WaitForChild("PlayerGui")

-- Игра свёрстана под портрет: без этого телефон повернёт экран и раскладка развалится.
-- То же стоит выставить в Studio: StarterGui -> ScreenOrientation = Portrait.
player.PlayerGui.ScreenOrientation = Enum.ScreenOrientation.Portrait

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

local hud = MatchHud.new(gui)
local keyboard = Keyboard.new(gui, { showDisplay = false }) -- ввод показывает MatchHud
keyboard.frame.Visible = false
keyboard.Changed:Connect(function(text)
	hud:setInput(text)
end)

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
local practiceButton, shopButton, coinsLabel

local function refreshLobbyUi()
	local inLobby = (mode == nil) and not inGame
	practiceButton.Visible = inLobby
	shopButton.Visible = inLobby
	coinsLabel.Visible = inLobby
end

local function lobbyButton(text, xScale, color)
	local b = Instance.new("TextButton")
	b.AnchorPoint = Vector2.new(1, 0)
	b.Position = UDim2.fromScale(xScale, 0.02)
	b.Size = UDim2.fromScale(0.18, 0.09)
	b.BackgroundColor3 = color
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Font = Enum.Font.Arimo
	b.TextScaled = true
	b.Text = text
	b.Parent = gui
	Instance.new("UICorner").Parent = b
	return b
end

practiceButton = lobbyButton("Жаттығу", 0.98, Color3.fromRGB(50, 110, 200))
shopButton = lobbyButton("Дүкен", 0.79, Color3.fromRGB(200, 150, 40))

coinsLabel = Instance.new("TextLabel")
coinsLabel.Position = UDim2.fromScale(0.02, 0.02)
coinsLabel.Size = UDim2.fromScale(0.26, 0.07)
coinsLabel.BackgroundColor3 = Color3.fromRGB(28, 28, 36)
coinsLabel.BackgroundTransparency = 0.25
coinsLabel.TextColor3 = Color3.fromRGB(255, 200, 60)
coinsLabel.Font = Enum.Font.Arimo
coinsLabel.TextScaled = true
coinsLabel.Text = "Монета: 0"
coinsLabel.Parent = gui
Instance.new("UICorner").Parent = coinsLabel

-- Магазин: клиент только просит, сервер решает
local shop = ShopUi.new(gui, {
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
shopButton.Activated:Connect(function()
	shop:open()
end)

profileUpdate.OnClientEvent:Connect(function(profile)
	shop:setProfile(profile)
	KeySoundPlayer.SetPack(profile.equipped)
	coinsLabel.Text = ("Монета: %d"):format(profile.coins)
end)

local function backToLobby()
	mode = nil
	inGame = false
	setMatchChrome(false)
	TableCamera.release()
	hud:hideOverlay()
	hud:hideHUD()
	hud:setBanner(nil)
	keyboard.frame.Visible = false
	refreshLobbyUi()
end

local function startPractice(level)
	lastLevel = level
	mode = "practice"
	hud:hideOverlay()
	hud:setBanner(nil)
	keyboard:clear()
	keyboard:setEnabled(false)
	refreshLobbyUi()
	joinPractice:FireServer(level, 1)
end

practiceButton.Activated:Connect(function()
	hud:showMenu(startPractice, function()
		hud:hideOverlay()
	end)
end)

-- «Шығу»: встать из-за стола / выйти из тренировки
hud:setLeaveHandler(function()
	leaveMatch:FireServer()
	if mode == "practice" then
		backToLobby() -- у тренировки нет события lobbyLeft
	end
end)

keyboard.Submitted:Connect(function(text)
	if currentTurnId then
		submitWord:FireServer(currentTurnId, text)
	end
end)

-- Общая подготовка экрана к партии (и по событию start, и по снимку state)
local function enterMatch(center)
	inGame = true
	setMatchChrome(true)
	shop:close()
	hud:hideOverlay()
	hud:setBanner(nil)
	keyboard:clear()
	keyboard:setEnabled(false)
	keyboard.frame.Visible = true
	refreshLobbyUi()
	if center then
		TableCamera.focus(center)
	end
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
			shop:close()
			refreshLobbyUi()
			if p.countdown then
				hud:setBanner(("Ойын %d с кейін басталады (%d/%d)"):format(p.countdown, p.seated, p.capacity))
			else
				hud:setBanner(("Ойыншылар күтілуде: %d/%d"):format(p.seated, p.capacity))
			end
		end
	elseif p.type == "lobbyLeft" then
		if mode == "table" then
			backToLobby()
		end
	elseif p.type == "start" then
		currentTurnId = nil
		enterMatch(p.center)
		hud:onStart(p.startWord, p.seats)
	elseif p.type == "state" then
		if not p.running then
			return
		end
		if not inGame then
			mode = mode or "table"
			enterMatch(p.center)
		end
		currentTurnId = p.turnId
		hud:applyState(p)
		keyboard:setEnabled(p.open and p.whoId == player.UserId)
	elseif p.type == "turn" then
		currentTurnId = p.turnId
		keyboard:clear() -- новый ход: никаких букв от прошлого хода
		hud:onTurn(p)
		keyboard:setEnabled(p.whoId == player.UserId)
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
		hud:onWord(p.by, p.word, mine)
		if mine then
			KeySoundPlayer.PlayWordAccepted(utf8.len(p.word) or 0)
		end
	elseif p.type == "reject" then
		if p.turnId ~= currentTurnId then
			return -- ответ на слово прошлого хода
		end
		keyboard:resolve(false) -- слово остаётся в поле для правки
		KeySoundPlayer.PlayWordRejected()
		hud:onReject(REJECT_TEXT[p.reason] or "Қате")
	elseif p.type == "timeout" then
		keyboard:setEnabled(false)
		hud:onTimeout(p.whoIndex, p.who, p.lives)
	elseif p.type == "eliminated" then
		hud:onEliminated(p.whoIndex)
	elseif p.type == "end" then
		inGame = false
		currentTurnId = nil
		lastSeq = nil
		setMatchChrome(false)
		keyboard:clear()
		keyboard:setEnabled(false)
		keyboard.frame.Visible = false
		local info = {
			won = p.winnerId ~= nil and p.winnerId == player.UserId,
			winner = p.winner,
			reward = p.reward,
			note = p.aborted and "ойын тоқтатылды" or (p.short and "ойын есептелмеді" or nil),
		}
		if mode == "practice" then
			info.buttons = {
				{ text = "Қайта ойнау", color = Color3.fromRGB(50, 110, 200), cb = function() startPractice(lastLevel) end },
				{ text = "Мәзір", color = Color3.fromRGB(70, 74, 92), cb = backToLobby },
			}
		else
			info.nextIn = p.nextIn -- за столом следующая партия стартует сама
		end
		hud:showEnd(info)
		refreshLobbyUi()
	end
end)

refreshLobbyUi()
requestProfile:FireServer() -- получить монеты и выбранный пак
