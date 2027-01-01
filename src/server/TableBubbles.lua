-- Бабл хода над столом: что сейчас происходит за столом, видят все игроки сервера.
-- Здесь только рассылка (RemoteEvent TableBubble), рисует клиент (TableBubble.lua).
--
-- Состояния (state):
--   typing — идёт ход: n набранных букв. Само слово не отправляется, подсмотреть его нельзя;
--   word   — слово отправлено: ok = true (принято) или false (ошибка), word и его длина n;
--   pause  — ход закончился без слова (время вышло, игрок ушёл);
--   none   — партия закончилась, бабл убирается.
-- В каждом событии id стола и who (UserId того, чей ход; у бота nil).

local TextService = game:GetService("TextService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local REJECT_INTERVAL = 0.4 -- ошибки подряд рассылаем не чаще

local TableBubbles = {}
TableBubbles.__index = TableBubbles

function TableBubbles.new(remote, id)
	return setmetatable({
		_remote = remote,
		_id = id,
		_state = "none",
		_who = nil,
		_typed = 0,
		_sentAt = -math.huge,
		_rejectedAt = -math.huge,
		_flush = nil, -- поток, который дошлёт последнее число букв
		_stage = 0, -- растёт с каждым состоянием, кроме typing: ответ фильтра не покажется в чужом ходу
	}, TableBubbles)
end

function TableBubbles:_send(state, word, ok, n)
	if self._flush then
		task.cancel(self._flush)
		self._flush = nil
	end
	self._state = state
	self._sentAt = os.clock()
	self._remote:FireAllClients({ id = self._id, state = state, who = self._who, word = word, ok = ok, n = n })
end

-- player: чей ход, nil у бота
function TableBubbles:turn(player)
	self._stage += 1
	self._who = player and player.UserId or nil
	self._typed = 0
	self:_send("typing", nil, nil, 0)
end

-- Не чаще Config.TYPING_INTERVAL. Последнее число не теряется: оно уйдёт, когда подойдёт время
function TableBubbles:typing(n)
	if n == self._typed then
		return
	end
	self._typed = n
	if self._flush then
		return
	end
	local wait = self._sentAt + Config.TYPING_INTERVAL - os.clock()
	if wait <= 0 then
		self:_send("typing", nil, nil, n)
		return
	end
	self._flush = task.delay(wait, function()
		self._flush = nil
		self:_send("typing", nil, nil, self._typed)
	end)
end

function TableBubbles:accepted(word)
	self._stage += 1
	self:_send("word", word, true, utf8.len(word))
end

-- known: слово есть в словаре. Остальное набрал игрок, и его увидит весь сервер, поэтому такой текст
-- сначала проходит фильтр Roblox. Не прошёл — вместо букв уходит только длина.
function TableBubbles:rejected(player, word, known)
	if os.clock() - self._rejectedAt < REJECT_INTERVAL then
		return
	end
	self._rejectedAt = os.clock()
	local n = word and utf8.len(word) or self._typed
	if known or not word then
		self:_send("word", word, false, n)
		return
	end
	local stage = self._stage
	task.spawn(function()
		local ok, clean = pcall(function()
			return TextService:FilterStringAsync(word, player.UserId):GetNonChatStringForBroadcastAsync()
		end)
		if self._stage == stage then
			self:_send("word", ok and clean == word and word or nil, false, n)
		end
	end)
end

function TableBubbles:pause()
	self._stage += 1
	self:_send("pause")
end

function TableBubbles:clear()
	self._stage += 1
	if self._state ~= "none" then
		self._who = nil
		self:_send("none")
	end
end

-- Игрок вошёл посреди хода: сразу видит, что за столом думают
function TableBubbles:replay(player)
	if self._state ~= "none" then
		self._remote:FireClient(player, { id = self._id, state = "typing", who = self._who, n = self._typed })
	end
end

return TableBubbles
