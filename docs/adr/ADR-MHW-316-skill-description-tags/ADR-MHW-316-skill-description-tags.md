# ADR-MHW-316: описание навыка без XML-тегов

- Статус: На рассмотрении
- Дата: 2026-12-10
- Pull request: [#316](https://github.com/PvtKaefsky/my-harness-wrapper/pull/316)
- Задачи: [#315](https://github.com/PvtKaefsky/my-harness-wrapper/issues/315)
- Ответственный: PvtKaefsky

## Постановка задачи

claude.ai не принимает пакет плагина `my-harness` версии 0.14.0, потому что описание навыка `pull-request-comments` содержит XML-тег ([#315](https://github.com/PvtKaefsky/my-harness-wrapper/issues/315)). Цель: убрать тег из описания, добавить проверку, что ни одно описание навыка в `plugins/` не содержит `<` или `>`, показать ту же проверку в A/B probe, записать правило в `docs/runbook.md` и повысить версии плагина и `BOOTSTRAP_VERSION`. Остальной текст `SKILL.md`, другие навыки, агенты и хуки, `config/CLAUDE.md`, `config/plugins.tsv`, `platform/codex` и версия `deslop-please` не меняются.

## Контекст

| Факт | Источник |
| --- | --- |
| claude.ai отвечает на загрузку пакета, собранного на `172a7a5`: `Plugin validation failed: Skill 'skills/pull-request-comments': SKILL.md description cannot contain XML tags` | загрузка, выполненная `PvtKaefsky`, [#315](https://github.com/PvtKaefsky/my-harness-wrapper/issues/315) |
| Описание `pull-request-comments` на `172a7a5` заканчивается словами «activity event or `` `<ci-monitor-event>` `` on one» и занимает 381 символ; из одиннадцати описаний навыков в `plugins/` только оно содержит `<` или `>` | `plugins/*/skills/*/SKILL.md` на `172a7a5` |
| `claude plugin validate` 2.1.341 пропускает пакет с профилем по умолчанию; с `--profile directory` его единственный отказ касается отсутствующего `LICENSE`; ни один профиль не называет тег | запуск, выполненный `PvtKaefsky`, [#315](https://github.com/PvtKaefsky/my-harness-wrapper/issues/315) |

Из этих фактов следует, что `claude plugin validate` не проверяет теги в описаниях навыков.

## Ограничения

- Предложение-триггер в `config/CLAUDE.md` сохраняет `` `<ci-monitor-event>` `` в обратных кавычках: оно не описание навыка, и тег в нём передаёт буквальный текст, который видит сессия.

## Решение

- Описание `pull-request-comments` называет событие словами, «CI monitor event», и сохраняет все остальные триггеры. Новая длина 377 символов.
- В `scripts/test-plugin-inventory.sh` рядом с проверкой 500 символов добавлена проверка каждого `plugins/*/skills/*/SKILL.md`: строка `description:` во фронтматтере должна быть и не должна содержать `<` или `>`. Строка вывода называет файл и найденный текст.
- В `probe/checks.sh` рядом с `plugin-description-length` добавлена проверка `skill-description-tags` с тем же условием, чтобы A/B probe показывал её.
- Правило записано в раздел «Packaging plugins for claude.ai» файла `docs/runbook.md` рядом с пределом 500 символов вместе с тем, что `claude plugin validate` не проверяет его ни с одним профилем.
- Требования изменены в разделах «Pull request comments», «A/B probe» и «Plugin inventory» файла `docs/requirements.md`; обе проверки описаны в `docs/scripts.md`.
- Версия плагина повышена до 0.14.1, `BOOTSTRAP_VERSION` в `env/setup.sh` до 0.1.82.

## Последствия

- Пакет, собранный после слияния, не содержит тегов в описаниях навыков.
- Описание навыка с `<` или `>`, а также навык без строки `description:` дают `fail` в `scripts/test-plugin-inventory.sh` и в проверке `skill-description-tags`.

## Альтернативы

| Вариант | Итог | Основание |
| --- | --- | --- |
| Описание: событие названо словами, «CI monitor event» | принят | решение `PvtKaefsky` |
| Предложение-триггер в `config/CLAUDE.md`: тег сохраняется | принят | решение `PvtKaefsky` |
| Охват проверки: каждый `plugins/*/skills/*/SKILL.md` | принят | решение `PvtKaefsky` |
| Условие проверки: любой `<` или `>`, включая одиночный символ вне тега | принят | решение `PvtKaefsky` |
| Условие проверки: только пара `<...>`, похожая на тег | отклонён | решение `PvtKaefsky` отклонять любой `<` или `>` |

## Итоги

| Результат | Подтверждение | Источник |
| --- | --- | --- |
| Все одиннадцать описаний навыков проходят проверку | одиннадцать строк `-> pass`, `fail -> 0` | `bash scripts/test-plugin-inventory.sh` |
| С возвращённым тегом проверка не проходит и называет файл и тег | `description plugins/my-harness/skills/pull-request-comments/SKILL.md -> <ci-monitor-event>`, затем `-> FAIL`, `fail -> 1` | `bash scripts/test-plugin-inventory.sh` с описанием из `172a7a5` |
| Закреплённая проверка описания проходит на новом тексте | `the description triggers on a created pull request and what arrives on it -> pass`, `fail -> 0` | `bash scripts/test-pr-comment-rules.sh` |

## Риски и непроверенное

- Не установлено, применяют ли это правило установки Claude Code.
- Отказывает ли claude.ai в описании с одиночным `<` или `>` вне тега, не проверено; проверка отклоняет и такие описания.
- Проверка читает только строку `description:`; у многострочного значения YAML она прочтёт лишь первую строку.
- Загрузка пакета 0.14.1 в claude.ai не проверялась.

## Развёртывание

1. После слияния `PvtKaefsky` вставляет `env/setup.sh` из `main` в облачное окружение; `BOOTSTRAP_VERSION` в нём равен 0.1.82.
2. `PvtKaefsky` запускает `bash scripts/install-local.sh` в Git Bash на каждом ПК.
3. `PvtKaefsky` собирает пакет и загружает его в claude.ai, как описано в разделе «Packaging plugins for claude.ai» файла `docs/runbook.md`.

## Связанные решения

- [ADR-MHW-281](../ADR-MHW-281-plugin-description-limit/ADR-MHW-281-plugin-description-limit.md): предел 500 символов для описания плагина, рядом с которым записано это правило.
