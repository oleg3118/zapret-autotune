<div align="center">

<img src="assets/banner.svg" alt="zapret-autotune" width="820">

<br/>

**Авто-подбор рабочей стратегии обхода DPI для [zapret](https://github.com/bol-van/zapret).**
Провайдер постоянно меняет методы блокировки — что работало вчера, сегодня может не работать.

<br/>

![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)
![Platform](https://img.shields.io/badge/platform-Linux%20%7C%20Windows-2ea44f.svg)

<sub>English version — **[README.md](README.md)**</sub>

</div>

---

## ✨ Что делает

- 🔍 **Канарейка по реальному пути** — проверяет `www.youtube.com` через *прямое* соединение (не через Tor/WARP), форсит IPv4, резолвит через **DoH** с кэшем и встроенными резервными IP. Никаких ложных «заблокировано» из-за подменённого DNS или proxy-env.
- 🔁 **Авто-перетюн** — когда текущая стратегия перестаёт пробивать (2 плохие проверки подряд), перебирает `.bat`-стратегии, ставит первую рабочую и запоминает её.
- 🛡️ **Учёт отвала провайдера** — если физический интернет лёг, сервис **не** дёргается; автопилот просто ждёт и продолжает, когда канал вернётся.
- 🐧 **Linux** (`nfqws`, systemd-таймер) и 🪟 **Windows** (`winws2`, SYSTEM scheduled task) — одна идея, нативно на каждой ОС.

## Идея

Статическая стратегия обхода — лотерея. DPI-боксы провайдера (ТСПУ) переобучаются, и одна и та же стратегия то работает, то нет. Ценность — не в «одной волшебной» стратегии, а в **подстройке на лету**: канарейка → детект деградации → перебор стратегий → выбор лучшей. Ровно как у мобильных клиентов вроде ByeByeDPI, только здесь — для хоста.

## Как это работает

```mermaid
flowchart TD
    T(["⏱ таймер/задача · каждые 2 мин"]) --> G{"Базовый интернет жив?<br/>TCP 1.1.1.1:443"}
    G -- нет --> W["пропуск · ждём провайдера"] --> T
    G -- да --> C["🩺 канарейка: DoH + curl --resolve<br/>гейт www.youtube · большинство 2/3"]
    C --> H{"healthy?"}
    H -- да --> R["сброс счётчика"] --> T
    H -- нет --> M["miss++"]
    M --> M2{"miss ≥ 2?"}
    M2 -- нет --> T
    M2 -- да --> S["🔁 перебор стратегий<br/>рестарт сервиса на каждый .bat"]
    S --> A["✅ ставим лучшую рабочую ·<br/>запоминаем под сеть"] --> T
```

1. **Канарейка** (`canary.py` / `win_autopilot.ps1`) — пробует набор доменов по прямому пути и судит «YouTube работает» по **большинству из 3** запросов к `www.youtube.com` на DoH-IP.
2. **Автопилот** — Linux гоняет `autopilot.sh run` из systemd-таймера раз в 2 мин; Windows — persistent-цикл под scheduled task. При **2 подряд** провалах → перебор → применить лучшую.
3. **Защита от отвала** — `base_online()` (TCP к `1.1.1.1:443` / `8.8.8.8:53`) не даёт бессмысленно дёргать сервис, пока провайдер лежит.

## Состав

```text
zapret-autotune/
├── linux/
│   ├── canary.py            # health-probe (python3 + curl, других зависимостей нет)
│   ├── autopilot.sh         # run | check | tune
│   ├── install.sh           # ставит systemd unit + таймер 2 мин
│   ├── uninstall.sh         # снимает таймер/юниты (--purge — удалить файлы)
│   ├── dtest                # ручной тест прямого пути (снимает proxy, DoH)
│   ├── config.example       # ZAPRET_DIR / SVC / THRESH / PROBE_TO
│   ├── dns_cache.example.json
│   └── systemd/             # dpi-autopilot.service + .timer
├── windows/
│   ├── win_autopilot.ps1    # persistent-цикл (keep-alive + канарейка + перебор)
│   └── install.ps1          # авто/ручной установщик (качает бандл + создаёт задачу)
├── docs/ARCHITECTURE.md
└── assets/banner.svg
```

## Требования

- **Готовый zapret-бандл со стратегиями `.bat`:**
  - Linux: [Sergeydigl3/zapret-discord-youtube-linux](https://github.com/Sergeydigl3/zapret-discord-youtube-linux) (`nfqws` + `zapret-latest/*.bat` + сервис `zapret_discord_youtube`).
  - Windows: [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube) (`winws2` + WinDivert + стратегии).
- **Linux:** `python3`, `curl`, root (systemd).
- **Windows:** PowerShell + встроенный `curl.exe`, права администратора (WinDivert-драйвер).

## Установка — Linux

```bash
# 1) поставь и запусти сам zapret (пример):
git clone https://github.com/Sergeydigl3/zapret-discord-youtube-linux.git ~/zapret-discord-youtube-linux
cd ~/zapret-discord-youtube-linux && ./service.sh        # выбрать/поставить стратегию

# 2) поставь автопилот:
git clone https://github.com/oleg3118/zapret-autotune.git ~/zapret-autotune
cd ~/zapret-autotune
ZAPRET_DIR=~/zapret-discord-youtube-linux ./linux/install.sh

# 3) проверка:
~/dpi-autopilot/autopilot.sh check          # healthy=True?
systemctl list-timers dpi-autopilot.timer   # тикает раз в 2 мин
dtest -o /dev/null -w '%{http_code} %{remote_ip}\n' https://www.youtube.com/
tail -f ~/dpi-autopilot/autopilot.log
```

`install.sh` копирует скрипты в `~/dpi-autopilot` (переопределяется `INSTALL_DIR`), генерит systemd-юниты с реальным путём, включает таймер и кладёт `dtest` в `/usr/local/bin`.

## Установка — Windows (на самом ПК)

> **Архиватор не нужен.** Установщик качает `.zip` и распаковывает встроенным `Expand-Archive` (fallback: .NET `ZipFile`). WinRAR/7-Zip не требуются.
>
> **Путь не хардкодится на `C:`.** По умолчанию — `<SystemDrive>\zapret` (т.е. `D:\zapret`, если системный диск не C:). Переопределяется через `-Root`, например `-Root "$env:ProgramFiles\zapret"`.

### ⚡ Автоустановка — одной командой

Из **обычного** PowerShell (сам поднимет права и сделает всё: найдёт и скачает свежий Flowseal-бандл, распакует, положит автопилот, создаст задачу):

```powershell
$u='https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows/install.ps1'
$f="$env:TEMP\za-install.ps1"; iwr -useb $u -OutFile $f
Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile","-ExecutionPolicy","Bypass","-File","`"$f`""
```

Уже поднял права? `iwr -useb https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows/install.ps1 | iex`

Другой путь или фиксированная версия — добавь `-Root` / `-Tag`:

```powershell
... -File ...\install.ps1 -Root "$env:ProgramFiles\zapret" -Tag 2.0.0
```

### 🧰 Ручная установка — бандл уже есть

```powershell
# 1) скачать .zip релиза Flowseal и «Извлечь всё» (Проводник сам открывает .zip)
#    в напр. D:\zapret -> должно быть bin\winws2.exe, bin\WinDivert.dll, lua\, lists\, *.bat

# 2) скачать установщик и указать ему папку (существующий бандл переиспользуется):
iwr -useb https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows/install.ps1 -OutFile install.ps1
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Root D:\zapret

# 3) проверка:
Get-Content D:\zapret\autopilot.log -Tail 5    # cycle# healthy=True ...
# остановить:  schtasks /end /tn zapret-autopilot ; taskkill /IM winws2.exe /F
```

`install.ps1` сидит `current.txt` / `dns_cache.json` и создаёт задачу `zapret-autopilot` (SYSTEM, at startup), живущую после ребута и разрыва SSH. Повторный запуск с `-Reinstall` обновит бандл; `-Tag <ver>` фиксирует версию Flowseal.

> Стартовая стратегия зависит от провайдера. На ISP автора работает `general (FAKE TLS AUTO).bat` (обычный `general.bat` — нет). Автопилот всё равно переберёт при необходимости.

## 🧹 Управление и удаление

**Windows** (PowerShell от админа, через `install.ps1`):

```powershell
... -File .\install.ps1 -Status             # состояние задачи + winws2 + последние строки лога
... -File .\install.ps1 -Stop               # disable + stop (не вернётся после ребута)
... -File .\install.ps1 -Start              # enable + start
... -File .\install.ps1 -Uninstall          # удалить задачу, остановить движок, файлы оставить
... -File .\install.ps1 -Uninstall -Purge   # плюс удалить папку бандла
```

**Linux** (systemd):

```bash
sudo systemctl stop  dpi-autopilot.timer    # остановить автоподбор (zapret остаётся на текущей стратегии)
sudo systemctl start dpi-autopilot.timer    # возобновить
./linux/uninstall.sh                        # снять таймер/юниты, файлы оставить
./linux/uninstall.sh --purge                # плюс удалить ~/dpi-autopilot и /usr/local/bin/dtest
```

## Конфигурация

| Где | Параметр | Смысл |
|-----|----------|-------|
| `~/dpi-autopilot/config` (Linux) | `ZAPRET_DIR` | путь к бандлу zapret (с `conf.env`) |
| | `SVC` | systemd-юнит zapret (по умолчанию `zapret_discord_youtube.service`) |
| | `THRESH` | сколько подряд unhealthy до перебора (по умолчанию `2`) |
| | `PROBE_TO` | таймаут одной пробы, сек (по умолчанию `8`) |
| `<root>\current.txt` (Windows; по умолчанию `<SystemDrive>\zapret`) | — | стартовая стратегия (`.bat`) |
| `canary.py` / `win_autopilot.ps1` | `builtin` IP | резервные IP на случай блока DoH — обновляй под регион/ISP |

## Пример вывода

```text
$ ~/dpi-autopilot/autopilot.sh check
[2026-12-13 13:33:50] check: healthy=True ok=11/7 yt=1 avg=350ms

$ python3 canary.py --group youtube --group general
  OK   www.youtube.com    code=200  404ms 142.251.152.4
  => 8/8 ok (need 5), YT(gate)=1, avg 404ms, healthy=True
```

## Поведение при отвале провайдера

Автопилот видит `base_online = false` и **ничего не перебирает/не рестартит** — просто ждёт (дешёвая проверка раз в 2 мин). Восстановление продолжится само, когда канал вернётся.

## Ограничения / дисклеймер

- Health-проверка эвристична (гейт `www.youtube.com` + латентность). При специфичном DPI (только QUIC, только видео-поток) пороги стоит подкрутить.
- `builtin` IP и список стратегий со временем устаревают — это часть «на лету».
- Инструмент для **личного обхода** в своей сети. Используй в рамках закона своей юрисдикции.

## Благодарности

Стоит на плечах гигантов: [bol-van/zapret](https://github.com/bol-van/zapret) (движки `nfqws`/`winws2` + Lua), [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube) и [Sergeydigl3/zapret-discord-youtube-linux](https://github.com/Sergeydigl3/zapret-discord-youtube-linux) (стратегии и обвязка). Идея динамического подбора — из [ByeByeDPI](https://github.com/romanvht/ByeByeDPI) / [FershAni/ByeByeDPI-Plus](https://github.com/FershAni/ByeByeDPI-Plus).

## Лицензия

MIT — см. [LICENSE](LICENSE).
