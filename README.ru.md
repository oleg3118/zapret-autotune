<div align="center">

<img src="assets/banner.svg" alt="zapret-autotune" width="820">

<br/>

**Автоматический подбор рабочей стратегии обхода DPI для [zapret](https://github.com/bol-van/zapret).**

Провайдер постоянно меняет методы блокировки: стратегия, которая работала вчера, сегодня может перестать работать. Этот инструмент сам проверяет, работает ли текущая стратегия, и при необходимости находит рабочую — без вашего участия.

<br/>

![Лицензия: MIT](https://img.shields.io/badge/license-MIT-blue.svg)
![Платформы](https://img.shields.io/badge/platform-Linux%20%7C%20Windows-2ea44f.svg)
![Bash](https://img.shields.io/badge/shell-bash-4EAA25?logo=gnu-bash&logoColor=white)
![Python](https://img.shields.io/badge/python-3.x-3776AB?logo=python&logoColor=white)
![PowerShell](https://img.shields.io/badge/powershell-5.1%2B-5391FE?logo=powershell&logoColor=white)
![PR welcome](https://img.shields.io/badge/PRs-welcome-brightgreen.svg)

[![CI](https://github.com/oleg3118/zapret-autotune/actions/workflows/ci.yml/badge.svg)](https://github.com/oleg3118/zapret-autotune/actions/workflows/ci.yml)

<sub>English version — **[README.md](README.md)**</sub>

</div>

---

## Содержание

- [Что делает программа](#-что-делает-программа)
- [Почему это нужно](#-почему-это-нужно)
- [Как это работает](#-как-это-работает)
- [Установка — Windows одной командой](#-установка-windows-одной-командой)
- [Обновление уже установленной версии](#-обновление-уже-установленной-версии)
- [Установка — Linux](#-установка-linux)
- [Требования](#-требования)
- [Управление и удаление](#-управление-и-удаление)
- [Настройка](#-настройка)
- [Состав репозитория](#-состав-репозитория)
- [Пример вывода](#-пример-вывода)
- [Частые вопросы](#-частые-вопросы)
- [Ограничения](#-ограничения-и-дисклеймер)
- [Благодарности](#-благодарности)
- [Лицензия](#-лицензия)

## 🔍 Что делает программа

- **Проверяет реальное соединение.** Небольшая служебная проверка («канарейка») обращается к `www.youtube.com` напрямую, минуя прокси и Tor, принудительно по IPv4. Адреса сайтов она получает через защищённый DNS (DoH), а не из обычного DNS, который провайдер может подменять. Результат: никаких ложных сообщений о блокировке из-за кэша, прокси-переменных или подменённого DNS.
- **Сама находит рабочую стратегию.** Если текущая стратегия перестала пропускать трафик (две проверки подряд не прошли), программа по очереди пробует остальные стратегии из сборника zapret, применяет первую рабочую и запоминает её.
- **Не мешает при аварии у провайдера.** Если интернет пропал полностью (а не только YouTube), программа ничего не трогает и не перезапускает: она ждёт, пока у провайдера всё восстановится, и продолжает работу сама.
- **Работает и на Linux, и на Windows.** Одна и та же логика, но для каждой системы — свой нативный механизм: в Linux — таймер systemd, в Windows — задача по расписанию с правами SYSTEM.

## 🎯 Почему это нужно

Стратегия обхода со временем перестаёт работать. Проверяющие устройства провайдера (ТСПУ) дообучаются, и вчерашняя рабочая стратегия сегодня уже не пробивает блокировку. Поэтому основная ценность — не в какой-то одной «волшебной» стратегии, а в умении **подобрать рабочую автоматически, по мере надобности**: проверили → увидели ухудшение → перебрали стратегии → применили лучшую.

Тот же подход используют мобильные клиенты вроде ByeByeDPI — только там он работает на телефоне, а здесь — на обычном компьютере под управлением Linux или Windows.

## ⚙️ Как это работает

```mermaid
flowchart TD
    T(["⏱ таймер / задача · каждые 2 минуты"]) --> G{"Интернет у провайдера жив?<br/>TCP-соединение с 1.1.1.1:443"}
    G -- нет --> W["пропустить проверку · подождать"] --> T
    G -- да --> C["🩺 проверка: сайт → его настоящий IP через DoH<br/>гейт www.youtube.com · нужно 2 успеха из 3"]
    C --> H{"всё работает?"}
    H -- да --> R["сбросить счётчик"] --> T
    H -- нет --> M["счётчик неудач +1"]
    M --> M2{"неудач подряд уже 2?"}
    M2 -- нет --> T
    M2 -- да --> S["🔁 перебор стратегий:<br/>для каждой — перезапуск zapret и проверка"]
    S --> A["✅ применить первую рабочую<br/>и запомнить её"] --> T
```

1. **Проверка («канарейка»)** — `linux/canary.py` (Linux) и функция `Canary` в `windows/win_autopilot.ps1` (Windows). Проверяется небольшой список сайтов по прямому соединению, а вывод «YouTube работает» делается по большинству из трёх запросов к `www.youtube.com` на его настоящий IP-адрес.
2. **Автопилот** — в Linux это `autopilot.sh run`, который по таймеру systemd запускается каждые две минуты; в Windows — постоянно работающий цикл под задачей по расписанию. Две неудачные проверки подряд — и программа начинает перебор стратегий.
3. **Защита от аварии у провайдера** — перед проверкой программа дёшево убеждается, что интернет вообще есть (TCP-соединения с `1.1.1.1:443` и `8.8.8.8:53`). Если сети нет, перебор не запускается и служба не перезапускается впустую.

## 🪟 Установка — Windows одной командой

Откройте **обычный** PowerShell (не от имени администратора) и выполните одну строку:

```powershell
irm https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows/install.ps1 | iex
```

Что произойдёт дальше:

1. Появится окно контроля учётных записей Windows (UAC) — нажмите **«Да»**.
2. Установщик скачает свежую версию сборника zapret с последними стратегиями (проект [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube)) и распакует его встроенными средствами Windows. **Внешний архиватор (WinRAR, 7-Zip и т. п.) не нужен.**
3. Поставит автопилот, создаст задачу по расписанию, которая запускает его при каждой загрузке Windows и работает от имени системы (SYSTEM), — после перезагрузки и даже после разрыва SSH-соединения всё продолжит работать.
4. Запустит службу обхода.

Папка установки по умолчанию — `<системный диск>\zapret` (например, `C:\zapret`, но если системный диск — `D:`, папка будет `D:\zapret`). Путь не закреплён за диском C: жёстко.

### Если нужна определённая папка или версия

Скачайте установщик в файл и запустите его с параметрами:

```powershell
iwr -useb https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows/install.ps1 -OutFile install.ps1
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Root "$env:ProgramFiles\zapret" -Tag 2.0.0
```

Параметры:

| Параметр | Что означает |
|----------|--------------|
| `-Root <путь>` | Куда ставить сборник. По умолчанию — `<системный диск>\zapret`. |
| `-Tag <версия>` | Какая версия сборника Flowseal нужна (например, `2.0.0`). Без параметра скачивается последняя. |
| `-Reinstall` | Скачать сборник заново, даже если он уже установлен. |
| `-NoStart` | Установить, но не запускать сразу. |

### Если сборник zapret уже установлен вручную

Распакуйте zip-архив нужного релиза Flowseal в папку, например `D:\zapret`. В ней должны лежать `bin\winws2.exe`, `bin\WinDivert.dll`, папки `lua\` и `lists\` и файлы стратегий `*.bat`. Затем запустите:

```powershell
iwr -useb https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows/install.ps1 -OutFile install.ps1
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Root D:\zapret
```

Существующий сборник будет использован повторно, заново ничего скачиваться не будет.

> Стартовая стратегия зависит от провайдера. На сети автора работает `general (FAKE TLS AUTO).bat` (обычный `general.bat` там не работает). Если у вас другая сеть, автопилот это выправит при первом же переборе.

Проверка после установки (PowerShell от имени администратора):

```powershell
Get-Content <папка_установки>\autopilot.log -Tail 5
# ожидаемая строка: cycle# ... healthy=True ...
```

## 🔄 Обновление уже установленной версии

Если программа уже установлена, обновить её можно так же просто, как поставить впервые, — одной строкой из **обычного** PowerShell (права администратора установщик запросит сам):

```powershell
irm https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows/update.ps1 | iex
```

Что делает обновление:

1. Останавливает работающую службу и задачу автопилота на время замены файлов.
2. Скачивает свежую версию сборника zapret (последний релиз Flowseal) и обновляет `win_autopilot.ps1`.
3. **Сохраняет ваши настройки и состояние:** выбранную стратегию (`current.txt`), кэш DNS (`dns_cache.json`), журнал (`autopilot.log`) и служебный файл запуска (`_run.bat`) — они не перезаписываются.
4. Снова регистрирует задачу и запускает автопилот. После обновления служба продолжит работать на той же стратегии, что и до него.

Нужна определённая версия сборника или другая папка? Скачайте установщик в файл и запустите его с ключом `-Update` и нужными параметрами:

```powershell
iwr -useb https://raw.githubusercontent.com/oleg3118/zapret-autotune/main/windows/install.ps1 -OutFile install.ps1
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Update -Root D:\zapret -Tag 2.0.0
```

> Тот же результат даст повторный запуск обычной команды установки — программа обнаружит уже установленный сборник и обновит его. Ключ `-Update` лишь делает намерение явным и сразу останавливает работающую службу.

## 🐧 Установка — Linux

Сначала установите и запустите сам zapret (пример для сборника [Sergeydigl3/zapret-discord-youtube-linux](https://github.com/Sergeydigl3/zapret-discord-youtube-linux)):

```bash
git clone https://github.com/Sergeydigl3/zapret-discord-youtube-linux.git ~/zapret-discord-youtube-linux
cd ~/zapret-discord-youtube-linux && ./service.sh    # выбрать и установить стратегию
```

Затем установите автопилот:

```bash
git clone https://github.com/oleg3118/zapret-autotune.git ~/zapret-autotune
cd ~/zapret-autotune
ZAPRET_DIR=~/zapret-discord-youtube-linux ./linux/install.sh
```

Проверка:

```bash
~/dpi-autopilot/autopilot.sh check                               # должно вывести healthy=True
systemctl list-timers dpi-autopilot.timer                        # таймер запущен, тикает раз в 2 минуты
dtest -o /dev/null -w '%{http_code} %{remote_ip}\n' https://www.youtube.com/
tail -f ~/dpi-autopilot/autopilot.log
```

`install.sh` копирует скрипты в `~/dpi-autopilot` (куда именно — можно изменить переменной `INSTALL_DIR`), создаёт юниты systemd с настоящими путями к файлам, включает таймер и кладёт вспомогательную команду `dtest` в `/usr/local/bin`.

## 📋 Требования

- **Готовый сборник zapret со стратегиями** (файлы `*.bat`):
  - Linux — [Sergeydigl3/zapret-discord-youtube-linux](https://github.com/Sergeydigl3/zapret-discord-youtube-linux): движок `nfqws`, стратегии в `zapret-latest/*.bat`, служба `zapret_discord_youtube`.
  - Windows — [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube): движок `winws2` и драйвер WinDivert. При установке одной командой этот сборник скачивается сам.
- **Linux:** Python 3, `curl`, права root (нужен systemd).
- **Windows:** PowerShell и встроенная утилита `curl.exe`. Права администратора установщик запросит сам — вручную открывать PowerShell от имени администратора не обязательно.

## 🧹 Управление и удаление

**Windows** — PowerShell от имени администратора, через `install.ps1`:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Status              # состояние задачи, движка и последние строки лога
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Stop                # остановить: задача отключена, после перезагрузки не вернётся
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Start               # снова включить и запустить
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Update             # обновить установленную версию, настройки сохранить
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Uninstall           # удалить задачу и остановить движок, файлы оставить
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Uninstall -Purge    # то же, плюс удалить папку со сборником
```

**Linux** — через systemd:

```bash
sudo systemctl stop  dpi-autopilot.timer     # остановить автоподбор (zapret продолжит работать на текущей стратегии)
sudo systemctl start dpi-autopilot.timer     # возобновить автоподбор
./linux/uninstall.sh                         # снять таймер и юниты, файлы оставить на месте
./linux/uninstall.sh --purge                 # то же, плюс удалить ~/dpi-autopilot и /usr/local/bin/dtest
```

## 🔧 Настройка

| Где | Параметр | Что означает |
|-----|----------|--------------|
| `~/dpi-autopilot/config` (Linux) | `ZAPRET_DIR` | Путь к папке со сборником zapret (там лежит `conf.env`). |
| | `SVC` | Юнит systemd службы zapret. По умолчанию — `zapret_discord_youtube.service`. |
| | `THRESH` | Сколько неудачных проверок подряд допустимо перед перебором стратегий. По умолчанию — `2`. |
| | `PROBE_TO` | Тайм-аут одной проверки, в секундах. По умолчанию — `8`. |
| `<папка установки>\current.txt` (Windows) | — | Текущая стратегия (имя файла `*.bat`). Можно править вручную. |
| `canary.py` / `win_autopilot.ps1` | встроенные IP (`builtin`) | Резервные IP-адреса на случай, если защищённый DNS (DoH) заблокирован. Обновляйте под свой регион и провайдера. |

Если вы живёте в другом регионе или у другого провайдера, обновите встроенные IP-адреса и файл `dns_cache*.json`. Эти значения привязаны к региону и со временем устаревают.

## 🗂 Состав репозитория

```text
zapret-autotune/
├── linux/
│   ├── canary.py            # проверка работоспособности (нужны только python3 и curl)
│   ├── autopilot.sh         # команды: run | check | tune
│   ├── install.sh           # устанавливает юниты systemd и таймер на 2 минуты
│   ├── uninstall.sh         # снимает таймер и юниты (с флагом --purge удаляет и файлы)
│   ├── dtest                # ручная проверка прямого соединения (снимает прокси, использует DoH)
│   ├── config.example       # пример настройки: ZAPRET_DIR / SVC / THRESH / PROBE_TO
│   ├── dns_cache.example.json
│   └── systemd/             # юниты dpi-autopilot.service и dpi-autopilot.timer
├── windows/
│   ├── win_autopilot.ps1    # постоянно работающий цикл: проверка + перебор стратегий
│   ├── install.ps1          # установщик и управление: скачивает сборник, создаёт задачу
│   └── update.ps1           # обновление уже установленной версии (запускает install.ps1 -Update)
├── docs/ARCHITECTURE.md     # подробнее об устройстве и о том, почему проверка устроена именно так
└── assets/banner.svg
```

## 🧪 Пример вывода

Linux:

```text
$ ~/dpi-autopilot/autopilot.sh check
[2026-12-13 13:33:50] check: healthy=True ok=11/7 yt=1 avg=350ms

$ python3 canary.py --group youtube --group general
  OK   www.youtube.com    code=200  404ms 142.251.152.4
  OK   i.ytimg.com        code=200  211ms 142.251.147.6
  OK   www.google.com     code=200  299ms 142.251.156.119
  OK   example.com        code=200  173ms 104.20.23.154
  => 8/8 ok (нужно 5), YT(гейт)=1, avg 404ms, healthy=True
```

Windows (файл `<папка установки>\autopilot.log`):

```text
[2026-12-13 13:17:18] cycle#1 healthy=True ok=6/5 gate=True avg=444ms
[2026-12-13 13:01:01] winws2 down -> relaunch general (FAKE TLS AUTO).bat
```

## ❓ Частые вопросы

**Почему проверяется именно `www.youtube.com`, а не `manifest.googlevideo.com`?**
`manifest.googlevideo.com` отвечает `404`, когда сервер просто отвечает. Это говорит лишь о том, что хост достижим, но не о том, что видео работает. `www.youtube.com` на его настоящем IP — гораздо более честный признак.

**Не будет ли программа конфликтовать с уже стоящей службой перезапуска?**
Нет. Когда у провайдера авария, проверка `base_online()` возвращает «сети нет»: программа не перебирает стратегии и не перезапускает службу, а просто ждёт. Когда сеть вернётся, работа продолжится сама.

**Проверки идут медленно или завершаются по тайм-ауту.**
Некоторые провайдеры блокируют серверы защищённого DNS (`cloudflare-dns.com`, `dns.google`). Проверка использует кэш ответов и встроенные IP-адреса, поэтому работает и в этом случае. Когда получится, кэш стоит обновить.

**Стратегия поменяется, пока всё и так работает?**
Нет. Перебор запускается только после `THRESH` (по умолчанию двух) неудачных проверок подряд, и применяется только та стратегия, которая действительно заработала.

## ⚠️ Ограничения и дисклеймер

- Проверка работоспособности эвристическая: она опирается на гейт `www.youtube.com` и на задержку отклика. При нетипичной блокировке (например, когда режется только видео-поток или только QUIC) пороги и список доменов, возможно, придётся подстроить под вашу сеть.
- Встроенные IP-адреса и список стратегий со временем устаревают — именно для этого и нужен периодический перебор «на лету».
- Это инструмент для личного использования в собственной сети. Используйте его в соответствии с законодательством вашей юрисдикции.

## 🙏 Благодарности

Проект стоит на плечах чужой работы, за что её авторам большое спасибо:

- **[bol-van/zapret](https://github.com/bol-van/zapret)** — движки десинхронизации `nfqws` (Linux) и `winws2` (Windows), а также ядро на Lua. Без них перебирать было бы нечего.
- **[Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube)** — подборка стратегий `.bat` для Windows и упаковка с драйвером WinDivert.
- **[Sergeydigl3/zapret-discord-youtube-linux](https://github.com/Sergeydigl3/zapret-discord-youtube-linux)** — порт для Linux: служба systemd `zapret_discord_youtube`, стратегии в `zapret-latest/*.bat`, обвязка на nftables.
- **[romanvht/ByeByeDPI](https://github.com/romanvht/ByeByeDPI)** и **[FershAni/ByeByeDPI-Plus](https://github.com/FershAni/ByeByeDPI-Plus)** — мобильные клиенты, чья идея подбора стратегии на лету вдохновила этот автопилот для компьютера.

Если upstream-стратегии или движки изменятся, не забудьте обновить их и здесь.

## 📄 Лицензия

[MIT](LICENSE) © vertu (oleg3118)
