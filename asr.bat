0<0# : ^
'''
@echo off
chcp 65001 >nul
set "PYTHONUTF8=1"
where python >nul 2>&1
if %errorlevel% equ 0 (
    python "%~f0" %*
) else (
    py -3 "%~f0" %*
)
set "RC=%ERRORLEVEL%"
if %RC% neq 0 pause
exit /b %RC%
'''
import argparse
import ctypes
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time
from dataclasses import dataclass, field
from pathlib import Path

# === КОНФИГУРАЦИЯ ПО УМОЛЧАНИЮ ===
VERSION = "1.0.2"
DEFAULT_MY_NAME = "Спикер 1"
DEFAULT_OTHER_NAME = "Спикер 2"
DEFAULT_GROUP_NAME = "Собеседники"
DEFAULT_LANG = "ru"
DEFAULT_CLEAN_WORK = True  # True = удалять все временные файлы/папки, оставлять только .txt
DEFAULT_SE_DIR: str | None = None  # путь для Portable Subtitle Edit, напр. r"C:\Tools\SubtitleEdit"

# Поддерживаемые медиаконтейнеры (FFmpeg)
VIDEO_EXTS = {
    ".mkv", ".mp4", ".mov", ".webm", ".avi", ".flv",
    ".wmv", ".m4v", ".ts", ".m2ts", ".mts", ".mpg", ".mpeg", ".3gp", ".ogv",
}
AUDIO_EXTS = {
    ".wav", ".mp3", ".m4a", ".flac", ".ogg", ".oga",
    ".opus", ".aac", ".wma", ".aiff", ".aif", ".alac", ".mp2", ".amr", ".mka",
}
SUPPORTED_EXTS = VIDEO_EXTS | AUDIO_EXTS

# Универсальные команды возврата в главное меню из любого шага
BACK_TOKENS = {"m", "back", "menu", "меню", "назад"}

# === ВСТРОЕННЫЙ README / СПРАВКА (кнопка H в меню или -h в CLI) ===
README_TEXT = f"""
ASR v{VERSION} — Automatic Speech Recognition (1 файл: Launcher + Drag&Drop + Меню + CLI)
Пайплайн: Видео/Аудио -> WAV (16 kHz mono) -> CrispASR (GigaAM-v4) -> _transcript.txt
Достаточно ffmpeg.exe из Subtitle Edit 5 (ffprobe.exe — опционально).

ПОДДЕРЖИВАЕМЫЕ ФОРМАТЫ:
  Видео: {', '.join(sorted(VIDEO_EXTS))}
  Аудио: {', '.join(sorted(AUDIO_EXTS))}
  (для нестандартного расширения, которое понимает FFmpeg: --allow-any-ext)

ЗАПУСК:
  1) Двойной клик по asr.bat             -> меню (перетащи файл в окно)
  2) Перетащить медиафайл на asr.bat     -> меню сразу с загруженным файлом
  3) CLI без меню:
     asr.bat "D:\\Media\\call.mkv" --tracks 2=Алексей 3=Мария
     asr.bat "D:\\Media\\podcast.mp3"
     asr.bat "D:\\Media\\daily.mkv" --tracks 2=Я 3=Коллеги --diarize-tracks 3
     asr.bat "D:\\Media\\daily.mkv" --tracks 2=Я 3=Коллеги --diarize-tracks 3 --diarize-method foxnose --num-speakers 3
     asr.bat "D:\\Media\\call.mkv" --tracks 2=Я 3=Коллега --keep-work
     asr.bat "D:\\Media\\call.mkv" --tracks 2=Я 3=Иван --skip-asr --no-times

ВСЕ ФЛАГИ CLI:
  media                 Путь к видео- или аудиофайлу
  --tracks N=NAME ...   Дорожки (нумерация с 1). Если в файле 1 дорожка — выбирается сама
  --diarize-tracks ...  Номера дорожек для диаризации (напр. --diarize-tracks 3 или 1)
  --diarize-method      sortformer (по умолч., до 8, overlap-aware) | foxnose (WeSpeaker)
  --num-speakers N      Точное число спикеров (передаётся только для foxnose)
  --lang CODE           Язык для CrispASR (по умолч.: ru)
  -o, --output PATH     Путь к итоговому .txt (по умолч.: <файл>_transcript.txt)
  --work-dir PATH       Своя папка для .wav / .srt (по умолч.: %TEMP%, при --keep-work: <файл>_work)
  --clean-work          Очищать всё временное, оставить только 1 .txt (ВКЛ по умолч.)
  --keep-work           Сохранить <файл>_work\\trackN.srt (для быстрого --skip-asr)
  --keep-wav            Сохранить также .wav (автоматически включает --keep-work)
  --write-srt           Дополнительно сохранить склеенный <файл>_merged.srt
  --no-times            Убрать таймкоды [HH:MM:SS] из .txt
  --no-merge            Не склеивать подряд идущие фразы одного спикера
  --allow-any-ext       Разрешить любое расширение файла (передать напрямую в FFmpeg)
  --list-tracks         Показать аудиодорожки файла (ffprobe / ffmpeg) и выйти
  --dry-run             Показать команды ffmpeg/crispasr без запуска
  --skip-extract        Пропустить ffmpeg (взять готовые trackN.wav)
  --skip-asr            Пересобрать .txt из готовых trackN.srt (нужен предыдущий --keep-work)
  --cli                 Принудительно запустить без интерактивного меню
  --se-dir PATH         Путь к папке Subtitle Edit (для Portable-версии)
  --model PATH          Явный путь к .gguf модели
  --crispasr PATH       Явный путь к crispasr.exe
  --ffmpeg PATH         Явный путь к ffmpeg.exe
  --ffprobe PATH        Явный путь к ffprobe.exe (опционально)
  --version             Показать версию и выйти

НАВИГАЦИЯ В МЕНЮ:
  Из любого подменю/вопроса: M (или Ctrl+C) — мгновенный возврат в главное меню.
  Выход из программы: 0 (или Q) в главном меню.
""".strip()

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    sys.stderr.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass


def enable_ansi_colors() -> bool:
    if os.name != "nt":
        return True
    try:
        kernel32 = ctypes.windll.kernel32
        handle = kernel32.GetStdHandle(-11)
        mode = ctypes.c_uint32()
        if not kernel32.GetConsoleMode(handle, ctypes.byref(mode)):
            return False
        return bool(kernel32.SetConsoleMode(handle, mode.value | 0x0004))
    except Exception:
        return False


USE_COLOR = enable_ansi_colors()


def c(text: str, code: str) -> str:
    return f"\033[{code}m{text}\033[0m" if USE_COLOR else text


