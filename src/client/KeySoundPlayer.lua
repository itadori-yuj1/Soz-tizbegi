--!strict
-- Клиентский аудио-менеджер клавиатуры.
-- Для обычных букв: пул из POOL_SIZE заранее созданных Sound, проигрываются по кругу,
-- чтобы быстрые нажатия не обрезали друг друга и не создавали новых объектов.
-- Остальные звуки (стереть/отправить/принято/ошибка/тик) по одному Sound.
-- При смене пака старые Sound уничтожаются: утечек нет.

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local KeySoundsConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("KeySoundsConfig"))

local POOL_SIZE = 8 -- 5 тоже работает, но при быстрой печати звуки начнут обрываться
local VOLUME_MIN, VOLUME_MAX = 0.9, 1.0

local KeySoundPlayer = {}

local rng = Random.new()
local enabled = true
local currentPack: KeySoundsConfig.Pack? = nil
local keyPool: { Sound } = {}
local keyIndex = 0
local singles: { [string]: Sound } = {}

local folder = Instance.new("Folder")
folder.Name = "KeySounds"
folder.Parent = SoundService

local function newSound(name: string, id: string): Sound?
	if id == "" then
		return nil
	end
	local s = Instance.new("Sound")
	s.Name = name
	s.SoundId = id
	s.Parent = folder
	return s
end

local function clear()
	folder:ClearAllChildren() -- уничтожает все Sound прошлого пака
	table.clear(keyPool)
	table.clear(singles)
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
		fire(s, speed)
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
		local s = newSound("Key" .. i, pack.KeySoundId)
		if s then
			keyPool[#keyPool + 1] = s
		end
	end
	local function single(name: string, id: string, fallback: string?)
		local s = newSound(name, id ~= "" and id or (fallback or ""))
		if s then
			singles[name] = s
		end
	end
	single("Backspace", pack.BackspaceSoundId)
	single("Submit", pack.SubmitSoundId)
	single("Accepted", pack.AcceptSoundId, pack.SubmitSoundId)
	single("Rejected", pack.RejectSoundId, pack.BackspaceSoundId)
	single("Tick", pack.TickSoundId)

	-- Предзагрузка, чтобы первое нажатие не запаздывало
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync(folder:GetChildren())
		end)
	end)
end

function KeySoundPlayer.SetEnabled(value: boolean)
	enabled = value
end

function KeySoundPlayer.PlayKey()
	if not enabled or #keyPool == 0 then
		return
	end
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
	playSingle("Rejected", randomSpeed() * 0.9)
end

function KeySoundPlayer.PlayTick()
	playSingle("Tick", 1)
end

function KeySoundPlayer.Destroy()
	clear()
	currentPack = nil
end

KeySoundPlayer.SetPack(KeySoundsConfig.DEFAULT_ID)

return KeySoundPlayer
