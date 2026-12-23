# ADR-MHW-322: отказ от доставки DISABLE_TELEMETRY и DO_NOT_TRACK и их удаление при локальной установке

- Статус: Принято
- Дата: 2026-12-15
- Pull request: [#322](https://github.com/PvtKaefsky/my-harness-wrapper/pull/322)
- Задачи: #319
- Ответственный: PvtKaefsky
- Родительское решение: [ADR-MHW-320](../ADR-MHW-320-claude-code-projects.md)

## Контекст

`config/settings.json` задаёт в `env` переменные `DISABLE_TELEMETRY` и `DO_NOT_TRACK` со значением `"1"`. Если задана любая из них, сессии Claude Code не подключаются к Remote Control автоматически ни по умолчанию организации, ни по умолчанию Claude Code; `PvtKaefsky` может включить автоподключение вручную ([документация Remote Control](https://code.claude.com/docs/en/remote-control), [#319](https://github.com/PvtKaefsky/my-harness-wrapper/issues/319)). Remote Control недоступен, если организация или `PvtKaefsky` требуют Trusted Devices или если приложение для компьютера старше v2.1.304.
Раздел «Telemetry» в `docs/requirements.md` после [#321](https://github.com/PvtKaefsky/my-harness-wrapper/pull/321) требует, чтобы полезная нагрузка не задавала эти переменные, а локальная установка удаляла их значение `"1"` из живого `settings.json` и сохраняла любое другое.
Шаг настроек в `scripts/install-local.sh` сливает файлы выражением `$l * $p`. Ключ, который полезная нагрузка перестала задавать, поэтому остаётся в живом файле: `{"env":{"DISABLE_TELEMETRY":"1"}}`, слитый с полезной нагрузкой без этого ключа, сохраняет его.
`env/setup.sh` клонирует харнесс в `/opt/my-harness-wrapper` командой `git clone` без проверки, существует ли этот каталог; если клонирование не удалось, он пишет `bootstrap -> skipped` и не запускает `scripts/bootstrap.sh`. Слияние в `scripts/bootstrap.sh` поэтому выполняется только в сборке, где каталога ещё нет, то есть без `settings.json` от прежней сборки харнесса.

## Ограничения

- Решение `PvtKaefsky` от 2026-12-15: `DISABLE_TELEMETRY` и `DO_NOT_TRACK` уходят из `config/settings.json`.
- Решение `PvtKaefsky` D9: `DISABLE_ERROR_REPORTING` и `CHROME_DEVTOOLS_MCP_NO_USAGE_STATISTICS` остаются в `config/settings.json`. Modern Web Guidance выключает свою телеметрию префиксом `DISABLE_TELEMETRY=1`, который шлюз требует, когда переменной нет в окружении сессии.

## Решение

- `config/settings.json` больше не задаёт `DISABLE_TELEMETRY` и `DO_NOT_TRACK`. `DISABLE_ERROR_REPORTING`, `CHROME_DEVTOOLS_MCP_NO_USAGE_STATISTICS` и четыре переменные `HARNESS_*` остаются.
- Выражение слияния в `scripts/install-local.sh` удаляет `env.DISABLE_TELEMETRY` и `env.DO_NOT_TRACK`, если живое значение равно строке `"1"`, которую доставлял харнесс. Любое другое значение, например `"0"` или число `1`, остаётся.
- Удаление при установке дополняет решение из раздела «Ограничения».
- Журнал установки пишет удалённые ключи строкой `jq -r .env.DISABLE_TELEMETRY, .env.DO_NOT_TRACK <файл> -> removed=[...]`, в форме остальных строк шага настроек.
- Слияние в `scripts/bootstrap.sh` не меняется.

## Последствия

- Сессии на компьютере после локальной установки и облачные сессии после новой сборки окружения запускаются без `DISABLE_TELEMETRY` и `DO_NOT_TRACK`.
- Значение `"1"`, заданное `PvtKaefsky` вручную, тоже удаляется: по значению его не отличить от доставленного харнессом.

## Альтернативы

| Вариант | Итог | Основание |
| --- | --- | --- |
| Удалять обе переменные при локальной установке, только если значение равно `"1"` | принят | Требование раздела «Telemetry»; другое значение задано не харнессом |
| Удалять обе переменные при любом значении | отклонён | Удаляет значения, которые харнесс не доставлял; требование сохраняет их |
| Только убрать переменные из `config/settings.json` | отклонён | Слияние `$l * $p` оставляет их на уже установленном компьютере |
| Добавить то же удаление в `scripts/bootstrap.sh` | отклонён | Это слияние не встречает `settings.json` от прежней сборки харнесса |

## Риски и непроверенное

- Установщик не запускался на живом `~/.claude`; удаление проверено слиянием в `scripts/test-install-settings.sh`.
- Подключение Remote Control без двух переменных не проверялось.
- Сборка облачного окружения поверх прежней сборки не запускалась.

## Развёртывание

- `PvtKaefsky` запускает `scripts/install-local.sh` на каждом компьютере, где харнесс уже установлен, после слияния объединённого pull request в `main`.
