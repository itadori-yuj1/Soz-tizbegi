-- Громкость игрока из окна «Баптаулар». Своё хранилище, отдельно от профиля: сбой здесь не заденет доллары и паки.
-- Клиент присылает только изменённые каналы. Известны ли они и верны ли числа, проверяет AudioConfig.clean.
--
-- В DataStore пишем изменения поверх сохранённого, а не всю таблицу: если загрузка не удалась,
-- остальные каналы игрока не сбросятся на значения по умолчанию.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AudioConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("AudioConfig"))

local AudioSettings = {}

local STORE_NAME = "SozSettings_v1"
local SAVE_DELAY = 8 -- с: все изменения за это время уходят одной записью
local TRIES, RETRY_DELAY = 3, 2
local CLOSE_WAIT = 20 -- с: сколько сервер ждёт записи при закрытии (лимит BindToClose — 30)
local RATE_MAX, RATE_WINDOW = 10, 5 -- не больше 10 сообщений за 5 с; клиент шлёт не чаще раза в 0,6 с

-- В неопубликованном плейсе GetDataStore бросает ошибку: тогда громкость живёт до выхода из игры
local storeOk, store = pcall(DataStoreService.GetDataStore, DataStoreService, STORE_NAME)

local sessions = {} -- [Player] = { key, pending = { [Id] = % }, scheduled, writing, rateAt, rateCount }
local finishing = 0 -- сколько последних записей сейчас идёт

-- true — сохранено или сохранять нечего
local function write(session)
	if not storeOk or next(session.pending) == nil then
		return true
	end
	local batch = session.pending
	session.pending, session.writing = {}, true
	local ok, err = pcall(store.UpdateAsync, store, session.key, function(old)
		local data = type(old) == "table" and old or {}
		local audio = AudioConfig.clean(data.audio)
		for id, percent in batch do
			audio[id] = percent
		end
		data.audio = audio
		return data
	end)
	session.writing = false
	if not ok then
		warn("[AudioSettings] не сохранилось:", err)
		for id, percent in batch do
			if session.pending[id] == nil then -- за время записи могло прийти значение новее
				session.pending[id] = percent
			end
		end
	end
	return ok
end

local function saveSoon(player, session)
	if session.scheduled then
		return
	end
	session.scheduled = true
	task.delay(SAVE_DELAY, function()
		session.scheduled = false
		if sessions[player] ~= session then
			return -- игрок вышел, пишет finish
		end
		if session.writing or not write(session) or next(session.pending) then
			saveSoon(player, session)
		end
	end)
end

-- Последняя запись: выход игрока или закрытие сервера. Второй вызов для того же игрока ничего не делает
local function finish(player)
	local session = sessions[player]
	if not session then
		return
	end
	sessions[player] = nil
	finishing += 1
	for _ = 1, TRIES do
		while session.writing do
			task.wait(0.1)
		end
		if write(session) then
			break
		end
		task.wait(RETRY_DELAY)
	end
	finishing -= 1
end

-- Возвращает true, если хотя бы одно значение принято
function AudioSettings.receive(player, raw)
	local session = sessions[player]
	if not session then
		return false
	end
	local now = os.clock()
	if now - session.rateAt >= RATE_WINDOW then
		session.rateAt, session.rateCount = now, 0
	end
	session.rateCount += 1
	if session.rateCount > RATE_MAX then
		return false
	end
	local changes = AudioConfig.clean(raw)
	if next(changes) == nil then
		return false
	end
	for id, percent in changes do
		session.pending[id] = percent
	end
	saveSoon(player, session)
	return true
end

-- remote: RemoteEvent AudioSettings (клиент -> сервер: изменённые каналы; сервер -> клиент: сохранённые)
function AudioSettings.init(remote)
	local function onPlayer(player)
		if sessions[player] then
			return
		end
		local session = {
			key = "u_" .. player.UserId,
			pending = {},
			scheduled = false,
			writing = false,
			rateAt = -math.huge,
			rateCount = 0,
		}
		sessions[player] = session
		if not storeOk then
			return
		end
		for try = 1, TRIES do
			local ok, data = pcall(store.GetAsync, store, session.key)
			if sessions[player] ~= session then
				return
			elseif ok then
				if type(data) == "table" then
					remote:FireClient(player, AudioConfig.clean(data.audio))
				end
				return
			elseif try == TRIES then
				warn("[AudioSettings] не загрузилось:", data)
			else
				task.wait(RETRY_DELAY)
			end
		end
	end

	remote.OnServerEvent:Connect(AudioSettings.receive)
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayer, player)
	end
	Players.PlayerRemoving:Connect(finish)
	game:BindToClose(function()
		for player in table.clone(sessions) do
			task.spawn(finish, player)
		end
		local started = os.clock()
		while finishing > 0 and os.clock() - started < CLOSE_WAIT do
			task.wait(0.1)
		end
	end)
end

return AudioSettings
