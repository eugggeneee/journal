"""Страница передачи зашифрованной заявки в Issues."""
def feedback(page):
    t = page.t
    kinds = t(('Ошибка','Идея','Вопрос'),('Памылка','Ідэя','Пытанне'),('Bug','Idea','Question'))
    types = ''.join(f'<option value="{key}">{label}</option>' for key,label in zip(('bug','idea','question'),kinds))
    return f'''<article class="article"><h1>{t('Написать разработчику','Напісаць распрацоўшчыку','Contact the developer')}</h1>
<p>{t('Форма шифрует текст и контакт для разработчика. Для отправки войдите в GitHub. Имя вашего аккаунта и факт обращения будут видны в публичном Issue.',
'Форма шыфруе тэкст і кантакт для распрацоўшчыка. Для адпраўкі ўвайдзіце ў GitHub. Імя вашага акаўнта і факт звароту будуць бачныя ў публічным Issue.',
'The form encrypts your message and contact for the developer. Sign in to GitHub to send it. Your account name and the fact that you sent a message will be visible in a public issue.')}</p>
<form data-feedback data-key="{page.assets['key']}" data-ready="{t('Подтвердите создание Issue в GitHub.','Пацвердзіце стварэнне Issue у GitHub.','Confirm the new issue on GitHub.')}"
data-long="{t('Скопируйте зашифрованный текст и вставьте его в Issue.','Скапіюйце зашыфраваны тэкст і ўстаўце яго ў Issue.','Copy the encrypted text and paste it into the issue.')}"
data-error="{t('Шифрование не удалось. Попробуйте ещё раз.','Не ўдалося зашыфраваць. Паспрабуйце яшчэ раз.','Encryption failed. Try again.')}">
<label>{t('Тип обращения','Від звароту','What is this about?')}<select name="kind">{types}</select></label>
<label>{t('Платформа','Платформа','Platform')}<select name="platform"><option>iOS</option><option>Android</option><option>Web</option></select></label>
<label>{t('Версия Journal','Версія Journal','Journal version')}<input maxlength="48" name="version"></label>
<label>{t('Сообщение','Паведамленне','Message')}<textarea name="message" required maxlength="6000" rows="6"></textarea></label>
<label>{t('Хотите получить личный ответ? Оставьте email или Telegram.','Хочаце атрымаць асабісты адказ? Пакіньце email або Telegram.','For a personal reply, leave your email or Telegram username.')}<input name="contact" maxlength="180"></label>
<label><input type="checkbox" name="publish"> {t('Можно опубликовать суть обращения без контакта.','Можна апублікаваць сутнасць звароту без кантакту.','The developer may publish a summary without my contact details.')}</label>
<button type="submit" disabled class="button">{t('Подготовить обращение','Падрыхтаваць зварот','Prepare message')}</button><p role="status"></p>
<div data-next hidden><textarea data-envelope readonly aria-label="Journal/1"></textarea>
<a data-issue class="button">{t('Продолжить в GitHub','Працягнуць у GitHub','Continue to GitHub')}</a></div></form>
<noscript><p>{t('Для шифрования включите JavaScript.','Для шыфравання ўключыце JavaScript.','Enable JavaScript to encrypt the message.')}</p></noscript>
<script defer src="{page.assets['feedback']}"></script></article>'''
