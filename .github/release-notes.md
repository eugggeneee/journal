## Journal {{TAG}}

МГТЭК · Дневник: расписание, отметки и пропуски. Android и iOS.

### Скачать

[Скачать Journal {{TAG}} для iPhone, iPad и Android](https://eugggeneee.github.io/journal/releases/#{{TAG}}).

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
