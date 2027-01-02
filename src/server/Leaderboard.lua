-- Рейтинг игроков этого сервера: победы, серия побед с людьми и баланс.
-- Числа берём из готовых снимков профилей (DataService.snapshot), запросов к DataStore нет.
-- Отдаётся только по запросу клиента, то есть при открытии окна.

local Players = game:GetService("Players")

local DataService = require(script.Parent.DataService)

local Leaderboard = {}

local CACHE_TIME = 3 -- с: столько один список раздаётся всем
local cached, cachedAt = nil, -math.huge

local function above(a, b)
	for _, field in { "wins", "streak", "cash" } do
		if a[field] ~= b[field] then
			return a[field] > b[field]
		end
	end
	return a.userId < b.userId
end

-- Список { userId, name, wins, streak, cash } по убыванию. Игроков без загруженного профиля в нём нет.
function Leaderboard.get()
	if cached and os.clock() - cachedAt < CACHE_TIME then
		return cached
	end
	local rows = {}
	for _, player in Players:GetPlayers() do
		local s = DataService.snapshot(player)
		if s then
			table.insert(
				rows,
				{ userId = player.UserId, name = player.DisplayName, wins = s.wins, streak = s.streak, cash = s.cash }
			)
		end
	end
	table.sort(rows, above)
	cached, cachedAt = rows, os.clock()
	return rows
end

-- remote: RemoteFunction Leaderboard (клиент -> сервер, без аргументов)
function Leaderboard.init(remote)
	remote.OnServerInvoke = Leaderboard.get
end

return Leaderboard
