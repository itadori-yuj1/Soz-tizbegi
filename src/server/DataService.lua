-- Профиль игрока: виртуальные доллары (cash), купленные звуковые паки, выбранный пак. Хранится в DataStore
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
local RELEASE_TRIES = 3 -- финальное сохранение: сколько раз пробуем записать
local RELEASE_RETRY_DELAY = 2

-- В неопубликованном плейсе (локальный .rbxl) GetDataStore сам бросает ошибку. Без pcall модуль не
-- загрузится, и вместе с ним упадёт весь сервер. При неудаче в store лежит текст ошибки (см. tryClaim).
local storeOk, store = pcall(DataStoreService.GetDataStore, DataStoreService, STORE_NAME)
local profiles = {} -- [Player] = { data = {...}, key = string, persist = bool, lost = bool, saving = bool, released = bool, releaseOk = bool? }
local releasing = {} -- [key] = true, пока идёт финальное сохранение
local loading = 0 -- сколько загрузок профиля сейчас идёт
local closing = false -- сервер закрывается
local syncHandler = nil

local function defaultData()
	return {
		cash = 0, -- виртуальные доллары, существуют только внутри игры
		owned = { [KeySoundsConfig.DEFAULT_ID] = true },
		equipped = KeySoundsConfig.DEFAULT_ID,
		-- серия побед: только партии с людьми (recordMatch)
		streak = 0, -- побед подряд
		bestStreak = 0,
		-- игра против бота
		points = 0,
		botDay = 0, -- сутки UTC, к которым относится botCoins
		botCoins = 0, -- долларов получено с ботов за эти сутки (имя поля прежнее)
		-- статистика для окна «Профиль»: все засчитанные партии, с людьми и с ботом
		wins = 0,
		words = 0, -- принятых слов
		playTime = 0, -- секунд в игре
	}
end

function DataService.setSyncHandler(fn)
	syncHandler = fn
end

-- Добавляет в профиль время с прошлого вызова, целыми секундами
local function countTime(entry)
	local passed = math.floor(os.clock() - entry.timeMark)
	entry.timeMark += passed
	entry.data.playTime += passed
end

