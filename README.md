# zapret-autotune (by vertu)

Автоподбор (auto-tune) рабочей стратегии для обхода DPI-блокировок через **[zapret](https://github.com/bol-van/zapret)** — потому что провайдер регулярно меняет методы блокировки, и стратегия, работавшая вчера, сегодня может не работать.

Скрипт держит обход живым сам: проверяет, реально ли открывается YouTube, а если стратегия «протухла» — перебирает доступные `.bat`-стратегии, ставит рабочую и запоминает её под текущую сеть. Работает на **Linux** (zapret `nfqws`) и **Windows** (zapret-win `winws2`).

## Идея

Статическая стратегия обхода — это лотерея. DPI-боксы провайдера переобучаются, и одна и та же стратегия то работает, то нет. Ценность — не в «одной волшебной» стратегии, а в **подстройке на лету**: канарейка (health-probe) → детект деградации → перебор стратегий → выбор лучшей. Ровно как это делают мобильные клиенты вроде ByeByeDPI, только здесь — для хоста.

## Как это работает

1. **Канарейка** (`canary.py` / `win_autopilot.ps1`) проверяет здоровье обхода по *реальному прямому пути*:
   - снимает proxy-env (`ALL_PROXY`/`HTTPS_PROXY` → иначе `curl` уходит через Tor и врёт),
   - форсит IPv4,
   - резолвит DNS через **DoH** с кэшем на диск + встроенными резервными IP (плейн `1.1.1.1` часто подменяется, а DoH иногда блокируется),
   - судит «YouTube работает» по `www.youtube.com` (большинство из 3 попыток к реальному DoH-IP через `--resolve`).
2. **Автопилот**:
   - Linux — `systemd`-таймер раз в 2 мин (`autopilot.sh run`),
   - Windows — `scheduled task` (persistent-цикл),
   - при **2 подряд** unhealthy → перебирает стратегии, ставит первую рабочую, пишет «сеть→стратегия» в память.
3. **Защита от отвала провайдера**: перед перебором проверяется, жив ли вообще интернет (`base_online`: TCP к `1.1.1.1:443`/`8.8.8.8:53`/`77.88.8.8:443`). Провайдер лёг → автопилот **не перебирает** (это бессмысленно и дёргает сервис), а ждёт; вернётся канал — либо продолжит на рабочей стратегии, либо подберёт новую, если DPI тоже сменился.

## Состав

```
linux/
  canary.py                 # health-probe (Python, без зависимостей кроме curl)
  autopilot.sh              # run/check/tune — оркестратор
  install.sh                # ставит systemd timer
  dtest                     # ручной тест прямого пути (curl без proxy + DoH)
  config.example            # ZAPRET_DIR / SVC / THRESH / PROBE_TO
  systemd/dpi-autopilot.*   # unit + 2-мин таймер
  dns_cache.example.json    # сид кэша IP
windows/
  win_autopilot.ps1         # persistent-цикл: keep-alive + канарейка + перебор
  install.ps1               # ставит scheduled task (SYSTEM, at startup)
```

## Требования

- **Готовый zapret-бандл со стратегиями `.bat`:**
  - Linux: [Sergeydigl3/zapret-discord-youtube-linux](https://github.com/Sergeydigl3/zapret-discord-youtube-linux) (форк Flowseal под Linux; `nfqws` + `zapret-latest/*.bat` + сервис `zapret_discord_youtube`).
  - Windows: [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube) (winws2 + WinDivert + стратегии).
- **Linux:** `python3`, `curl`, root (systemd).
- **Windows:** PowerShell + встроенный `curl.exe`, права администратора (WinDivert-драйвер).

## Установка — Linux

```bash
# 1) поставь и запусти сам zapret-бандл (пример):
git clone https://github.com/Sergeydigl3/zapret-discord-youtube-linux.git ~/zapret-discord-youtube-linux
cd ~/zapret-discord-youtube-linux && ./service.sh        # выбрать/поставить стратегию (сервис zapret_discord_youtube)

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

`install.sh` копирует скрипты в `~/dpi-autopilot` (можно переопределить `INSTALL_DIR`), генерит systemd-юниты с реальным путём и включает таймер. `dtest` ставится в `/usr/local/bin`.

## Установка — Windows (на самом ПК)

```powershell
# 1) скачать свежий Flowseal-релиз и распаковать в C:\zapret
#    (должно быть: C:\zapret\bin\winws2.exe, bin\WinDivert.dll, lua\, lists\, general*.bat, service.bat)

# 2) положи папку windows\ из этого репозитория рядом (например C:\zapret-installer\)
#    и запусти в PowerShell от Администратора:
cd C:\zapret-installer
powershell -ExecutionPolicy Bypass -File install.ps1 -Root C:\zapret

# 3) проверка:
Get-Content C:\zapret\autopilot.log -Tail 5    # cycle# healthy=True ...
# остановить:  schtasks /end /tn zapret-autopilot ; taskkill /IM winws2.exe /F
```

`install.ps1` кладёт `win_autopilot.ps1` в `C:\zapret`, сидит `current.txt` и `dns_cache.json`, создаёт задачу `zapret-autopilot` (SYSTEM, at startup) и запускает её.

> Какую стратегию взять стартовой — зависит от провайдера. На домашнем ISP работает `general (FAKE TLS AUTO).bat` (обычный `general.bat` — нет). Автопилот всё равно переберёт при необходимости.

## Конфигурация

- Linux: `~/dpi-autopilot/config` (`ZAPRET_DIR`, `SVC`, `THRESH` — порог проваливай до перебора, `PROBE_TO` — таймаут пробы).
- Windows: `C:\zapret\current.txt` (стартовая стратегия), `win_autopilot.ps1` (`$candsOrdered`, `$builtin` IP, `THRESH`-эквивалент в цикле `$miss`).
- Если у тебя другой регион/ISP — обнови `builtin`-IP в `canary.py`/`win_autopilot.ps1` и `dns_cache*.json` (они ISP/регион-зависимы).

## Поведение при отвале провайдера

Автопилот видит, что базовый интернет лёг (`base_online` = false), и **ничего не перебирает/не рестартит** — просто ждёт (раз в 2 мин дешёвая проверка). Восстановление само начнётся, когда канал вернётся.

## Ограничения / дисклеймер

- Health-проверка субъективна (гейт — `www.youtube.com` + латентность). При специфичном DPI (только QUIC, только видео-поток) пороги стоит подкрутить.
- `builtin` IP и списки стратегий со временем устаревают — это часть «на лету».
- Инструмент для **личного обхода блокировок** в своей сети. Используй в рамках закона своей юрисдикции.

## Благодарности

Стоит на плечах гигантов: [bol-van/zapret](https://github.com/bol-van/zapret) (движки `nfqws`/`winws2` + Lua), [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube) и [Sergeydigl3/zapret-discord-youtube-linux](https://github.com/Sergeydigl3/zapret-discord-youtube-linux) (стратегии и обвязка). Идея динамического подбора — из [ByeByeDPI](https://github.com/romanvht/ByeByeDPI) / [FershAni/ByeByeDPI-Plus](https://github.com/FershAni/ByeByeDPI-Plus).

## Лицензия

MIT — см. [LICENSE](LICENSE).
