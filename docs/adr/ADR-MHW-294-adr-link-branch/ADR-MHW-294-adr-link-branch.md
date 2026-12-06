# ADR-MHW-294: ссылка на ADR ведёт на рабочую ветку до одобрения

- Статус: На рассмотрении
- Дата: 2026-12-06
- Pull request: [#294](https://github.com/PvtKaefsky/my-harness-wrapper/pull/294)
- Задачи: #293
- Ответственный: PvtKaefsky

## Постановка задачи

Задача [#293](https://github.com/PvtKaefsky/my-harness-wrapper/issues/293): первая строка описания pull request, `ADR: <URL>`, должна вести на ветку, где ADR уже лежит. Цель: ссылка не отвечает 404, пока pull request проходит ревью и ждёт одобрения. Границы: правило в спецификации, в навыках `my-harness:decision-records` и `my-harness:task-delegation`, в `config/CLAUDE.md`, тесты правила и документация, которую правило затрагивает. Ограничение: `scripts/adr-check.sh` не меняется.

## Контекст

- До этого изменения первая строка вела на путь ADR в базовой ветке pull request ([`docs/requirements.md` на `a0be209`](https://github.com/PvtKaefsky/my-harness-wrapper/blob/a0be209/docs/requirements.md)).
- Базовая ветка получает ADR только при слиянии, поэтому ссылка отвечает 404 всё время, пока pull request открыт ([#293](https://github.com/PvtKaefsky/my-harness-wrapper/issues/293)).
- `scripts/adr-check.sh` проверяет только окончание URL: путь ADR с данным номером на голове ветки. Имя ветки в URL он не разбирает (раздел `scripts/adr-check.sh` в [`docs/requirements.md` на `a0be209`](https://github.com/PvtKaefsky/my-harness-wrapper/blob/a0be209/docs/requirements.md)).
- Помощник `link()` в [`scripts/test-adr-check.sh` на `a0be209`](https://github.com/PvtKaefsky/my-harness-wrapper/blob/a0be209/scripts/test-adr-check.sh) уже строит URL с веткой `release/topic`, то есть с `/` в имени.

## Решение

- Пока ADR не одобрен, первая строка ведёт на путь ADR в рабочей ветке, то есть в ветке, где ADR лежит в этот момент. После одобрения она ведёт на целевую ветку, базовую ветку pull request: pull request с одобренным ADR и есть тот, что сливается.
- D1, рабочая ветка. Для pull request, который несёт ADR, это его собственная головная ветка. Механический pull request ссылается на ADR родителя в ветке, где этот ADR лежит, когда строку задают: в своей базовой ветке, если ADR уже там, иначе в головной ветке pull request, который этот ADR несёт. Строка механического pull request при одобрении не переключается.
- D2, когда и кто переключает строку. Для отдельного или сводного ADR строку переключает на этапе одобрения сессия, которая просит одобрения: после коммита, ставящего `Принято`, и до проверки с `--approved`. Для дочернего ADR одобрением служит слияние его pull request оркестратором, и оркестратор переключает строку сразу после этого слияния.
- D3, проверка ветки. Правило закрепляет `scripts/test-decision-record-rules.sh` в навыках, в `config/CLAUDE.md` и в спецификации. `scripts/test-adr-check.sh` закрепляет, что проходит URL с веткой `release/282-adr-operator-login`, где в имени есть `/`.

## Последствия

- Ссылка в описании открытого pull request открывает ADR на всё время ревью.
- Между одобрением и слиянием целевая ветка ещё не содержит ADR, и ссылка отвечает 404 до слияния.
- У оркестратора появляется новое действие: переключение первой строки описания после слияния дочернего pull request и после одобрения отдельного или сводного ADR.

## Альтернативы

| Вариант | Итог | Основание |
| --- | --- | --- |
| Ссылка на базовую ветку с самого начала | отклонён | ссылка отвечает 404 до слияния ([#293](https://github.com/PvtKaefsky/my-harness-wrapper/issues/293)) |
| Рабочая ветка до одобрения, целевая после | принят | рабочая ветка содержит ADR до одобрения, а pull request с одобренным ADR сливается ([#293](https://github.com/PvtKaefsky/my-harness-wrapper/issues/293)) |
| Проверка принимает оба имени ветки и не пропускает ссылку на неверную ветку до и после одобрения | отклонён | `scripts/adr-check.sh` проверяет только окончание URL и принимает любую ветку ([#293](https://github.com/PvtKaefsky/my-harness-wrapper/issues/293)), а постановка задачи оставляет скрипт без изменений |

## Итоги

| Результат | Подтверждение | Источник |
| --- | --- | --- |
| Правило стоит в спецификации, в обоих навыках и в `config/CLAUDE.md` | `scripts/test-decision-record-rules.sh` выдаёт `fail -> 0` | запуск на голове [#294](https://github.com/PvtKaefsky/my-harness-wrapper/pull/294) |
| URL с веткой `release/282-adr-operator-login` проходит проверку | `scripts/test-adr-check.sh` выдаёт `fail -> 0` | запуск на голове [#294](https://github.com/PvtKaefsky/my-harness-wrapper/pull/294) |

## Риски и непроверенное

- Ни один тест не ловит ссылку на неверную ветку: правильность ветки держится только на правиле.
- Переключение строки выполняется вручную. Если его пропустить, после слияния ссылка останется на рабочую ветку, которая может быть удалена, и `scripts/adr-check.sh --approved` этого не заметит.

## Связанные решения

- [ADR-MHW-203](../ADR-MHW-203-decision-records/ADR-MHW-203-decision-records.md): ввело первую строку описания со ссылкой на ADR.