function DataService.snapshot(player)
	local entry = profiles[player]
	if not entry then
		return nil
	end
	countTime(entry)
	return {
		cash = entry.data.cash,
		owned = table.clone(entry.data.owned),
		equipped = entry.data.equipped,
		points = entry.data.points,
		streak = entry.data.streak,
		bestStreak = entry.data.bestStreak,
		wins = entry.data.wins,
		words = entry.data.words,
		playTime = entry.data.playTime,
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
	-- До перехода на доллары баланс лежал в coins: 1 монета = $1. Если cash уже есть, coins не читаем,
	-- поэтому повторная загрузка ничего не прибавляет.
	data.cash = math.max(0, math.floor(tonumber(saved.cash) or tonumber(saved.coins) or 0))
	-- в старых профилях этих полей нет: остаются нули
	for _, field in { "points", "streak", "bestStreak", "botDay", "botCoins", "wins", "words", "playTime" } do
		data[field] = math.max(0, math.floor(tonumber(saved[field]) or 0))
	end
	data.wins = math.max(data.wins, data.bestStreak) -- побед не меньше, чем в лучшей серии: раньше их не считали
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

-- Игрок вышел, пока профиль загружался: снимаем свой лок, иначе следующий вход ждёт LOCK_TIMEOUT
local function releaseClaim(key)
	local ok, err = pcall(function()
		store:UpdateAsync(key, function(old)
			if not old or not old.lock or old.lock.jobId ~= game.JobId then
				return nil
			end
			local new = table.clone(old)
			new.lock = nil
			return new
		end)
	end)
	if not ok then
		warn("[DataService] не удалось снять лок:", err)
	end
end

function DataService.load(player)
	local key = "p_" .. player.UserId
	local deadline = os.clock() + LOAD_WAIT
	local ok, err, claimed, existing

	-- игрок вернулся на этот же сервер раньше, чем дописалось его финальное сохранение
	while releasing[key] and os.clock() < deadline do
		task.wait(0.1)
	end

	repeat
		ok, err, claimed, existing = tryClaim(key)
		if ok and claimed then
			break
		end
		if not ok and (not storeOk or RunService:IsStudio()) then
			break -- повторять бессмысленно: плейс не опубликован или в Studio нет доступа к API
		end
		task.wait(RETRY_DELAY) -- сбой DataStore или лок держит другой сервер
	until os.clock() > deadline or player.Parent == nil or closing

	if player.Parent == nil or closing then
		if ok and claimed and (closing or not Players:GetPlayerByUserId(player.UserId)) then
			releaseClaim(key)
		end
		return
	end

	local entry = { data = defaultData(), key = key, persist = true, lost = false, timeMark = os.clock() }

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
		releasing[entry.key] = true
	end
	if not waitUntil(function()
		return not entry.saving
	end, release and SAVE_WAIT_RELEASE or SAVE_WAIT) then
		-- предыдущее сохранение зависло: не подтверждаем (покупка останется NotProcessedYet)
		if release then
			entry.releaseOk = false
			releasing[entry.key] = nil
		end
		return false
	end
	entry.saving = true
	local ok = writeProfile(player, entry, release == true)
	if release then
		for _ = 2, RELEASE_TRIES do
			if ok or entry.lost or not entry.persist then
				break
			end
			task.wait(RELEASE_RETRY_DELAY)
			ok = writeProfile(player, entry, true)
		end
	end
	entry.saving = false
	if release then
		entry.releaseOk = ok
		releasing[entry.key] = nil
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
	countTime(entry)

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
			-- Копия для серверов со старым кодом: они знают только coins и при сохранении стирают cash
			new.coins = new.cash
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

function DataService.grantCash(player, amount)
	local entry = profiles[player]
	if not entry or amount <= 0 then
		return
	end
	entry.data.cash += math.floor(amount)
	sync(player)
end

local function addMatch(data, won, words)
	data.wins += won and 1 or 0
	data.words += words or 0
end

-- Засчитанная партия за столом с людьми: статистика и серия побед, доллары начисляет grantCash.
-- won: true — победа, серия +1; false — поражение или выход, серия 0; nil — ничья, серия прежняя
function DataService.recordMatch(player, won, words)
	local entry = profiles[player]
	if not entry then
		return
	end
	local data = entry.data
	addMatch(data, won, words)
	if won ~= nil then
		data.streak = won and data.streak + 1 or 0
		data.bestStreak = math.max(data.bestStreak, data.streak)
	end
	sync(player)
end

-- Итог партии с ботом: серию побед она не меняет. result = { won, words, points, cash, cashPerDay }, числа считает сервер.
-- Возвращает, что начислено на самом деле (доллары ограничены суточным пределом), или nil без профиля.
function DataService.recordBotMatch(player, result)
	local entry = profiles[player]
	if not entry then
		return nil
	end
	local data = entry.data
	local day = os.time() // 86400
	if data.botDay ~= day then
		data.botDay, data.botCoins = day, 0
	end
	local cash = math.clamp(result.cash, 0, math.max(0, result.cashPerDay - data.botCoins))
	data.botCoins += cash
	data.cash += cash
	data.points += result.points
	addMatch(data, result.won, result.words)
	sync(player)
	return {
		cash = cash,
		points = result.points,
		capped = cash < result.cash,
	}
end

function DataService.spendCash(player, amount)
	local entry = profiles[player]
	if not entry or amount < 0 or entry.data.cash < amount then
		return false
	end
	entry.data.cash -= amount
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

local function startLoad(player)
	loading += 1
	DataService.load(player)
	loading -= 1
end

function DataService.init()
	Players.PlayerAdded:Connect(function(player)
		task.spawn(startLoad, player)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(startLoad, player)
	end

	Players.PlayerRemoving:Connect(function(player)
		DataService.save(player, true) -- финальное сохранение и снятие лока
		profiles[player] = nil
	end)

	-- Завершение сервера: сохраняем всех параллельно, но не дольше ~25 с (лимит BindToClose 30 с)
	game:BindToClose(function()
		closing = true -- незаконченные загрузки снимут свой лок сами, ждём их ниже
		local pending = 0
		for player in profiles do
			pending += 1
			task.spawn(function()
				DataService.save(player, true)
				pending -= 1
			end)
		end
		local started = os.clock()
		while (pending > 0 or loading > 0) and os.clock() - started < 25 do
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
