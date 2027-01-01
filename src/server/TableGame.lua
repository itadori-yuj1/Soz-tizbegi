-- Одна партия за столом. Вся логика на сервере: ходы, таймер, жизни, проверка слов.
-- Клиент только шлёт SubmitWord и получает события TableState.
--
-- Места (seats): { player = Player?, bot = "easy"|"medium"|"hard"?, name, lives, alive, index }
-- Идентичность в событиях: номер места (whoIndex/byIndex/winnerIndex) и UserId (whoId/byId/winnerId).
-- Имена (DisplayName) только для показа: они не уникальны.
-- События для клиентов (type): start, pick (ходящий первым выбирает первую букву), turn, word, reject (только отправителю), timeout, eliminated, end,
-- state (полный снимок по запросу клиента).
-- Ещё time (сработало «+15 сек») и hint (буквы подсказки, только отправителю).
-- Общие события несут seq (номер по порядку в партии): по пропуску клиент запрашивает снимок.
-- Событие turn несёт turnId: клиент отправляет его вместе со словом, старые пакеты отбрасываются.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Rules = require(Shared:WaitForChild("KazakhRules"))
local Bot = require(script.Parent.BotAI)

local TableGame = {}
TableGame.__index = TableGame

-- Номер хода уникален на весь сервер, а не на партию: пакет, задержавшийся из прошлой
-- партии, не совпадёт с номером хода новой.
local turnCounter = 0

-- rules (необязательно): отличия партии от обычной, поля как в Config.BOT_MATCH
function TableGame.new(dict, seats, tableStateRemote, rules)
	local self = setmetatable({
		rules = rules or Config,
		dict = dict,
		seats = seats,
		remote = tableStateRemote,
		rng = Random.new(),
		used = {},
		chain = {},
		round = 1,
		letter = nil,
		current = nil,
		deadline = 0,
		turnResult = nil, -- nil (идёт приём) | "pick" (выбор первой буквы) | "word" | "timeout" | "left"
		pick = nil, -- { options, time }: идёт выбор первой буквы
		turnToken = 0, -- он же turnId для клиента (из общего turnCounter)
		turnStart = 0,
		turnLength = 0, -- длительность текущего хода вместе с добавленным временем
		turnsPlayed = 0, -- ходов, закончившихся словом или тайм-аутом
		acceptedWords = 0, -- принятых слов игроков и ботов
		seq = 0,
		running = false,
		exhausted = false,
		onEnd = nil,
		onWord = nil,
		onTurn = nil, -- function(letter, seat): начался ход на эту букву (табличка и бабл стола), задаёт TableService
		onTyping = nil, -- function(n): сколько букв набрал тот, чей ход
		onReject = nil, -- function(player, word, reason): слово не принято; word = nil, если это не слово
		onPause = nil, -- function(): ход закончился без слова
		rewardFn = nil, -- function(seat, isWinner) -> { coins = n }, задаёт TableService
		center = nil, -- центр стола (для камеры клиента), задаёт TableService
		bot = nil, -- { name, level, seat = Vector3? }: партия с ботом, задаёт Main
		nextIn = nil, -- через сколько секунд следующая партия за столом (для экрана итогов)
		letterFrom = nil, -- буква, с которой сработало правило отката (иначе nil)
		onAnomaly = nil, -- function(player, info): подозрительное поведение, задаёт сервис (иначе warn)
	}, TableGame)

	for i, seat in seats do
		seat.index = i
		seat.accepted = 0
		if seat.player then
			seat.boosts = { hint = self.rules.HINTS, time = self.rules.EXTRA_TIMES }
		end
	end

	-- Буква играбельна, если на неё достаточно слов в словаре и остались неиспользованные
	self._isPlayable = function(letter)
		return dict:startCount(letter) >= Config.MIN_START_COUNT and dict:hasUnused(letter, self.used)
	end

	return self
end

-- ===== вспомогательное =====

function TableGame:_snapshot()
	local out = {}
	for i, seat in self.seats do
		out[i] = {
			name = seat.name,
			lives = seat.lives,
			alive = seat.alive,
			bot = seat.bot ~= nil,
			userId = seat.player and seat.player.UserId or nil,
		}
	end
	return out
end

