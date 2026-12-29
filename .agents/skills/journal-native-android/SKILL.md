---
name: journal-native-android
description: RemoteViews, AppWidget, Configuration Activity, уведомления, нативный Android тест и безопасность.
---

# RemoteViews, AppWidget, Configuration Activity, уведомления, нативный Android тест и безопасность

1. Используйте фактический RemoteViews стек Journal, не заменяйте его Glance/Compose по общему шаблону. Следуйте генерации `scripts/icons` и нативным `scripts/acceptance/android.sh`, не коммитьте generated `android/`.
2. Проверяйте семь видов и поддерживаемые размеры, приватность, настройки экземпляра, отмену через Cancel/Back и атомарный Save. Нативный preview должен соответствовать настоящему RemoteViews; один экземпляр не меняет другой.
3. Сверяйте PendingIntent, экспортированные компоненты, разрешения, каналы, IPC, bitmap memory и freshness. Не раскрывайте личные данные и не принимайте внешние ID/субъекты как доверенные. Используйте точный APK и нативные результаты Pixel 6 / Pixel Tablet.
4. AVD/Robolectric/RemoteViews rendering не являются доказательством physical-device/launcher. Источники: [configuration Activity](https://developer.android.com/develop/ui/views/appwidgets/configuration), [advanced widgets](https://developer.android.com/develop/ui/views/appwidgets/advanced).
