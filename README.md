# ASR — Local Automatic Speech Recognition

Локальный офлайн-инструмент в **одном файле** (`asr.bat`) для превращения **любых видео- и аудиофайлов** (созвоны, лекции, интервью, подкасты, записи экрана) в читаемый диалог **`.txt`** с разметкой спикеров — без облака, подписок и сторонних Python-зависимостей. Переиспользует уже установленный **Subtitle Edit 5** (`ffmpeg`, `ffprobe`, `CrispASR`, `GigaAM-v4`).

[![Release](https://img.shields.io/github/v/release/Supernubb/asr)](https://github.com/Supernubb/asr/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/Supernubb/asr/total)](https://github.com/Supernubb/asr/releases)
[![License](https://img.shields.io/github/license/Supernubb/asr)](LICENSE)
![Platform](https://img.shields.io/badge/Platform-Windows%2010%2F11-0078D4?style=flat)
![Python](https://img.shields.io/badge/Python-3.10%2B-3776AB?style=flat&logo=python&logoColor=white)
![Dependencies](https://img.shields.io/badge/Python%20deps-None%20(stdlib)-brightgreen?style=flat)

---

## Возможности

* **Любой видео- или аудиофайл** (проверка расширений встроена + `--allow-any-ext` для редких контейнеров):
  * Видео: `.3gp`, `.avi`, `.flv`, `.m2ts`, `.m4v`, `.mkv`, `.mov`, `.mp4`, `.mpeg`, `.mpg`, `.mts`, `.ogv`, `.ts`, `.webm`, `.wmv`
  * Аудио: `.aac`, `.aif`, `.aiff`, `.alac`, `.amr`, `.flac`, `.m4a`, `.mka`, `.mp2`, `.mp3`, `.oga`, `.ogg`, `.opus`, `.wav`, `.wma`
* **100% локально и бесплатно** — записи никуда не отправляются.
* **Умная работа с многодорожечными файлами:**
  * 1 аудиодорожка (подкаст, лекция, YouTube) → подхватывается автоматически;
  * раздельные дорожки (твой микрофон отдельно от собеседников) → **100% точное разделение спикеров даже при перебиваниях**;
  * групповые записи → диаризация через **NVIDIA Sortformer** (до 8 спикеров, overlap-aware) или **FoxNose** (WeSpeaker + кластеризация).
* **Чистота на диске:** по умолчанию все временные `.wav` и `.srt` создаются в системном `%TEMP%` и автоматически удаляются (даже при ошибке или `Ctrl+C`). Рядом с исходником остаётся **строго 1 файл: `<имя>_transcript.txt`**.
* **Всё в 1 файле (`asr.bat`):** полиглот Batch + Python — нативный Drag-and-Drop в Windows, интерактивное меню по цифрам (с возвратом назад `M` / `Ctrl+C` из любого шага), полноценный CLI и встроенный README (`H` / `-h`).
* **Компактное интерактивное меню на 25 строк** — целиком помещается в стандартное окно Windows Terminal 120×30.

---

## Установка и быстрый старт

### Требования
1. **Windows 10 / 11**
2. **Python 3.10+** (`python --version`)
3. **[Subtitle Edit 5](https://github.com/SubtitleEdit/subtitleedit)** (установочная или Portable-версия), где один раз скачаны `FFmpeg`(SE 5 предлагает скачать при первом открытии видео; нужен только `ffmpeg.exe`, `ffprobe.exe` — **опционально**: при его отсутствии дорожки читаются напрямую через `ffmpeg -i`, также подхватывается `General.FfmpegPath` из `Settings.json`), движок **`Crisp ASR`** и модель **`gigaam-v4-e2e-rnnt-q8_0.gguf`** (`Video → Speech to text…`).  
   *(Никаких `pip install`, Conda, PyTorch или отдельного CUDA Toolkit не нужно.)*

### Скачивание
Скачайте `asr.bat` (или архив `asr-vX.Y.Z-win.zip` и проверьте хеш по `SHA256SUMS.txt`) со страницы **[Releases](https://github.com/Supernubb/asr/releases/latest)**.

### Запуск
* **Двойной клик** по `asr.bat` → откроется меню, перетащите файл в окно консоли.
* **Drag-and-Drop**: перетащите видео/аудио мышкой на иконку `asr.bat` → меню откроется сразу с подгруженным файлом и списком его дорожек.
* **CLI без меню** — см. команды ниже.

---

## Как это работает

```text
Видео / Аудио файл
   │
   ├─► [1/3] ffmpeg (ffprobe — опц.) ──► WAV (16 kHz, mono, pcm_s16le) в %TEMP%
   │
   ├─► [2/3] crispasr.exe     ──► GigaAM-v4 GGUF (+ опц. Sortformer / FoxNose) ──► trackN.srt
   │
   └─► [3/3] Склейка по таймкодам + подстановка имён + объединение подряд фраз
                                  │
                                  ▼
                       <имя>_transcript.txt  (и автоочистка %TEMP%)
```

Пример вывода:
```text
[00:00:02] Алексей: Привет! Слышно меня нормально?
[00:00:05] Мария: Да, отлично. Давай пройдёмся по задачам на неделю.
```

---

## Интерактивное меню

| Клавиша | Действие |
| :---: | :--- |
| **`1`** | Запустить расшифровку |
| **`2`** | Пресет **1×1 (2 дорожки)** (дорожки 2 и 3, без диаризации) |
| **`3`** | Пресет **групповой** (с диаризацией спикеров; для 1-дорожечного файла — дорожка 1) |
| **`4`** | Ручная настройка дорожек, имён, диаризации, числа спикеров и `work_dir` |
| **`5`** | Вкл/выкл таймкодов `[HH:MM:SS]` |
| **`6`** | Вкл/выкл склейки подряд идущих реплик одного спикера |
| **`7`** | Дополнительно сохранять общий `<имя>_merged.srt` |
| **`8`** | Очищать `_work` и временные файлы *(по умолч. **ВКЛ** → только 1 `.txt`)* |
| **`9`** | Метод диаризации (`sortformer` ↔ `foxnose`) |
| **`A`** | Показать аудиодорожки файла (`ffprobe` / `ffmpeg`) |
| **`B`** | Пересобрать `.txt` из готовых `trackN.srt` *(требует пункт `8 = ВЫКЛ`)* |
| **`C`** | Выбрать / сменить медиафайл |
| **`D`** | Показать эквивалентную CLI-команду и `dry-run` |
| **`E`** | Открыть папку с результатом в Проводнике |
| **`H`** | Встроенный README (форматы и все флаги CLI) |
| **`M` / `Ctrl+C`** | Возврат в главное меню из любого шага |
| **`0`** | Выход |

---

## Примеры CLI

```powershell
# Однодорожечное аудио или видео (дорожка 1 выберется автоматически)
asr.bat "D:\Media\podcast.mp3"

# Многодорожечное видео (диалог 1×1, чисто 1 файл _transcript.txt на выходе)
asr.bat "D:\Media\call.mkv" --tracks 2=Алексей 3=Мария

# Групповая запись (диаризация дорожки 3 через NVIDIA Sortformer)
asr.bat "D:\Media\daily.mkv" --tracks 2=Я 3=Коллеги --diarize-tracks 3

# Диаризация через FoxNose (WeSpeaker) с явным числом спикеров
asr.bat "D:\Media\daily.mkv" --tracks 2=Я 3=Коллеги --diarize-tracks 3 --diarize-method foxnose --num-speakers 3

# Сохранить лёгкие _work\trackN.srt и позже мгновенно переименовать спикеров
asr.bat "D:\Media\call.mkv" --tracks 2=Я 3=Коллега --keep-work
asr.bat "D:\Media\call.mkv" --tracks 2=Я 3=Иван --skip-asr --no-times

# Показать дорожки / проверить команды без запуска / вывести версию
asr.bat "D:\Media\call.mkv" --list-tracks
asr.bat "D:\Media\call.mkv" --dry-run
asr.bat --version
```

---

## Все флаги CLI

| Флаг | По умолчанию | Описание |
| :--- | :--- | :--- |
| `media` | — | Путь к видео- или аудиофайлу |
| `--tracks N=NAME ...` | авто (`1` для 1 дорожки; иначе `2`/`3`) | Дорожки и имена (нумерация с `1`). Пробелы — в кавычках: `3="Иван П."` |
| `--diarize-tracks ...` | пусто | Номера дорожек из `--tracks`, где нужно разделять спикеров |
| `--diarize-method` | `sortformer` | `sortformer` (NVIDIA Nemotron-3-Diarization, до 8, overlap-aware) или `foxnose` (WeSpeaker) |
| `--num-speakers N` | авто | Точное число спикеров на диаризуемой дорожке *(только для `foxnose`)* |
| `--lang CODE` | `ru` | Код языка для `crispasr` |
| `-o`, `--output PATH` | `<файл>_transcript.txt` | Куда сохранить итоговый `.txt` |
| `--work-dir PATH` | `%TEMP%` *(или `<файл>_work` при `--keep-work`)* | Явная рабочая папка |
| `--clean-work` | **вкл** | Удалять всё временное, оставить только `.txt` |
| `--keep-work` | выкл | Сохранять `_work\trackN.srt` |
| `--keep-wav` | выкл | Сохранять также `.wav` *(включает `--keep-work`)* |
| `--write-srt` | выкл | Дополнительно сохранить общий `<файл>_merged.srt` |
| `--no-times` | выкл | Убрать таймкоды `[HH:MM:SS]` из `.txt` |
| `--no-merge` | выкл | Не склеивать подряд идущие фразы одного спикера |
| `--allow-any-ext` | выкл | Отключить проверку расширения файла |
| `--list-tracks` | выкл | Вывести список аудиодорожек (`ffprobe` / `ffmpeg`) и выйти |
| `--dry-run` | выкл | Показать команды `ffmpeg`/`crispasr` без запуска |
| `--skip-extract` | выкл | Пропустить `ffmpeg` |
| `--skip-asr` | выкл | Пересобрать `.txt` из готовых `trackN.srt` |
| `--cli` | выкл | Запустить без интерактивного меню |
| `--se-dir PATH` | `%APPDATA%\Subtitle Edit` и папка скрипта | Папка с Subtitle Edit (для Portable-версии) |
| `--model PATH` | автопоиск `gigaam-v4*` | Явный путь к `.gguf` модели |
| `--crispasr PATH` | автопоиск | Явный путь к `crispasr.exe` |
| `--ffmpeg PATH` | `PATH` / папка SE | Явный путь к `ffmpeg.exe` |
| `--ffprobe PATH` | автопоиск | Явный путь к `ffprobe.exe` *(опционально)* |
| `--version` | — | Показать версию `asr.bat` |

---

## Как устроен полиглот `asr.bat`

Первые строки файла — чистый ASCII-блок: `cmd.exe` трактует `0<0# : ^` вместе с `'''` как метку, включает UTF-8 (`chcp 65001` + `PYTHONUTF8=1`), запускает `python "%~f0" %*` (или `py -3`) и завершается на `exit /b %RC%`, не доходя до кириллицы ниже. Python видит `0<0# : ^` как безвредное выражение `0 < 0` с комментарием, а bat-блок — как неиспользуемую строку.

> Сохраняйте `asr.bat` строго в **UTF-8 (без BOM)** с переводами строк **CRLF** (автоматически контролируется файлом `.gitattributes`).

---

## Благодарности

* **[Subtitle Edit](https://github.com/SubtitleEdit/subtitleedit)** — управление локальными ASR-движками и FFmpeg на Windows.
* **[CrispASR](https://github.com/CrispStrobe/CrispASR)** (MIT) — единый C++ / `ggml` рантайм с автоопределением моделей по GGUF и встроенной диаризацией (`sortformer` / `foxnose`).
* **[GigaAM](https://github.com/salute-developers/GigaAM)** (MIT) — [`ai-sage/GigaAM-v4`](https://huggingface.co/ai-sage/GigaAM-v4) и [`ai-sage/GigaAM-Multilingual-v2`](https://huggingface.co/ai-sage/GigaAM-Multilingual-v2).

## Лицензия

[MIT](LICENSE)