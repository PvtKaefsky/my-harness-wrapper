# ADR-MHW-327: режим 100755 для скриптов, которые правила вызывают без `bash`

- Статус: На рассмотрении
- Дата: 2026-12-16
- Pull request: [#327](https://github.com/PvtKaefsky/my-harness-wrapper/pull/327)
- Задачи: #326
- Ответственный: PvtKaefsky
- Родительское решение: [ADR-MHW-320](../ADR-MHW-320-claude-code-projects.md)

## Контекст

`config/CLAUDE.md`, `config/project-instructions.md` и навыки `my-harness:task-delegation`, `my-harness:decision-records` и `deslop-please:deslop-please` дают команды `scripts/ab-probe.sh`, `scripts/adr-check.sh`, `scripts/deslop-install.sh`, `scripts/deslop-run.sh`, `scripts/labels.sh` и `scripts/leftovers.sh` без `bash`. Все шесть хранились в git с режимом `100644` (`git ls-files -s scripts/`), поэтому на Linux такой вызов завершается с кодом 126 ([#326](https://github.com/PvtKaefsky/my-harness-wrapper/issues/326)).
У каждого из шести первая строка `#!/bin/bash`, а окончания строк LF.

## Решение

- Все шесть скриптов хранятся с режимом `100755`; их содержимое не меняется.
- Новая строка спецификации в разделе «Scratch work and cleanup» `docs/requirements.md` требует режим `100755` для каждого `scripts/*.sh`, который называют `config/CLAUDE.md`, `config/project-instructions.md` или `SKILL.md` навыка.
- `scripts/test-cleanup-rules.sh` выводит список имён `*.sh` из этих текстов, оставляет те, что лежат в `scripts/`, и для каждого читает режим из индекса git (`git ls-files -s`). Проверка падает и называет файл, если режим не `100755`, и падает, если список пуст.

## Альтернативы

| Вариант | Итог | Основание |
| --- | --- | --- |
| Режим из индекса git | принят | Индекс клона хранит режим из коммита на любой файловой системе. A/B-проба получает дерево через `git clone` и `git checkout` коммита (`scripts/ab-probe.sh`, функция `clone`). |
| `test -x` по рабочему дереву | отклонён | `test -x` читает режим файла в рабочем дереве. Git for Windows считает исполняемым любой файл, который начинается с `#!` (`docs/scripts.md`, раздел `git-hooks/`), поэтому на Windows такая проверка проходит и при режиме `100644`. |
| Вызывать скрипты через `bash` в текстах правил | отклонён | [#326](https://github.com/PvtKaefsky/my-harness-wrapper/issues/326) ожидает, что команда в том виде, в каком её пишет навык, запускает скрипт. |

## Последствия

- Команда в том виде, в каком её пишут правила, запускает скрипт на Linux.
- Скрипт из `scripts/`, который назовут тексты правил, не пройдёт `scripts/test-cleanup-rules.sh`, пока не получит режим `100755`.

## Риски и непроверенное

- `env/setup.sh` правила называют скриптом настройки облачного окружения, а не командой; он лежит вне `scripts/` и в проверку не входит.