-- Внешний колбэк (награды, табличка стола, лог) не должен ронять партию
local function safeCall(name, fn, ...)
	if not fn then
		return nil
	end
	local ok, result = pcall(fn, ...)
	if not ok then
		warn(("[TableGame] ошибка в %s: %s"):format(name, tostring(result)))
		return nil
	end
	return result
end

function TableGame:_nextSeq()
	self.seq += 1
	return self.seq
end

function TableGame:_broadcast(payload)
	payload.seq = self:_nextSeq()
	for _, seat in self.seats do
		if seat.player then
			self.remote:FireClient(seat.player, payload)
		end
	end
end

function TableGame:_aliveCount()
	local n = 0
	for _, seat in self.seats do
		if seat.alive then
			n += 1
		end
	end
	return n
end

function TableGame:_humanCount()
	local n = 0
	for _, seat in self.seats do
		if seat.player and seat.alive then
			n += 1
		end
	end
	return n
end

function TableGame:_nextAliveIndex(idx)
	local n = #self.seats
	for step = 1, n do
		local i = (idx + step - 1) % n + 1
		if self.seats[i].alive then
			return i
		end
	end
	return idx
end

function TableGame:_turnTime()
	local r = self.rules
	return math.max(r.TURN_TIME_MIN, r.TURN_TIME_BASE - (self.round - 1) * r.TURN_TIME_STEP)
end