GREEN = lambda s: c(s, "92")
YELLOW = lambda s: c(s, "93")
RED = lambda s: c(s, "91")
CYAN = lambda s: c(s, "96")
DIM = lambda s: c(s, "90")
BOLD = lambda s: c(s, "1")

TIME_RE = re.compile(
    r"(\d{2}):(\d{2}):(\d{2})[,.](\d{3})\s*-->\s*(\d{2}):(\d{2}):(\d{2})[,.](\d{3})"
)
SPEAKER_TAG_RE = re.compile(r"^\(\s*speaker\s+(\d+)\s*\)\s*", re.IGNORECASE)
FFMPEG_STREAM_RE = re.compile(
    r"^\s*Stream\s+#\d+:(\d+)(?:\[[^\]]+\])?(?:\([^)]*\))?:\s*([A-Za-z]+):\s*(.+)$"
)
FFMPEG_TITLE_RE = re.compile(r"^\s*title\s*:\s*(.+)$", re.IGNORECASE)


class BackToMenu(Exception):
    """Мгновенный возврат в главное меню из любого шага."""


@dataclass
class JobState:
    media: Path | None = None
    tracks: list[tuple[int, str]] = field(
        default_factory=lambda: [(2, DEFAULT_MY_NAME), (3, DEFAULT_OTHER_NAME)]
    )
    tracks_explicit: bool = False
    diarize_tracks: list[int] = field(default_factory=list)
    diarize_method: str = "sortformer"
    num_speakers: int | None = None
    lang: str = DEFAULT_LANG
    se_dir: str | None = DEFAULT_SE_DIR
    model_arg: str | None = None
    crispasr_arg: str | None = None
    ffmpeg_arg: str | None = None
    ffprobe_arg: str | None = None
    output: Path | None = None
    work_dir: Path | None = None
    clean_work: bool = DEFAULT_CLEAN_WORK
    write_srt: bool = False
    no_times: bool = False
    no_merge: bool = False
    keep_wav: bool = False
    allow_any_ext: bool = False
    skip_extract: bool = False
    skip_asr: bool = False
    last_output: Path | None = None
    cached_streams_for: Path | None = None
    cached_streams: list[dict] = field(default_factory=list)


def clear_screen() -> None:
    os.system("cls" if os.name == "nt" else "clear")


def set_title(title: str) -> None:
    if os.name == "nt":
        try:
            ctypes.windll.kernel32.SetConsoleTitleW(title)
        except Exception:
            pass


def ask(prompt: str, *, allow_zero_back: bool = False) -> str:
    try:
        raw = input(prompt)
    except (KeyboardInterrupt, EOFError):
        time.sleep(0.1)
        raise BackToMenu()
    val = raw.strip()
    if val.lower() in BACK_TOKENS or (allow_zero_back and val == "0"):
        raise BackToMenu()
    return val


def pause_to_menu(msg: str = "Enter / M / Ctrl+C — вернуться в главное меню...") -> None:
    try:
        input(f"\n{DIM(msg)}")
    except (KeyboardInterrupt, EOFError):
        time.sleep(0.1)


def _fix_readonly(func, path: str, _exc: BaseException) -> None:
    try:
        os.chmod(path, stat.S_IWRITE)
        func(path)
    except OSError:
        pass


def remove_dir_safe(path: Path) -> None:
    if not path.exists():
        return
    try:
        if sys.version_info >= (3, 12):
            shutil.rmtree(path, onexc=_fix_readonly)
        else:
            shutil.rmtree(
                path,
                onerror=lambda func, p, exc_info: _fix_readonly(func, p, exc_info[1]),
            )
    except OSError as exc:
        print(YELLOW(f"Не удалось полностью удалить временную папку {path}: {exc}"))


def clean_dragged_path(raw: str) -> Path:
    s = raw.strip()
    if s.startswith("& "):
        s = s[2:].strip()
    while len(s) >= 2 and s[0] == s[-1] and s[0] in ('"', "'"):
        s = s[1:-1].strip()
    return Path(s).expanduser()


def is_supported_media(path: Path, allow_any_ext: bool = False) -> bool:
    if not path.is_file():
        return False
    if allow_any_ext:
        return True
    return path.suffix.lower() in SUPPORTED_EXTS


def format_unsupported_ext_msg(path: Path) -> str:
    ext = path.suffix.lower() or "(без расширения)"
    return (
        f"Неподдерживаемый формат файла: {ext}\n"
        f"  Видео: {', '.join(sorted(VIDEO_EXTS))}\n"
        f"  Аудио: {', '.join(sorted(AUDIO_EXTS))}\n"
        f"  Если FFmpeg точно умеет этот формат — передай флаг --allow-any-ext."
    )


def find_se_dirs(explicit_dir: str | None) -> list[Path]:
    dirs: list[Path] = []
    if explicit_dir:
        dirs.append(Path(explicit_dir).expanduser())
    appdata = os.environ.get("APPDATA")
    if appdata:
        dirs.append(Path(appdata) / "Subtitle Edit")
    dirs.append(Path(__file__).resolve().parent)
    return [d for d in dirs if d.exists()]


def find_exe(name: str, se_dirs: list[Path]) -> Path | None:
    on_path = shutil.which(name)
    if on_path:
        return Path(on_path)
    filename = f"{name}.exe" if os.name == "nt" else name
    if name == "ffmpeg":
        for d in se_dirs:
            settings_json = d / "Settings.json"
            if settings_json.is_file():
                try:
                    data = json.loads(settings_json.read_text(encoding="utf-8-sig"))
                    general = data.get("General")
                    raw_path = (general.get("FfmpegPath") if isinstance(general, dict) else None) or data.get("FfmpegPath")
                    if isinstance(raw_path, str) and raw_path.strip():
                        p = Path(raw_path.strip()).expanduser()
                        if p.is_file():
                            return p
                        candidate = p / filename
                        if candidate.is_file():
                            return candidate
                except Exception:
                    pass
    for d in se_dirs:
        direct = d / "ffmpeg" / filename
        if direct.is_file():
            return direct
        if name == "crispasr":
            direct_crisp = d / "CrispASR" / filename
            if direct_crisp.is_file():
                return direct_crisp
        for match in d.rglob(filename):
            if match.is_file():
                return match
    return None


def find_optional_file(se_dirs: list[Path], patterns: list[str]) -> Path | None:
    roots = [d / "CrispASR" / "models" for d in se_dirs]
    roots.append(Path.home() / ".cache" / "crispasr")
    for pattern in patterns:
        for root in roots:
            if not root.exists():
                continue
            matches = sorted(root.rglob(pattern))
            if matches:
                return matches[0]
    return None


