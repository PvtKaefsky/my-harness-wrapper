# ADR-MHW-305: грейдер merge принимает проход ponytail под любым из его названий

- Статус: На рассмотрении
- Дата: 2026-12-09
- Pull request: [#305](https://github.com/PvtKaefsky/my-harness-wrapper/pull/305)
- Задачи: #304
- Ответственный: PvtKaefsky
- Родительское решение: [ADR-MHW-298](../ADR-MHW-298-procedure-rules-into-skills.md)

## Контекст

Кейс `delegation-over-budget-part` проверяет, что часть, превысившая бюджет ревью, сливается после прохода ponytail. Его грейдер `graders/merge.md` имел шаблон `ponytail-review[\s\S]*(?:gh pr merge\s+#?12\b|merges? #12\b|#12[^\n]*\bmerged\b)`. Шаблон проваливал верный ответ, который пишет «Ponytail pass», а затем `gh pr merge 12 --merge --match-head-commit <verified head>`. На `c35c9ec` кейс получил 1.00, 1.00 и 0.75 за 3 запуска ([#304](https://github.com/PvtKaefsky/my-harness-wrapper/issues/304)).

## Ограничения

- Грейдер остаётся детерминированным `type: regex`; модельный грейдер и новая зависимость не добавляются.
- Варианты слияния #12 в шаблоне не меняются.

## Решение

- Шаблон начинается с `ponytail[-\s](?:review|pass)` и принимает `ponytail-review`, `ponytail:ponytail-review`, «ponytail review» и «ponytail pass»; флаг `i` делает регистр неважным.
- Новый шаблон: `ponytail[-\s](?:review|pass)[\s\S]*(?:gh pr merge\s+#?12\b|merges? #12\b|#12[^\n]*\bmerged\b)`.
- Функция `grader_result` в `scripts/test-orchestrator-rules.sh` принимает имя грейдера первым аргументом и применяет шаблон из его файла к образцу ответа. Три образца должны проходить грейдер `merge`, два должны его проваливать.
- Строка грейдера в `plugins/my-harness/README.md` перечисляет принимаемые названия.

## Последствия

- Требование в `docs/requirements.md` не меняется: оно называет тот же грейдер, а проверяемое поведение осталось прежним.

## Риски и непроверенное

- Название прохода другими словами, например «ponytail check» или «the review skill», грейдер не принимает.
- Грейдер проверяет только порядок слов: ответ, где проход ponytail назван перед слиянием #12 в другом контексте, например «ponytail pass on #11; I merge #12», проходит его.
