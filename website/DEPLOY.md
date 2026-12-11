# Публикация сайта Journal

Сайт хранится в `website/`. Публикуется только папка `website/dist/`. Настройка репозитория Settings → Pages → Source: **GitHub Actions**. Отдельный workflow `.github/workflows/journal-pages.yml` не меняет теги, файлы и подписи релизов приложения.

1. Предложите правки сайта в pull request: запустится статическая проверка.
2. После слияния в `main` workflow **Journal Pages** обновит данные стабильного выпуска, проверит артефакт и опубликует сайт. Также доступен ручной запуск из `main`; плановая проверка страхует обновление данных релиза.
3. Проверьте публичные страницы, метаданные и источник AltStore:

```sh
python3 website/scripts/check_site.py https://eugggeneee.github.io/journal/
```

Telegram обычно считывает статические Open Graph-метаданные без JavaScript. Картинка доступна по HTTPS в формате JPEG 1200×630. Старый предпросмотр может остаться в кэше сервиса.

Obtainium добавляет GitHub-источник без предварительных версий. AltStore Classic добавляет HTTPS-источник `altstore.json`. Для установки IPA нужна подпись.
