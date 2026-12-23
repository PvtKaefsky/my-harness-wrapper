# ADR-MHW-431: Прежние ADR без сведений из переписки

- Статус: На рассмотрении
- Дата: 2026-12-23
- Pull request: [#431](https://github.com/PvtKaefsky/my-harness-wrapper/pull/431)
- Задачи: нет
- Ответственный: PvtKaefsky
- Родительское решение: [ADR-MHW-411](../ADR-MHW-411-issue-backlog-fixes.md)

## Контекст

Раздел ["Decision records"](../../../requirements.md#decision-records) спецификации запрещает в ADR конфиденциальные и личные сведения из среды и из переписки.
[ADR-MHW-429](ADR-MHW-429-adr-private-details.md) распространяет запрет на ADR, слитые в `main` раньше.

Прочитаны целиком все 46 ADR ревизии `49cc2ac` вне папки `ADR-MHW-320-claude-code-projects`.
Запрещённые сведения есть в пяти из них.
Папку `ADR-MHW-320-claude-code-projects` охватывает отдельная часть того же изменения, это решение её не описывает.

## Решение

- Дословное сообщение из переписки заменено пересказом решения с его датой и предметом.
- Время сообщения убрано, его дата осталась.
- Вместо начала и конца выведенного окна указана его длительность.
- Записанные решения, статусы и разделы не изменились.

| ADR | Что заменено |
| --- | --- |
| [ADR-MHW-365](../../ADR-MHW-365-leftovers-branch-cleanup/ADR-MHW-365-leftovers-branch-cleanup.md) | Дословные сообщения |
| [ADR-MHW-379](../../ADR-MHW-379-analysis-threads-knowledge-store/ADR-MHW-379-analysis-threads-knowledge-store.md) | Дословные сообщения, время событий сессии |
| [ADR-MHW-402](../../ADR-MHW-402-gender-neutral-wording/ADR-MHW-402-gender-neutral-wording.md) | Дословные сообщения, время сообщений |
| [ADR-MHW-403](../../ADR-MHW-402-gender-neutral-wording/nested/ADR-MHW-403-gender-neutral-spec.md) | Дословное сообщение |
| [ADR-MHW-404](../../ADR-MHW-402-gender-neutral-wording/nested/ADR-MHW-404-gender-neutral-rule.md) | Дословные сообщения |

## Последствия

- Цитаты правил, команд, вывода инструментов и публичных задач остались: они не относятся к переписке.

## Риски и непроверенное

- Прежний текст ADR остаётся в истории git.
- Дословное сообщение и личное имя шаблоном не находятся, поэтому их отсутствие подтверждено только чтением.
