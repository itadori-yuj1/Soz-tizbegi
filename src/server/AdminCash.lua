-- Выдача cash админу для тестов. Права, сумму и частоту проверяет только сервер: панель на клиенте —
-- лишь кнопки, подделанный вызов события обычному игроку ничего не даст.
--
-- Кто админ: владелец плейса (если плейс принадлежит пользователю, а не группе) и UserId из ADMIN_IDS.
-- В Studio правила те же, поэтому отказ обычному игроку можно проверить и там.
-- Список лежит на сервере и клиентам не отправляется.
--
-- Начисляет DataService.grantCash: тот же путь, что у наград, вместе с обновлением счётчика у игрока.

local Players = game:GetService("Players")

local DataService = require(script.Parent.DataService)

local AdminCash = {}

local ADMIN_IDS = {
	-- [123456789] = true, -- UserId ещё одного админа
}

local MAX_AMOUNT = 10000 -- долларов за один вызов
local COOLDOWN = 1 -- с между вызовами
local SAVE_DELAY = 3 -- с: несколько выдач подряд сохраняются одной записью
local DENY_LOG_EVERY = 30 -- с: чаще про одного и того же игрока в консоль не пишем

local lastCall = {} -- [Player] = os.clock() последнего вызова
local lastDenied = {} -- [Player] = os.clock() последней записи об отказе
local savePending = {} -- [Player] = true, пока ждёт сохранение

function AdminCash.isAdmin(player)
	if ADMIN_IDS[player.UserId] == true then
		return true
	end
	return game.CreatorType == Enum.CreatorType.User and game.CreatorId > 0 and player.UserId == game.CreatorId
end

local function who(player)
	return ("%s (%d)"):format(player.Name, player.UserId)
end

-- Целое число от 1 до MAX_AMOUNT. NaN и бесконечность не проходят: остаток от деления у них не 0
local function validAmount(amount)
	return type(amount) == "number" and amount % 1 == 0 and amount >= 1 and amount <= MAX_AMOUNT
end

-- Если игрок выйдет раньше, его профиль сохранит сам DataService
local function saveSoon(player)
	if savePending[player] then
		return
	end
	savePending[player] = true
	task.delay(SAVE_DELAY, function()
		savePending[player] = nil
		if player.Parent and not DataService.save(player) then
			warn(("[AdminCash] %s: сохранить сразу не удалось"):format(who(player))) -- повторит автосохранение
		end
	end)
end

-- Возвращает ответ для панели или nil, если игрок не админ (ему не отвечаем)
function AdminCash.grant(player, amount)
	local now = os.clock()
	if not AdminCash.isAdmin(player) then
		if now - (lastDenied[player] or -math.huge) >= DENY_LOG_EVERY then
			lastDenied[player] = now
			warn(("[AdminCash] отказ: %s не админ"):format(who(player)))
		end
		return nil
	end
	if now - (lastCall[player] or -math.huge) < COOLDOWN then
		return { kind = "result", ok = false, reason = "cooldown" }
	end
	lastCall[player] = now
	if not validAmount(amount) then
		warn(("[AdminCash] %s: сумма не принята"):format(who(player)))
		return { kind = "result", ok = false, reason = "amount" }
	end
	local before = DataService.snapshot(player)
	if not before then
		return { kind = "result", ok = false, reason = "loading" }
	end
	DataService.grantCash(player, amount)
	local cash = DataService.snapshot(player).cash
	print(("[AdminCash] %s: +%d, было %d, стало %d"):format(who(player), amount, before.cash, cash))
	saveSoon(player)
	return { kind = "result", ok = true, amount = amount, cash = cash }
end

-- remote: RemoteEvent AdminCash (клиент -> сервер: сумма; сервер -> только админу: { kind = "access" | "result" })
function AdminCash.init(remote)
	local function onPlayer(player)
		if AdminCash.isAdmin(player) then
			remote:FireClient(player, { kind = "access", max = MAX_AMOUNT })
		end
	end
	remote.OnServerEvent:Connect(function(player, amount)
		local reply = AdminCash.grant(player, amount)
		if reply then
			remote:FireClient(player, reply)
		end
	end)
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayer, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		lastCall[player], lastDenied[player], savePending[player] = nil, nil, nil
	end)
end

return AdminCash