def find_model(se_dirs: list[Path], model_arg: str | None) -> Path | None:
    if model_arg:
        p = Path(model_arg).expanduser()
        return p if p.is_file() else None
    return find_optional_file(
        se_dirs,
        [
            "*gigaam-v4*e2e*rnnt*.gguf",
            "*gigaam-v4*.gguf",
            "*gigaam-multilingual-v2*e2e*rnnt*.gguf",
            "*gigaam*.gguf",
        ],
    )


def resolve_tools(state: JobState) -> tuple[list[Path], Path | None, Path | None, Path | None, Path | None]:
    se_dirs = find_se_dirs(state.se_dir)
    ffmpeg = Path(state.ffmpeg_arg).expanduser() if state.ffmpeg_arg else find_exe("ffmpeg", se_dirs)
    ffprobe = Path(state.ffprobe_arg).expanduser() if state.ffprobe_arg else find_exe("ffprobe", se_dirs)
    if not ffprobe and ffmpeg:
        sibling = ffmpeg.parent / ("ffprobe.exe" if os.name == "nt" else "ffprobe")
        if sibling.is_file():
            ffprobe = sibling
    crispasr = Path(state.crispasr_arg).expanduser() if state.crispasr_arg else find_exe("crispasr", se_dirs)
    model = find_model(se_dirs, state.model_arg)
    return se_dirs, ffmpeg, ffprobe, crispasr, model


def parse_track_spec(spec: str) -> tuple[int, str]:
    if "=" not in spec:
        raise argparse.ArgumentTypeError(
            f"Неверный формат дорожки '{spec}'. Используй НОМЕР=ИМЯ, например: 2=Алексей"
        )
    num_str, name = spec.split("=", 1)
    try:
        num = int(num_str.strip())
    except ValueError as e:
        raise argparse.ArgumentTypeError(f"Номер дорожки должен быть числом: '{spec}'") from e
    if num < 1:
        raise argparse.ArgumentTypeError(f"Номер дорожки начинается с 1: '{spec}'")
    name = name.strip()
    if not name:
        raise argparse.ArgumentTypeError(f"Имя спикера не может быть пустым: '{spec}'")
    return num, name


def format_cmd(cmd: list[str]) -> str:
    return subprocess.list2cmdline(cmd) if os.name == "nt" else " ".join(cmd)


def run_cmd(cmd: list[str], cwd: Path | None = None, dry_run: bool = False) -> None:
    print(DIM(f"> {format_cmd(cmd)}"))
    if dry_run:
        return
    proc = subprocess.run(cmd, cwd=str(cwd) if cwd else None)
    if proc.returncode != 0:
        raise RuntimeError(f"Команда завершилась с кодом {proc.returncode}")


def probe_audio_streams(ffprobe: Path | None, ffmpeg: Path | None, media: Path) -> list[dict]:
    if ffprobe and ffprobe.is_file():
        cmd = [
            str(ffprobe),
            "-v", "error",
            "-select_streams", "a",
            "-show_entries", "stream=index,codec_name,channels,sample_rate:stream_tags=title",
            "-of", "json",
            str(media),
        ]
        proc = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
        if proc.returncode != 0:
            raise RuntimeError(f"ffprobe ошибка: {proc.stderr.strip()}")
        return (json.loads(proc.stdout or "{}")).get("streams", [])

    if not ffmpeg or not ffmpeg.is_file():
        raise RuntimeError("Не найден ffmpeg.exe (скачай FFmpeg в Subtitle Edit 5 или укажи --ffmpeg).")

    # Без выходного файла ffmpeg возвращает код 1 — это норма, информация идёт в stderr
    cmd = [str(ffmpeg), "-hide_banner", "-i", str(media)]
    proc = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
    stderr = proc.stderr or ""
    if "Input #0" not in stderr:
        raise RuntimeError(f"ffmpeg не смог прочитать файл:\n{stderr.strip()}")

    streams: list[dict] = []
    current_audio: dict | None = None
    for line in stderr.splitlines():
        if line.startswith("Output #") or line.startswith("At least one output"):
            break
        m = FFMPEG_STREAM_RE.match(line)
        if m:
            idx_str, kind, details = m.groups()
            if kind == "Audio":
                parts = [p.strip() for p in details.split(",")]
                codec_name = parts[0].split()[0] if parts and parts[0] else "?"
                hz_idx = next((i for i, p in enumerate(parts) if "Hz" in p), None)
                sr_match = re.search(r"(\d+)\s*Hz", details)
                sample_rate = sr_match.group(1) if sr_match else "?"
                channels = parts[hz_idx + 1] if (hz_idx is not None and hz_idx + 1 < len(parts)) else "?"
                current_audio = {
                    "index": int(idx_str),
                    "codec_name": codec_name,
                    "channels": channels,
                    "sample_rate": sample_rate,
                    "tags": {},
                }
                streams.append(current_audio)
            else:
                current_audio = None
            continue
        if current_audio is not None:
            tm = FFMPEG_TITLE_RE.match(line)
            if tm and "title" not in current_audio["tags"]:
                current_audio["tags"]["title"] = tm.group(1).strip()
    return streams


def print_streams(streams: list[dict], media_name: str) -> None:
    print(BOLD(f"Аудиодорожки в {media_name}:"))
    for i, st in enumerate(streams, start=1):
        title = st.get("tags", {}).get("title", "-")
        print(
            f"  Дорожка {CYAN(str(i))} (ffmpeg 0:a:{i - 1}): "
            f"codec={st.get('codec_name')} ch={st.get('channels')} "
            f"rate={st.get('sample_rate')} title='{title}'"
        )


def to_ms(h: str, m: str, s: str, ms: str) -> int:
    return ((int(h) * 60 + int(m)) * 60 + int(s)) * 1000 + int(ms)


def fmt_time_short(ms: int) -> str:
    total_s = ms // 1000
    h, rem = divmod(total_s, 3600)
    m, s = divmod(rem, 60)
    return f"{h:02d}:{m:02d}:{s:02d}"


def fmt_time_srt(ms: int) -> str:
    total_s, rem_ms = divmod(ms, 1000)
    h, rem = divmod(total_s, 3600)
    m, s = divmod(rem, 60)
    return f"{h:02d}:{m:02d}:{s:02d},{rem_ms:03d}"


