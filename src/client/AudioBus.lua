-- Громкость по каналам AudioConfig. У каждого канала своя SoundGroup внутри общей группы Master:
-- ползунок меняет группу, поэтому все её звуки, и уже играющие тоже, становятся тише или громче сразу.
-- Сохраняет сервер (AudioSettings): сюда приходят сохранённые значения, туда уходят только изменённые каналы.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local AudioConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("AudioConfig"))

local AudioBus = {}

local SAVE_DELAY = 0.6 -- с после последнего движения ползунка: одно сообщение серверу вместо десятков

local groups = {} -- [Id канала] = SoundGroup
local values = {} -- [Id канала] = 0..100
local touched = {} -- [Id канала] = true: игрок уже двигал ползунок, поздний ответ сервера его не перебьёт
local pending = {} -- [Id канала] = 0..100: ещё не отправлено
local saveToken = 0
local remote = nil
local music = nil

local function apply(id, percent)
	values[id] = percent
	groups[id].Volume = percent / 100
end

do
	local master = Instance.new("SoundGroup")
	master.Name = "SozAudio"
	groups[AudioConfig.MASTER] = master
	for _, channel in AudioConfig.Channels do
		if not groups[channel.Id] then
			local group = Instance.new("SoundGroup")
			group.Name = channel.Id
			group.Parent = master
			groups[channel.Id] = group
		end
		apply(channel.Id, AudioConfig.DEFAULT)
	end
	master.Parent = SoundService
end

function AudioBus.group(id)
	return groups[id]
end

function AudioBus.get(id)
	return values[id]
end

-- Отправить изменения сейчас, не дожидаясь паузы
function AudioBus.flush()
	if remote and next(pending) then
		remote:FireServer(pending)
		pending = {}
	end
end

function AudioBus.set(id, percent)
	percent = math.clamp(math.round(percent), 0, 100)
	if values[id] == percent then
		return
	end
	apply(id, percent)
	touched[id], pending[id] = true, percent
	saveToken += 1
	local token = saveToken
	task.delay(SAVE_DELAY, function()
		if token == saveToken then
			AudioBus.flush()
		end
	end)
end

-- audioRemote: RemoteEvent AudioSettings. onLoaded: пришли сохранённые значения
function AudioBus.start(audioRemote, onLoaded)
	remote = audioRemote
	remote.OnClientEvent:Connect(function(saved)
		for id, percent in AudioConfig.clean(saved) do
			if not touched[id] then
				apply(id, percent)
			end
		end
		onLoaded()
	end)
end

-- Музыка лобби: в партии стоит на паузе. Пока AudioConfig.LOBBY_MUSIC_ID пуст, ничего не делает
function AudioBus.setLobbyMusic(playing)
	if AudioConfig.LOBBY_MUSIC_ID == "" then
		return
	end
	if not music then
		music = Instance.new("Sound")
		music.Name = "LobbyMusic"
		music.SoundId = AudioConfig.LOBBY_MUSIC_ID
		music.Looped = true
		music.Volume = AudioConfig.LOBBY_MUSIC_VOLUME
		music.SoundGroup = groups.LobbyMusic
		music.Parent = SoundService
	end
	music.Playing = playing -- false ставит на паузу, true продолжает с того же места
end

return AudioBus
