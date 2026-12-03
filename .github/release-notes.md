## Journal {{TAG}}

МГТЭК · Дневник: расписание, отметки и пропуски. Android и iOS.

### Скачать

[Установить Journal {{TAG}} на iPhone или iPad](https://eugggeneee.github.io/journal/ru/releases/{{TAG}}/ios/) · [Установить на Android](https://eugggeneee.github.io/journal/ru/releases/{{TAG}}/android/).

- Android-сборка {{ANDROID_SIGNING}}.
- iOS-сборка не подписана Apple: подпись ставит AltStore или Sideloadly при установке.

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