def parse_srt(path: Path, default_speaker: str) -> list[tuple[int, int, str, str]]:
    raw = path.read_text(encoding="utf-8-sig")
    if not raw.strip():
        return []
    blocks = re.split(r"\r?\n\r?\n+", raw.strip())
    entries: list[tuple[int, int, str, str]] = []
    for block in blocks:
        lines = block.splitlines()
        ts_idx = next((i for i, l in enumerate(lines) if "-->" in l), None)
        if ts_idx is None:
            continue
        match = TIME_RE.search(lines[ts_idx])
        if not match:
            continue
        start_ms = to_ms(*match.groups()[:4])
        end_ms = to_ms(*match.groups()[4:])
        text = " ".join(l.strip() for l in lines[ts_idx + 1 :] if l.strip())
        if not text:
            continue
        speaker = default_speaker
        sp_match = SPEAKER_TAG_RE.match(text)
        if sp_match:
            speaker = f"{default_speaker} #{int(sp_match.group(1)) + 1}"
            text = text[sp_match.end() :].strip()
        if not text:
            continue
        entries.append((start_ms, end_ms, speaker, text))
    return entries


def build_cli_preview(state: JobState) -> str:
    parts = [f'"{Path(__file__).name}"']
    if state.media:
        parts.append(f'"{state.media}"')
    parts.append("--tracks")
    for n, name in state.tracks:
        parts.append(f'{n}="{name}"' if " " in name else f"{n}={name}")
    if state.diarize_tracks:
        parts.append("--diarize-tracks " + " ".join(str(x) for x in state.diarize_tracks))
        if state.diarize_method != "sortformer":
            parts.append(f"--diarize-method {state.diarize_method}")
        if state.diarize_method == "foxnose" and state.num_speakers:
            parts.append(f"--num-speakers {state.num_speakers}")
    if state.no_times:
        parts.append("--no-times")
    if state.no_merge:
        parts.append("--no-merge")
    if state.write_srt:
        parts.append("--write-srt")
    if state.allow_any_ext:
        parts.append("--allow-any-ext")
    if not state.clean_work:
        parts.append("--keep-wav" if state.keep_wav else "--keep-work")
    if state.skip_asr:
        parts.append("--skip-asr")
    elif state.skip_extract:
        parts.append("--skip-extract")
    if state.work_dir:
        parts.append(f'--work-dir "{state.work_dir}"')
    if state.output:
        parts.append(f'--output "{state.output}"')
    if state.se_dir:
        parts.append(f'--se-dir "{state.se_dir}"')
    return " ".join(parts)


def _execute_steps(
    state: JobState,
    active_tracks: list[tuple[int, str]],
    active_diarize: list[int],
    media: Path,
    work_dir: Path,
    out_txt: Path,
    out_srt: Path,
    se_dirs: list[Path],
    ffmpeg: Path | None,
    crispasr: Path | None,
    model: Path | None,
    *,
    skip_extract: bool,
    skip_asr: bool,
    dry_run: bool,
) -> tuple[dict[int, Path], dict[int, Path]]:
    wav_paths = {n: work_dir / f"track{n}.wav" for n, _ in active_tracks}
    if not skip_extract:
        print(CYAN("--- [1/3] Извлечение аудиодорожек (ffmpeg) ---"))
        cmd = [str(ffmpeg), "-y", "-hide_banner", "-i", str(media)]
        for track_num, _ in active_tracks:
            cmd += [
                "-map", f"0:a:{track_num - 1}",
                "-vn", "-ar", "16000", "-ac", "1", "-c:a", "pcm_s16le",
                str(wav_paths[track_num]),
            ]
        run_cmd(cmd, dry_run=dry_run)
        print()
    else:
        print(DIM("--- [1/3] Извлечение пропущено ---"))

    srt_paths = {n: work_dir / f"track{n}.srt" for n, _ in active_tracks}
    vad_model = find_optional_file(se_dirs, ["*silero*.bin", "*silero*.gguf", "*firered*vad*.gguf"])
    sortformer_model = find_optional_file(se_dirs, ["*sortformer*.gguf", "*nemotron*diar*.gguf"])
    diarize_set = set(active_diarize)

    if not skip_asr:
        print(CYAN("--- [2/3] Расшифровка дорожек (CrispASR) ---"))
        for track_num, speaker_name in active_tracks:
            wav = wav_paths[track_num]
            out_base = work_dir / f"track{track_num}"
            if not dry_run and not wav.is_file():
                raise RuntimeError(f"Не найден WAV файл: {wav}")

            cmd = [
                str(crispasr),
                "-m", str(model),
                "-f", str(wav),
                "-l", state.lang,
                "--vad",
            ]
            if vad_model:
                cmd += ["--vad-model", str(vad_model)]
            cmd += ["--split-on-punct", "-osrt", "-of", str(out_base)]

            if track_num in diarize_set:
                cmd += ["--diarize", "--diarize-method", state.diarize_method]
                if state.diarize_method == "sortformer":
                    cmd += ["--diarize-model", str(sortformer_model) if sortformer_model else "auto"]
                elif state.diarize_method == "foxnose":
                    cmd += ["--diarize-embedder", "auto"]
                    if state.num_speakers:
                        cmd += ["--diarize-num-speakers", str(state.num_speakers)]

            print(f"\n>> Дорожка {track_num} ({speaker_name}):")
            run_cmd(cmd, cwd=crispasr.parent, dry_run=dry_run)
        print()
    else:
        print(DIM("--- [2/3] Расшифровка пропущена ---"))

    print(CYAN("--- [3/3] Склейка в итоговый диалог ---"))
    if dry_run:
        print(YELLOW(f"(dry-run) Будет создан файл: {out_txt}"))
        if state.clean_work and not skip_asr:
            print(DIM("(dry-run) Все временные файлы и папки будут удалены (останется только .txt)."))
        return wav_paths, srt_paths

    all_entries: list[tuple[int, int, str, str]] = []
    for track_num, speaker_name in active_tracks:
        srt = srt_paths[track_num]
        if not srt.is_file():
            hint = (
                "При включённом пункте 8 (очистка _work) файлы .srt не сохраняются — "
                "выключи пункт 8 (или передай --keep-work) перед расшифровкой."
                if skip_asr
                else "Если в пути есть кириллица и crispasr не смог его открыть, задай --work-dir C:\\Temp\\asr_work."
            )
            raise RuntimeError(f"Не найден файл субтитров: {srt}\n{hint}")
        all_entries.extend(parse_srt(srt, speaker_name))

    all_entries.sort(key=lambda x: (x[0], x[1]))

    if not state.no_merge and all_entries:
        merged = [list(all_entries[0])]
        for start_ms, end_ms, speaker, text in all_entries[1:]:
            if speaker == merged[-1][2]:
                merged[-1][1] = max(merged[-1][1], end_ms)
                merged[-1][3] = f"{merged[-1][3]} {text}"
            else:
                merged.append([start_ms, end_ms, speaker, text])
        all_entries = [(a, b, c_, d) for a, b, c_, d in merged]

    out_lines = [
        f"{speaker}: {text}" if state.no_times else f"[{fmt_time_short(start_ms)}] {speaker}: {text}"
        for start_ms, _, speaker, text in all_entries
    ]
    out_txt.write_text("\n".join(out_lines) + "\n", encoding="utf-8")
    state.last_output = out_txt
    print(GREEN(f"\nГотово! {out_txt} ({len(all_entries)} реплик)"))

    if state.write_srt:
        srt_blocks = [
            f"{idx}\n{fmt_time_srt(start_ms)} --> {fmt_time_srt(end_ms)}\n{speaker}: {text}"
            for idx, (start_ms, end_ms, speaker, text) in enumerate(all_entries, start=1)
        ]
        out_srt.write_text("\n\n".join(srt_blocks) + "\n", encoding="utf-8")
        print(GREEN(f"Создан общий SRT: {out_srt}"))

    return wav_paths, srt_paths


