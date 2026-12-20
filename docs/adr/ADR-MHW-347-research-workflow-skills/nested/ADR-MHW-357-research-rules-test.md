# ADR-MHW-357: проверка `scripts/test-research-rules.sh` для правил исследовательских навыков

- Статус: На рассмотрении
- Дата: 2026-12-20
- Pull request: [#357](https://github.com/PvtKaefsky/my-harness-wrapper/pull/357)
- Задачи: #346
- Ответственный: PvtKaefsky
- Родительское решение: [ADR-MHW-347](../ADR-MHW-347-research-workflow-skills.md)

## Контекст

Строки `docs/requirements.md` из разделов «Research workflow», «Glossary authoring», «Experiment monitoring» и «Baseline selection», принятые в [#348](https://github.com/PvtKaefsky/my-harness-wrapper/pull/348), называют в столбце Test скрипт `scripts/test-research-rules.sh`, которого не было.
Правила, которые эти строки задают, внесены в [#349](https://github.com/PvtKaefsky/my-harness-wrapper/pull/349), [#350](https://github.com/PvtKaefsky/my-harness-wrapper/pull/350), [#351](https://github.com/PvtKaefsky/my-harness-wrapper/pull/351) и [#352](https://github.com/PvtKaefsky/my-harness-wrapper/pull/352).

## Решение

- Новый `scripts/test-research-rules.sh` содержит по одной проверке на каждую из 43 строк спецификации, которые его называют; имя проверки совпадает с текстом столбца Test.
- Каждая проверка ищет точные фразы правила в тексте навыка: `research-workflow` с тремя справочниками этапов и `records.md`, `glossary-authoring`, `experiment-monitoring`, `baseline-selection` и пункт `repository-setup`, который ссылается на `glossary-authoring`.
- Перед поиском скрипт склеивает строки файла, убирает маркеры списка `- ` и сжимает пробелы, поэтому перенос строки в Markdown не ломает проверку.
- Проверка «the stage references» также требует, чтобы `references/stages.md` не существовал, а проверка «the moved row rules and the pointer» требует, чтобы в `repository-setup` не осталось прежнего пункта о строках глоссария.
- Первый аргумент скрипта может назвать другую папку навыков; так проверки удаления запускаются на копии.
- Скрипт печатает `fail -> <n>` последней строкой и завершается с ненулевым кодом при любой неудаче, поэтому `probe/checks.sh` подхватывает его как остальные `scripts/test-*.sh`.

## Последствия

- Если из текста навыка удалить или переформулировать закреплённое правило, соответствующая проверка печатает своё имя с `FAIL`.
- Если формулировку правила меняют без изменения смысла, фразу в скрипте тоже нужно исправить.

## Риски и непроверенное

- Поиск идёт по подстроке: фраза, оставшаяся в изменённом предложении, проверку пройдёт.
- Скрипты не запускались в контейнере Linux и на Windows. На коммите `dcff4f4` все 27 `scripts/test-*.sh` запущены нативно под Linux, командой `bash scripts/test-<name>.sh </dev/null`, и каждый завершился строкой `fail -> 0`.
