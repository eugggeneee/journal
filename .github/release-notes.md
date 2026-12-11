## Journal {{TAG}}

МГТЭК · Дневник: расписание, отметки и пропуски. Android и iOS.

### Скачать

Файлы для Android и iOS находятся в разделе **Assets** этого выпуска.

- Android-сборка подписана релизным ключом Journal.
- iOS-сборка не подписана Apple: её нужно подписать перед установкой.

### Что нового

{{CHANGES}}

### Проверка подлинности

Сборки создаются на GitHub Actions и имеют подпись-аттестацию GitHub.

```
gh attestation verify Journal-{{TAG}}-android.apk --repo {{REPO}}
```

Контрольные суммы SHA-256 (`SHA256SUMS.txt`):

```
{{SUMS}}
```