def run_pipeline(state: JobState, dry_run: bool = False, skip_asr_override: bool = False) -> None:
    if state.media is None:
        raise RuntimeError("Медиафайл не выбран.")
    media = state.media.expanduser().resolve()
    skip_asr = state.skip_asr or skip_asr_override
    skip_extract = state.skip_extract or skip_asr

    if not media.exists() and not (skip_asr and state.work_dir):
        raise RuntimeError(f"Файл не найден: {media}")
    if media.exists():
        if media.is_dir():
            raise RuntimeError(f"Указана папка вместо файла: {media}")
        if not is_supported_media(media, allow_any_ext=state.allow_any_ext):
            raise RuntimeError(format_unsupported_ext_msg(media))

    se_dirs, ffmpeg, ffprobe, crispasr, model = resolve_tools(state)
    out_txt = (state.output.expanduser() if state.output else media.parent / f"{media.stem}_transcript.txt").resolve()
    out_srt = out_txt.with_name(f"{media.stem}_merged.srt")

    active_tracks = list(state.tracks)
    active_diarize = list(state.diarize_tracks)

    if not skip_extract:
        if not ffmpeg:
            raise RuntimeError("Не найден ffmpeg.exe (для Portable SE укажи --se-dir или --ffmpeg).")
        streams = probe_audio_streams(ffprobe, ffmpeg, media)
        if not streams:
            raise RuntimeError("В файле не найдено ни одной аудиодорожки.")
        if not state.tracks_explicit and len(streams) == 1:
            active_tracks = [(1, DEFAULT_OTHER_NAME)]
            active_diarize = [1] if state.diarize_tracks else []
            print(CYAN("Обнаружена 1 аудиодорожка — автоматически выбрана дорожка 1.\n"))
        else:
            for track_num, _ in active_tracks:
                if track_num > len(streams):
                    raise RuntimeError(
                        f"Запрошена дорожка {track_num}, но в файле только {len(streams)} аудиодорожек. "
                        f"Проверь список (--list-tracks или пункт A в меню) и выбери нужные в пункте 4 / --tracks."
                    )

    if not skip_asr:
        if not crispasr:
            raise RuntimeError("Не найден crispasr.exe (для Portable SE укажи --se-dir или --crispasr).")
        if not model:
            raise RuntimeError("Не найдена модель GigaAM .gguf (укажи --model или --se-dir).")

    use_auto_temp = state.clean_work and state.work_dir is None and not skip_extract and not skip_asr
    display_work = (
        Path(tempfile.gettempdir()) / "asr_temp (автоудаление)"
        if use_auto_temp
        else (state.work_dir.expanduser() if state.work_dir else media.parent / f"{media.stem}_work").resolve()
    )

    print(BOLD("=== Запуск пайплайна ==="))
    print(f"Файл:        {media}")
    print(f"Рабочая:     {display_work}")
    print(f"Результат:   {out_txt}")
    print(f"Дорожки:     {', '.join(f'{n}={name}' for n, name in active_tracks)}")
    if active_diarize:
        extra = f", спикеров: {state.num_speakers}" if (state.diarize_method == "foxnose" and state.num_speakers) else ""
        print(f"Диаризация:  дорожки {active_diarize} ({state.diarize_method}{extra})")
    if not skip_asr:
        print(f"Модель:      {model.name}")
    print(f"Очистка:     {'ДА (останется только .txt)' if (state.clean_work and not skip_asr) else 'НЕТ (.srt сохраняются)'}")
    print()

    if use_auto_temp:
        if dry_run:
            _execute_steps(
                state, active_tracks, active_diarize, media,
                Path(tempfile.gettempdir()) / "asr_temp",
                out_txt, out_srt, se_dirs, ffmpeg, crispasr, model,
                skip_extract=skip_extract, skip_asr=skip_asr, dry_run=True,
            )
            return
        with tempfile.TemporaryDirectory(prefix="asr_", ignore_cleanup_errors=True) as tmp_str:
            _execute_steps(
                state, active_tracks, active_diarize, media,
                Path(tmp_str), out_txt, out_srt, se_dirs, ffmpeg, crispasr, model,
                skip_extract=skip_extract, skip_asr=skip_asr, dry_run=False,
            )
        print(DIM("Все временные файлы и папка очищены."))
        return

    work_dir = (state.work_dir.expanduser() if state.work_dir else media.parent / f"{media.stem}_work").resolve()
    created_work_dir = False
    if not dry_run and not skip_asr:
        created_work_dir = not work_dir.exists()
        work_dir.mkdir(parents=True, exist_ok=True)

    wav_paths, srt_paths = _execute_steps(
        state, active_tracks, active_diarize, media,
        work_dir, out_txt, out_srt, se_dirs, ffmpeg, crispasr, model,
        skip_extract=skip_extract, skip_asr=skip_asr, dry_run=dry_run,
    )
    if dry_run:
        return

    if state.clean_work and not skip_asr:
        if not state.keep_wav and not skip_extract:
            for wav in wav_paths.values():
                if wav.is_file():
                    wav.unlink(missing_ok=True)
        for srt in srt_paths.values():
            if srt.is_file():
                srt.unlink(missing_ok=True)
        if created_work_dir:
            remove_dir_safe(work_dir)
            print(DIM("Временные файлы и рабочая папка очищены."))
        else:
            try:
                work_dir.rmdir()
                print(DIM("Временные файлы и пустая рабочая папка очищены."))
            except OSError:
                print(DIM("Наши временные файлы удалены (папка не пуста, оставлена для безопасности)."))
    elif not state.keep_wav and not skip_extract:
        for wav in wav_paths.values():
            if wav.is_file():
                wav.unlink(missing_ok=True)
        print(DIM("Временные .wav удалены (лёгкие .srt оставлены в рабочей папке)."))


