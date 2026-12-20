# ADR-MHW-358: общие документы для тринадцати навыков

- Статус: На рассмотрении
- Дата: 2026-12-20
- Pull request: [#358](https://github.com/PvtKaefsky/my-harness-wrapper/pull/358)
- Задачи: #346
- Ответственный: PvtKaefsky
- Родительское решение: [ADR-MHW-347](../ADR-MHW-347-research-workflow-skills.md)

## Контекст

Части изменения [#346](https://github.com/PvtKaefsky/my-harness-wrapper/issues/346), слитые в `release/346-research-workflow-skills` (#348 по #357), добавили навыки `glossary-authoring`, `experiment-monitoring` и `baseline-selection`, разбили `references/stages.md` навыка `research-workflow` на три справочника, добавили шесть случаев оценки, `scripts/test-research-rules.sh` с 43 проверками и по одной проверке в четыре других теста.
На головной фиксации `58a139d` общие документы ещё описывали прежнее состояние:

- `plugins/my-harness/README.md` называл удалённый `references/stages.md` и девять других навыков;
- `README.md` называл двадцать шесть тестовых сценариев и десять навыков;
- `docs/scripts.md` не описывал `scripts/test-research-rules.sh` и новые проверки, а строка `scripts/test-plugin-inventory.sh` называла десять навыков;
- описание `my-harness` в `.claude-plugin/marketplace.json` называло восемь навыков.

## Решение

- `plugins/my-harness/README.md` перечисляет три новых навыка и справочники `framing.md`, `execution.md` и `handoff.md` вместо `stages.md`, а таблица случаев оценки получает шесть строк.
- `README.md` называет двадцать семь тестовых сценариев, три новых навыка и получает строку `scripts/test-research-rules.sh`.
- `docs/scripts.md` получает раздел `scripts/test-research-rules.sh` с таблицей всех 43 проверок и строки новых проверок в разделах четырёх тестов; строка `scripts/test-plugin-inventory.sh` называет тринадцать навыков.
- Описание `my-harness` в `.claude-plugin/marketplace.json` совпадает с описанием в `plugins/my-harness/.claude-plugin/plugin.json`.
- `docs/environment.md` и `docs/runbook.md` не меняются: ни один факт в них не изменился, а строка о десяти навыках в `docs/environment.md` записывает датированное испытание.

## Последствия

- Общие документы описывают состояние комбинированной ветки после #348 по #357.
- Версия плагина не меняется: её поднимает отдельная часть изменения.
