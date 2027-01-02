--!strict
-- Клиентский аудио-менеджер клавиатуры.
-- Для обычных букв: пул из POOL_SIZE заранее созданных Sound, проигрываются по кругу,
-- чтобы быстрые нажатия не обрезали друг друга и не создавали новых объектов.
-- Остальные звуки (стереть/отправить/принято/ошибка/тик) по одному Sound.
-- Принято/ошибка/тик берутся из KeySoundsConfig.Common, если у пака нет своих; щелчок кнопок меню всегда оттуда.
-- При смене пака старые Sound уничтожает Trove: утечек нет.
-- Частые нажатия: буквы звучат не чаще раза в MIN_KEY_GAP, повторное прослушивание обрывает прошлое.

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local KeySoundsConfig = require(Shared:WaitForChild("KeySoundsConfig"))
local Trove = require(Shared:WaitForChild("Trove"))
local AudioBus = require(script.Parent:WaitForChild("AudioBus"))

local POOL_SIZE = 8 -- 5 тоже работает, но при быстрой печати звуки начнут обрываться
local VOLUME_MIN, VOLUME_MAX = 0.9, 1.0
local MIN_KEY_GAP = 0.03 -- с: почти одновременные нажатия дают один щелчок, а не треск
local PREVIEW_STEP = 0.14 -- с между щелчками при прослушивании
local PREVIEW_TAIL = 2 -- с: последний щелчок доигрывает, потом звуки прослушивания удаляются

local KeySoundPlayer = {}

local rng = Random.new()
local enabled = true
local currentPack: KeySoundsConfig.Pack? = nil
local keyPool: { Sound } = {}
local keyIndex = 0
local singles: { [string]: Sound } = {}
local speedMul: { [string]: number } = {} -- множитель тона, если звук взят из запасного
local lastKeyAt = 0 -- os.clock() последнего щелчка буквы
local packTrove = Trove.new() -- звуки выбранного пака
local previewTrove = Trove.new() -- прослушивание в магазине

local folder = Instance.new("Folder")
folder.Name = "KeySounds"
folder.Parent = SoundService

-- channel: канал громкости из AudioConfig
local function newSound(trove: Trove.Trove, name: string, id: string, channel: string): Sound?
	if id == "" then
		return nil
	end
	local s = trove:Add(Instance.new("Sound"))
	s.Name = name
	s.SoundId = id
	s.SoundGroup = AudioBus.group(channel)
	s.Parent = folder
	return s
end

local clickSound = newSound(Trove.new(), "Click", KeySoundsConfig.Common.ClickSoundId, "UI") -- живёт всегда, от пака не зависит

local function clear()
	packTrove:Clean() -- уничтожает все Sound прошлого пака
	table.clear(keyPool)
	table.clear(singles)
	table.clear(speedMul)
	keyIndex = 0
end

local function fire(s: Sound, speed: number)
	s.PlaybackSpeed = speed
	s.Volume = rng:NextNumber(VOLUME_MIN, VOLUME_MAX)
	s.TimePosition = 0
	s:Play()
end

local function randomSpeed(): number
	local pack = currentPack
	if not pack then
		return 1
	end
	return rng:NextNumber(pack.PitchRange[1], pack.PitchRange[2])
end

local function playSingle(name: string, speed: number)
	if not enabled then
		return
	end
	local s = singles[name]
	if s then
		fire(s, speed * (speedMul[name] or 1))
	end
end

-- ===== публичный API =====

function KeySoundPlayer.SetPack(packId: string)
	local pack = KeySoundsConfig.get(packId) or KeySoundsConfig.get(KeySoundsConfig.DEFAULT_ID)
	if not pack or pack == currentPack then
		return
	end
	clear()
	currentPack = pack

	for i = 1, POOL_SIZE do
		local s = newSound(packTrove, "Key" .. i, pack.KeySoundId, "Keys")
		if s then
			keyPool[#keyPool + 1] = s
		end
	end
	-- Если своего звука нет, берём запасной и меняем тон, чтобы кнопки звучали по-разному
	local function single(name: string, id: string, fallbacks: { { string | number } }, channel: string)
		local useId, mul = id, 1
		if useId == "" then
			for _, f in fallbacks do
				if (f[1] :: string) ~= "" then
					useId, mul = f[1] :: string, f[2] :: number
					break
				end
			end
		end
		local s = newSound(packTrove, name, useId, channel)
		if s then
			singles[name] = s
			speedMul[name] = mul
		end
	end
	single("Backspace", pack.BackspaceSoundId, { { pack.KeySoundId, 0.75 } }, "Keys")
	single("Submit", pack.SubmitSoundId, { { pack.KeySoundId, 1.25 } }, "Keys")
	local common = KeySoundsConfig.Common
	single("Accepted", pack.AcceptSoundId, { { common.AcceptSoundId, 1 } }, "Correct")
	single("Rejected", pack.RejectSoundId, { { common.RejectSoundId, 1 } }, "Wrong")
	single("Tick", pack.TickSoundId, { { common.TickSoundId, 1 } }, "Timer")

	-- Предзагрузка, чтобы первое нажатие не запаздывало
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync(folder:GetChildren())
		end)
	end)
