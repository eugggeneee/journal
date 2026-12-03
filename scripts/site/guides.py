"""Тексты инструкций в порядке ru, bel, en."""
from html import escape

GUIDES = {
    'windows': (
        ('AltStore Classic в Windows','AltStore Classic у Windows','AltStore Classic on Windows'),
        'https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows',
        [('Установите iTunes и iCloud с сайта Apple. Затем скачайте AltServer для Windows и запустите Setup.exe.',
          'Усталюйце iTunes і iCloud з сайта Apple. Спампуйце AltServer для Windows і запусціце Setup.exe.',
          'Install iTunes and iCloud from Apple. Download AltServer for Windows and run Setup.exe.'),
         ('Запустите AltServer от имени администратора. При запросе разрешите доступ к частным сетям. Войдите в iTunes. Подключите разблокированный iPhone по USB, подтвердите доверие и включите синхронизацию по Wi-Fi в iTunes.',
          'Запусціце AltServer ад імя адміністратара. Пры запыце дазвольце доступ да прыватных сетак. Увайдзіце ў iTunes. Падлучыце разблакаваны iPhone праз USB, пацвердзіце давер і ўключыце сінхранізацыю праз Wi-Fi у iTunes.',
          'Run AltServer as administrator. Allow private network access if prompted and sign in to iTunes. Connect your unlocked iPhone by USB, trust the computer and enable Wi-Fi sync in iTunes.'),
         ('В меню AltServer в области уведомлений выберите Install AltStore и своё устройство. Введите Apple Account в окне AltServer. На iPhone появится Classic.',
          'У меню AltServer у вобласці апавяшчэнняў выберыце Install AltStore і сваю прыладу. Увядзіце Apple Account у акне AltServer. На iPhone з’явіцца Classic.',
          'Open AltServer in the system tray. Choose Install AltStore and your device, then sign in to AltServer with your Apple Account. Classic appears on your home screen.')]),
    'mac': (
        ('AltStore Classic на Mac','AltStore Classic на Mac','AltStore Classic on Mac'),
        'https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos',
        [('Скачайте AltServer для macOS, перенесите его в Программы и запустите. В строке меню появится значок AltServer.',
          'Спампуйце AltServer для macOS, перанясіце яго ў Праграмы і запусціце. У радку меню з’явіцца значок AltServer.',
          'Download AltServer for macOS, move it to Applications and launch it. Look for its icon in the menu bar.'),
         ('Подключите разблокированный iPhone кабелем. Подтвердите доверие в Finder и на телефоне. В Finder включите показ iPhone при подключении к Wi-Fi.',
          'Падлучыце разблакаваны iPhone кабелем. Пацвердзіце давер у Finder і на тэлефоне. У Finder уключыце паказ iPhone пры падлучэнні праз Wi-Fi.',
          'Connect the unlocked iPhone with a cable. Confirm trust in Finder and on your phone. In Finder enable showing the iPhone when on Wi-Fi.'),
         ('В строке меню откройте AltServer → Install AltStore, выберите устройство и войдите в Apple Account. Дождитесь значка Classic на iPhone.',
          'У радку меню адкрыйце AltServer → Install AltStore, выберыце прыладу і ўвайдзіце ў Apple Account. Дачакайцеся значка Classic на iPhone.',
          'From the menu bar choose AltServer → Install AltStore, select your device and sign in with your Apple Account. Wait for the Classic icon on the iPhone.')]),
    'apk': (
        ('Установка APK','Усталяванне APK','Install an APK'),
        'https://support.google.com/android/answer/9457058',
        [('Откройте страницу нужной версии Journal и нажмите «Скачать APK». Найдите файл Journal в загрузках браузера.',
          'Адкрыйце старонку патрэбнай версіі Journal і націсніце «Спампаваць APK». Знайдзіце файл Journal у спампаваных файлах браўзера.',
          'Open your chosen Journal release and select Download APK. Find the Journal file in your browser’s downloads.'),
         ('Нажмите на файл. Если Android запросит разрешение, откройте предложенные настройки и разрешите установку из этого приложения. Вернитесь к установщику.',
          'Націсніце на файл. Калі Android запытае дазвол, адкрыйце прапанаваныя налады і дазвольце ўсталяванне з гэтай праграмы. Вярніцеся да ўсталёўшчыка.',
          'Tap the file. If Android asks for permission, open the suggested settings and allow installs from this app. Return to the installer.'),
         ('Подтвердите установку и откройте Journal. При конфликте подписи сохраните резервную копию в установленном Journal перед сменой сборки.',
          'Пацвердзіце ўсталяванне і адкрыйце Journal. Пры канфлікце подпісаў захавайце рэзервовую копію ва ўсталяваным Journal перад зменай зборкі.',
          'Confirm installation and open Journal. If the signing keys conflict, export a backup from the installed copy before switching builds.')]),
    'obtainium': (
        ('Обновления в Obtainium','Абнаўленні ў Obtainium','Updates with Obtainium'),
        'https://wiki.obtainium.imranr.dev/sources/',
        [('Установите Obtainium с официального сайта. Откройте Add App и вставьте адрес репозитория Journal.',
          'Усталюйце Obtainium з афіцыйнага сайта. Адкрыйце Add App і ўстаўце адрас рэпазіторыя Journal.',
          'Install Obtainium from its official website. Open Add App and paste the Journal repository URL.'),
         ('Для стабильного канала оставьте предварительные версии выключенными. Для беты включите их и задайте фильтр названия выпуска по выражению ниже.',
          'Для стабільнага канала пакіньце папярэднія версіі выключанымі. Для бэты ўключыце іх і задайце фільтр назвы выпуску паводле выразу ніжэй.',
          'Leave pre-releases off for stable. For beta, include pre-releases and filter the release title using the expression below.'),
         ('Проверьте номер найденного выпуска, добавьте Journal и выберите Android APK. Следующую версию устанавливайте кнопкой Update в Obtainium.',
          'Праверце нумар знойдзенага выпуску, дадайце Journal і выберыце Android APK. Наступную версію ўсталёўвайце кнопкай Update у Obtainium.',
          'Check the detected version, add Journal and choose its Android APK. Use Update in Obtainium for future versions.')]),
}
TRUST = ('На iPhone откройте Настройки → Основные → VPN и управление устройством и подтвердите доверие профилю своего Apple Account. В iOS 16 и новее включите режим разработчика в разделе конфиденциальности, перезагрузите телефон и подтвердите включение.',
         'На iPhone адкрыйце Налады → Асноўныя → VPN і кіраванне прыладай і пацвердзіце давер профілю свайго Apple Account. У iOS 16 і навейшых версіях уключыце рэжым распрацоўшчыка ў наладах прыватнасці, перазапусціце тэлефон і пацвердзіце ўключэнне.',
         'On iPhone, open Settings → General → VPN & Device Management and trust your Apple Account profile. On iOS 16 or later, enable Developer Mode in Privacy & Security, restart the phone and confirm.')


