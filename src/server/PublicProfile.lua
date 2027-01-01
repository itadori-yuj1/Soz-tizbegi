-- Публичная часть профиля: её видят другие игроки в окне «Ойыншы профилі».
-- Берём готовый снимок профиля (DataService.snapshot), лишних запросов к DataStore нет.
-- Доллары, покупки и время в игре наружу не отдаём.

local Players = game:GetService("Players")

local DataService = require(script.Parent.DataService)

local PublicProfile = {}

local FIELDS = { "points", "wins", "streak", "bestStreak", "words", "equipped" }
local CACHE_TIME = 5 -- с: столько один и тот же срез раздаётся без нового снимка
local ASK_INTERVAL = 0.4 -- с: чаще один игрок спрашивать не может

local cache = {} -- [Player] = { at, data }
local askedAt = {} -- [Player] = os.clock() последнего запроса

-- Возвращает срез или nil и причину: "busy" (слишком часто), "left" (игрока нет на сервере), "loading"
function PublicProfile.get(viewer, userId)
	local now = os.clock()
	if askedAt[viewer] and now - askedAt[viewer] < ASK_INTERVAL then
		return nil, "busy"
	end
	askedAt[viewer] = now
	local target = type(userId) == "number" and userId % 1 == 0 and Players:GetPlayerByUserId(userId)
	if not target then
		return nil, "left"
	end
	local entry = cache[target]
	if entry and now - entry.at < CACHE_TIME then
		return entry.data
	end
	local snapshot = DataService.snapshot(target)
	if not snapshot then
		return nil, "loading"
	end
	local data = {}
	for _, field in FIELDS do
		data[field] = snapshot[field]
	end
	cache[target] = { at = now, data = data }
	return data
end

-- remote: RemoteFunction ViewProfile (клиент -> сервер: UserId)
function PublicProfile.init(remote)
	remote.OnServerInvoke = PublicProfile.get
	Players.PlayerRemoving:Connect(function(player)
		cache[player] = nil
		askedAt[player] = nil
	end)
end

return PublicProfile
