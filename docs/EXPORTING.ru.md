# Сборки для Linux и Windows

Это руководство описывает воспроизводимый экспорт **Linux x86_64** и **Windows x86_64** для прототипа Rush Protocol. Оно не означает, что проект готов к релизу. Пока решение о лицензии в [issue #44](https://github.com/Mr1Err0r1/rush_protocol/issues/44) не принято, публиковать или распространять игровые бинарные файлы нельзя.

## Требования

- Godot **4.7.2.stable** (точная версия проекта и CI).
- Соответствующие **шаблоны экспорта Godot 4.7.2.stable**. Откройте официальный [архив Godot 4.7.2](https://godotengine.org/download/archive/4.7.2-stable/) и скачайте шаблоны экспорта. Не смешивайте шаблоны разных версий Godot.
- Linux x86_64 позволяет собрать обе платформы. В Windows команды можно выполнить в PowerShell при наличии Godot в `PATH`; также доступен экспорт через редактор Godot.

## Установка шаблонов

В редакторе Godot выберите **Editor → Manage Export Templates → Download and Install** для версии 4.7.2.stable. Либо скачайте официальный архив `.tpz` и выберите его через **Editor → Manage Export Templates → Install from File**. Убедитесь, что редактор сообщает об установленных шаблонах именно для этой версии движка.

## Экспорт одной командой

В Linux из корневой папки репозитория выполните:

```sh
GODOT_BIN=godot bash scripts/release/export-linux-windows.sh
```

В `GODOT_BIN` можно указать абсолютный путь к исполняемому файлу Godot. Скрипт проверяет версию движка, выполняет headless-импорт проекта в редакторе и экспортирует оба релизных пресета. Результаты игнорируются Git:

- Пакет Linux: `.export/linux/Rush_Protocol.x86_64` **и** `.export/linux/Rush_Protocol.pck`
- Пакет Windows: `.export/windows/Rush_Protocol.exe` **и** `.export/windows/Rush_Protocol.pck`

При копировании или упаковке каждый исполняемый файл должен оставаться рядом с соответствующим `.pck`: этот PCK содержит игровые ресурсы. Linux-пресет рассчитан на x86_64, поэтому headless-запуск требует Linux x86_64 (или подходящий эмулятор).

В Windows PowerShell шаги можно выполнить отдельно (каталоги вывода должны существовать):

```powershell
New-Item -ItemType Directory -Force .export/linux, .export/windows | Out-Null
godot --headless --editor --path . --quit
godot --headless --path . --export-release "Linux/X11" ".export/linux/Rush_Protocol.x86_64"
godot --headless --path . --export-release "Windows Desktop" ".export/windows/Rush_Protocol.exe"
```

Пресеты находятся в `export_presets.cfg`. Они используют release-шаблоны x86_64 и включают ресурсы проекта. Пути отсчитываются от корня репозитория; сгенерированные файлы в `.export/` намеренно не добавляются в Git.

## Проверка файлов

В Linux проверьте, что все четыре файла пакетов непустые, а бинарные файлы имеют ожидаемые форматы:

```sh
test -s .export/linux/Rush_Protocol.x86_64 && test -s .export/linux/Rush_Protocol.pck
test -s .export/windows/Rush_Protocol.exe && test -s .export/windows/Rush_Protocol.pck
file .export/linux/Rush_Protocol.x86_64 .export/windows/Rush_Protocol.exe
```

На Linux x86_64 запустите Linux-сборку в headless-режиме для базовой проверки упакованного проекта (соответствующий PCK должен находиться рядом):

```sh
.export/linux/Rush_Protocol.x86_64 --headless --quit
```

Успешный экспорт и headless-запуск не заменяют интерактивное тестирование, проверку графики и звука или запуск Windows-сборки в самой Windows. Перед возможным распространением Windows-сборку необходимо запустить в Windows. Регрессионные тесты и smoke-тесты сцен описаны в [основной README](../README.md).

## Замечания о воспроизводимости

Исполняемый файл Godot и шаблоны экспорта должны иметь абсолютно одинаковую версию. Используйте закоммиченные пресеты и скрипт из чистого клона. Скрипт обеспечивает повторяемость шагов, но не гарантирует побайтно идентичные файлы между операционными системами, сборками движка и окружениями. Для разрешённого тестового пакета фиксируйте Git-коммит, версию Godot, платформу и SHA-256. Тестовый артефакт не является публичным релизом; сначала необходимо решить issue #44 и выполнить релизную проверку.
