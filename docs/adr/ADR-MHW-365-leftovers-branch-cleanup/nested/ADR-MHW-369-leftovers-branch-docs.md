# ADR-MHW-369: описание удаления веток слитых частей в документации `leftovers.sh`

- Статус: На рассмотрении
- Дата: 2026-12-20
- Pull request: [#369](https://github.com/PvtKaefsky/my-harness-wrapper/pull/369)
- Задачи: #364
- Ответственный: PvtKaefsky
- Родительское решение: [ADR-MHW-365](../ADR-MHW-365-leftovers-branch-cleanup.md)

## Контекст

[#367](https://github.com/PvtKaefsky/my-harness-wrapper/pull/367) научил `scripts/leftovers.sh --task <label>` удалять головные ветки pull request, слитых в `<label>`, на `origin` и локально.
Строки спецификации для этого добавил [#366](https://github.com/PvtKaefsky/my-harness-wrapper/pull/366).
`docs/scripts.md` по-прежнему утверждал, что скрипт не удаляет веток.
Строка `Local branches` в разделе «What stays on the PC» файла `docs/runbook.md` утверждала то же.
Строка `scripts/leftovers.sh` в таблице скриптов `README.md` веток не упоминала.

## Решение

- В разделе `scripts/leftovers.sh` файла `docs/scripts.md` появился подраздел `Branches`. Он описывает списки, которые читает `--task`, ветки, которые скрипт никогда не выбирает, защиту по вершине и по рабочему дереву, а также адреса `origin`, которые скрипт считает адресами GitHub.
- Таблица команд удаления получила строки `Branch` и `Remote branch` с формами `git update-ref -d` и `git push --force-with-lease`. Порядок удаления описан отдельным абзацем.
- Список видов `<kind>` включает `branch` и `remote-branch`. Таблица вывода включает четыре строки пропуска веток.
- Строка `--session` сообщает, что режим не выбирает веток и не вызывает `gh`.
- `docs/runbook.md` описывает, какие ветки остаются после `--task`, и что делать со строкой `left ->` для ветки.
- Строка `scripts/leftovers.sh` в `README.md` называет удаление веток слитых частей.

## Последствия

- `scripts/test-leftovers.sh` читает из `docs/scripts.md` только раздел `Declared caches`, и это изменение его не затрагивает.

## Риски и непроверенное

- Документация описывает скрипт на объединённой ветке после слияния #367. Запуск на настоящем форже здесь не выполнялся: это шаг проверки задачи на её объединённой ветке.
