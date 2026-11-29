-- Профиль игрока: монеты, купленные звуковые паки, выбранный пак. Хранится в DataStore.
-- Всё меняется только на сервере; клиент получает снимок через syncHandler (см. ShopService).
--
-- ВАЖНО для тестов в Studio: включи Game Settings -> Security -> "Enable Studio Access to API Services",
-- иначе DataStore недоступен. В этом случае профиль живёт только в памяти и НЕ сохраняется
-- (флаг persist = false), чтобы не затереть реальные данные.
-- Упрощение MVP: нет блокировки сессий. Если игрок одновременно зайдёт на два сервера, данные могут разойтись.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local KeySoundsConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("KeySoundsConfig"))

local DataService = {}

local STORE_NAME = "SozProfile_v1"
local AUTOSAVE_SECONDS = 120

local store = DataStoreService:GetDataStore(STORE_NAME)
local profiles = {} -- [Player] = { data = {...}, persist = bool }
local syncHandler = nil

local function defaultData()
	return {
		coins = 0,
		owned = { [KeySoundsConfig.DEFAULT_ID] = true },
		equipped = KeySoundsConfig.DEFAULT_ID,
	}
end

function DataService.setSyncHandler(fn)
	syncHandler = fn
end

function DataService.snapshot(player)
	local entry = profiles[player]
	if not entry then
		return nil
	end
	return {
		coins = entry.data.coins,
		owned = table.clone(entry.data.owned),
		equipped = entry.data.equipped,
	}
end

local function sync(player)
	if syncHandler and profiles[player] then
		syncHandler(player, DataService.snapshot(player))
	end
end

function DataService.load(player)
	local entry = { data = defaultData(), persist = true }
	local ok, result = pcall(function()
		return store:GetAsync("p_" .. player.UserId)
	end)
	if ok then
		if type(result) == "table" then
			local d = entry.data
			d.coins = math.max(0, math.floor(tonumber(result.coins) or 0))
			if type(result.owned) == "table" then
				for id, v in result.owned do
					if v == true and KeySoundsConfig.get(id) then
						d.owned[id] = true
					end
				end
			end
			if type(result.equipped) == "string" then
				d.equipped = result.equipped
			end
		end
	else
		entry.persist = false
		warn("[DataService] не удалось загрузить профиль, работаем без сохранения:", result)
	end
	if not entry.data.owned[entry.data.equipped] then
		entry.data.equipped = KeySoundsConfig.DEFAULT_ID
	end
	if player.Parent == nil then
		return -- игрок успел выйти
	end
	profiles[player] = entry
	sync(player)
end

-- true, если сохранено (или сохранять нечего / нельзя)
function DataService.save(player)
	local entry = profiles[player]
	if not entry or not entry.persist then
		return true
	end
	local ok, err = pcall(function()
		store:UpdateAsync("p_" .. player.UserId, function()
			return entry.data
		end)
	end)
	if not ok then
		warn("[DataService] ошибка сохранения:", err)
	end
	return ok
end

function DataService.owns(player, packId)
	local entry = profiles[player]
	return entry ~= nil and entry.data.owned[packId] == true
end

function DataService.grantCoins(player, amount)
	local entry = profiles[player]
	if not entry or amount <= 0 then
		return
	end
	entry.data.coins += math.floor(amount)
	sync(player)
end

function DataService.spendCoins(player, amount)
	local entry = profiles[player]
	if not entry or amount < 0 or entry.data.coins < amount then
		return false
	end
	entry.data.coins -= amount
	sync(player)
	return true
end

-- Выдаёт пак и сразу делает его выбранным
function DataService.grantPack(player, packId)
	local entry = profiles[player]
	if not entry or not KeySoundsConfig.get(packId) then
		return false
	end
	entry.data.owned[packId] = true
	entry.data.equipped = packId
	sync(player)
	return true
end

function DataService.equip(player, packId)
	local entry = profiles[player]
	if not entry or not entry.data.owned[packId] then
		return false
	end
	entry.data.equipped = packId
	sync(player)
	return true
end

function DataService.init()
	Players.PlayerAdded:Connect(function(player)
		task.spawn(DataService.load, player)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(DataService.load, player)
	end

	Players.PlayerRemoving:Connect(function(player)
		DataService.save(player)
		profiles[player] = nil
	end)

	game:BindToClose(function()
		for player in profiles do
			DataService.save(player)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_SECONDS)
			for player in profiles do
				DataService.save(player)
			end
		end
	end)
end

return DataService
