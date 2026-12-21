# Changelog

Все заметные изменения в проекте документируются в этом файле.
Формат основан на [Keep a Changelog](https://keepachangelog.com/ru/1.1.0/),
проект следует [Semantic Versioning](https://semver.org/lang/ru/).

## [Unreleased]

## [1.0.0] - 2026-12-21

### Added
- Первый стабильный релиз `asr.bat` (единый полиглот Batch + Python без сторонних зависимостей).
- Нативный Drag-and-Drop, интерактивное цветное меню с возвратом назад (`M` / `Ctrl+C`) и полноценный CLI-режим.
- Проверка поддерживаемых видео- и аудиорасширений (`--allow-any-ext` для нестандартных контейнеров).
- Автоматический выбор дорожки `1` для однодорожечных файлов.
- Поддержка многодорожечных файлов и диаризации через CrispASR (`sortformer` и `foxnose`).
- Автоматическая очистка временных файлов через `%TEMP%` по умолчанию (на выходе только `.txt`) и опция `--keep-work` для мгновенной пересборки имён (`--skip-asr`).
- Флаг `--version` и встроенный README (`H` / `-h`).

[Unreleased]: https://github.com/Supernubb/asr/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/Supernubb/asr/releases/tag/v1.0.0