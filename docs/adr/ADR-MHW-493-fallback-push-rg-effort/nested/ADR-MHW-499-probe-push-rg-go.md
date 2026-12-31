# ADR-MHW-499: проверки пробы A/B для поиска `rg`, отправки из запасного потока и согласия на Fable

- Статус: На рассмотрении
- Дата: 2026-12-31
- Pull request: [#499](https://github.com/PvtKaefsky/my-harness-wrapper/pull/499)
- Задачи: #490, #491, #495
- Ответственный: PvtKaefsky
- Родительское решение: [ADR-MHW-493](../ADR-MHW-493-fallback-push-rg-effort.md)

## Контекст

`scripts/ab-probe.sh` запускает `probe/` кандидата на базовом дереве и на дереве кандидата.
Изменение, которое добавляет поведение, должно добавить хотя бы одну проверку, которая это поведение показывает (`config/CLAUDE.md`, раздел "A/B probes").
Три новых поведения сводного изменения не показывала ни одна проверка: чтение образца `rg` как текста ([#491](https://github.com/PvtKaefsky/my-harness-wrapper/issues/491)), отправка из запасного потока после отказа ([#490](https://github.com/PvtKaefsky/my-harness-wrapper/issues/490)) и расход usage credits в вопросе о запуске задачи ([#495](https://github.com/PvtKaefsky/my-harness-wrapper/issues/495)).
Требования к трём проверкам записаны в `docs/requirements.md`, раздел "A/B probe" ([ADR-MHW-494](ADR-MHW-494-fallback-push-rg-spec.md)).

## Решение

- `probe/checks.sh` получает проверки `governance-rg-search`, `fallback-push` и `go-usage-credits`.
- Каждая проверка через `record_lines` ищет одну строку прохода в журнале тестового скрипта, который проба уже запускает.
- `governance-rg-search` читает строку `scripts/test-governance-guard.sh` о пропущенном вызове `rg 'a|env |b' docs`.
- `fallback-push` и `go-usage-credits` читают по одной строке `scripts/test-project-rules.sh`.

## Последствия

- Прогон пробы против базы показывает три поведения строками `shown`.
- Дерево, где тестовый скрипт не печатает нужную строку, получает по соответствующей проверке `fail`.

## Проверка

Было: дерево `78bffb5`. Стало: дерево `6ff66f0`. На обоих деревьях выполнен `probe/checks.sh` из `ee26d8c` без блока проверки `install`. Облачный контейнер Linux без Docker, 2026-12-31.

| Метрика | Было | Стало | Условия |
| --- | --- | --- | --- |
| Три новые проверки в состоянии `pass` | 0 из 3 | 3 из 3 | `governance-rg-search`, `fallback-push`, `go-usage-credits` |
| Остальные проверки в состоянии `pass` | 57 из 57 | 57 из 57 | все проверки, кроме трёх новых и `install` |

## Риски и непроверенное

- `scripts/ab-probe.sh` с Docker не запускался.
- Проверка `install` не выполнялась: она устанавливает harness в `/opt/my-harness-wrapper`.
- Своей проверки для усилия координатора `low` ([#492](https://github.com/PvtKaefsky/my-harness-wrapper/issues/492)) нет: требования называют три проверки, а `tested-role-models` проходит на обоих деревьях.
- В `docs/scripts.md` пока нет строк о трёх новых проверках: их добавляет часть с документацией.
