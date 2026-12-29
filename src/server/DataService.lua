-- Профиль игрока: монеты, купленные звуковые паки, выбранный пак. Хранится в DataStore
-- с блокировкой сессии (session locking): профиль «принадлежит» одному серверу за раз.
--
-- Как работает блокировка:
--  * при загрузке сервер атомарно (UpdateAsync) пишет в профиль lock = { jobId, time };
--  * если лок держит другой живой сервер, ждём освобождения до LOAD_WAIT секунд (игрок только что ушёл
--    с другого сервера, лок снимется при его выходе); не дождались: игрока выкидываем с просьбой зайти позже;
--  * лок обновляется при каждом автосохранении (AUTOSAVE_SECONDS); лок старше LOCK_TIMEOUT считается
--    протухшим (сервер упал) и перехватывается: вход не блокируется надолго после сбоя;
--  * при выходе игрока лок снимается финальным сохранением;
--  * если при сохранении видим чужой лок (нас перехватили), НЕ перезаписываем данные и выкидываем игрока.
--
-- Запросов мало: одно UpdateAsync на игрока раз в AUTOSAVE_SECONDS плюс загрузка/выход.
--
-- Студия: включи Game Settings -> Security -> "Enable Studio Access to API Services".
-- Без этого в Studio профиль живёт в памяти и не сохраняется. На живом сервере при недоступном
-- DataStore игрок получает кик, а покупки за Robux откладываются (NotProcessedYet), а не теряются.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local KeySoundsConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("KeySoundsConfig"))

local DataService = {}

local STORE_NAME = "SozProfile_v1"
local AUTOSAVE_SECONDS = 90
local LOCK_TIMEOUT = 240 -- лок без обновления дольше этого = сервер упал, можно перехватить
local LOAD_WAIT = 25 -- сколько ждём освобождения лока на другом сервере (больше SAVE_WAIT_RELEASE + запись)
local RETRY_DELAY = 3

-- В неопубликованном плейсе (локальный .rbxl) GetDataStore сам бросает ошибку. Без pcall модуль не
-- загрузится, и вместе с ним упадёт весь сервер. При неудаче в store лежит текст ошибки (см. tryClaim).
local storeOk, store = pcall(DataStoreService.GetDataStore, DataStoreService, STORE_NAME)
local profiles = {} -- [Player] = { data = {...}, key = string, persist = bool, lost = bool, saving = bool, released = bool, releaseOk = bool? }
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

-- Пытаемся занять профиль. Возвращает: ok (запрос прошёл), claimed (лок наш), existing (прежние данные)
local function tryClaim(key)
	local claimed, existing = false, nil
	local ok, err = pcall(function()
		if not storeOk then
			error(store, 0) -- дальше решает load: в Studio играем без сохранения, на живом сервере кик
		end
		store:UpdateAsync(key, function(old)
			local lock = old and old.lock
			if lock and lock.jobId ~= game.JobId and os.time() - (lock.time or 0) < LOCK_TIMEOUT then
				claimed = false
				return nil -- чужой живой лок: ничего не меняем
			end
			claimed = true
			existing = old
			local new = old and table.clone(old) or {}
			new.lock = { jobId = game.JobId, time = os.time() }
			return new
		end)
	end)
	return ok, err, claimed, existing
end

local function applyExisting(data, saved)
	if type(saved) ~= "table" then
		return
	end
	data.coins = math.max(0, math.floor(tonumber(saved.coins) or 0))
	if type(saved.owned) == "table" then
		for id, v in saved.owned do
			if v == true and KeySoundsConfig.get(id) then
				data.owned[id] = true
			end
		end
	end
	if type(saved.equipped) == "string" then
		data.equipped = saved.equipped
	end
end

function DataService.load(player)
	local key = "p_" .. player.UserId
	local deadline = os.clock() + LOAD_WAIT
	local ok, err, claimed, existing

	repeat
		ok, err, claimed, existing = tryClaim(key)
		if not ok or claimed then
			break
		end
		task.wait(RETRY_DELAY) -- лок держит другой сервер: возможно, игрок только что оттуда ушёл
	until os.clock() > deadline or player.Parent == nil

	if player.Parent == nil then
		return
	end

	local entry = { data = defaultData(), key = key, persist = true, lost = false }

	if not ok then
		if RunService:IsStudio() then
			entry.persist = false
			warn("[DataService] DataStore недоступен, в Studio работаем без сохранения:", err)
		else
			warn("[DataService] не удалось загрузить профиль:", err)
			player:Kick("Не удалось загрузить профиль. Зайдите ещё раз через минуту.")
			return
		end
	elseif not claimed then
		player:Kick("Профиль ещё занят на другом сервере. Зайдите ещё раз через минуту.")
		return
	else
		applyExisting(entry.data, existing)
	end

	if not entry.data.owned[entry.data.equipped] then
		entry.data.equipped = KeySoundsConfig.DEFAULT_ID
	end
	profiles[player] = entry
	sync(player)
