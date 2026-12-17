// Match the landing page's language priority. Keep the dashboard usable offline.
const languageURL = new URL(location.href);
const requested = languageURL.searchParams.get('lang');
let savedLanguage;
try { savedLanguage = localStorage.getItem('flix_ge_lang'); } catch {}
const language = [requested,savedLanguage].find(v=>v==='ja'||v==='en') ||
  ((navigator.languages?.[0] || navigator.language || '').toLowerCase().startsWith('ja')?'ja':'en');
const english = language==='en';
const locale = english?'en-US':'ja-JP';
const tr = (ja,en)=>english?en:ja;
document.documentElement.lang=language;
const picker=document.getElementById('language');
picker.value=language;
picker.title=picker.selectedOptions[0].text;
picker.setAttribute('aria-label',tr('言語','Language'));
picker.onchange=()=>{
  const next=picker.value;
  try { localStorage.setItem('flix_ge_lang',next); } catch {}
  languageURL.searchParams.set('lang',next);
  location.assign(languageURL);
};
