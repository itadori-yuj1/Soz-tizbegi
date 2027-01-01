-- Профиль другого игрока: кнопка «Профиль» рядом с ним и окно просмотра.
--   * ProximityPrompt создаёт каждый клиент у себя, на чужих персонажах. На себе и на боте его нет;
--   * вид свой (Style = Custom): тёмная полупрозрачная плашка по центру торса, на ПК ещё и клавиша E;
--   * во время своей партии промпты выключены целиком (setEnabled);
--   * данные — публичный срез профиля с сервера (ViewProfile), коротко хранятся и здесь.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Trove = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Trove"))
local ProfileUi = require(script.Parent.ProfileUi)
local StudKit = require(script.Parent.StudKit)

local ProfileViewer = {}

local PROMPT = "ProfilePrompt"
local DISTANCE = 9
local REFRESH = 0.4 -- персонаж может появиться или догрузиться (стриминг) в любой момент
local BUTTON_W, BUTTON_KEY_W, BUTTON_H = 84, 116, 28 -- видимая плашка, px холста; KEY_W — когда в подписи есть клавиша
local HIT_X, HIT_Y = 12, 10 -- прозрачный запас вокруг плашки с каждой стороны: пальцем легче попасть
local TORSO_Y = -0.4 -- от центра HumanoidRootPart, стады: и издалека плашка не заходит на голову
local PLATE = Color3.fromRGB(58, 62, 72)
local PLATE_STATE = { [Enum.GuiState.Hover] = Color3.fromRGB(78, 84, 98), [Enum.GuiState.Press] = Color3.fromRGB(38, 41, 48) }
local CACHE_TIME = 5
local RETRIES, RETRY_DELAY = 5, 0.8 -- профиль игрока, который только вошёл, ещё грузится

local player = Players.LocalPlayer
local playerGui, remote, canOpen = nil, nil, nil
local scale = 1
local window = nil
local shown = nil -- показанная кнопка { gui, w }: пересчитываем при смене размера экрана
local cache = {} -- [UserId] = { at, data }
local request = 0 -- номер последнего запроса: ответ на прошлый не попадёт в новое окно

local function load(userId)
	request += 1
	local mine = request
	local saved = cache[userId]
	if saved and os.clock() - saved.at < CACHE_TIME then
		window:setProfile(saved.data)
		return
	end
	for _ = 1, RETRIES do
		local ok, data, reason = pcall(remote.InvokeServer, remote, userId)
		if mine ~= request or not window:isOpen() then
			return
		end
		if ok and data then
			cache[userId] = { at = os.clock(), data = data }
			window:setProfile(data)
			return
		end
		if reason == "left" then
			window:setNote("Ойыннан шықты")
			return
		end
		task.wait(RETRY_DELAY)
		if mine ~= request or not window:isOpen() then
			return
		end
	end
	window:setNote("Жүктелмеді")
end

local function view(target)
	if not target.Parent or not canOpen() or window:isOpen() then
		return
	end
	window:view({ id = target.UserId, name = target.Name, displayName = target.DisplayName })
	task.spawn(load, target.UserId)
end

local function buttonSize(w)
	return UDim2.fromOffset((w + HIT_X * 2) * scale, (BUTTON_H + HIT_Y * 2) * scale)
end

-- Кнопка на игроке. Нажатие мышью или пальцем открывает окно напрямую, клавишу E обрабатывает сам промпт
local function showButton(prompt, inputType)
	local target = Players:GetPlayerFromCharacter(prompt.Parent and prompt.Parent.Parent)
	if not target then
		return
	end
	local key = inputType == Enum.ProximityPromptInputType.Keyboard
	local w = key and BUTTON_KEY_W or BUTTON_W
	local trove = Trove.new()
	local gui = trove:Add(StudKit.make("BillboardGui", {
		Name = "ProfileButton",
		ResetOnSpawn = false,
		Active = true, -- иначе касания уходят в мир
		AlwaysOnTop = true,
		LightInfluence = 0,
		Adornee = prompt.Parent,
		Size = buttonSize(w),
		StudsOffsetWorldSpace = Vector3.new(0, TORSO_Y, 0),
	}, playerGui))
	shown = { gui = gui, w = w }
	local button = StudKit.make("TextButton", {
		Name = "Open",
		BackgroundTransparency = 1,
		Text = "",
		Size = UDim2.fromScale(1, 1),
	}, gui)
	local plate = StudKit.make("Frame", {
		Name = "Plate",
		BackgroundColor3 = PLATE,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(w / (w + HIT_X * 2), BUTTON_H / (BUTTON_H + HIT_Y * 2)),
	}, button)
	StudKit.make("UICorner", { CornerRadius = UDim.new(0.28, 0) }, plate)
	StudKit.stroke(plate, Color3.fromRGB(150, 156, 168), 1.5, 0.35)
	StudKit.text(plate, {
		Name = "Label",
		Text = key and "Профиль · E" or "Профиль",
		Max = 34,
		Thickness = 1.5,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.84, 0.7),
	})
	trove:Connect(button:GetPropertyChangedSignal("GuiState"), function()
		plate.BackgroundColor3 = PLATE_STATE[button.GuiState] or PLATE
	end)
	trove:Connect(button.Activated, function()
		view(target)
	end)
	trove:Connect(prompt.PromptHidden, function()
		trove:Destroy()
	end)
	trove:Connect(prompt.Destroying, function()
		trove:Destroy()
	end)
end

local function attach(other)
	local root = other.Character and other.Character:FindFirstChild("HumanoidRootPart")
	if not root or root:FindFirstChild(PROMPT) then
		return
	end
	local prompt = StudKit.make("ProximityPrompt", {
		Name = PROMPT,
		ActionText = "Профиль",
		ObjectText = other.DisplayName,
		Style = Enum.ProximityPromptStyle.Custom,
		KeyboardKeyCode = Enum.KeyCode.E,
		MaxActivationDistance = DISTANCE,
		RequiresLineOfSight = false, -- стол между игроками не мешает
	}, root)
	prompt.Triggered:Connect(function()
		view(other)
	end)
end

function ProfileViewer.setEnabled(value)
	ProximityPromptService.Enabled = value
end

function ProfileViewer.layout(m)
	scale = m.scale
	if shown then
		shown.gui.Size = buttonSize(shown.w)
	end
	window:layout(m)
end

function ProfileViewer.close()
	window:close()
end

-- props: { canvas, playerGui, remote, canOpen() -> можно ли сейчас открыть окно }
function ProfileViewer.start(props)
	playerGui, remote, canOpen = props.playerGui, props.remote, props.canOpen
	window = ProfileUi.new(props.canvas, nil, true)
	ProximityPromptService.PromptShown:Connect(function(prompt, inputType)
		if prompt.Name == PROMPT then
			showButton(prompt, inputType)
		end
	end)
	Players.PlayerRemoving:Connect(function(other)
		cache[other.UserId] = nil
		window:onLeft(other.UserId)
	end)
	task.spawn(function()
		while true do
			for _, other in Players:GetPlayers() do
				if other ~= player then
					attach(other)
				end
			end
			task.wait(REFRESH)
		end
	end)
end

return ProfileViewer