end

-- Сохраняет профиль и продлевает лок. release = true: снять лок (выход игрока).
-- Возвращает true, если данные в безопасности.
--
-- Одновременно для игрока идёт не больше одного UpdateAsync (флаг entry.saving):
--  * DataService.save ждёт текущее сохранение и пишет само: покупка подтверждается только реальной записью;
--  * DataService.autosave пропускает такт, если сохранение уже идёт: потоки не копятся при тормозах DataStore;
--  * финальное (release) выполняется ровно один раз, даже если его вызвали и PlayerRemoving, и BindToClose;
--    второй вызов ждёт результат первого.
local SAVE_WAIT = 20 -- сколько обычное сохранение (покупка) ждёт текущее, дольше: считаем неудачей
-- Финальное ждёт меньше: пока оно не закончится, другой сервер ждёт лок (LOAD_WAIT)
local SAVE_WAIT_RELEASE = 8

local writeProfile -- объявлено ниже

local function waitUntil(cond, limit)
	local started = os.clock()
	while not cond() and os.clock() - started < (limit or SAVE_WAIT) do
		task.wait(0.1)
	end
	return cond()
end

function DataService.save(player, release)
	local entry = profiles[player]
	if not entry then
		return true
	end
	if entry.released then
		if not release then
			-- финальное сохранение уже началось: новые изменения (покупка) в него могли не попасть,
			-- поэтому не подтверждаем. Roblox повторит ProcessReceipt в следующей сессии.
			return false
		end
		-- второй вызов финального (PlayerRemoving + BindToClose): ждём итог первого
		waitUntil(function()
			return entry.releaseOk ~= nil
		end)
		return entry.releaseOk == true
	end
	if release then
		entry.released = true -- с этого момента автосохранения не стартуют
	end
	if not waitUntil(function()
		return not entry.saving
	end, release and SAVE_WAIT_RELEASE or SAVE_WAIT) then
		-- предыдущее сохранение зависло: не подтверждаем (покупка останется NotProcessedYet)
		if release then
			entry.releaseOk = false
		end
		return false
	end
	entry.saving = true
	local ok = writeProfile(player, entry, release == true)
	entry.saving = false
	if release then
		entry.releaseOk = ok
	end
	return ok
end

-- Для периодического автосохранения: если сохранение уже идёт или игрок выходит, просто пропускаем
function DataService.autosave(player)
	local entry = profiles[player]
	if not entry or entry.saving or entry.released then
		return
	end
	DataService.save(player, false)
end

function writeProfile(player, entry, release)
	if not entry.persist then
		return RunService:IsStudio() -- вне Studio без сохранения нельзя подтверждать покупки
	end
	if entry.lost then
		return false
	end

	local lostLock = false
	local ok, err = pcall(function()
		store:UpdateAsync(entry.key, function(old)
			local lock = old and old.lock
			if lock and lock.jobId ~= game.JobId then
				lostLock = true
				return nil -- нас перехватили: чужие данные не затираем
			end
			lostLock = false
			local new = table.clone(entry.data)
			if not release then
				new.lock = { jobId = game.JobId, time = os.time() }
			end
			return new
		end)
	end)

	if lostLock then
		entry.lost = true
		warn("[DataService] профиль перехвачен другим сервером:", player.Name)
		if player.Parent then
			player:Kick("Сессия профиля потеряна. Зайдите ещё раз.")
		end
		return false
	end
	if not ok then
		warn("[DataService] ошибка сохранения:", err)
		return false
	end
	return true
end

-- Профиль загружен (в Studio без API тоже true: профиль живёт в памяти)
function DataService.isLoaded(player)
	return profiles[player] ~= nil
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
		DataService.save(player, true) -- финальное сохранение и снятие лока
		profiles[player] = nil
	end)

	-- Завершение сервера: сохраняем всех параллельно, но не дольше ~25 с (лимит BindToClose 30 с)
	game:BindToClose(function()
		local pending = 0
		for player in profiles do
			pending += 1
			task.spawn(function()
				DataService.save(player, true)
				pending -= 1
			end)
		end
		local started = os.clock()
		while pending > 0 and os.clock() - started < 25 do
			task.wait(0.1)
		end
	end)

	-- Автосохранение + продление лока (одно UpdateAsync на игрока раз в AUTOSAVE_SECONDS)
	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_SECONDS)
			for player in profiles do
				task.spawn(DataService.autosave, player)
			end
		end
	end)
end

return DataService
