# Разработка notdot

Для работы нужен Mac с актуальными Xcode Command Line Tools. Приложение поддерживает macOS 13 и новее. Swift-пакетов и сторонних библиотек для сборки нет.

## Проверка

Из корня проекта выполните `bash test.sh`. Сертификат для этого не нужен.

Скрипт проверяет типы в основном приложении, расширении Finder, службе XPC и тестовом приложении. Затем запускает тесты из [Tests](Tests) и проверяет архивы шаблонов Office. Тесты истории используют отдельный буфер обмена.

## Сборка

Для полной сборки нужен сертификат подписи кода с закрытым ключом в Связке ключей. Посмотрите, какие сертификаты доступны на этом Mac.

```sh
security find-identity -v -p codesigning
```

Скопируйте 40 символов отпечатка нужного сертификата в файл `.signing-identity` в корне проекта. В файле должна быть одна строка без кавычек. Git его игнорирует. Переменная окружения `NOTDOT_SIGN_IDENTITY` имеет приоритет над файлом.

```sh
bash build.sh
open build/notdot.app
```

Перед запуском завершите другую копию notdot, иначе приложения будут конкурировать за глобальные сочетания. При выходе история буфера очищается.

Скрипт собирает универсальное приложение для Apple Silicon и Intel. Сначала он подписывает службу XPC, затем расширение Finder и само приложение. Служба проверяет идентификатор и сертификат расширения. Сохраняйте один и тот же сертификат между локальными сборками.

Для проверки контекстного меню отдельно от основного приложения выполните `bash finder-probe.sh`. Тестовое приложение появится в `build/FinderProbe/`. Не включайте оба расширения одновременно.

## Ветки и изменения

В `main` хранится стабильная версия. Текущие изменения собираем в `develop`. Для каждой задачи создавайте отдельную ветку от свежей `develop`. Например, для исправления поиска по буферу обмена выполните следующие команды в клоне репозитория.

```sh
git switch develop
git pull --ff-only
git switch -c fix/clipboard-search
```

После правок запустите `bash test.sh` и посмотрите `git diff`. Добавьте в коммит только файлы задачи. Пример для изменения поиска и его теста.

```sh
git add Sources/ClipboardHistory.swift Tests/ClipboardHistoryTests.swift
git diff --cached
git commit -m "Исправить поиск по закреплённым записям"
git push -u origin HEAD
```

Откройте pull request в `develop`. Опишите, что изменилось и как это проверить. Для правок интерфейса приложите скриншот с вымышленными данными. [GitHub Actions](.github/workflows/checks.yml) запускает проверки при отправке изменений в `main` и `develop`, а также для pull request. Перед выпуском откройте pull request из `develop` в `main`.

## Где искать код

| Задача | Файлы |
| --- | --- |
| Запуск приложения и меню | [NoticeToolsApp.swift](Sources/NoticeToolsApp.swift), [ToolsMenu.swift](Sources/ToolsMenu.swift) |
| Сочетания клавиш и конфликты | [ShortcutStore.swift](Sources/ShortcutStore.swift), [GlobalShortcut.swift](Sources/GlobalShortcut.swift) |
| Мышь | [ScrollTap.swift](Sources/ScrollTap.swift), [ScrollWheel.swift](Sources/ScrollWheel.swift), [PointerSpeed.swift](Sources/PointerSpeed.swift) |
| История, поиск и вставка | [ClipboardHistory.swift](Sources/ClipboardHistory.swift), [ClipboardPanel.swift](Sources/ClipboardPanel.swift), [ClipboardView.swift](Sources/ClipboardView.swift) |
| Окна, снимки и клавиатура | [WindowPlacement.swift](Sources/WindowPlacement.swift), [ScreenClip.swift](Sources/ScreenClip.swift), [CleanMyKeyboard.swift](Sources/CleanMyKeyboard.swift) |
| Finder | [Переключатель](Sources/FinderSettings.swift), [расширение](Finder/Extension), [протокол XPC](Finder/FinderCommand.swift), [служба](Finder/Service) |

Готовые шаблоны Office лежат в [Templates](Finder/Service/Templates). Скрипт [generate_templates.py](Finder/Service/generate_templates.py) перезаписывает их. Только для этой операции нужны Python, `python-docx`, `openpyxl`, `python-pptx` и `lxml`.

## Подготовка выпуска

1. Проверьте версию и номер сборки в [Info.plist](Info.plist). Скрипт переносит их в расширение и службу.
2. Выполните `bash test.sh`, затем `bash build.sh`. Проверьте на Mac меню, разрешения, сочетания и команды Finder.
3. Выполните `bash package.sh`. Расположение значков и размер окна Finder хранятся в `Resources/DMGLayout`. Скрипт копирует этот шаблон на образ как `.DS_Store` и проверяет архитектуры, подпись, содержимое образа и ссылку на «Программы».
4. Создайте тег версии на проверенном коммите, например `v2.2`. В GitHub Releases приложите `build/notdot.dmg` и `build/notdot.dmg.sha256`. Оставляйте имя образа одинаковым для всех версий. Включать папку `build/` в коммит не нужно.
5. Отметьте стабильный выпуск как Latest. После публикации проверьте [кнопку скачивания](https://github.com/noticeqqw/notdot/releases/latest/download/notdot.dmg) без входа в GitHub.

Для проверки загрузки сохраните оба файла в одну папку и выполните в ней `shasum -a 256 -c notdot.dmg.sha256`.

Скрипт работает локально и ничего не публикует. Сборку с локальной подписью можно распространять через GitHub Releases. Укажите в описании выпуска, что macOS может запросить подтверждение при первом запуске. Для стандартной проверки Gatekeeper на других компьютерах понадобятся Developer ID и [нотариальное заверение Apple](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).