def prompt_media(state: JobState) -> None:
    while True:
        print(BOLD("\nПеретащи видео- или аудиофайл прямо в это окно и нажми Enter"))
        print(DIM("(пустой Enter, M или Ctrl+C — вернуться в главное меню)"))
        raw = ask("> ")
        if not raw:
            return
        p = clean_dragged_path(raw)
        if not p.exists():
            print(RED(f"Файл не найден: {p}"))
            continue
        if p.is_dir():
            print(RED(f"Указана папка вместо файла: {p}"))
            continue
        if not is_supported_media(p, allow_any_ext=state.allow_any_ext):
            print(RED(format_unsupported_ext_msg(p)))
            continue
        state.media = p.resolve()
        state.last_output = None
        state.cached_streams_for = None
        state.cached_streams = []
        return


def refresh_streams_cache(state: JobState, ffprobe: Path | None, ffmpeg: Path | None) -> None:
    if not state.media or (not ffprobe and not ffmpeg) or not state.media.is_file():
        return
    if state.cached_streams_for == state.media:
        return
    try:
        state.cached_streams = probe_audio_streams(ffprobe, ffmpeg, state.media)
        state.cached_streams_for = state.media
    except Exception:
        state.cached_streams = []
        state.cached_streams_for = state.media


def configure_tracks_interactive(state: JobState, ffprobe: Path | None, ffmpeg: Path | None) -> None:
    clear_screen()
    print(BOLD(":: РУЧНАЯ НАСТРОЙКА ДОРОЖЕК И СПИКЕРОВ"))
    print(DIM("   (Enter = оставить текущее | M или Ctrl+C = отмена и в главное меню)\n"))

    if state.media and (ffprobe or ffmpeg):
        refresh_streams_cache(state, ffprobe, ffmpeg)
        if state.cached_streams:
            print_streams(state.cached_streams, state.media.name)
            print()

    default_nums = ",".join(str(n) for n, _ in state.tracks)
    raw_nums = ask(f"Номера дорожек через запятую [{default_nums}]: ")
    if not raw_nums:
        nums = [n for n, _ in state.tracks]
    else:
        nums = []
        for token in re.split(r"[,\s;]+", raw_nums):
            if not token:
                continue
            try:
                val = int(token)
                if val >= 1 and val not in nums:
                    nums.append(val)
            except ValueError:
                print(RED(f"Пропущено нечисловое значение: {token}"))
        if not nums:
            print(RED("Нужна хотя бы одна дорожка."))
            pause_to_menu()
            return

    existing_names = dict(state.tracks)
    existing_diar = set(state.diarize_tracks)
    new_tracks: list[tuple[int, str]] = []
    new_diar: list[int] = []

    print()
    for n in nums:
        cur_name = existing_names.get(n, DEFAULT_MY_NAME if n == 2 else DEFAULT_OTHER_NAME)
        name = ask(f"Имя для дорожки {n} [{cur_name}]: ") or cur_name
        new_tracks.append((n, name))

        cur_d = "y" if n in existing_diar else "n"
        ans = ask(f"  На дорожке {n} говорят несколько человек (диаризация)? [y/N, текущ: {cur_d}]: ").lower()
        use_d = (ans in ("y", "yes", "д", "да", "1")) if ans else (n in existing_diar)
        if use_d:
            new_diar.append(n)

    new_method = state.diarize_method
    new_num_sp = state.num_speakers
    if new_diar:
        print()
        print("Метод диаризации:")
        print("  1. sortformer (NVIDIA, авто до 8 спикеров, overlap-aware)")
        print("  2. foxnose    (WeSpeaker, можно указать точное кол-во спикеров)")
        print("  0. В главное меню (без сохранения)")
        m_choice = ask(f"Выбор [Enter = {new_method}]: ", allow_zero_back=True)
        if m_choice == "1":
            new_method = "sortformer"
            new_num_sp = None
        elif m_choice == "2":
            new_method = "foxnose"
        if new_method == "foxnose":
            cur_sp = str(new_num_sp) if new_num_sp else "авто"
            sp_raw = ask(f"Сколько спикеров на диаризуемой дорожке (0=авто) [{cur_sp}]: ")
            if sp_raw.isdigit():
                new_num_sp = int(sp_raw) or None

    cur_wd = str(state.work_dir) if state.work_dir else "авто"
    raw_wd = ask(f"\nСвоя рабочая папка для .wav/.srt (0=авто) [{cur_wd}]: ")
    new_work_dir = state.work_dir
    if raw_wd == "0":
        new_work_dir = None
    elif raw_wd:
        new_work_dir = clean_dragged_path(raw_wd)

    state.tracks = new_tracks
    state.tracks_explicit = True
    state.diarize_tracks = new_diar
    state.diarize_method = new_method
    state.num_speakers = new_num_sp
    state.work_dir = new_work_dir