-- До count разных случайных букв, на которые сейчас можно ходить
function TableGame:_randomPlayableLetters(count)
	local pool = {}
	for letter in self.dict.byFirst do
		if self._isPlayable(letter) then
			pool[#pool + 1] = letter
		end
	end
	self.rng:Shuffle(pool)
	return table.move(pool, 1, math.min(count, #pool), 1, {})
end

-- Выбор следующей буквы после слова (правило «предпоследней буквы» и его обобщение)
function TableGame:_advanceLetter(word)
	self.letter = Rules.nextLetter(word, self._isPlayable) or self:_randomPlayableLetters(1)[1]
	local last = Rules.lastLetter(word)
	self.letterFrom = (self.letter ~= last) and last or nil
	if not self.letter then
		self.exhausted = true -- слова закончились
	end
end

-- ===== первая буква =====

-- Тот, кто ходит первым, выбирает букву из options. Не успел или вышел — выбирает сервер.
function TableGame:_pickLetter()
	local options = self:_randomPlayableLetters(Config.PICK_OPTIONS)
	if #options == 0 then
		self.exhausted = true
		return
	end
	local seat = self.seats[self:_nextAliveIndex(0)]
	self.current = seat
	turnCounter += 1
	self.turnToken = turnCounter
	self.pick = { options = options, time = Config.PICK_TIME }
	self.deadline = workspace:GetServerTimeNow() + Config.PICK_TIME
	self:_broadcast({
		type = "pick",
		turnId = self.turnToken,
		who = seat.name,
		whoIndex = seat.index,
		whoId = seat.player and seat.player.UserId or nil,
		options = options,
		deadline = self.deadline,
		pickTime = Config.PICK_TIME,
		seats = self:_snapshot(),
	})
	while self.running and not self.letter and seat.player and self:_aliveCount() > 1 and workspace:GetServerTimeNow() < self.deadline + Config.GRACE do
		task.wait(0.05)
	end
	self.pick = nil
	if not self.running then
		return
	end
	self.letter = self.letter or options[self.rng:NextInteger(1, #options)]
end

-- Вызывается из RemoteEvent PickLetter. Принимается один раз, только от выбирающего и только буква из options
function TableGame:pickLetter(player, turnId, letter)
	local pick = self.pick
	if not self.running or not pick or self.letter or self.current.player ~= player or turnId ~= self.turnToken then
		return
	end
	if workspace:GetServerTimeNow() > self.deadline + Config.GRACE or type(letter) ~= "string" then
		return
	end
	if table.find(pick.options, letter) then
		self.letter = letter
	end
end

-- ===== принятие слова =====

function TableGame:_reject(player, reason)
	self.remote:FireClient(player, { type = "reject", reason = reason, turnId = self.turnToken })
end

-- Подсчёт быстрых ответов: только запись об аномалии, решение принимает человек
function TableGame:_checkSpeed(seat, word, answerTime)
	if not seat.player or not answerTime then
		return
	end
	if answerTime >= Config.FAST_ANSWER_SEC or (utf8.len(word) or 0) < Config.FAST_ANSWER_MIN_LEN then
		return
	end
	seat.fastAnswers = (seat.fastAnswers or 0) + 1
	if seat.fastAnswers == Config.FAST_ANSWER_FLAG then
		local info = { kind = "suspicious_speed", word = word, answerTime = answerTime, count = seat.fastAnswers }
		if self.onAnomaly then
			safeCall("onAnomaly", self.onAnomaly, seat.player, info)
		else
			warn(("[Сөз Тізбегі] аномалия: %s (%d) быстрые ответы x%d"):format(
				seat.player.Name, seat.player.UserId, seat.fastAnswers))
		end
	end
end

-- answerTime: секунды от начала хода (по серверу); у бота nil
function TableGame:_accept(seat, word, answerTime)
	self.turnResult = "word"
	seat.accepted += 1
	self.acceptedWords += 1
	self:_checkSpeed(seat, word, answerTime)
	self.used[word] = true
	self.chain[#self.chain + 1] = word
	self:_advanceLetter(word)
	self:_broadcast({
		type = "word",
		by = seat.name,
		byIndex = seat.index,
		byId = seat.player and seat.player.UserId or nil,
		word = word,
		nextLetter = self.letter,
	})
	safeCall("onWord", self.onWord, word)
end

-- Вызывается из RemoteEvent SubmitWord (игрок -> сервер): turnId из события turn и текст.
-- Порядок проверок важен: сначала всё, что отбрасывается молча (чужой/закрытый/старый/поздний ход),
-- потом лимит попыток, потом сама проверка слова.
function TableGame:submit(player, turnId, raw)
	if not self.running or self.turnResult then
		return -- ход уже закрыт: второй тап, повтор пакета
	end
	local seat = self.current
	if not seat or seat.player ~= player then
		return -- не твой ход
	end
	if type(turnId) ~= "number" or turnId ~= self.turnToken then
		return -- пакет от прошлого хода (опоздал) или подделан
	end
	local now = workspace:GetServerTimeNow()
	if now > self.deadline + Config.GRACE then
		return -- пришло после дедлайна; время клиента не учитываем
	end
	if seat.turnRejects >= Config.MAX_REJECTS_PER_TURN then
		return self:_reject(player, "limit")
	end

	local word = Rules.normalize(raw)
	local reason = nil
	if not word then
		reason = "format"
	elseif Rules.firstLetter(word) ~= self.letter then
		reason = "letter"
	elseif not self.dict:has(word) then
		reason = "unknown"
	elseif self.used[word] then
		reason = "used"
	end
	if reason then
		-- Неверное слово НЕ сбрасывает таймер и не отнимает жизнь, но попытки за ход ограничены.
		-- format (пусто, чужой символ) попытку не тратит: его ограничивает только лимит частоты в Main.
		if reason ~= "format" then
			seat.turnRejects += 1
		end
		safeCall("onReject", self.onReject, player, word, reason)
		return self:_reject(player, reason)
	end
	self:_accept(seat, word, now - self.turnStart)
end

-- Вызывается из RemoteEvent Typing: сколько букв набрано в свой ход. Само слово клиент не присылает.
function TableGame:typing(player, turnId, n)
	local seat = self.current
	if not self.running or self.turnResult or not seat or seat.player ~= player or turnId ~= self.turnToken then
		return
	end
	if type(n) ~= "number" or n % 1 ~= 0 then
		return
	end
	safeCall("onTyping", self.onTyping, math.clamp(n, 0, Config.MAX_TYPED))
end

-- Вызывается из RemoteEvent UseBoost. kind: "hint" («Көмек») или "time" («+15 сек»).
-- Работает только в свой открытый ход, остаток считает сервер. Лишнее отбрасывается молча.
function TableGame:useBoost(player, turnId, kind)
	local seat = self.current
	if not self.running or self.turnResult or not seat or seat.player ~= player or turnId ~= self.turnToken then
		return
	end
	if workspace:GetServerTimeNow() > self.deadline or type(kind) ~= "string" then
		return
	end
	local left = seat.boosts and seat.boosts[kind]
	if not left or left <= 0 then
		return
	end

	if kind == "time" then
		seat.boosts.time = left - 1
		self.deadline += self.rules.EXTRA_SECONDS
		self.turnLength += self.rules.EXTRA_SECONDS
		self:_broadcast({
			type = "time",
			turnId = self.turnToken,
			whoIndex = seat.index,
			deadline = self.deadline,
			turnTime = self.turnLength,
			left = left - 1,
		})
		return
	end

	-- Первая подсказка за ход открывает половину слова, вторая всё слово
	local hint = seat.hint
	if hint and hint.shown >= #hint.chars then
		return
	end
	if not hint then
		local word = self.dict:pickRandom(self.letter, self.used, self.rng)
		if not word then
			return
		end
		hint = { chars = Rules.chars(word), shown = 0 }
		seat.hint = hint
	end
	hint.shown = hint.shown == 0 and math.max(2, math.ceil(#hint.chars / 2)) or #hint.chars
	seat.boosts.hint = left - 1
	self.remote:FireClient(player, {
		type = "hint",
		turnId = self.turnToken,
		text = table.concat(hint.chars, "", 1, hint.shown),
		length = #hint.chars,
		left = left - 1,
	})
end

function TableGame:hasPlayer(player)
	for _, seat in self.seats do
		if seat.player == player then
			return true
		end
	end
	return false
end

-- Полный снимок для клиента, который потерял состояние (пересоздал HUD, пропустил событие).
-- Не увеличивает seq: клиент берёт его seq как текущий.
function TableGame:stateFor(player)
	local seat = self.current
	local boosts = nil
	for _, s in self.seats do
		if s.player == player then
			boosts = s.boosts
		end
	end
	local tail = {}
	for i = math.max(1, #self.chain - 4), #self.chain do
		tail[#tail + 1] = self.chain[i]
	end
	return {
		type = "state",
		seq = self.seq,
		running = self.running,
		turnId = self.turnToken,
		open = self.running and self.turnResult == nil, -- идёт ли приём слов сейчас
		who = seat and seat.name or nil,
		whoIndex = seat and seat.index or nil,
		whoId = seat and seat.player and seat.player.UserId or nil,
		letter = self.letter,
		fromLetter = self.letterFrom,
		deadline = self.deadline,
		turnTime = self.turnLength,
		options = self.pick and self.pick.options or nil, -- идёт выбор первой буквы
		pickTime = self.pick and self.pick.time or nil,
		round = self.round,
		bot = self.bot,
		boosts = boosts,
		seats = self:_snapshot(),
		chainTail = tail,
		words = #self.chain,
		center = self.center,
	}
end

function TableGame:_scheduleBot(seat, token, turnTime)
	local delay = Bot.plan(seat.bot, turnTime, self.rng)
	if not delay then
		return -- бот «не успеет»
	end
	task.delay(delay, function()
		if not self.running or self.turnToken ~= token or self.turnResult then
			return
		end
		local word = Bot.chooseWord(self.dict, self.letter, self.used, self.rng)
		if word then
			self:_accept(seat, word)
		end
	end)
end

function TableGame:removePlayer(player)
	for _, seat in self.seats do
		if seat.player == player then
			seat.player = nil
			seat.alive = false
			if self.current == seat and not self.turnResult then
				self.turnResult = "left"
			end
		end
	end
	if self.current and not self.turnResult and self:_aliveCount() <= 1 then
		self.turnResult = "left" -- соперников не осталось: ход не доигрываем
	end
	if self:_humanCount() == 0 then
		self.running = false
	end
end

-- ===== игровой цикл =====

function TableGame:_playTurn(seat)
	local turnTime = self:_turnTime()
	self.current = seat
	self.turnResult = nil
	turnCounter += 1
	self.turnToken = turnCounter
	local token = self.turnToken
	seat.turnRejects = 0
	seat.hint = nil
	self.turnLength = turnTime
	self.turnStart = workspace:GetServerTimeNow()
	self.deadline = self.turnStart + turnTime

	self:_broadcast({
		type = "turn",
		turnId = token,
		who = seat.name,
		whoIndex = seat.index,
		whoId = seat.player and seat.player.UserId or nil,
		letter = self.letter,
		fromLetter = self.letterFrom,
		deadline = self.deadline, -- в workspace:GetServerTimeNow(): клиент считает остаток сам
		turnTime = turnTime,
		round = self.round,
		seats = self:_snapshot(),
	})

	safeCall("onTurn", self.onTurn, self.letter, seat)

	if seat.bot then
		self:_scheduleBot(seat, token, turnTime)
	end

	while self.running and not self.turnResult and workspace:GetServerTimeNow() < self.deadline + Config.GRACE do
		task.wait(0.05)
	end

	if not self.running then
		return
	end
	if self.turnResult == "word" then
		self.turnsPlayed += 1
		task.wait(self.rules.BETWEEN_TURNS)
		return
	end
	safeCall("onPause", self.onPause)
	if self.turnResult == "left" then
		return
	end

	-- Таймер истёк: закрываем ход ДО любых ожиданий, чтобы позднее слово уже не прошло.
	-- Буква остаётся прежней для следующего игрока.
	self.turnResult = "timeout"
	self.turnsPlayed += 1
	seat.lives -= 1
	self:_broadcast({ type = "timeout", who = seat.name, whoIndex = seat.index, lives = seat.lives })
	if seat.lives <= 0 then
		seat.alive = false
		self:_broadcast({ type = "eliminated", who = seat.name, whoIndex = seat.index })
	end
	task.wait(self.rules.BETWEEN_TURNS)
end

function TableGame:run()
	self.running = true
	self.turnResult = "pick" -- до первого хода слова и усиления не принимаются

	self:_broadcast({
		type = "start",
		seats = self:_snapshot(),
		center = self.center,
		bot = self.bot,
		boosts = { hint = self.rules.HINTS, time = self.rules.EXTRA_TIMES },
	})
	task.wait(self.rules.START_DELAY)
	if self.running and self:_aliveCount() > 1 then
		self:_pickLetter()
	end

	local idx = 0
	while self.running and not self.exhausted and self:_aliveCount() > 1 do
		local nextIdx = self:_nextAliveIndex(idx)
		if nextIdx <= idx then
			self.round += 1 -- прошли полный круг
		end
		idx = nextIdx
		self:_playTurn(self.seats[idx])
	end

	self:_finish()
end

function TableGame:_finish()
	local winner = nil
	if self:_aliveCount() == 1 then
		for _, seat in self.seats do
			if seat.alive then
				winner = seat
			end
		end
	end
	self.running = false
	-- Партия не засчитывается (short), если принято мало слов или кто-то из проигравших
	-- не принял ни одного: так не фармят победы выходом в начале или тайм-аутами второго аккаунта.
	-- Ушедшие тоже проверяются: их seat.accepted сохраняется.
	local short = self.acceptedWords < Config.MIN_WORDS_FOR_RESULT
	for _, seat in self.seats do
		if seat ~= winner and seat.accepted == 0 then
			short = true
		end
	end
	local info = { short = short, turns = self.turnsPlayed, words = self.acceptedWords }
	local seq = self:_nextSeq()
	-- Итог у каждого игрока свой: награда зависит от того, победил ли он
	for _, seat in self.seats do
		if seat.player then
			local reward = safeCall("rewardFn", self.rewardFn, seat, seat == winner, info) or { coins = 0 }
			self.remote:FireClient(seat.player, {
				type = "end",
				seq = seq,
				short = info.short,
				winner = winner and winner.name or nil,
				winnerIndex = winner and winner.index or nil,
				winnerId = winner and winner.player and winner.player.UserId or nil,
				words = #self.chain,
				nextIn = self.nextIn,
				reward = reward,
			})
		end
	end
	self:_callOnEnd(winner)
end

-- onEnd вызывается ровно один раз: он освобождает стол и gameOf
function TableGame:_callOnEnd(winner)
	if self._ended then
		return
	end
	self._ended = true
	safeCall("onEnd", self.onEnd, self, winner)
end

-- Точка запуска партии. Любая ошибка внутри run не оставляет стол «занятым навсегда»:
-- игрокам уходит end (aborted), onEnd освобождает стол и gameOf.
function TableGame:runSafe()
	local ok, err = xpcall(self.run, debug.traceback, self)
	if ok then
		return
	end
	warn("[TableGame] партия прервана ошибкой:\n" .. tostring(err))
	self.running = false
	if self._ended then
		return
	end
	local seq = self:_nextSeq()
	for _, seat in self.seats do
		if seat.player then
			pcall(function()
				self.remote:FireClient(seat.player, {
					type = "end",
					seq = seq,
					aborted = true,
					words = #self.chain,
					nextIn = self.nextIn,
					reward = { coins = 0 },
				})
			end)
		end
	end
	self:_callOnEnd(nil)
end

return TableGame
