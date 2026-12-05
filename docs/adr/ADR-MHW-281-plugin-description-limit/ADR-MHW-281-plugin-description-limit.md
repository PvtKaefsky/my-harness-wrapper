# ADR-MHW-281: описание плагина не длиннее 500 символов

- Статус: Принято
- Дата: 2026-12-05
- Pull request: [#281](https://github.com/PvtKaefsky/my-harness-wrapper/pull/281)
- Задачи: [#280](https://github.com/PvtKaefsky/my-harness-wrapper/issues/280)
- Ответственный: PvtKaefsky

## Постановка задачи

claude.ai не принимает пакет плагина `my-harness` версии 0.11.0, потому что поле `description` в `plugins/my-harness/.claude-plugin/plugin.json` длиннее 500 символов ([#280](https://github.com/PvtKaefsky/my-harness-wrapper/issues/280)). Цель: сократить описание до 500 символов или меньше, сохранив перечень того, что поставляет плагин (навыки, два агента, напоминание на каждый запрос, ограничитель Modern Web Guidance, защиту вызовов инструментов и журнал отказов). Кроме того, нужна проверка длины в тестовом скрипте, запись об ограничении в `docs/runbook.md` и повышение версий плагина и `BOOTSTRAP_VERSION`. Другие файлы плагина, его навыки и хуки, `config/plugins.tsv`, `platform/codex` и `plugins/deslop-please/` не меняются.

## Контекст

| Факт | Источник |
| --- | --- |
| claude.ai отвечает на загрузку пакета, собранного на `f54d244`: `Plugin validation failed: Plugin description must be at most 500 characters.` | загрузка, выполненная `PvtKaefsky`, [#280](https://github.com/PvtKaefsky/my-harness-wrapper/issues/280) |
| Длина описания: 505 на `f54d244` и `1880417`, 453 на `6220455`, 452 на `a90a253`, 400 на `d5b348c` | `jq -r '.description \| length' plugins/my-harness/.claude-plugin/plugin.json` на каждом коммите |
| `claude plugin validate` пропускает пакет с профилем по умолчанию и с `--profile directory`; во втором случае единственный отказ касается отсутствующего `LICENSE` | запуск, выполненный `PvtKaefsky`, [#280](https://github.com/PvtKaefsky/my-harness-wrapper/issues/280) |
| claude.ai принял пакет 0.9.0, в котором тоже нет `LICENSE` | загрузка, выполненная `PvtKaefsky`, [#280](https://github.com/PvtKaefsky/my-harness-wrapper/issues/280) |

Из этих фактов следует, что `claude plugin validate` не проверяет длину описания, а отсутствие `LICENSE` не помешало загрузке 0.9.0 в claude.ai.

## Ограничения

- Предел 500 символов взят из ответа claude.ai.
- Описание должно и дальше перечислять всё, что поставляет плагин.

## Решение

- Описание `my-harness` сокращено до 497 символов: фраза «and keeping its reply section out» заменена на «and its reply section out», остальной текст не изменился.
- Проверка длины добавлена в `scripts/test-plugin-inventory.sh` и охватывает каждый плагин, включая `deslop-please`: для каждого `plugins/*/.claude-plugin/plugin.json` она выводит длину, полученную через `jq '.description | length'`, и не проходит, если длина больше 500 или поле не читается. Строка вывода называет файл и длину.
- В `probe/checks.sh` добавлена проверка `plugin-description-length` с той же границей 500 символов. Она читает манифесты проверяемого дерева, поэтому A/B probe этого изменения против `main` показывает её как изменение: на базе она не проходит, на кандидате проходит. Проверка в `scripts/test-plugin-inventory.sh` этого не даёт, потому что probe запускает на базе её собственную копию скрипта.
- Ограничение записано в раздел «Packaging plugins for claude.ai» файла `docs/runbook.md` вместе с тем, что `claude plugin validate` его не проверяет.
- Требования добавлены в разделы «Plugin inventory» и «A/B probe» файла `docs/requirements.md`, а обе проверки описаны в `docs/scripts.md`.
- Версия плагина повышена до 0.11.1, `BOOTSTRAP_VERSION` в `env/setup.sh` до 0.1.78.

## Последствия

- Пакет, собранный после слияния, укладывается в предел claude.ai.
- Слишком длинное описание даёт `fail` в `scripts/test-plugin-inventory.sh`.

## Альтернативы

| Вариант | Итог | Основание |
| --- | --- | --- |
| Охват проверки: каждый плагин в `plugins/` | принят | решение `PvtKaefsky` |
| Охват проверки: только `my-harness` | отклонён | решение `PvtKaefsky` проверять каждый плагин |
| Место проверки: `scripts/test-plugin-inventory.sh` | принят | скрипт проверяет инвентаризацию плагинов (`scripts/plugin-inventory.sh`) и её правило в `docs/environment-changes.md` (`scripts/test-plugin-inventory.sh`) |
| Место проверки: `scripts/test-deslop-rules.sh` | отклонён | скрипт проверяет правила прохода deslop и плагин `plugins/deslop-please` (`scripts/test-deslop-rules.sh`) |
| Запись об ограничении: раздел «Packaging plugins for claude.ai» в `docs/runbook.md` | принят | решение `PvtKaefsky` |

## Изменения в ходе работы

| Изменение | Что оно поменяло в решении |
| --- | --- |
| При утверждении ADR добавлено требование, чтобы A/B probe показывал изменение | Добавлена проверка `plugin-description-length` в `probe/checks.sh` и строка требования о ней в `docs/requirements.md` |

## Итоги

| Результат | Подтверждение | Источник |
| --- | --- | --- |
| Описание `my-harness` занимает 497 символов | вывод `497` | `jq -r '.description \| length' plugins/my-harness/.claude-plugin/plugin.json` |
| Проверка проходит на новом описании и не проходит на описании из `f54d244` | `fail -> 0`; с описанием из `f54d244` строка `plugins/my-harness/.claude-plugin/plugin.json description is at most 500 characters -> FAIL` после строки с длиной `505` | `bash scripts/test-plugin-inventory.sh` |
| A/B probe показывает изменение: проверка `plugin-description-length` не проходит на базе `main` (`f54d244`) и проходит на кандидате `76a6f86`, регрессий нет | `check plugin-description-length baseline -> fail, candidate -> pass, shown`; `verdict -> no regression, regressions=0 shown=1 failing=0`; остальные 26 проверок `ok`; код выхода 0 | `bash scripts/ab-probe.sh <repo> origin/main 76a6f86fa9fa4a69b6f6d19c1b95e91f66c50e56` |

## Риски и непроверенное

- Не установлено, применяют ли этот предел сессии Claude Code.
- `jq` считает длину в кодовых точках Unicode; как считает claude.ai, не проверено. Текущие описания состоят из символов ASCII, и для них оба способа дают одно число.
- Загрузка пакета 0.11.1 в claude.ai не проверялась.

## Развёртывание

1. После слияния соберите пакет и загрузите его в claude.ai, как описано в разделе «Packaging plugins for claude.ai» файла `docs/runbook.md`.
