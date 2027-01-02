-- Каналы громкости: список для окна «Баптаулар», групп SoundGroup (AudioBus) и проверки на сервере (AudioSettings).

local AudioConfig = {}

AudioConfig.DEFAULT = 100 -- громкость канала, пока игрок её не менял, %

-- Фоновая музыка лобби. Пусто = музыки нет, и вместо её ползунка на вкладке «Музыка» стоит подпись
AudioConfig.LOBBY_MUSIC_ID = ""
AudioConfig.LOBBY_MUSIC_VOLUME = 0.35 -- громкость самой записи при 100 % на ползунке

-- Вкладки окна. CanReset: на вкладке есть кнопка «Қалпына келтіру»
AudioConfig.Tabs = {
	{ Id = "general", Title = "Жалпы" },
	{ Id = "sfx", Title = "Дыбыс", CanReset = true },
	{ Id = "music", Title = "Музыка" },
}

-- Id попадает в сохранение игрока: не переименовывай. Остальные каналы звучат внутри Master
AudioConfig.MASTER = "Master"
AudioConfig.Channels = {
	{ Id = "Master", Tab = "general", Title = "Жалпы", Hint = "Барлық дыбыс" },
	{ Id = "LobbyMusic", Tab = "music", Title = "Музыка", Hint = "Лобби музыкасы" },
	{ Id = "Keys", Tab = "sfx", Title = "Пернелер", Hint = "Әріп теру" },
	{ Id = "UI", Tab = "sfx", Title = "Түймелер", Hint = "Мәзір мен терезелер" },
	{ Id = "Correct", Tab = "sfx", Title = "Дұрыс сөз", Hint = "Сөз қабылданды" },
	{ Id = "Wrong", Tab = "sfx", Title = "Қате сөз", Hint = "Сөз қабылданбады" },
	{ Id = "Timer", Tab = "sfx", Title = "Таймер", Hint = "Соңғы секундтар" },
}

-- Ползунок без звука не показываем
function AudioConfig.isShown(channel)
	return channel.Id ~= "LobbyMusic" or AudioConfig.LOBBY_MUSIC_ID ~= ""
end

-- Целое число процентов. NaN и бесконечность не проходят: остаток от деления у них не 0
local function validPercent(value)
	return type(value) == "number" and value % 1 == 0 and value >= 0 and value <= 100
end

-- Из любых данных (сохранение, сообщение клиента) берёт только известные каналы с верными числами
function AudioConfig.clean(raw)
	local out = {}
	if type(raw) == "table" then
		for _, channel in AudioConfig.Channels do
			local value = raw[channel.Id]
			if validPercent(value) then
				out[channel.Id] = value
			end
		end
	end
	return out
end

return AudioConfig
