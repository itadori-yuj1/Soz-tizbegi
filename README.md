# Сөз Тізбегі: серверный каркас (MVP)

Структура под Rojo (`rojo serve` -> Connect в Studio):

- `src/shared/Config.lua`: жизни, таймеры, пороги
- `src/shared/KazakhRules.lua`: нормализация слов, правило следующей буквы
- `src/server/Dictionary.lua`: загрузка и индекс словаря
- `src/server/BotAI.lua`: уровни бота (задержка + шанс не успеть)
- `src/server/TableGame.lua`: партия: ходы, таймер, жизни, победа
- `src/server/TableService.lua`: лобби: подключает столы из `Workspace.Lobby` (теги `LobbyTable`, `SeatSlot`), отсчёт и запуск партии
- `src/server/DataService.lua`: профиль (виртуальные доллары, купленные паки, выбранный пак) в DataStore
- `src/server/ShopService.lua`: покупка пака за виртуальные доллары / Robux (Developer Products), выбор пака
- `src/server/Main.server.lua`: Remotes, режим тренировки
- `src/data/Words.lua`: словарь (1159 слов, объединены из двух ваших файлов)
- `src/client/Keyboard.lua`: экранная казахская клавиатура
- `src/shared/KeySoundsConfig.lua`: каталог звуковых паков клавиатуры (ID аудио вставить в заглушки)
- `src/client/KeySoundPlayer.lua`: пул звуков, смена пака, звуки принятия/ошибки
- `src/client/MatchHud.lua`: HUD партии: игроки и жизни, буква, таймер, поле ввода, анимации, меню, итоги
- `src/client/ShopUi.lua`: магазин звуковых паков (прослушать / купить / выбрать)
- `src/client/TableCamera.lua`: камера за столом (плавный вход и выход)
- `src/client/GameClient.client.lua`: клиент: меню -> партия с ботом -> результат

## Протокол (RemoteEvent'ы в ReplicatedStorage.SozRemotes)

- клиент -> сервер: `SubmitWord(text)`, `JoinPractice(level)`, `UseBoost(turnId, kind)`
- сервер -> клиент: `LeaveMatch()` (кнопка «Шығу»), `TableState(payload)`, где `payload.type`:
  `start`, `turn` (who, letter, deadline, turnTime, round, seats), `word` (by, word, nextLetter),
  `reject` (reason: format | letter | unknown | used), `timeout`, `eliminated`, `end`.

`deadline` приходит в `workspace:GetServerTimeNow()`. Клиент считает остаток сам, не получая тики с сервера.

## Решения, которые стоит держать в голове

- Неверное слово не сбрасывает таймер и не отнимает жизнь. Жизнь отнимает только истёкший таймер.
- После таймаута буква остаётся прежней для следующего игрока.
- Правило «мёртвых» букв общее: идём с конца слова назад, пока буква не станет играбельной.
  Играбельна = слов на неё >= `MIN_START_COUNT` и остались неиспользованные.
- Слова на экране берутся только из твоего словаря, поэтому чистка словаря от мата это и есть модерация.
- Код не запускался в Studio. Первый прогон на ноутбуке: подставить в `JoinPractice` разные уровни,
  проверить таймаут, `ң` на конце (таң, аң, тың) и выход игрока посреди хода.

## Настройка магазина

- Для сохранения в Studio: Game Settings -> Security -> «Enable Studio Access to API Services». Без этого профиль живёт только в памяти.
- Покупка за Robux: создай Developer Product на каждый платный пак (Creator Hub -> Monetization) и впиши ID в `ProductId` в `KeySoundsConfig.lua`. `0` = за Robux не продаётся.
- Награды: `CASH_WIN` / `CASH_PLAY` в `Config.lua`. За партию с ботом: `BOT_MATCH` там же (очки, серия и до $20 в сутки).
- Блокировка сессий (DataService): лок на сервер с обновлением при автосохранении (90 с) и перехватом протухшего лока (240 с), чтобы после падения сервера вход не блокировался надолго. Проверить можно только с двумя серверами (Studio этого не покажет).

## Дальше

1. Настоящий словарь (в идеале разбить файлы по первой букве) и `MIN_START_COUNT` ~ 30.
2. Столы стоят в плейсе (`Workspace.Lobby`, хранятся в `.rbxl`, не в git): заменить примитивы на красивые модели. Без них столы строит код (`Workspace.SozLobby`).
3. Проверить UI на телефоне (шрифт, размеры кнопок), добавить звук тик-так и анимации.
4. Рейтинг и DataStore (только после стабильного ядра).
