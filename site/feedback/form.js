import sodium from 'libsodium-wrappers';

const form = document.querySelector('[data-feedback]');
const status = form.querySelector('[role=status]');
const next = form.querySelector('[data-next]');
const envelope = form.querySelector('[data-envelope]');
const openIssue = 'https://github.com/eugggeneee/journal/issues/new?template=journal-message.md';
form.querySelector('[type=submit]').disabled = false;
form.elements.version.value = (new URLSearchParams(location.search).get('version') || '').slice(0,48);
form.addEventListener('input', event => {
  if (event.target === envelope) return;
  next.hidden = true;
  envelope.value = '';
  status.textContent = '';
});
form.addEventListener('submit', async event => {
  event.preventDefault();
  try {
    await sodium.ready;
    const fields = new FormData(form);
    const payload = Object.fromEntries(['kind','message','contact','platform','version'].map(k => [k, String(fields.get(k) || '').trim()]));
    payload.publish = fields.has('publish');
    const key = sodium.from_base64(form.dataset.key, sodium.base64_variants.ORIGINAL);
    const cipher = sodium.crypto_box_seal(sodium.from_string(JSON.stringify(payload)), key);
    envelope.value = 'Journal/1 ' + sodium.to_base64(cipher, sodium.base64_variants.ORIGINAL);
    const query = '&body=' + encodeURIComponent(envelope.value);
    const short = query.length < 5700;
    form.querySelector('[data-issue]').href = openIssue + (short ? query : '');
    status.textContent = short ? form.dataset.ready : form.dataset.long;
    next.hidden = false;
    form.querySelector('[data-issue]').focus();
  } catch {
    next.hidden = true;
    status.textContent = form.dataset.error;
  }
});