def guide(page, key, has_beta=True):
    t = page.t
    title, url, steps = GUIDES[key]
    steps = list(steps)
    if key in ('windows', 'mac'):
        steps.extend([TRUST, ('Откройте Classic, вернитесь на страницу установки Journal и добавьте источник выбранного канала.',
            'Адкрыйце Classic, вярніцеся на старонку ўсталявання Journal і дадайце крыніцу выбранага канала.',
            'Open Classic, return to Journal’s installation page and add your chosen channel’s source.')])
    extra = ''
    if key in ('windows','mac'):
        filename = 'altinstaller.zip' if key == 'windows' else 'altserver.zip'
        label = t('Скачать AltServer','Спампаваць AltServer','Download AltServer')
        extra = f'<a class="button alt" href="https://cdn.altstore.io/file/altstore/{filename}">{label}</a>'
        if key == 'mac':
            extra += '<p>AltServer · macOS 11+. '+t('Для macOS 10.14–10.15 в инструкции AltStore есть версия 1.6.2.','Для macOS 10.14–10.15 у інструкцыі AltStore ёсць версія 1.6.2.','For macOS 10.14–10.15 the official guide links to AltServer 1.6.2.')+'</p>'
        else:
            extra += '<p><a href="https://www.apple.com/itunes/download/win64">iTunes · 64-bit</a> · <a href="https://www.apple.com/itunes/download/win32">iTunes · 32-bit</a></p>'
    if key == 'obtainium':
        extra = '<p><code>https://github.com/eugggeneee/journal</code></p><p>Beta · <code>-beta\\.[0-9]+$</code></p><a href="https://obtainium.imranr.dev/">Obtainium</a>'
    content = ''.join(f'<li class="step">{escape(t(*step))}</li>' for step in steps)
    if key in ('mac','windows'):
        labels = ['Mac' if key == 'mac' else 'Windows', 'AltServer', 'iPhone', 'AltStore Classic', 'Journal']
    elif key == 'obtainium':
        labels = ['Obtainium', 'Add App', 'GitHub', 'Journal · APK', 'Update']
    else:
        labels = ['APK', t('Загрузки','Спампаваныя файлы','Downloads'), t('Установить','Усталяваць','Install'), 'Journal']
    flow = '<ol class="guide-flow">'+''.join(f'<li>{escape(label)}</li>' for label in labels)+'</ol>'
    platform = 'ios' if key in ('windows','mac') else 'android'
    links = page.link(platform+'/',t('Стабильная версия','Стабільная версія','Stable release'),'button')
    if has_beta:
        links += page.link(platform+'/beta/',t('Бета','Бэта','Beta'),'button alt')
    return f'<article class="article"><h1>{t(*title)}</h1>{flow}{extra}<ol>{content}</ol><p><time datetime="2026-12-03">2026-12-03</time> · <a href="{url}">{t("Инструкция разработчика","Інструкцыя распрацоўшчыка","Developer’s guide")}</a></p><div class="actions">{links}</div></article>'
