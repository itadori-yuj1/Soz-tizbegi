-- Тир партии за столом с людьми и приз за неё. Приз платит игра: с игроков ничего не списывается.
--
-- Тир выбирается один раз при старте: самый высокий, порог которого есть на балансе у каждого участника.
-- Если кому-то не хватает даже до первого, берётся первый. Вышедший игрок тир уже не меняет.
--
-- Каждому игроку за партию начисляется не больше одного раза. Защита держится на matchId:
-- повторный вызов и вызов после close ничего не дают.

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local DataService = require(script.Parent.DataService)

local MatchTiers = {}

local open = {} -- [matchId] = { tier = строка Config.MATCH_TIERS, paid = { [UserId] = true }, won = bool }

-- balances: балансы всех участников. Возвращает строку Config.MATCH_TIERS
function MatchTiers.pick(balances)
	local lowest = math.huge
	for _, cash in balances do
		lowest = math.min(lowest, cash)
	end
	local tier = Config.MATCH_TIERS[1]
	for _, t in Config.MATCH_TIERS do
		if lowest >= t.MIN and t.MIN > tier.MIN then
			tier = t
		end
	end
	return tier
end

-- Начало партии. Возвращает matchId и тир
function MatchTiers.start(players)
	local balances = {}
	for i, player in players do
		local profile = DataService.snapshot(player)
		balances[i] = profile and profile.cash or 0
	end
	local id = HttpService:GenerateGUID(false)
	local tier = MatchTiers.pick(balances)
	open[id] = { tier = tier, paid = {}, won = false }
	return id, tier
end

-- Награда игрока за засчитанную партию: победителю приз тира, остальным CASH_PLAY.
-- Возвращает начисленное или nil, если по этому matchId игроку уже начисляли либо партия закрыта.
function MatchTiers.award(matchId, player, isWinner)
	local match = open[matchId]
	if not match or match.paid[player.UserId] or (isWinner and match.won) then
		return nil
	end
	match.paid[player.UserId] = true -- до начисления: повторный вызов уже не пройдёт
	match.won = match.won or isWinner
	local cash = isWinner and match.tier.CASH_WIN or Config.CASH_PLAY
	DataService.grantCash(player, cash)
	return cash
end

-- Партия закончилась или прервана: больше по этому matchId не начисляется
function MatchTiers.close(matchId)
	open[matchId] = nil
end

return MatchTiers
