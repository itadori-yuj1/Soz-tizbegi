-- Ежедневная награда: раз в сутки (UTC), семь дней по кругу. Пропущенный день круг не сбрасывает.
-- Суммы в Config.DAILY_REWARDS, доллары начисляет только DataService.grantCash.
--
-- Когда и какой день взят, лежит в отдельном хранилище SozDaily_v1: { day, step }. Отметка ставится
-- атомарно (UpdateAsync) ДО начисления, поэтому второй вызов, второй сервер или перезаход ничего не добавят.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local DataService = require(script.Parent.DataService)

local DailyRewards = {}

local STORE_NAME = "SozDaily_v1"
local DAY = 86400
local REWARDS = Config.DAILY_REWARDS

-- В неопубликованном плейсе GetDataStore сам бросает ошибку (см. DataService)
local storeOk, store = pcall(DataStoreService.GetDataStore, DataStoreService, STORE_NAME)
local studioMemory = {} -- [key] = запись: в Studio без доступа к API отметки живут до конца запуска
local records = {} -- [Player] = { day, step }: step — последний взятый день круга, 0 — ещё ни одного
local busy = {} -- [Player] = true, пока идёт запрос к хранилищу

local function parse(saved)
	saved = type(saved) == "table" and saved or {}
	local step = math.floor(tonumber(saved.step) or 0)
	return { day = math.floor(tonumber(saved.day) or 0), step = math.clamp(step, 0, #REWARDS) }
end

-- change(saved) возвращает новую запись или nil (ничего не менять). Возвращает true, если запрос прошёл.
local function update(key, change)
	local ok, err = storeOk, store
	if storeOk then
		ok, err = pcall(store.UpdateAsync, store, key, change)
	end
	if ok then
		return true
	end
	if not RunService:IsStudio() then
		warn("[DailyRewards] хранилище недоступно:", err)
		return false
	end
	local new = change(studioMemory[key])
	if new then
		studioMemory[key] = new
	end
	return true
end

local function load(key)
	local record = nil
	local ok = update(key, function(saved)
		record = parse(saved)
		return nil
	end)
	return ok and record or nil
end

-- Возвращает запись после попытки взять награду или nil, если хранилище не ответило
local function claim(player, key)
	local today = os.time() // DAY
	local before, record, taken
	local ok = update(key, function(saved)
		before, record, taken = saved, parse(saved), nil
		if record.day >= today then
			return nil -- сегодня уже взято, в том числе на другом сервере
		end
		taken = record.step % #REWARDS + 1
		record = { day = today, step = taken }
		return record
	end)
	if not ok then
		return nil
	end
	if taken then
		if not player.Parent or not DataService.isLoaded(player) then
			-- вышел, пока шёл запрос: доллары начислять некому, возвращаем отметку
			update(key, function(saved)
				local now = parse(saved)
				return now.day == today and now.step == taken and (before or { day = 0, step = 0 }) or nil
			end)
			return nil
		end
		DataService.grantCash(player, REWARDS[taken])
		task.spawn(DataService.save, player) -- не ждём автосохранения
	end
	return record
end

-- wantClaim = true: взять награду, иначе только узнать состояние.
-- Возвращает { step, canClaim, left } (left — секунд до новых суток) или nil и причину.
function DailyRewards.request(player, wantClaim)
	if busy[player] then
		return nil, "busy"
	end
	if wantClaim == true and not DataService.isLoaded(player) then
		return nil, "loading"
	end
	local record = records[player]
	if not record or (wantClaim == true and record.day < os.time() // DAY) then
		busy[player] = true
		local key = "p_" .. player.UserId
		record = if wantClaim == true then claim(player, key) else load(key)
		busy[player] = nil
		if not record then
			return nil, "store"
		end
		if player.Parent then
			records[player] = record
		end
	end
	local now = os.time()
	return { step = record.step, canClaim = record.day < now // DAY, left = DAY - now % DAY }
end

-- remote: RemoteFunction DailyReward (клиент -> сервер: true — взять, false — узнать)
function DailyRewards.init(remote)
	remote.OnServerInvoke = DailyRewards.request
	Players.PlayerRemoving:Connect(function(player)
		records[player] = nil
		busy[player] = nil
	end)
end

return DailyRewards