end

-- Короткое прослушивание пака в магазине (не меняет активный пак)
function KeySoundPlayer.Preview(packId: string)
	local pack = KeySoundsConfig.get(packId)
	if not pack or not enabled then
		return
	end
	previewTrove:Clean() -- нажали «Тыңдау» ещё раз: начинаем заново, звуки не копятся
	local lo, hi = pack.PitchRange[1], pack.PitchRange[2]
	local seq: { { string | number } } = {}
	for _ = 1, 5 do
		table.insert(seq, { pack.KeySoundId, rng:NextNumber(lo, hi) })
	end
	table.insert(seq, { pack.BackspaceSoundId ~= "" and pack.BackspaceSoundId or pack.KeySoundId, pack.BackspaceSoundId ~= "" and 1 or 0.75 })
	table.insert(seq, { pack.SubmitSoundId ~= "" and pack.SubmitSoundId or pack.KeySoundId, pack.SubmitSoundId ~= "" and 1 or 1.25 })
	previewTrove:Add(task.spawn(function()
		local played: { Sound } = {}
		for _, item in seq do
			local s = newSound(previewTrove, "Preview", item[1] :: string, "Keys")
			if s then
				played[#played + 1] = s
				fire(s, item[2] :: number)
			end
			task.wait(PREVIEW_STEP)
		end
		task.wait(PREVIEW_TAIL)
		for _, s in played do
			previewTrove:Remove(s)
		end
	end))
end

function KeySoundPlayer.SetEnabled(value: boolean)
	enabled = value
end

function KeySoundPlayer.PlayKey()
	local now = os.clock()
	if not enabled or #keyPool == 0 or now - lastKeyAt < MIN_KEY_GAP then
		return
	end
	lastKeyAt = now
	keyIndex = keyIndex % #keyPool + 1
	fire(keyPool[keyIndex], randomSpeed())
end

function KeySoundPlayer.PlayBackspace()
	playSingle("Backspace", randomSpeed())
end

function KeySoundPlayer.PlaySubmit()
	playSingle("Submit", randomSpeed())
end

-- Чем длиннее принятое слово, тем выше и ярче тон
function KeySoundPlayer.PlayWordAccepted(wordLength: number)
	playSingle("Accepted", math.clamp(0.95 + wordLength * 0.03, 0.95, 1.4))
end

function KeySoundPlayer.PlayWordRejected()
	playSingle("Rejected", 1)
end

function KeySoundPlayer.PlayTick()
	playSingle("Tick", 1)
end

-- Кнопки меню и окон (StudKit.onClick)
function KeySoundPlayer.PlayClick()
	if enabled and clickSound then
		fire(clickSound, 1)
	end
end

-- Образец звука канала: игрок отпустил ползунок в окне «Баптаулар». У музыки образца нет, её слышно и так
function KeySoundPlayer.PlaySample(channel: string)
	if channel == "Keys" then
		KeySoundPlayer.PlayKey()
	elseif channel == "Correct" then
		KeySoundPlayer.PlayWordAccepted(5)
	elseif channel == "Wrong" then
		KeySoundPlayer.PlayWordRejected()
	elseif channel == "Timer" then
		KeySoundPlayer.PlayTick()
	elseif channel ~= "LobbyMusic" then
		KeySoundPlayer.PlayClick()
	end
end

function KeySoundPlayer.Destroy()
	clear()
	previewTrove:Clean()
	currentPack = nil
end

KeySoundPlayer.SetPack(KeySoundsConfig.DEFAULT_ID)

return KeySoundPlayer