def run_interactive(state: JobState, initial_notice: str = "") -> int:
    set_title(f"ASR v{VERSION}")
    notice = initial_notice
    if state.media is None and not initial_notice:
        clear_screen()
        print(BOLD(f"  ASR v{VERSION} — Automatic Speech Recognition"))
        try:
            prompt_media(state)
        except BackToMenu:
            pass

    while True:
        _, ffmpeg, ffprobe, crispasr, model = resolve_tools(state)
        refresh_streams_cache(state, ffprobe, ffmpeg)
        clear_screen()

        status_ff = GREEN("[OK]") if ffmpeg else RED("[НЕТ]")
        status_cr = GREEN("[OK]") if crispasr else RED("[НЕТ]")
        status_md = GREEN(model.name) if model else RED("[НЕТ]")

        print(CYAN("=" * 74))
        print(BOLD(f"  ASR v{VERSION} — Automatic Speech Recognition   (CrispASR / GigaAM)"))
        print(CYAN("=" * 74))
        if state.media:
            n_tr = f"  ({len(state.cached_streams)} аудиодорож.)" if state.cached_streams else ""
            print(f"  Файл:        {BOLD(str(state.media))}{DIM(n_tr)}")
        else:
            print(f"  Файл:        {YELLOW('не выбран (нажми C и перетащи медиафайл)')}")
        print(f"  Инструменты: ffmpeg {status_ff} | crispasr {status_cr} | {status_md}")
        if not state.tracks_explicit and len(state.cached_streams) == 1:
            tracks_str = f"1={DEFAULT_OTHER_NAME}" + (YELLOW(" [диар.]") if state.diarize_tracks else "") + DIM(" (авто)")
        else:
            tracks_str = ", ".join(
                f"{n}={name}" + (YELLOW(" [диар.]") if n in state.diarize_tracks else "")
                for n, name in state.tracks
            )
        print(f"  Спикеры:     {tracks_str}")
        if notice:
            for line in notice.splitlines():
                print(YELLOW(f"  >> {line}"))
            notice = ""
        print(DIM("-" * 74))

        flag_on = GREEN("[ВКЛ ]")
        flag_off = DIM("[ВЫКЛ]")
        diar_info = (
            f"{state.diarize_method} | спикеров: {state.num_speakers or 'авто'}"
            if state.diarize_method == "foxnose"
            else "sortformer | авто (до 8)"
        )
        clean_hint = DIM(" (только 1 .txt)") if state.clean_work else DIM(" (оставит _work\\*.srt)")

        print(f"  {BOLD(GREEN('1.'))} Запустить расшифровку")
        print(DIM("  :: СПИКЕРЫ И ДОРОЖКИ"))
        print(f"  2. Пресет 1x1 (2 дорожки)      {DIM('(дорожка 2 и 3, без диаризации)')}")
        print(f"  3. Пресет групповой            {DIM('(с диаризацией спикеров)')}")
        print("  4. Настроить дорожки / имена / кол-во спикеров вручную")
        print(DIM("  :: ОПЦИИ"))
        print(f"  5. Таймкоды [HH:MM:SS]         {flag_off if state.no_times else flag_on}")
        print(f"  6. Склейка фраз одного спикера {flag_off if state.no_merge else flag_on}")
        print(f"  7. Также сохранить общий .srt  {flag_on if state.write_srt else flag_off}")
        print(f"  8. Очищать _work и врем. файлы {flag_on if state.clean_work else flag_off}{clean_hint}")
        print(f"  9. Метод диаризации            {CYAN(f'[{diar_info}]')}")
        print(DIM("  :: УТИЛИТЫ И СПРАВКА"))
        print("  A. Дорожки файла (инфо)        D. CLI-команда и dry-run")
        print(f"  B. Пересобрать .txt {DIM('(8=ВЫКЛ)')}   E. Открыть папку с результатом")
        print("  C. Выбрать / сменить файл      H. Справка / README (флаги CLI)")
        print("  0. Выход")
        print(CYAN("=" * 74))

        try:
            choice = input("  Выбор (M = обновить, 0 = выход): ").strip().lower()
        except KeyboardInterrupt:
            time.sleep(0.1)
            notice = "Для выхода из программы нажми 0."
            continue
        except EOFError:
            return 0

        try:
            if choice in ("0", "q"):
                return 0
            elif choice in ("", "m"):
                continue
            elif choice == "1":
                if not state.media:
                    prompt_media(state)
                    if not state.media:
                        continue
                clear_screen()
                try:
                    run_pipeline(state)
                except KeyboardInterrupt:
                    time.sleep(0.1)
                    print(YELLOW("\nОперация прервана пользователем. Временная папка очищена."))
                except Exception as exc:
                    print(RED(f"\nОШИБКА: {exc}"))
                pause_to_menu()
            elif choice == "2":
                if len(state.cached_streams) == 1:
                    notice = "В файле 1 аудиодорожка — для разделения спикеров выбери пункт 3 (диаризация) или 4."
                    continue
                print(DIM("  (Enter = оставить, M / Ctrl+C = в главное меню)"))
                cur_me = next((name for n, name in state.tracks if n == 2), DEFAULT_MY_NAME)
                cur_other = next((name for n, name in state.tracks if n == 3), DEFAULT_OTHER_NAME)
                me = ask(f"  Имя для дорожки 2 [{cur_me}]: ") or cur_me
                other = ask(f"  Имя для дорожки 3 [{cur_other}]: ") or cur_other
                state.tracks = [(2, me), (3, other)]
                state.tracks_explicit = True
                state.diarize_tracks = []
            elif choice == "3":
                print(DIM("  (Enter = оставить, M / Ctrl+C = в главное меню)"))
                if len(state.cached_streams) == 1:
                    grp = ask(f"  Базовое имя для дорожки 1 [{DEFAULT_GROUP_NAME}]: ") or DEFAULT_GROUP_NAME
                    new_tracks = [(1, grp)]
                    new_diar = [1]
                else:
                    cur_me = next((name for n, name in state.tracks if n == 2), DEFAULT_MY_NAME)
                    cur_grp = next((name for n, name in state.tracks if n == 3), DEFAULT_GROUP_NAME)
                    if cur_grp == DEFAULT_OTHER_NAME:
                        cur_grp = DEFAULT_GROUP_NAME
                    me = ask(f"  Имя для дорожки 2 [{cur_me}]: ") or cur_me
                    grp = ask(f"  Базовое имя для дорожки 3 [{cur_grp}]: ") or cur_grp
                    new_tracks = [(2, me), (3, grp)]
                    new_diar = [3]
                new_num_sp = state.num_speakers
                if state.diarize_method == "foxnose":
                    sp_raw = ask("  Сколько спикеров на диаризуемой дорожке (0/Enter = авто): ")
                    if sp_raw.isdigit():
                        new_num_sp = int(sp_raw) or None
                state.tracks = new_tracks
                state.tracks_explicit = True
                state.diarize_tracks = new_diar
                state.num_speakers = new_num_sp
            elif choice == "4":
                configure_tracks_interactive(state, ffprobe, ffmpeg)
            elif choice == "5":
                state.no_times = not state.no_times
            elif choice == "6":
                state.no_merge = not state.no_merge
            elif choice == "7":
                state.write_srt = not state.write_srt
            elif choice == "8":
                state.clean_work = not state.clean_work
                if state.clean_work:
                    state.keep_wav = False
            elif choice == "9":
                if state.diarize_method == "sortformer":
                    print(DIM("  (M / Ctrl+C = отмена и в главное меню)"))
                    sp_raw = ask("  Число спикеров для foxnose (0/Enter = авто): ")
                    state.diarize_method = "foxnose"
                    state.num_speakers = int(sp_raw) if sp_raw.isdigit() and int(sp_raw) > 0 else None
                else:
                    state.diarize_method = "sortformer"
                    state.num_speakers = None
            elif choice == "a":
                clear_screen()
                if not state.media:
                    print(YELLOW("Сначала выбери файл (пункт C)."))
                elif not ffprobe and not ffmpeg:
                    print(RED("ffmpeg.exe / ffprobe.exe не найдены."))
                else:
                    try:
                        streams = probe_audio_streams(ffprobe, ffmpeg, state.media)
                        state.cached_streams = streams
                        state.cached_streams_for = state.media
                        print_streams(streams, state.media.name)
                    except Exception as exc:
                        print(RED(f"ОШИБКА: {exc}"))
                pause_to_menu()
            elif choice == "b":
                clear_screen()
                try:
                    run_pipeline(state, skip_asr_override=True)
                except KeyboardInterrupt:
                    time.sleep(0.1)
                    print(YELLOW("\nОперация прервана."))
                except Exception as exc:
                    print(RED(f"\nОШИБКА: {exc}"))
                pause_to_menu()
            elif choice == "c":
                prompt_media(state)
            elif choice == "d":
                clear_screen()
                print(BOLD("Эквивалентная CLI-команда:\n"))
                print(CYAN(build_cli_preview(state)))
                print()
                if state.media:
                    try:
                        run_pipeline(state, dry_run=True)
                    except Exception as exc:
                        print(RED(f"\nОШИБКА: {exc}"))
                pause_to_menu()
            elif choice == "e":
                target = state.last_output or state.media
                if target and target.exists():
                    if os.name == "nt":
                        subprocess.Popen(["explorer", "/select,", str(target)])
                    notice = f"Открыто: {target.name}"
                else:
                    notice = "Пока нечего открывать — сначала выбери файл или запусти расшифровку."
            elif choice in ("h", "?"):
                clear_screen()
                print(README_TEXT)
                pause_to_menu()
            else:
                notice = f"Неизвестный пункт: '{choice}'"
        except BackToMenu:
            notice = "Возврат в главное меню."
            continue


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description=f"ASR v{VERSION} — локальная расшифровка видео и аудио (CrispASR / GigaAM-v4)",
        epilog=README_TEXT,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    parser.add_argument("media", nargs="?", type=Path, help="Путь к видео- или аудиофайлу")
    parser.add_argument("--version", action="version", version=f"ASR {VERSION}")
    parser.add_argument("--tracks", nargs="+", type=parse_track_spec, default=None)
    parser.add_argument("--diarize-tracks", nargs="*", type=int, default=[])
    parser.add_argument("--diarize-method", choices=["sortformer", "foxnose"], default="sortformer")
    parser.add_argument("--num-speakers", type=int, default=None)
    parser.add_argument("--lang", default=DEFAULT_LANG)
    parser.add_argument("--se-dir", default=DEFAULT_SE_DIR)
    parser.add_argument("--model", default=None)
    parser.add_argument("--crispasr", default=None)
    parser.add_argument("--ffmpeg", default=None)
    parser.add_argument("--ffprobe", default=None)
    parser.add_argument("-o", "--output", type=Path, default=None)
    parser.add_argument("--work-dir", type=Path, default=None)
    clean_group = parser.add_mutually_exclusive_group()
    clean_group.add_argument("--clean-work", action="store_true", help="Очищать всё временное (по умолчанию)")
    clean_group.add_argument("--keep-work", action="store_true", help="Сохранять _work\\trackN.srt")
    parser.add_argument("--keep-wav", action="store_true", help="Сохранять также .wav (включает --keep-work)")
    parser.add_argument("--allow-any-ext", action="store_true", help="Не проверять расширение файла")
    parser.add_argument("--write-srt", action="store_true")
    parser.add_argument("--no-times", action="store_true")
    parser.add_argument("--no-merge", action="store_true")
    parser.add_argument("--list-tracks", action="store_true")
    parser.add_argument("--skip-extract", action="store_true")
    parser.add_argument("--skip-asr", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--cli", action="store_true", help="Не открывать интерактивное меню")
    return parser


def main() -> int:
    argv = sys.argv[1:]

    if not argv:
        return run_interactive(JobState())

    if len(argv) == 1 and not argv[0].startswith("-"):
        candidate = clean_dragged_path(argv[0])
        if candidate.exists():
            if candidate.is_dir():
                return run_interactive(JobState(), initial_notice=f"Указана папка вместо файла: {candidate}")
            if is_supported_media(candidate):
                return run_interactive(JobState(media=candidate.resolve()))
            return run_interactive(JobState(), initial_notice=format_unsupported_ext_msg(candidate))

    parser = build_parser()
    args = parser.parse_args(argv)

    if args.keep_wav or args.keep_work:
        clean_work = False
    elif args.clean_work:
        clean_work = True
    else:
        clean_work = DEFAULT_CLEAN_WORK

    tracks_explicit = args.tracks is not None
    tracks = args.tracks if tracks_explicit else [(2, DEFAULT_MY_NAME), (3, DEFAULT_OTHER_NAME)]

    state = JobState(
        media=args.media.expanduser().resolve() if args.media else None,
        tracks=tracks,
        tracks_explicit=tracks_explicit,
        diarize_tracks=args.diarize_tracks,
        diarize_method=args.diarize_method,
        num_speakers=args.num_speakers,
        lang=args.lang,
        se_dir=args.se_dir,
        model_arg=args.model,
        crispasr_arg=args.crispasr,
        ffmpeg_arg=args.ffmpeg,
        ffprobe_arg=args.ffprobe,
        output=args.output,
        work_dir=args.work_dir,
        clean_work=clean_work,
        write_srt=args.write_srt,
        no_times=args.no_times,
        no_merge=args.no_merge,
        keep_wav=args.keep_wav,
        allow_any_ext=args.allow_any_ext,
        skip_extract=args.skip_extract,
        skip_asr=args.skip_asr,
    )

    if args.list_tracks:
        if not state.media or not state.media.exists():
            raise RuntimeError(f"Файл не найден: {state.media}")
        if not is_supported_media(state.media, allow_any_ext=state.allow_any_ext):
            raise RuntimeError(format_unsupported_ext_msg(state.media))
        _, ffmpeg, ffprobe, _, _ = resolve_tools(state)
        if not ffprobe and not ffmpeg:
            raise RuntimeError("ffmpeg.exe / ffprobe.exe не найдены.")
        print_streams(probe_audio_streams(ffprobe, ffmpeg, state.media), state.media.name)
        return 0

    if not state.media and not (state.skip_asr and state.work_dir):
        return run_interactive(state)

    run_pipeline(state, dry_run=args.dry_run)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except KeyboardInterrupt:
        print(YELLOW("\nПрервано пользователем."))
        raise SystemExit(130)
    except Exception as exc:
        print(RED(f"\nОШИБКА: {exc}"), file=sys.stderr)
        raise SystemExit(1)