const state = {
  token: localStorage.getItem('bp_token') || null,
  clubCode: localStorage.getItem('bp_club_code') || null,
  clubName: localStorage.getItem('bp_club_name') || null,
  user: null,
  tables: [],
  tariffs: [],
  barItems: [],
  barCategories: [],
  currentShift: null,
  checkoutBase: null,
  barCart: [],
  selectedBarCategoryId: null,
  selectedPosCategoryId: null,
  tableBarCategoryId: null,
  debtSummary: { total: 0, count: 0 },
  freeTableMode: {}, // { [tableId]: 'open' | 60 }
  busy: false,
  archiveSection: 'sessions',
  receiptConfig: {
    paper_width: '80mm',
    auto_open: true,
    auto_print: false,
    printer_name: 'Standart USB / Brauzer printer',
    header_text: '',
    footer_text: 'Tashrifingiz uchun rahmat!',
  },
};

const fmtNum = (n) => Number(n || 0).toLocaleString('uz-UZ').replace(/,/g, ' ');
const fmt = (n) => fmtNum(n) + L(" so'm", " сум");
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

function fmtTimer(seconds) {
  const s = Math.max(0, Math.floor(seconds));
  const h = String(Math.floor(s / 3600)).padStart(2, '0');
  const m = String(Math.floor((s % 3600) / 60)).padStart(2, '0');
  const sec = String(s % 60).padStart(2, '0');
  return `${h}:${m}:${sec}`;
}

function fmtDuration(minutes) {
  const total = Math.max(0, Math.floor(Number(minutes) || 0));
  const h = Math.floor(total / 60);
  const m = total % 60;
  if (h === 0) return L(`${m} daq`, `${m} мин`);
  if (m === 0) return L(`${h} soat`, `${h} ч`);
  return L(`${h} soat ${m} daq`, `${h} ч ${m} мин`);
}

function showToast(msg) {
  const el = document.getElementById('toast');
  el.textContent = msg;
  el.classList.remove('hidden');
  setTimeout(() => el.classList.add('hidden'), 3200);
}

let _activeApiCount = 0;
function _startTopLoader() {
  _activeApiCount += 1;
  const el = document.getElementById('top-loader');
  if (el) {
    el.classList.remove('done');
    el.classList.add('active');
  }
}
function _endTopLoader() {
  _activeApiCount = Math.max(0, _activeApiCount - 1);
  if (_activeApiCount === 0) {
    const el = document.getElementById('top-loader');
    if (el) {
      el.classList.remove('active');
      el.classList.add('done');
      setTimeout(() => { if (_activeApiCount === 0) el.classList.remove('done'); }, 260);
    }
  }
}

// Global form submit button spinner
document.addEventListener('submit', (e) => {
  const btn = e.target && e.target.querySelector('button[type="submit"]');
  if (btn) {
    btn.classList.add('is-loading');
    setTimeout(() => btn.classList.remove('is-loading'), 4000);
  }
}, true);

async function api(path, options = {}) {
  const headers = { 'Content-Type': 'application/json', ...(options.headers || {}) };
  if (state.token) headers['Authorization'] = `Bearer ${state.token}`;
  const silent = options.silent === true;
  if (!silent) _startTopLoader();
  try {
    const res = await fetch(path, { ...options, headers });
    if (res.status === 401 && path !== '/api/auth/login') {
      logout();
      throw new Error(L('Sessiya tugadi', 'Сессия истекла'));
    }
    const data = await res.json().catch(() => ({}));
    if (!res.ok) throw new Error(data.detail || L('Xatolik yuz berdi', 'Произошла ошибка'));
    return data;
  } finally {
    if (!silent) _endTopLoader();
    document.querySelectorAll('.btn.is-loading').forEach((b) => b.classList.remove('is-loading'));
  }
}

// 2-Step Auth: Step 1 (5-digit Club ID) -> Step 2 (PIN Keypad or Login & Password)
let pinBuffer = '';
let authMode = 'pin';

const IS_SUPER_DOMAIN = (
  window.location.hostname === 'super.samr.uz' ||
  window.location.hostname === 'admin.samr.uz' ||
  new URLSearchParams(window.location.search).get('super') === '1'
);
function showSuperDirectLogin() {
  state.clubCode = 'samar';
  state.clubName = 'SAMR SuperAdmin';
  document.getElementById('club-lookup-form').classList.add('hidden');
  document.getElementById('club-register-form')?.classList.add('hidden');
  document.getElementById('auth-step-2').classList.remove('hidden');
  const pill = document.querySelector('#auth-step-2 .club-pill');
  const tabs = document.querySelector('#auth-step-2 .seg-tabs');
  if (pill) pill.classList.add('hidden');
  if (tabs) tabs.classList.add('hidden');
  document.getElementById('pin-login-box').classList.add('hidden');
  document.getElementById('login-form').classList.remove('hidden');
  const sub = document.querySelector('.brand-sub');
  if (sub) sub.textContent = 'SAMR SuperAdmin — Boshqaruv Markazi';
}

function showClubStep() {
  if (IS_SUPER_DOMAIN) return showSuperDirectLogin();
  document.getElementById('club-lookup-form').classList.remove('hidden');
  document.getElementById('club-register-form')?.classList.add('hidden');
  document.getElementById('auth-step-2').classList.add('hidden');
}
function showRegisterStep() {
  document.getElementById('club-lookup-form').classList.add('hidden');
  document.getElementById('auth-step-2').classList.add('hidden');
  document.getElementById('club-register-form')?.classList.remove('hidden');
  document.getElementById('reg-error')?.classList.add('hidden');
}
function showCredentialsStep(code, name) {
  state.clubCode = code;
  state.clubName = name;
  localStorage.setItem('bp_club_code', code);
  localStorage.setItem('bp_club_name', name);
  document.getElementById('selected-club-name').textContent = name;
  document.getElementById('selected-club-code').textContent = `#${code}`;
  document.getElementById('club-lookup-form').classList.add('hidden');
  document.getElementById('auth-step-2').classList.remove('hidden');
  clearPin();
  switchAuthMode(code.toLowerCase() === 'samar' ? 'password' : 'pin');
}
function switchAuthMode(mode) {
  authMode = mode;
  document.getElementById('mode-pin-btn').classList.toggle('active', mode === 'pin');
  document.getElementById('mode-pass-btn').classList.toggle('active', mode === 'password');
  document.getElementById('pin-login-box').classList.toggle('hidden', mode !== 'pin');
  document.getElementById('login-form').classList.toggle('hidden', mode !== 'password');
}
function renderPinDots() {
  document.querySelectorAll('#pin-dots .pin-dot').forEach((dot, idx) => {
    dot.classList.toggle('filled', idx < pinBuffer.length);
  });
}
function clearPin() {
  pinBuffer = '';
  renderPinDots();
  document.getElementById('pin-error').classList.add('hidden');
}
function backspacePin() {
  pinBuffer = pinBuffer.slice(0, -1);
  renderPinDots();
}
async function pressPin(digit) {
  if (pinBuffer.length >= 4) return;
  pinBuffer += digit;
  renderPinDots();
  document.getElementById('pin-error').classList.add('hidden');
  if (pinBuffer.length === 4) {
    try {
      const data = await api('/api/auth/pin-login', {
        method: 'POST',
        body: JSON.stringify({ club_code: state.clubCode, pin: pinBuffer }),
      });
      state.token = data.access_token;
      state.user = data.user;
      localStorage.setItem('bp_token', state.token);
      clearPin();
      enterApp();
    } catch (err) {
      const errEl = document.getElementById('pin-error');
      errEl.textContent = err.message;
      errEl.classList.remove('hidden');
      const dotsEl = document.getElementById('pin-dots');
      dotsEl.classList.add('shake');
      pinBuffer = '';
      setTimeout(() => {
        dotsEl.classList.remove('shake');
        renderPinDots();
      }, 380);
    }
  }
}
document.addEventListener('keydown', (e) => {
  const step2Visible = !document.getElementById('login-screen').classList.contains('hidden')
    && !document.getElementById('auth-step-2').classList.contains('hidden')
    && authMode === 'pin';
  if (!step2Visible) return;
  if (e.key >= '0' && e.key <= '9') pressPin(e.key);
  if (e.key === 'Backspace') backspacePin();
});
function resetClubSelection() {
  state.clubCode = null;
  state.clubName = null;
  localStorage.removeItem('bp_club_code');
  localStorage.removeItem('bp_club_name');
  document.getElementById('club-code-input').value = '';
  document.getElementById('login-error').classList.add('hidden');
  clearPin();
  showClubStep();
}

document.getElementById('club-lookup-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const errEl = document.getElementById('club-lookup-error');
  errEl.classList.add('hidden');
  const code = document.getElementById('club-code-input').value.trim();
  try {
    const data = await api(`/api/clubs/lookup/${encodeURIComponent(code)}`);
    showCredentialsStep(data.club_code, data.name);
  } catch (err) {
    errEl.textContent = err.message;
    errEl.classList.remove('hidden');
  }
});

document.getElementById('club-register-form')?.addEventListener('submit', async (e) => {
  e.preventDefault();
  const errEl = document.getElementById('reg-error');
  const btn = document.getElementById('reg-submit-btn');
  errEl.classList.add('hidden');
  btn.disabled = true;
  try {
    const data = await api('/api/clubs/register', {
      method: 'POST',
      body: JSON.stringify({
        club_name: document.getElementById('reg-club-name').value.trim(),
        owner_phone: document.getElementById('reg-phone').value.trim(),
        tables_count: Number(document.getElementById('reg-tables').value || 4),
        admin_username: document.getElementById('reg-admin-user').value.trim(),
        admin_password: document.getElementById('reg-admin-pass').value,
        cashier_pin: document.getElementById('reg-cashier-pin').value.trim() || '2222',
        accept_terms: document.getElementById('reg-accept-terms').checked,
      }),
    });
    state.token = data.access_token;
    state.user = data.user;
    state.clubCode = data.club_code;
    state.clubName = data.club_name;
    localStorage.setItem('bp_token', state.token);
    localStorage.setItem('bp_club_code', state.clubCode);
    localStorage.setItem('bp_club_name', state.clubName);
    await enterApp();
    showToast(`Klub yaratildi! ID: #${data.club_code} · 7 kun bepul sinov yoqildi`);
  } catch (err) {
    errEl.textContent = err.message;
    errEl.classList.remove('hidden');
  } finally {
    btn.disabled = false;
  }
});

document.getElementById('login-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const errEl = document.getElementById('login-error');
  errEl.classList.add('hidden');
  try {
    const data = await api('/api/auth/login', {
      method: 'POST',
      body: JSON.stringify({
        club_code: state.clubCode,
        username: document.getElementById('login-username').value.trim(),
        password: document.getElementById('login-password').value,
      }),
    });
    state.token = data.access_token;
    state.user = data.user;
    localStorage.setItem('bp_token', state.token);
    enterApp();
  } catch (err) {
    errEl.textContent = err.message;
    errEl.classList.remove('hidden');
  }
});

function logout() {
  const wasCashier = state.user && state.user.role === 'cashier';
  if (typeof closeAllModals === 'function') closeAllModals();
  if (typeof closeMobileMore === 'function') closeMobileMore();
  if (typeof closeBarCartSheet === 'function') closeBarCartSheet();
  state.token = null;
  state.user = null;
  localStorage.removeItem('bp_token');
  document.getElementById('app-shell').classList.add('hidden');
  document.getElementById('login-screen').classList.remove('hidden');
  if (IS_SUPER_DOMAIN) {
    showSuperDirectLogin();
  } else if (state.clubCode && state.clubName) {
    showCredentialsStep(state.clubCode, state.clubName);
    if (!wasCashier) switchAuthMode('password');
  } else {
    showClubStep();
  }
}
document.getElementById('logout-btn').addEventListener('click', logout);

function openMobileMore() {
  document.getElementById('mobile-more-backdrop')?.classList.remove('hidden');
  document.getElementById('mobile-more-sheet')?.classList.remove('hidden');
}
function closeMobileMore() {
  document.getElementById('mobile-more-backdrop')?.classList.add('hidden');
  document.getElementById('mobile-more-sheet')?.classList.add('hidden');
}
function mobileNavGo(tab) {
  closeMobileMore();
  switchTab(tab);
}
function toggleMobileSidebar() {}
function closeMobileSidebar() {}

function switchTab(tab) {
  if (!tab) return;
  closeMobileMore();
  if (typeof closeBarCartSheet === 'function') closeBarCartSheet();
  document.querySelectorAll('.nav-item').forEach((b) => b.classList.toggle('active', b.dataset.tab === tab));
  document.querySelectorAll('.mbn-item[data-tab]').forEach((b) => b.classList.toggle('active', b.dataset.tab === tab));
  const moreBtn = document.getElementById('mbn-more-btn');
  if (moreBtn) {
    const inBottom = !!document.querySelector(`.mbn-item[data-tab="${tab}"]:not([style*="display: none"])`);
    moreBtn.classList.toggle('active', !inBottom);
  }
  document.querySelectorAll('.tab-panel').forEach((p) => p.classList.toggle('active', p.id === `tab-${tab}`));
  const isAdmin = state.user && state.user.role === 'admin';
  const tabTitles = {
    tables: isAdmin ? 'Jonli nazorat' : 'Stollar',
    'bar-pos': 'Bar',
    reservations: 'Bronlar',
    debtors: 'Qarzdorlar',
    archive: 'Arxiv',
    reports: 'Hisobotlar & Smenalar',
    bar: 'Bar & Ombor',
    relays: 'Chiroq & Rele',
    users: 'Xodimlar',
    vip: 'VIP Mijozlar',
    settings: 'Tariflar & Stollar',
    'receipt-settings': 'Chek & Printer',
    'my-billing': 'Obuna & To\'lov',
    clubs: 'Klublar (SaaS Boshqaruv)',
    'saas-plans': 'SaaS Obuna Tariflari',
    'saas-billing': 'To\'lovlar (SaaS)',
    'saas-leads': 'Arizalar (samr.uz)',
    'cashier-release': 'Kassir Ilova (Yangilash)',
  };
  document.getElementById('page-title').textContent = L(tabTitles[tab] || tab, ({
    tables: isAdmin ? 'Живой контроль' : 'Столы',
    'bar-pos': 'Бар',
    reservations: 'Брони',
    debtors: 'Должники',
    archive: 'Архив',
    reports: 'Отчёты и смены',
    bar: 'Бар и склад',
    relays: 'Свет и реле',
    users: 'Сотрудники',
    vip: 'VIP клиенты',
    settings: 'Тарифы и столы',
    'receipt-settings': 'Чек и принтер',
    'my-billing': 'Подписка и оплата',
    clubs: 'Клубы (SaaS управление)',
    'saas-plans': 'SaaS тарифы подписки',
    'saas-billing': 'Платежи (SaaS)',
    'saas-leads': 'Заявки (samr.uz)',
    'cashier-release': 'Кассовое приложение',
  }[tab] || tab));
  window._currentTab = tab;
  if (tab === 'reports') loadReports();
  if (tab === 'relays') loadRelaysTab();
  if (tab === 'reservations') loadReservations();
  if (tab === 'bar-pos') loadBarPos();
  if (tab === 'debtors') loadDebtors();
  if (tab === 'archive') loadArchive();
  if (tab === 'bar') loadBar();
  if (tab === 'users') loadUsers();
  if (tab === 'settings') loadSettings();
  if (tab === 'receipt-settings') loadReceiptSettingsTab();
  if (tab === 'my-billing') loadMyBilling();
  if (tab === 'clubs') loadClubs();
  if (tab === 'saas-plans') loadSaasPlans();
  if (tab === 'saas-billing') loadSaasBilling();
  if (tab === 'saas-leads') loadSaasLeads();
  if (tab === 'cashier-release') loadCashierRelease();
}

async function enterApp() {
  try {
    state.user = await api('/api/auth/me');
    const isSuper = state.user.role === 'superadmin';
    const isAdmin = state.user.role === 'admin';
    const isCashier = state.user.role === 'cashier';

    document.getElementById('login-screen').classList.add('hidden');
    document.getElementById('app-shell').classList.remove('hidden');
    document.getElementById('user-badge').textContent = isSuper ? 'SuperAdmin' : (isAdmin ? state.user.full_name : 'Kassir');
    document.getElementById('user-avatar').textContent = isSuper ? 'S' : (isAdmin ? 'A' : 'K');
    document.getElementById('sidebar-club-badge').textContent = isSuper ? 'SaaS Master' : `${state.user.club_name} (#${state.user.club_code})`;
    const lbl = document.getElementById('nav-tables-lbl');
    if (lbl) lbl.textContent = isAdmin ? 'Jonli nazorat' : 'Stollar';
    const mbnLbl = document.getElementById('mbn-tables-lbl');
    if (mbnLbl) mbnLbl.textContent = isAdmin ? 'Jonli nazorat' : 'Stollar';
    const pwdBtn = document.getElementById('btn-change-pwd');
    if (pwdBtn) pwdBtn.style.display = isCashier ? 'none' : '';
    const mbPwdBtn = document.getElementById('mb-change-pwd');
    if (mbPwdBtn) mbPwdBtn.style.display = isCashier ? 'none' : '';
    const logoutBtn = document.getElementById('logout-btn');
    if (logoutBtn) {
      logoutBtn.textContent = isCashier ? '🔒 Qulflash' : '🚪 Chiqish';
      logoutBtn.title = isCashier ? 'Ekranni PIN bilan qulflash' : 'Hisobdan chiqish';
    }
    const mbLogoutBtn = document.getElementById('mb-logout-btn');
    if (mbLogoutBtn) mbLogoutBtn.textContent = isCashier ? '🔒 Qulflash' : '🚪 Chiqish';
    const retSuperBtn = document.getElementById('btn-return-super');
    if (retSuperBtn) retSuperBtn.classList.toggle('hidden', !localStorage.getItem('bp_super_token') || isSuper);
    const mbRetSuperBtn = document.getElementById('mb-return-super');
    if (mbRetSuperBtn) mbRetSuperBtn.classList.toggle('hidden', !localStorage.getItem('bp_super_token') || isSuper);
    const subBanner = document.getElementById('sub-expiry-banner');
    if (subBanner) {
      const showWarn = isAdmin && (state.user.subscription_expired || (state.user.subscription_days_left !== null && state.user.subscription_days_left <= 5));
      subBanner.classList.toggle('hidden', !showWarn);
      if (showWarn) {
        document.getElementById('sub-expiry-text').textContent = state.user.subscription_expired
          ? L('⛔ Obuna muddati tugagan! Klub ishlashini tiklash uchun to‘lov qiling.', '⛔ Срок подписки истёк! Оплатите, чтобы возобновить работу клуба.')
          : L(`⚠️ Obuna muddati tugashiga ${state.user.subscription_days_left} kun qoldi! O‘z vaqtida uzaytiring.`, `⚠️ До конца подписки осталось ${state.user.subscription_days_left} дн.! Продлите вовремя.`);
      }
    }

    document.querySelectorAll('.superadmin-only').forEach((el) => {
      el.style.display = isSuper ? '' : 'none';
    });
    document.querySelectorAll('.club-only').forEach((el) => {
      el.style.display = isSuper ? 'none' : '';
    });
    document.querySelectorAll('.admin-only').forEach((el) => {
      el.style.display = isAdmin ? '' : 'none';
    });
    document.querySelectorAll('.cashier-only').forEach((el) => {
      el.style.display = isCashier ? '' : 'none';
    });

    updateUzbekDateSub();
    if (isSuper) {
      document.getElementById('user-shift-time').textContent = L('Platforma egasi', 'Владелец платформы');
      switchTab('clubs');
    } else if (isAdmin && state.user.subscription_expired) {
      document.getElementById('user-shift-time').textContent = L('Obuna muddati tugagan', 'Подписка истекла');
      switchTab('my-billing');
      showToast(L('Obuna muddati tugagan! Davom ettirish uchun to‘lov qiling.', 'Срок подписки истёк! Оплатите для продолжения.'));
    } else {
      switchTab('tables');
      await refreshAll();
    }
  } catch {
    logout();
  }
}

document.querySelectorAll('.nav-item[data-tab]').forEach((btn) => {
  btn.addEventListener('click', () => switchTab(btn.dataset.tab));
});

function updateUzbekDateSub() {
  const days = getLang() === 'ru'
    ? ['Воскресенье', 'Понедельник', 'Вторник', 'Среда', 'Четверг', 'Пятница', 'Суббота']
    : ['Yakshanba', 'Dushanba', 'Seshanba', 'Chorshanba', 'Payshanba', 'Juma', 'Shanba'];
  const months = getLang() === 'ru'
    ? ['января', 'февраля', 'марта', 'апреля', 'мая', 'июня', 'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря']
    : ['yanvar', 'fevral', 'mart', 'aprel', 'may', 'iyun', 'iyul', 'avgust', 'sentabr', 'oktabr', 'noyabr', 'dekabr'];
  const d = new Date();
  document.getElementById('live-date-sub').textContent = getLang() === 'ru'
    ? `${days[d.getDay()]}, ${d.getDate()} ${months[d.getMonth()]} · живой статус`
    : `${days[d.getDay()]}, ${d.getDate()}-${months[d.getMonth()]} · jonli holat`;
}

window.refreshActiveViewForLang = function () {
  if (!state.user) return;
  updateUzbekDateSub();
  const isSuper = state.user.role === 'superadmin';
  const isAdmin = state.user.role === 'admin';
  const isCashier = state.user.role === 'cashier';
  document.getElementById('user-badge').textContent = isSuper ? 'SuperAdmin' : (isAdmin ? state.user.full_name : L('Kassir', 'Кассир'));
  const lbl = document.getElementById('nav-tables-lbl');
  if (lbl) lbl.textContent = isAdmin ? L('Jonli nazorat', 'Живой контроль') : L('Stollar', 'Столы');
  const mbnLbl = document.getElementById('mbn-tables-lbl');
  if (mbnLbl) mbnLbl.textContent = isAdmin ? L('Jonli nazorat', 'Живой контроль') : L('Stollar', 'Столы');
  const logoutBtn = document.getElementById('logout-btn');
  if (logoutBtn) {
    logoutBtn.textContent = isCashier ? L('🔒 Qulflash', '🔒 Блокировка') : L('🚪 Chiqish', '🚪 Выйти');
    logoutBtn.title = isCashier ? L('Ekranni PIN bilan qulflash', 'Заблокировать экран ПИН-кодом') : L('Hisobdan chiqish', 'Выйти из аккаунта');
  }
  const mbLogoutBtn = document.getElementById('mb-logout-btn');
  if (mbLogoutBtn) mbLogoutBtn.textContent = isCashier ? L('🔒 Qulflash', '🔒 Блокировка') : L('🚪 Chiqish', '🚪 Выйти');
  if (isSuper) {
    document.getElementById('user-shift-time').textContent = L('Platforma egasi', 'Владелец платформы');
  } else if (typeof renderShiftStatus === 'function') {
    renderShiftStatus();
  }
  if (window._currentTab) switchTab(window._currentTab);
  if (typeof renderTables === 'function') renderTables();
};

function playAlertBeep() {
  try {
    const ctx = new (window.AudioContext || window.webkitAudioContext)();
    const osc = ctx.createOscillator();
    const gain = ctx.createGain();
    osc.type = 'sine';
    osc.frequency.setValueAtTime(880, ctx.currentTime);
    gain.gain.setValueAtTime(0.08, ctx.currentTime);
    gain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + 0.35);
    osc.connect(gain);
    gain.connect(ctx.destination);
    osc.start();
    osc.stop(ctx.currentTime + 0.35);
  } catch (_) {}
}
state.alertedSessions = new Set();

// Live ticks (wall-clock synced so background tabs / screen sleep never drift)
setInterval(() => {
  const delta = state.tablesLoadedAt ? Math.max(0, Math.floor((Date.now() - state.tablesLoadedAt) / 1000)) : 0;
  state.tables.forEach((t) => {
    if (t.active_session) {
      const s = t.active_session;
      const baseSec = s._base_elapsed !== undefined ? s._base_elapsed : s.elapsed_seconds;
      const baseAmt = s._base_amount !== undefined ? s._base_amount : s.live_table_amount;
      s._base_elapsed = baseSec;
      s._base_amount = baseAmt;
      s.elapsed_seconds = baseSec + delta;

      const el = document.getElementById(`timer-${t.id}`);
      if (el) el.textContent = fmtTimer(s.elapsed_seconds);

      const rate = isNightNow(t.tariff) ? t.tariff.night_rate : t.tariff.day_rate;
      const exactAmt = baseAmt + (delta / 3600) * rate;
      s.live_table_amount = Math.round(exactAmt / 100) * 100;
      s.estimated_total = s.live_table_amount + s.bar_amount;
      const priceEl = document.getElementById(`price-${t.id}`);
      if (priceEl) {
        if (priceEl.firstChild && priceEl.firstChild.nodeType === Node.TEXT_NODE) {
          priceEl.firstChild.nodeValue = `${fmtNum(s.estimated_total)} `;
        } else {
          priceEl.innerHTML = `${fmtNum(s.estimated_total)} <span>${L("so'm", "сум")}</span>`;
        }
      }

      if (s.mode === 'fixed_minutes' && s.target_minutes) {
        const elapsedMin = Math.floor(s.elapsed_seconds / 60);
        const targetMin = s.target_minutes;
        const pct = Math.min(100, Math.round((s.elapsed_seconds / (targetMin * 60)) * 100));
        const rem = Math.max(0, targetMin - elapsedMin);
        const pFill = document.getElementById(`pfill-${t.id}`);
        const pLbl = document.getElementById(`plbl-${t.id}`);
        const isDone = s.elapsed_seconds >= targetMin * 60;
        if (pFill) {
          pFill.style.width = `${pct}%`;
          if (isDone) pFill.style.background = 'var(--danger)';
        }
        if (pLbl) {
          pLbl.innerHTML = isDone
            ? `<span style="color:var(--danger);font-weight:700;">${L("Vaqt tugadi!", "Время вышло!")}</span><span>${L(`${elapsedMin} daq o'tdi`, `Прошло ${elapsedMin} мин`)}</span>`
            : `<span>${L(`${elapsedMin} daq o'tdi`, `Прошло ${elapsedMin} мин`)}</span><span>${L(`${rem} daq qoldi`, `Осталось ${rem} мин`)}</span>`;
        }
        if (isDone && !state.alertedSessions.has(s.id)) {
          state.alertedSessions.add(s.id);
          playAlertBeep();
          showToast(L(`⏰ ${t.name}: belgilangan ${targetMin} daqiqa tugadi!`, `⏰ ${t.name}: ${targetMin} мин истекли!`));
        }
      }
    }
  });
}, 1000);

let _isPolling = false;
setInterval(() => {
  if (_isPolling || document.hidden || state.busy || !state.token || !state.user || state.user.role === 'superadmin') return;
  _isPolling = true;
  Promise.allSettled([loadTables(), loadDebtSummary()]).finally(() => {
    _isPolling = false;
  });
}, 15000);
document.addEventListener('visibilitychange', () => {
  if (!document.hidden && state.token && state.user && state.user.role !== 'superadmin') {
    loadTables();
  }
});

window.addEventListener('offline', () => {
  if (typeof toast === 'function') toast(L('Internet aloqasi uzildi!', 'Нет подключения к интернету!'), 'error');
});
window.addEventListener('online', () => {
  if (typeof toast === 'function') toast(L('Internet qayta ulandi', 'Интернет восстановлен'), 'success');
  if (state.token && state.user && state.user.role !== 'superadmin') loadTables();
});

async function refreshAll() {
  const tasks = [loadTables(), loadShift(), loadBar(), loadDebtSummary(), loadReceiptConfig(), loadVipCustomers()];
  if (state.user && state.user.role === 'admin') {
    tasks.push(loadTariffs());
  }
  await Promise.all(tasks);
}
async function loadVipCustomers() {
  try {
    state.vipCustomers = await api('/api/vip');
    renderVipTable();
  } catch {
    state.vipCustomers = [];
  }
}
async function loadReceiptConfig() {
  try {
    state.receiptConfig = await api('/api/receipt-config');
  } catch {}
}

async function loadDebtSummary() {
  try {
    const unpaid = await api('/api/debtors?only_unpaid=true');
    state.debtSummary = {
      count: unpaid.length,
      total: unpaid.reduce((acc, d) => acc + d.total_debt, 0),
    };
    renderKpiRow();
  } catch {}
}

async function loadTables() {
  state.tables = await api('/api/tables');
  state.tablesLoadedAt = Date.now();
  renderTables();
}

function isNightNow(tariff) {
  const h = new Date().getHours();
  if (tariff.day_start_hour < tariff.night_start_hour) {
    return !(h >= tariff.day_start_hour && h < tariff.night_start_hour);
  }
  return !(h >= tariff.day_start_hour || h < tariff.night_start_hour);
}

function renderKpiRow() {
  const free = state.tables.filter((t) => t.status === 'free').length;
  const occ = state.tables.filter((t) => t.status === 'occupied').length;
  const res = state.tables.filter((t) => t.status === 'reserved').length;

  const s = state.currentShift;
  const rev = s ? s.total_revenue : 0;
  const cash = s ? s.cash_total : 0;
  const card = s ? s.card_total : 0;
  const totalPay = cash + card;
  const cashPct = totalPay > 0 ? Math.round((cash / totalPay) * 100) : 0;
  const cardPct = totalPay > 0 ? 100 - cashPct : 0;

  document.getElementById('tables-summary').innerHTML = `
    <div class="stat-card">
      <div class="stat-icon green"><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="5" width="18" height="14" rx="2"/><circle cx="8" cy="12" r="1.2"/><circle cx="16" cy="12" r="1.2"/></svg></div>
      <div>
        <div class="stat-label">${L("Band stollar", "Занятые столы")}</div>
        <div class="stat-value green">${occ} / ${state.tables.length}</div>
        <div class="stat-sub">${L(`${free} ta bo'sh`, `${free} свободно`)}</div>
      </div>
    </div>
    <div class="stat-card">
      <div class="stat-icon slate"><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="2" y="5" width="20" height="14" rx="2"/><path d="M2 10h20"/></svg></div>
      <div>
        <div class="stat-label">${L("Smena tushumi", "Выручка смены")}</div>
        <div class="stat-value">${fmtNum(rev)}</div>
        <div class="stat-sub">${L("so'm", "сум")}</div>
      </div>
    </div>
    <div class="stat-card">
      <div class="stat-icon slate"><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><circle cx="12" cy="12" r="9"/><path d="M12 3v18"/></svg></div>
      <div>
        <div class="stat-label">${L("Naqd / Karta", "Наличные / Карта")}</div>
        <div class="stat-value" style="font-size:16px;">${fmtNum(cash)} / ${fmtNum(card)}</div>
        <div class="stat-sub">${cashPct}% / ${cardPct}%</div>
      </div>
    </div>
    <div class="stat-card">
      <div class="stat-icon red"><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><path d="M14 2v6h6M8 13h8M8 17h5"/></svg></div>
      <div>
        <div class="stat-label">${L("Qarzdorlik", "Задолженность")}</div>
        <div class="stat-value red">${fmtNum(state.debtSummary.total)}</div>
        <div class="stat-sub">${L(`${state.debtSummary.count} ta qarzdor`, `${state.debtSummary.count} должн.`)}</div>
      </div>
    </div>
  `;

  document.getElementById('section-counts').innerHTML = `
    <span>${L(`${occ} o'yinda`, `${occ} в игре`)}</span>
    <span>${L(`${free} bo'sh`, `${free} свободно`)}</span>
  `;
}

function setFreeMode(tableId, mode) {
  state.freeTableMode[tableId] = mode;
  renderTables();
}

function ensureShiftOpenForAction() {
  if (state.user && state.user.role === 'cashier' && !state.currentShift) {
    showToast(L("Avval kassa smenasini oching!", "Сначала откройте кассовую смену!"));
    openShiftModal();
    return false;
  }
  return true;
}

async function quickStartTable(tableId) {
  if (!ensureShiftOpenForAction()) return;
  const t = state.tables.find((x) => x.id === tableId);
  if (!t || t.status !== 'free' || t._starting) return;
  t._starting = true;
  const modeVal = state.freeTableMode[tableId] || 'open';
  const isFixed = modeVal === 60;
  const prevStatus = t.status;
  const prevLight = t.light_on;
  const prevSession = t.active_session;
  // Optimistic UI: switch table to active immediately without waiting for network
  t.status = 'occupied';
  t.light_on = true;
  t.active_session = {
    id: 0,
    started_at: new Date().toISOString(),
    mode: isFixed ? 'fixed_minutes' : 'open',
    target_minutes: isFixed ? 60 : null,
    elapsed_seconds: 0,
    _base_elapsed: 0,
    elapsed_minutes: 0,
    live_table_amount: 0,
    bar_amount: 0,
    bar_orders: [],
    losses: [],
  };
  state.tablesLoadedAt = Date.now();
  renderTables();
  try {
    const res = await api(`/api/tables/${tableId}/start`, {
      method: 'POST',
      body: JSON.stringify({
        mode: isFixed ? 'fixed_minutes' : 'open',
        target_minutes: isFixed ? 60 : null,
      }),
    });
    if (t.active_session) t.active_session.id = res.session_id;
    t.light_on = res.light_on;
    showToast(L(`O'yin boshlandi! ${res.relay_message}`, `Игра началась! ${res.relay_message}`));
    loadTables();
    if (!state.currentShift) loadShift();
  } catch (err) {
    t.status = prevStatus;
    t.light_on = prevLight;
    t.active_session = prevSession;
    renderTables();
    showToast(err.message);
  } finally {
    t._starting = false;
  }
}

function openQuickNewGameModal() {
  const firstFree = state.tables.find((t) => t.status === 'free');
  if (!firstFree) return showToast(L("Hozircha bo'sh stol yo'q", "Пока нет свободных столов"));
  openStartModal(firstFree.id);
}

function renderTables() {
  renderKpiRow();
  const isAdmin = state.user && state.user.role === 'admin';
  const statusLabel = { free: L("Bo'sh", "Свободен"), occupied: L("O'yinda", "В игре") };

  const typeLabel = { russian: L('Rus biliardi', 'Русский бильярд'), pool: L('Pool', 'Пул'), snooker: L('Snuker', 'Снукер'), vip: 'VIP' };

  document.getElementById('tables-grid').innerHTML = state.tables.map((t) => {
    const s = t.active_session;
    const night = isNightNow(t.tariff);
    const tariffChip = night ? L('🌙 Tungi tarif', '🌙 Ночной тариф') : L('☀ Kunduzgi tarif', '☀ Дневной тариф');
    const selectedMode = state.freeTableMode[t.id] || 'open';

    let bodyHtml = '';
    let footerHtml = '';

    if (s) {
      const isFixed = s.mode === 'fixed_minutes' && s.target_minutes;
      const pct = isFixed ? Math.min(100, Math.round((s.elapsed_seconds / (s.target_minutes * 60)) * 100)) : 0;
      const rem = isFixed ? Math.max(0, s.target_minutes - s.elapsed_minutes) : 0;
      const expired = isFixed && s.elapsed_seconds >= s.target_minutes * 60;
      const barCount = s.bar_orders.reduce((acc, o) => acc + o.quantity, 0);

      bodyHtml = `
        <div class="card-meter">
          <div class="big-timer" id="timer-${t.id}">${fmtTimer(s.elapsed_seconds)}</div>
          <div class="card-amount" id="price-${t.id}">${fmtNum(s.estimated_total)} <span>${L("so'm", "сум")}</span></div>
        </div>
        ${isFixed ? `
          <div class="progress-wrap">
            <div class="progress-track"><div class="progress-fill" id="pfill-${t.id}" style="width:${pct}%;${expired ? 'background:var(--danger);' : ''}"></div></div>
            <div class="progress-labels" id="plbl-${t.id}">${expired ? `<span style="color:var(--danger);font-weight:700;">${L("Vaqt tugadi!", "Время вышло!")}</span><span>${L(`${s.elapsed_minutes} daq o'tdi`, `Прошло ${s.elapsed_minutes} мин`)}</span>` : `<span>${L(`${s.elapsed_minutes} daq o'tdi`, `Прошло ${s.elapsed_minutes} мин`)}</span><span>${L(`${rem} daq qoldi`, `Осталось ${rem} мин`)}</span>`}</div>
          </div>
        ` : ''}
        <div class="chips-row">
          <span class="info-chip">${tariffChip}</span>
          <span class="info-chip">${isFixed ? L(`${s.target_minutes} daqiqa`, `${s.target_minutes} мин`) : L('Ochiq vaqt', 'Открытое время')}</span>
          <span class="info-chip">${L("Bar", "Бар")}: ${barCount > 0 ? barCount : L("yo'q", "нет")}</span>
          ${(s.losses && s.losses.length) ? `<span class="info-chip" style="border-color:rgba(245,158,11,0.4);color:#fde68a;">🎱 ${s.losses.length} ${L("partiya", "парт.")}</span>` : ''}
        </div>
      `;
      footerHtml = isAdmin ? '' : `
        <div class="card-actions" style="position:relative;">
          <button class="btn btn-outline btn-sm" onclick="openLossesModal(${t.id})" title="${L('Yutqazganlar hisobi', 'Учёт проигравших')}">🎱 ${L('Partiya', 'Партия')}</button>
          <button class="btn btn-outline btn-sm" onclick="openBarOrderModal(${t.id})">🍸 ${L('Bar', 'Бар')}</button>
          <button class="btn btn-danger-soft btn-sm" onclick="openCheckoutModal(${t.id})">${L("✓ Yopish", "✓ Закрыть")}</button>
          <button class="btn btn-outline btn-sm card-more-btn" style="flex:0 0 38px;" onclick="toggleTableMenu(${t.id}, event)" title="${L('Boshqa amallar', 'Ещё')}">⋮</button>
          <div id="table-menu-${t.id}" class="card-more-menu hidden" style="position:absolute;right:0;bottom:60px;background:#0e1814;border:1px solid rgba(255,255,255,0.16);border-radius:10px;padding:6px;min-width:145px;z-index:30;box-shadow:0 12px 28px rgba(0,0,0,0.55);display:flex;flex-direction:column;gap:4px;">
            <button class="btn btn-outline btn-sm" style="height:36px;border-radius:8px;border:none;background:rgba(255,255,255,0.05);flex-direction:row;justify-content:flex-start;padding:0 12px;width:100%;" onclick="openTransferModal(${t.id})">⇄ ${L("Ko'chirish", "Перенос")}</button>
          </div>
        </div>
      `;
    } else {
      bodyHtml = `
        <div class="card-meter">
          <div class="big-timer">00:00:00</div>
          <div class="card-amount muted">0 <span>${L("so'm", "сум")}</span></div>
        </div>
        <div class="chips-row">
          <span class="info-chip">${L("Boshlashga tayyor", "Готов к игре")}</span>
          <span class="info-chip">${fmtNum(night ? t.tariff.night_rate : t.tariff.day_rate)}/${L("soat", "час")}</span>
        </div>
      `;
      footerHtml = isAdmin ? '' : `
        <div class="card-actions">
          <button class="mode-pill ${selectedMode === 'open' ? 'selected' : ''}" onclick="setFreeMode(${t.id}, 'open')">${L("Ochiq vaqt", "Открытое")}</button>
          <button class="mode-pill ${selectedMode === 60 ? 'selected' : ''}" onclick="setFreeMode(${t.id}, 60)">${L("60 daq", "60 мин")}</button>
          <button class="btn btn-primary btn-sm" onclick="quickStartTable(${t.id})">${L("▷ Boshlash", "▷ Старт")}</button>
        </div>
      `;
    }

    const cardStatus = s ? 'occupied' : 'free';
    return `
      <div class="billiard-card ${cardStatus}">
        <div class="table-hero">
          <div class="table-hero-top">
            <span class="hero-light-pill ${t.light_on ? 'on' : ''}"><span class="ldot"></span>${t.light_on ? L('Chiroq yoniq', 'Свет вкл.') : L("Chiroq o'chiq", 'Свет выкл.')}</span>
            <span class="badge badge-${cardStatus}">${statusLabel[cardStatus]}</span>
          </div>
          <div class="table-hero-bottom">
            <div class="table-title" style="text-shadow:0 2px 8px rgba(0,0,0,0.8);">${esc(t.name)}</div>
            <span class="table-type-tag">${typeLabel[t.table_type] || t.table_type}</span>
          </div>
        </div>
        ${bodyHtml}
        ${footerHtml}
      </div>
    `;
  }).join('');
}

// Modals helpers
function openModal(id) {
  document.getElementById('modal-backdrop').classList.remove('hidden');
  document.getElementById(id).classList.remove('hidden');
}
function closeAllModals() {
  document.getElementById('modal-backdrop').classList.add('hidden');
  document.querySelectorAll('.modal').forEach((m) => m.classList.add('hidden'));
}
document.getElementById('modal-backdrop').addEventListener('click', closeAllModals);

// Start Session (Cashier)
function openStartModal(tableId) {
  if (!ensureShiftOpenForAction()) return;
  const t = state.tables.find((x) => x.id === tableId);
  document.getElementById('start-table-id').value = tableId;
  document.getElementById('start-session-title').textContent = `${t.name} — O'yinni boshlash`;
  document.getElementById('start-notes').value = '';
  openModal('modal-start-session');
}
function toggleTargetMinutes() {
  const mode = document.getElementById('start-mode').value;
  document.getElementById('target-minutes-group').classList.toggle('hidden', mode !== 'fixed_minutes');
}
document.getElementById('start-session-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const tableId = document.getElementById('start-table-id').value;
  const mode = document.getElementById('start-mode').value;
  try {
    const res = await api(`/api/tables/${tableId}/start`, {
      method: 'POST',
      body: JSON.stringify({
        mode,
        target_minutes: mode === 'fixed_minutes' ? Number(document.getElementById('start-target-minutes').value) : null,
        notes: document.getElementById('start-notes').value || null,
      }),
    });
    closeAllModals();
    showToast(L(`O'yin boshlandi! ${res.relay_message}`, `Игра началась! ${res.relay_message}`));
    await Promise.all([loadTables(), !state.currentShift ? loadShift() : Promise.resolve()]);
  } catch (err) {
    showToast(err.message);
  }
});

function buildPosEntries(items) {
  const groups = new Map();
  const entries = [];
  items.forEach((item) => {
    const gName = (item.group_name || '').trim();
    if (!gName) {
      entries.push({ type: 'single', item });
    } else {
      if (!groups.has(gName)) {
        const entry = { type: 'group', groupName: gName, items: [], image_url: item.image_url };
        groups.set(gName, entry);
        entries.push(entry);
      }
      const grp = groups.get(gName);
      grp.items.push(item);
      if (!grp.image_url && item.image_url) grp.image_url = item.image_url;
    }
  });
  return entries.map((e) => {
    if (e.type === 'group' && e.items.length === 1) {
      return { type: 'single', item: e.items[0] };
    }
    return e;
  });
}

let pendingVariantAction = null;
function openVariantsModal(groupName, items, onPick) {
  pendingVariantAction = onPick;
  document.getElementById('variants-title').textContent = groupName;
  document.getElementById('variants-list').innerHTML = items.map((i) => `
    <button type="button" class="btn btn-outline" style="justify-content:space-between;padding:12px 14px;" onclick="pickVariant(${i.id})">
      <span><b>${esc(i.variant_label || i.name)}</b> <span style="color:var(--muted);font-size:12px;">(${i.stock_qty} ta)</span></span>
      <span style="color:var(--primary-bright);font-weight:700;">${fmt(i.price)}</span>
    </button>
  `).join('');
  document.getElementById('modal-backdrop').classList.remove('hidden');
  document.getElementById('modal-variants').classList.remove('hidden');
}
function closeVariantsModal() {
  document.getElementById('modal-variants').classList.add('hidden');
  if (document.getElementById('modal-bar-order').classList.contains('hidden')) {
    document.getElementById('modal-backdrop').classList.add('hidden');
  }
}
function pickVariant(itemId) {
  closeVariantsModal();
  if (pendingVariantAction) pendingVariantAction(itemId);
}

// Bar Order on Table (Cashier — 2-level Category -> Product + Search + Variants)
function openBarOrderModal(tableId) {
  const t = state.tables.find((x) => x.id === tableId);
  state.tableBarCategoryId = null;
  document.getElementById('bar-order-table-id').value = tableId;
  document.getElementById('bar-order-title').textContent = `${t.name} — Bar buyurtmasi`;
  const searchEl = document.getElementById('table-bar-search');
  if (searchEl) searchEl.value = '';
  renderTableBarPicker(tableId);
  renderCurrentTableBarOrders(t);
  openModal('modal-bar-order');
}
function renderTableBarPicker(tableId) {
  const header = document.getElementById('table-bar-header');
  const grid = document.getElementById('bar-picker-list');
  const q = (document.getElementById('table-bar-search')?.value || '').trim().toLowerCase();

  if (q) {
    header.innerHTML = `<h4>Qidiruv: "${esc(q)}"</h4>`;
    const matched = state.barItems.filter((i) => i.is_active && (`${i.name} ${i.group_name || ''}`).toLowerCase().includes(q));
    renderPosEntryCards(grid, buildPosEntries(matched), (id) => addBarItemToTable(tableId, id));
    return;
  }

function getCatIcon(name) {
  const n = (name || '').toLowerCase();
  if (n.includes('choy') || n.includes('kofe')) return '☕';
  if (n.includes('yegulik') || n.includes('gazak') || n.includes('sendvich')) return '🍔';
  if (n.includes('energetik')) return '⚡';
  if (n.includes('salqin') || n.includes('ichimlik')) return '🥤';
  return '🍹';
}
  if (state.tableBarCategoryId === null) {
    header.innerHTML = `<h4>Kategoriyalar</h4>`;
    grid.innerHTML = state.barCategories.map((c) => {
      const cnt = state.barItems.filter((i) => i.is_active && i.category_id === c.id).length;
      const icon = getCatIcon(c.name);
      return `
        <button type="button" class="pos-card" onclick="selectTableBarCategory(${tableId}, ${c.id})">
          ${c.image_url ? `<img class="pos-card-img" src="${esc(c.image_url)}" alt="" onerror="this.outerHTML='<div class=\\'pos-card-img\\'>${icon}</div>'" />` : `<div class="pos-card-img">${icon}</div>`}
          <div class="pos-card-body">
            <div class="pos-card-title">${esc(c.name)}</div>
            <div class="pos-card-muted">${cnt} ta mahsulot</div>
          </div>
        </button>
      `;
    }).join('');
  } else {
    const cat = state.barCategories.find((c) => c.id === state.tableBarCategoryId);
    header.innerHTML = `<button type="button" class="btn btn-outline btn-sm" onclick="selectTableBarCategory(${tableId}, null)">← Orqaga</button><h4>${esc(cat ? cat.name : '')}</h4>`;
    const items = state.barItems.filter((i) => i.is_active && i.category_id === state.tableBarCategoryId);
    renderPosEntryCards(grid, buildPosEntries(items), (id) => addBarItemToTable(tableId, id));
  }
}
function renderPosEntryCards(gridEl, entries, onAddFn) {
  if (!entries.length) {
    gridEl.innerHTML = `<p style="color:var(--muted);font-size:13px;">Mahsulot topilmadi</p>`;
    return;
  }
  gridEl._entries = entries;
  gridEl._onAdd = onAddFn;
  const isMobileBarGrid = gridEl.id === 'bar-pos-picker' && window.innerWidth <= 900;

  if (isMobileBarGrid) {
    gridEl.innerHTML = entries.map((e, idx) => {
      if (e.type === 'group') {
        const minP = Math.min(...e.items.map((x) => x.price));
        const totalStock = e.items.reduce((a, x) => a + (x.stock_qty || 0), 0);
        return `
          <div class="mbar-card ${totalStock <= 0 ? 'out-of-stock' : ''}">
            <div class="mbar-img-box" onclick="handlePosEntryClick(this.parentElement.parentElement, ${idx})">
              ${e.image_url ? `<img src="${esc(e.image_url)}" alt="" onerror="this.style.display='none'" />` : `<span class="mbar-img-placeholder">🍹</span>`}
              <span class="mbar-stock-pill ${totalStock <= 0 ? 'empty' : ''}">${totalStock > 0 ? `${totalStock} ${L('ta', 'шт')}` : L('Tugagan', 'Нет')}</span>
            </div>
            <div class="mbar-body">
              <div class="mbar-title">${esc(e.groupName)}</div>
              <div class="mbar-price">${fmt(minP)}+</div>
              <div class="mbar-action">
                <button type="button" class="mbar-add-btn" ${totalStock <= 0 ? 'disabled' : ''} onclick="handlePosEntryClick(this.closest('.pos-grid'), ${idx})">${totalStock > 0 ? L('+ Tanlash', '+ Выбрать') : L('Tugagan', 'Нет')}</button>
              </div>
            </div>
          </div>
        `;
      }
      const i = e.item;
      const cartItem = state.barCart.find((c) => c.bar_item_id === i.id);
      const qty = cartItem ? cartItem.quantity : 0;
      const out = i.stock_qty <= 0;
      const low = !out && i.low_stock;
      return `
        <div class="mbar-card ${qty > 0 ? 'in-cart' : ''} ${out ? 'out-of-stock' : ''}">
          <div class="mbar-img-box">
            ${i.image_url ? `<img src="${esc(i.image_url)}" alt="" onerror="this.style.display='none'" />` : `<span class="mbar-img-placeholder">🥤</span>`}
            <span class="mbar-stock-pill ${out ? 'empty' : (low ? 'low' : '')}">${out ? L('Tugagan', 'Нет') : (low ? `${L('Kam', 'Мало')}: ${i.stock_qty}` : `${i.stock_qty} ${L('ta', 'шт')}`)}</span>
          </div>
          <div class="mbar-body">
            <div class="mbar-title">${esc(i.name)}</div>
            <div class="mbar-price">${fmt(i.price)}</div>
            <div class="mbar-action">
              ${out
                ? `<button type="button" class="mbar-add-btn" disabled>${L('Tugagan', 'Нет')}</button>`
                : (qty > 0
                  ? `<div class="mbar-qty-bar">
                       <button type="button" class="mbar-qty-btn" onclick="decBarCart(${i.id})">−</button>
                       <span class="mbar-qty-val">${qty}</span>
                       <button type="button" class="mbar-qty-btn" onclick="addToBarCart(${i.id})">+</button>
                     </div>`
                  : `<button type="button" class="mbar-add-btn" onclick="addToBarCart(${i.id})">${L("+ Qo'shish", "+ Добавить")}</button>`
                )}
            </div>
          </div>
        </div>
      `;
    }).join('');
    return;
  }

  gridEl.innerHTML = entries.map((e, idx) => {
    if (e.type === 'group') {
      const minP = Math.min(...e.items.map((x) => x.price));
      return `
        <button type="button" class="pos-row-btn" onclick="handlePosEntryClick(this.parentElement, ${idx})">
          <div class="pos-row-left">
            ${e.image_url ? `<img class="pos-row-thumb" src="${esc(e.image_url)}" alt="" onerror="this.style.display='none'" />` : ''}
            <div style="min-width:0;">
              <div class="pos-row-title">${esc(e.groupName)}</div>
              <div class="pos-row-sub">${e.items.length} ${L('xil variant', 'вариант.')}</div>
            </div>
          </div>
          <div class="pos-row-right">
            <span class="pos-row-price">${fmt(minP)}+</span>
            <span class="pos-row-add">+</span>
          </div>
        </button>
      `;
    }
    const i = e.item;
    return `
      <button type="button" class="pos-row-btn" onclick="handlePosEntryClick(this.parentElement, ${idx})">
        <div class="pos-row-left">
          ${i.image_url ? `<img class="pos-row-thumb" src="${esc(i.image_url)}" alt="" onerror="this.style.display='none'" />` : ''}
          <div style="min-width:0;">
            <div class="pos-row-title">${esc(i.name)}</div>
            <div class="pos-row-sub">${i.stock_qty <= 0 ? `<span style="color:var(--danger);">${L('Tugagan', 'Нет')}</span>` : (i.low_stock ? `<span style="color:#f59e0b;font-weight:700;">⚠ ${L('Kam', 'Мало')}: ${i.stock_qty} ${L('ta', 'шт')}</span>` : `${i.stock_qty} ${L('ta', 'шт')}`)}</div>
          </div>
        </div>
        <div class="pos-row-right">
          <span class="pos-row-price">${fmt(i.price)}</span>
          <span class="pos-row-add">+</span>
        </div>
      </button>
    `;
  }).join('');
}
function handlePosEntryClick(gridEl, idx) {
  const entry = gridEl._entries[idx];
  const onAdd = gridEl._onAdd;
  if (!entry || !onAdd) return;
  if (entry.type === 'group') {
    openVariantsModal(entry.groupName, entry.items, onAdd);
  } else {
    onAdd(entry.item.id);
  }
}
function selectTableBarCategory(tableId, catId) {
  state.tableBarCategoryId = catId;
  renderTableBarPicker(tableId);
}
function renderCurrentTableBarOrders(table) {
  const orders = table.active_session ? table.active_session.bar_orders : [];
  const el = document.getElementById('current-table-bar-orders');
  if (!orders.length) {
    el.innerHTML = `<p style="color:var(--muted);font-size:13px;">Hozircha buyurtma yo'q</p>`;
    return;
  }
  const grouped = {};
  let totalBar = 0;
  orders.forEach((o) => {
    totalBar += o.total_price;
    if (!grouped[o.bar_item_id]) {
      grouped[o.bar_item_id] = { barItemId: o.bar_item_id, item_name: o.item_name, qty: 0, total: 0, lastOrderId: o.id };
    }
    grouped[o.bar_item_id].qty += o.quantity;
    grouped[o.bar_item_id].total += o.total_price;
    grouped[o.bar_item_id].lastOrderId = o.id;
  });
  el.innerHTML = Object.values(grouped).map((g) => `
    <div class="bar-order-row">
      <span><b>${esc(g.item_name)}</b></span>
      <span style="display:inline-flex;align-items:center;gap:8px;">
        <span class="qty-ctrl">
          <button type="button" class="qty-btn minus" onclick="removeBarOrder(${table.id}, ${g.lastOrderId}, 1)" title="${L('1 ta kamaytirish', 'Уменьшить на 1')}">−</button>
          <span class="qty-val">${g.qty}</span>
          <button type="button" class="qty-btn" onclick="addBarItemToTable(${table.id}, ${g.barItemId})" title="${L('1 ta qo‘shish', 'Добавить 1')}">+</button>
        </span>
        <b>${fmt(g.total)}</b>
      </span>
    </div>
  `).join('') + `
    <div style="border-top:1px solid var(--border);margin-top:10px;padding-top:10px;display:flex;justify-content:space-between;font-weight:800;font-size:14px;">
      <span>${L("Jami bar:", "Итого бар:")}</span>
      <span style="color:var(--primary-bright);">${fmt(totalBar)}</span>
    </div>
  `;
}
async function addBarItemToTable(tableId, itemId) {
  const t = state.tables.find((x) => x.id === tableId);
  const item = state.barItems.find((x) => x.id === itemId);
  if (!t || !t.active_session || !item) return;
  if (item.stock_qty <= 0) return showToast(L('Omborda qolmagan', 'Нет на складе'));

  // Optimistic instant UI update
  const tempId = -Date.now();
  const prevStock = item.stock_qty;
  item.stock_qty -= 1;
  t.active_session.bar_orders.push({
    id: tempId,
    bar_item_id: item.id,
    item_name: item.name,
    quantity: 1,
    unit_price: item.price,
    total_price: item.price,
  });
  t.active_session.bar_amount = (t.active_session.bar_amount || 0) + item.price;
  renderTableBarPicker(tableId);
  renderCurrentTableBarOrders(t);

  try {
    const res = await api(`/api/tables/${tableId}/bar-orders`, {
      method: 'POST',
      body: JSON.stringify({ bar_item_id: itemId, quantity: 1 }),
    });
    const tempOrder = t.active_session.bar_orders.find((o) => o.id === tempId);
    if (tempOrder && res && res.id) tempOrder.id = res.id;
    renderCurrentTableBarOrders(t);
    renderTables();
    showToast(L("Buyurtma qo'shildi", "Заказ добавлен"));
  } catch (err) {
    item.stock_qty = prevStock;
    t.active_session.bar_orders = t.active_session.bar_orders.filter((o) => o.id !== tempId);
    t.active_session.bar_amount = Math.max(0, (t.active_session.bar_amount || 0) - item.price);
    renderTableBarPicker(tableId);
    renderCurrentTableBarOrders(t);
    showToast(err.message);
  }
}
async function removeBarOrder(tableId, orderId, step = 0) {
  if (orderId < 0) return;
  const t = state.tables.find((x) => x.id === tableId);
  const order = t && t.active_session ? t.active_session.bar_orders.find((o) => o.id === orderId) : null;
  const item = order ? state.barItems.find((x) => x.id === order.bar_item_id) : null;

  // Optimistic instant UI update
  if (order && t && t.active_session) {
    if (step === 1 && order.quantity > 1) {
      order.quantity -= 1;
      order.total_price = order.unit_price * order.quantity;
      t.active_session.bar_amount = Math.max(0, (t.active_session.bar_amount || 0) - order.unit_price);
      if (item) item.stock_qty += 1;
    } else {
      t.active_session.bar_orders = t.active_session.bar_orders.filter((o) => o.id !== orderId);
      t.active_session.bar_amount = Math.max(0, (t.active_session.bar_amount || 0) - order.total_price);
      if (item) item.stock_qty += order.quantity;
    }
    renderTableBarPicker(tableId);
    renderCurrentTableBarOrders(t);
  }

  try {
    const qs = step ? `?step=${step}` : '';
    await api(`/api/tables/bar-orders/${orderId}${qs}`, { method: 'DELETE' });
    renderTables();
    if (step) showToast(L("1 ta olib tashlandi", "Убрано 1 шт."));
  } catch (err) {
    await Promise.all([loadTables(), loadBar()]);
    const updated = state.tables.find((x) => x.id === tableId);
    if (updated) {
      renderTableBarPicker(tableId);
      renderCurrentTableBarOrders(updated);
    }
    showToast(err.message);
  }
}

// Partiyalar (Yutqazgan o'sha partiyaning haqini to'laydi)
function calcLossSummary(losses) {
  if (!losses || !losses.length) return [];
  const byPlayer = {};
  losses.forEach((l, idx) => {
    if (!byPlayer[l.player]) {
      byPlayer[l.player] = { player: l.player, count: 0, amount: 0, parts: [] };
    }
    byPlayer[l.player].count += 1;
    byPlayer[l.player].amount += Number(l.amount || 0);
    byPlayer[l.player].parts.push(`#${idx + 1}`);
  });
  return Object.values(byPlayer).sort((a, b) => b.amount - a.amount || b.count - a.count);
}
function openLossesModal(tableId) {
  document.getElementById('losses-table-id').value = tableId;
  document.getElementById('loss-player-input').value = '';
  renderLossesModal(tableId);
  openModal('modal-table-losses');
}
function renderLossesModal(tableId) {
  const t = state.tables.find((x) => x.id === Number(tableId));
  if (!t || !t.active_session) return;
  const s = t.active_session;
  document.getElementById('losses-modal-title').textContent = L(`🎱 ${t.name} — Partiyalar hisobi`, `🎱 ${t.name} — Учёт партий`);
  const losses = s.losses || [];
  const tableAmt = Math.max(0, s.live_table_amount || 0);
  const barAmt = Math.max(0, s.bar_amount || 0);
  const recordedAmt = losses.reduce((a, l) => a + Number(l.amount || 0), 0);
  const currentPartAmt = Math.max(0, tableAmt - recordedAmt);
  const summary = calcLossSummary(losses);

  document.getElementById('losses-quick-players').innerHTML = summary.length
    ? summary.map((p) => `
        <button type="button" class="btn btn-outline btn-sm" onclick="quickAddLoss(${t.id}, '${esc(p.player)}')">
          +1 <b>${esc(p.player)}</b> <span class="badge badge-reserved" style="margin-left:4px;">${p.count}</span>
        </button>
      `).join('')
    : `<span style="font-size:12px;color:var(--muted);">${L("Yutqazgan o‘yinchining ismini yozing (masalan: Jamol)", "Введите имя проигравшего (напр.: Джамол)")}</span>`;

  document.getElementById('losses-split-box').innerHTML = `
    <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap;margin-bottom:8px;padding-bottom:8px;border-bottom:1px solid var(--border);font-size:12px;color:var(--muted);">
      <span>${L("Stol jami:", "Стол итого:")} <b style="color:var(--text);">${fmt(tableAmt)}</b> · ${L("Bar:", "Бар:")} <b style="color:var(--text);">${fmt(barAmt)}</b></span>
      <span>${L("Joriy partiya:", "Текущая партия:")} <b style="color:#fbbf24;">${fmt(currentPartAmt)}</b></span>
    </div>
    ${summary.length
      ? summary.map((p) => `
          <div class="checkout-row">
            <span><b>${esc(p.player)}</b> <span style="font-size:11.5px;color:var(--muted);">(${p.count}x: ${p.parts.join(', ')})</span></span>
            <b style="color:var(--primary-bright);">${fmt(p.amount)}</b>
          </div>
        `).join('')
      : `<div style="font-size:12.5px;color:var(--muted);">${L("Hali partiyalar kiritilmagan", "Партии пока не добавлены")}</div>`}
  `;

  document.getElementById('losses-history-list').innerHTML = losses.length
    ? losses.map((l, idx) => `
        <div style="display:flex;justify-content:space-between;align-items:center;padding:6px 8px;border-bottom:1px solid var(--border);font-size:12.5px;">
          <div>
            <b>#${idx + 1}</b> · <span style="color:var(--muted);">${l.from ? `${esc(l.from)} → ` : ''}${esc(l.at)}${l.minutes !== undefined ? ` (${l.minutes} ${L("daq", "мин")})` : ''}</span>
            — <b>${esc(l.player)}</b> ${L("yutqazdi", "проиграл")}
          </div>
          <div style="display:flex;align-items:center;gap:8px;">
            <b style="color:var(--primary-bright);">${fmt(l.amount || 0)}</b>
            <button type="button" class="btn btn-ghost btn-sm" style="color:var(--danger);padding:2px 6px;" onclick="removeTableLoss(${t.id}, ${idx})">✕</button>
          </div>
        </div>
      `).reverse().join('')
    : `<div style="font-size:12px;color:var(--muted);">${L("Tarix bo‘sh", "История пуста")}</div>`;
}
async function quickAddLoss(tableId, player) {
  try {
    const res = await api(`/api/tables/${tableId}/losses`, { method: 'POST', body: JSON.stringify({ player }) });
    const t = state.tables.find((x) => x.id === Number(tableId));
    if (t && t.active_session && res.losses) t.active_session.losses = res.losses;
    renderLossesModal(tableId);
    renderTables();
    showToast(L(`${player}: +1 yutqazdi`, `${player}: +1 проигрыш`));
  } catch (err) {
    showToast(err.message);
  }
}
async function removeTableLoss(tableId, idx) {
  try {
    const res = await api(`/api/tables/${tableId}/losses/${idx}`, { method: 'DELETE' });
    const t = state.tables.find((x) => x.id === Number(tableId));
    if (t && t.active_session && res.losses) t.active_session.losses = res.losses;
    renderLossesModal(tableId);
    renderTables();
  } catch (err) {
    showToast(err.message);
  }
}
document.getElementById('add-loss-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const tableId = Number(document.getElementById('losses-table-id').value);
  const player = document.getElementById('loss-player-input').value.trim();
  if (!player) return;
  document.getElementById('loss-player-input').value = '';
  await quickAddLoss(tableId, player);
});

// Checkout (Cashier)
function openCheckoutModal(tableId) {
  const t = state.tables.find((x) => x.id === tableId);
  const s = t.active_session;
  state.checkoutBase = s;
  document.getElementById('checkout-table-id').value = tableId;
  document.getElementById('checkout-title').textContent = L(`${t.name} — Hisob-kitob`, `${t.name} — Расчёт`);
  const vipSel = document.getElementById('checkout-vip-select');
  if (vipSel) {
    const activeVips = (state.vipCustomers || []).filter((v) => v.is_active);
    vipSel.innerHTML = `<option value="">${L('Oddiy mijoz (chegirmasiz)', 'Обычный клиент (без скидки)')}</option>` +
      activeVips.map((v) => `<option value="${v.id}">${esc(v.full_name)} · ${esc(v.phone)} (-${v.discount_percent}%)</option>`).join('');
    vipSel.value = '';
  }
  updateCheckoutVipPreview();
  document.getElementById('checkout-payment-method').value = 'cash';
  document.getElementById('checkout-debt-fields').classList.add('hidden');
  document.getElementById('checkout-debtor-name').value = '';
  document.getElementById('checkout-debtor-phone').value = '';
  openModal('modal-checkout');
}
function updateCheckoutVipPreview() {
  const s = state.checkoutBase;
  if (!s) return;
  const vipId = Number(document.getElementById('checkout-vip-select')?.value || 0);
  const vip = vipId ? (state.vipCustomers || []).find((v) => v.id === vipId) : null;
  const vipDiscount = vip ? Math.round(s.live_table_amount * (vip.discount_percent / 100)) : 0;
  const total = Math.max(0, s.live_table_amount + s.bar_amount - vipDiscount);
  const split = calcLossSummary(s.losses || []);
  const splitHtml = split.length
    ? `<div style="border-top:1px dashed var(--border);margin-top:8px;padding-top:8px;">
         <div style="font-size:11.5px;color:var(--muted);margin-bottom:4px;">${L(`🎱 Partiyalar bo‘yicha (${s.losses.length} partiya):`, `🎱 По партиям (${s.losses.length} парт.):`)}</div>
         ${split.map((p) => `<div class="checkout-row" style="font-size:12.5px;"><span>${esc(p.player)} (${p.parts.join(', ')}):</span><b>${fmt(p.amount)}</b></div>`).join('')}
       </div>`
    : '';
  document.getElementById('checkout-summary').innerHTML = `
    <div class="checkout-row"><span>${L("O'yin vaqti:", "Время игры:")}</span><span>${fmtDuration(s.elapsed_minutes)}</span></div>
    <div class="checkout-row"><span>${L("Stol haqi:", "За стол:")}</span><span>${fmt(s.live_table_amount)}</span></div>
    <div class="checkout-row"><span>${L("Bar buyurtmalari:", "Заказы бара:")}</span><span>${fmt(s.bar_amount)}</span></div>
    ${vip ? `<div class="checkout-row" style="color:var(--primary-bright);"><span>${L("VIP chegirma", "VIP скидка")} (${vip.discount_percent}%):</span><span>−${fmt(vipDiscount)}</span></div>` : ''}
    <div class="checkout-row total"><span>${L("Jami to'lov:", "Итого к оплате:")}</span><span>${fmt(total)}</span></div>
    ${splitHtml}
  `;
}
function toggleDebtFields() {
  const isDebt = document.getElementById('checkout-payment-method').value === 'debt';
  document.getElementById('checkout-debt-fields').classList.toggle('hidden', !isDebt);
  document.getElementById('checkout-debtor-name').required = isDebt;
  document.getElementById('checkout-debtor-phone').required = isDebt;
}
function cancelActiveSession() {
  const s = state.checkoutBase;
  const tableId = document.getElementById('checkout-table-id').value;
  const t = state.tables.find((x) => x.id === Number(tableId));
  const needsReason = s && s.elapsed_seconds > 120;

  document.getElementById('cancel-sess-title').textContent = L(`${t ? t.name : 'Stol'} — O'yinni bekor qilish`, `${t ? t.name : 'Стол'} — Отмена игры`);
  document.getElementById('cancel-sess-desc').textContent = needsReason
    ? L(`O'yin boshlanganiga 2 daqiqadan oshgan (${s.elapsed_minutes} daq). Bekor qilish uchun sabab (izoh) yozish majburiy.`, `С начала игры прошло более 2 минут (${s.elapsed_minutes} мин). Причина отмены обязательна.`)
    : L("O'yinni bekor qilsangiz hisob 0 so'm bo'ladi, bar mahsulotlari omborga qaytadi va chiroq o'chadi.", "При отмене игры счёт будет 0 сум, товары бара вернутся на склад, а свет выключится.");
  document.getElementById('cancel-reason-label').textContent = needsReason ? L('Sabab (izoh) — majburiy', 'Причина — обязательно') : L('Sabab (ixtiyoriy)', 'Причина (необяз.)');
  const inp = document.getElementById('cancel-reason-input');
  inp.value = '';
  inp.required = Boolean(needsReason);

  document.getElementById('modal-checkout').classList.add('hidden');
  openModal('modal-cancel-session');
}
function fillCancelReason(text) {
  document.getElementById('cancel-reason-input').value = text;
}
document.getElementById('cancel-session-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  if (state.busy) return;
  const tableId = document.getElementById('checkout-table-id').value;
  const s = state.checkoutBase;
  const reason = document.getElementById('cancel-reason-input').value.trim();
  if (s && s.elapsed_seconds > 120 && reason.length < 3) {
    return showToast("Sabab (izoh) kamida 3 ta harf bo'lishi shart!");
  }
  state.busy = true;
  try {
    const res = await api(`/api/tables/${tableId}/cancel`, {
      method: 'POST',
      body: JSON.stringify({ reason: reason || '2 daqiqa ichida bekor qilindi' }),
    });
    closeAllModals();
    showToast(`${res.table_name} o'yini bekor qilindi (${res.elapsed_minutes} daq)`);
    await Promise.all([loadTables(), loadBar()]);
  } catch (err) {
    showToast(err.message);
  } finally {
    state.busy = false;
  }
});

document.getElementById('checkout-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  if (state.busy) return;
  state.busy = true;
  const tableId = document.getElementById('checkout-table-id').value;
  const method = document.getElementById('checkout-payment-method').value;
  try {
    const res = await api(`/api/tables/${tableId}/stop`, {
      method: 'POST',
      body: JSON.stringify({
        payment_method: method,
        extra_discount: 0,
        vip_customer_id: Number(document.getElementById('checkout-vip-select')?.value || 0) || null,
        debtor_name: method === 'debt' ? document.getElementById('checkout-debtor-name').value.trim() : null,
        debtor_phone: method === 'debt' ? document.getElementById('checkout-debtor-phone').value.trim() : null,
      }),
    });
    closeAllModals();
    showToast(`${res.table_name} yopildi! ${method === 'debt' ? 'Qarzga yozildi: ' : 'Jami: '}${fmt(res.total_amount)}`);
    await Promise.all([loadTables(), loadShift(), loadDebtSummary()]);
    if (state.receiptConfig.auto_open) {
      showReceipt({
        id: res.session_id,
        title: res.table_name,
        started_at: res.started_at,
        ended_at: res.ended_at,
        duration_minutes: res.elapsed_minutes,
        table_amount: res.table_amount,
        bar_amount: res.bar_amount,
        bar_summary: res.bar_summary,
        bar_items: res.bar_items || [],
        discount_amount: res.discount_amount || 0,
        total_amount: res.total_amount,
        payment_method: res.payment_method,
        losses: res.losses || [],
      });
    }
  } catch (err) {
    showToast(err.message);
  } finally {
    state.busy = false;
  }
});

// Transfer (Cashier)
function toggleTableMenu(id, ev) {
  if (ev) ev.stopPropagation();
  document.querySelectorAll('.card-more-menu').forEach((m) => {
    if (m.id !== `table-menu-${id}`) m.classList.add('hidden');
  });
  const el = document.getElementById(`table-menu-${id}`);
  if (el) el.classList.toggle('hidden');
}
document.addEventListener('click', () => {
  document.querySelectorAll('.card-more-menu').forEach((m) => m.classList.add('hidden'));
});

function openTransferModal(tableId) {
  const others = state.tables.filter((t) => t.id !== tableId && t.status !== 'maintenance');
  if (!others.length) return showToast("Ko'chirish yoki birlashtirish uchun boshqa stol yo'q");
  document.getElementById('transfer-src-id').value = tableId;
  document.getElementById('transfer-dst-id').innerHTML = others.map((t) => {
    const lbl = t.status === 'occupied'
      ? `${t.name} (${L("Band — Birlashtirish", "Занят — Объединить")})`
      : `${t.name} (${L("Bo'sh — Ko'chirish", "Свободен — Перенос")})`;
    return `<option value="${t.id}" data-status="${t.status}">${lbl}</option>`;
  }).join('');
  openModal('modal-transfer');
}
document.getElementById('transfer-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const srcId = document.getElementById('transfer-src-id').value;
  const sel = document.getElementById('transfer-dst-id');
  const dstId = sel.value;
  const dstStatus = sel.options[sel.selectedIndex]?.dataset?.status || 'free';
  const endpoint = dstStatus === 'occupied' ? `/api/tables/${srcId}/merge` : `/api/tables/${srcId}/transfer`;
  try {
    await api(endpoint, { method: 'POST', body: JSON.stringify({ target_table_id: Number(dstId) }) });
    closeAllModals();
    showToast(dstStatus === 'occupied' ? L("Stollar hisobi birlashtirildi", "Счета столов объединены") : L("O'yin boshqa stolga ko'chirildi", "Игра перенесена"));
    await loadTables();
  } catch (err) {
    showToast(err.message);
  }
});

// Shift
function renderShiftStatus() {
  const pill = document.getElementById('shift-status-pill');
  const pillText = document.getElementById('shift-pill-text');
  const userShiftTime = document.getElementById('user-shift-time');
  if (state.currentShift) {
    pillText.textContent = L('Smena ochiq', 'Смена открыта');
    pill.classList.add('open');
    const dt = new Date(state.currentShift.opened_at);
    userShiftTime.textContent = L(
      `Smena: ${String(dt.getHours()).padStart(2, '0')}:${String(dt.getMinutes()).padStart(2, '0')} dan`,
      `Смена: с ${String(dt.getHours()).padStart(2, '0')}:${String(dt.getMinutes()).padStart(2, '0')}`
    );
  } else {
    pillText.textContent = L('Smena yopiq', 'Смена закрыта');
    pill.classList.remove('open');
    userShiftTime.textContent = L('Smena yopiq', 'Смена закрыта');
  }
}
async function loadShift() {
  const res = await api('/api/shifts/current');
  state.currentShift = res.shift;
  renderShiftStatus();
  renderKpiRow();
}
function openShiftModal() {
  if (!state.user || state.user.role === 'admin') return;
  const body = document.getElementById('shift-modal-body');
  if (state.currentShift) {
    const s = state.currentShift;
    const expList = (s.expenses || []).map((e) => `
      <div style="display:flex;justify-content:space-between;align-items:center;padding:5px 0;border-bottom:1px solid var(--border);font-size:12.5px;">
        <span>${esc(e.reason)}</span>
        <span><b style="color:var(--danger);">-${fmt(e.amount)}</b> <button type="button" class="btn btn-ghost btn-sm" style="padding:1px 6px;" onclick="deleteShiftExpense(${e.id})">✕</button></span>
      </div>
    `).join('') || `<div style="font-size:12px;color:var(--muted);">${L("Chiqimlar yo‘q", "Расходов нет")}</div>`;

    body.innerHTML = `
      <div class="checkout-box">
        <div class="checkout-row"><span>${L("Ochgan:", "Открыл:")}</span><span>${esc(s.opened_by)}</span></div>
        <div class="checkout-row"><span>${L("Boshlang'ich naqd:", "Начальная наличность:")}</span><span>${fmt(s.opening_cash)}</span></div>
        <div class="checkout-row"><span>${L("Naqd tushum:", "Наличная выручка:")}</span><span>${fmt(s.cash_total)}</span></div>
        <div class="checkout-row"><span>${L("Karta tushum:", "Выручка по карте:")}</span><span>${fmt(s.card_total)}</span></div>
        <div class="checkout-row"><span>${L("Kassa chiqimlari:", "Расходы кассы:")}</span><span style="color:var(--danger);">-${fmt(s.expenses_total || 0)}</span></div>
        <div class="checkout-row total"><span>${L("Kassadagi kutilayotgan naqd:", "Ожидаемая наличность:")}</span><span>${fmt(s.expected_cash)}</span></div>
      </div>
      <div style="margin:12px 0;padding:10px 12px;background:var(--surface-2);border:1px solid var(--border);border-radius:10px;">
        <div style="font-size:12px;font-weight:700;margin-bottom:6px;">${L("💸 Kassa chiqimi (xarajat) yozish", "💸 Записать расход из кассы")}</div>
        <div style="display:flex;gap:6px;margin-bottom:8px;">
          <input type="text" id="exp-reason" placeholder="${L("Sababi (choy, usta...)", "Причина (чай, мастер...)")}" style="flex:1;background:var(--surface);border:1px solid var(--border);color:var(--text);padding:7px 10px;border-radius:8px;font-size:12.5px;" />
          <input type="number" id="exp-amount" placeholder="${L("Summa", "Сумма")}" min="100" style="width:110px;background:var(--surface);border:1px solid var(--border);color:var(--text);padding:7px 10px;border-radius:8px;font-size:12.5px;" />
          <button type="button" class="btn btn-outline btn-sm" onclick="addShiftExpense()">${L("+ Chiqim", "+ Расход")}</button>
        </div>
        <div style="max-height:110px;overflow-y:auto;">${expList}</div>
      </div>
      <div class="form-group"><label>${L("Kassadagi haqiqiy naqd (so'm)", "Фактическая наличность в кассе (сум)")}</label><input type="number" id="close-shift-cash" value="${s.expected_cash}" /></div>
      <div class="modal-actions"><button class="btn btn-danger" onclick="closeCurrentShift()">${L("Smenani yopish (Z-Hisobot)", "Закрыть смену (Z-отчёт)")}</button></div>
    `;
  } else {
    body.innerHTML = `
      <div class="form-group"><label>${L("Boshlang'ich kassa naqd puli (so'm)", "Начальная наличность в кассе (сум)")}</label><input type="number" id="open-shift-cash" value="0" /></div>
      <div class="modal-actions"><button class="btn btn-primary" onclick="openNewShift()">${L("Smenani ochish", "Открыть смену")}</button></div>
    `;
  }
  openModal('modal-shift');
}
async function addShiftExpense() {
  const reason = document.getElementById('exp-reason').value.trim();
  const amount = Number(document.getElementById('exp-amount').value || 0);
  if (!reason || amount <= 0) return showToast(L('Sabab va summani kiriting', 'Укажите причину и сумму'));
  try {
    await api('/api/shifts/expenses', { method: 'POST', body: JSON.stringify({ reason, amount }) });
    await loadShift();
    openShiftModal();
    showToast(L('Kassa chiqimi yozildi', 'Расход кассы записан'));
  } catch (err) {
    showToast(err.message);
  }
}
async function deleteShiftExpense(id) {
  try {
    await api(`/api/shifts/expenses/${id}`, { method: 'DELETE' });
    await loadShift();
    openShiftModal();
  } catch (err) {
    showToast(err.message);
  }
}
document.getElementById('shift-status-pill').addEventListener('click', openShiftModal);
document.getElementById('nav-shift-btn').addEventListener('click', openShiftModal);
async function openNewShift() {
  await api('/api/shifts/open', { method: 'POST', body: JSON.stringify({ opening_cash: Number(document.getElementById('open-shift-cash').value || 0) }) });
  closeAllModals();
  showToast(L('Yangi kassa smenasi ochildi', 'Новая кассовая смена открыта'));
  await loadShift();
}
function showZReportReceipt(s) {
  const cfg = state.receiptConfig || {};
  const clubTitle = state.user && state.user.club_name ? state.user.club_name : 'SAMR Biliard';
  const clubCode = state.user && state.user.club_code ? `#${state.user.club_code}` : '';
  const loc = getLang() === 'ru' ? 'ru-RU' : 'uz-UZ';
  const diff = (s.closing_cash || 0) - (s.expected_cash || 0);
  const diffSign = diff > 0 ? '+' : '';
  const modalEl = document.getElementById('modal-receipt');
  modalEl.classList.toggle('paper-58', cfg.paper_width === '58mm');
  modalEl.style.maxWidth = cfg.paper_width === '58mm' ? '300px' : '380px';

  document.getElementById('receipt-content').innerHTML = `
    <div class="receipt-head">
      <div class="receipt-club">${esc(clubTitle)}</div>
      <div class="receipt-sub">${esc(clubCode)} · ${L("Z-HISOBOT (SMENA YOPILDI)", "Z-ОТЧЁТ (СМЕНА ЗАКРЫТА)")}</div>
    </div>
    <div class="receipt-row"><span>${L("Smena №:", "Смена №:")}</span><b>#${s.id}</b></div>
    <div class="receipt-row"><span>${L("Ochgan:", "Открыл:")}</span><span>${esc(s.opened_by)}</span></div>
    <div class="receipt-row"><span>${L("Yopgan:", "Закрыл:")}</span><span>${esc(s.closed_by || '')}</span></div>
    <div class="receipt-row"><span>${L("Ochilgan:", "Открыта:")}</span><span>${new Date(s.opened_at).toLocaleString(loc)}</span></div>
    <div class="receipt-row"><span>${L("Yopilgan:", "Закрыта:")}</span><span>${s.closed_at ? new Date(s.closed_at).toLocaleString(loc) : ''}</span></div>
    <div class="receipt-divider"></div>
    <div class="receipt-row"><span>${L("O'yinlar soni:", "Кол-во игр:")}</span><b>${s.sessions_count}</b></div>
    <div class="receipt-row"><span>${L("Stol tushumi:", "Выручка столов:")}</span><span>${fmt(s.table_revenue)}</span></div>
    <div class="receipt-row"><span>${L("Bar tushumi:", "Выручка бара:")}</span><span>${fmt(s.bar_revenue)}</span></div>
    <div class="receipt-row"><span>${L("Jami tushum:", "Общая выручка:")}</span><b>${fmt(s.total_revenue)}</b></div>
    <div class="receipt-divider"></div>
    <div class="receipt-row"><span>${L("Boshlang'ich naqd:", "Начальная нал.:")}</span><span>${fmt(s.opening_cash)}</span></div>
    <div class="receipt-row"><span>${L("Naqd tushum:", "Нал. выручка:")}</span><span>${fmt(s.cash_total)}</span></div>
    <div class="receipt-row"><span>${L("Karta / Click:", "Карта / Click:")}</span><span>${fmt(s.card_total)}</span></div>
    <div class="receipt-row"><span>${L("Kassa chiqimlari:", "Расходы кассы:")}</span><span>-${fmt(s.expenses_total || 0)}</span></div>
    <div class="receipt-divider"></div>
    <div class="receipt-row"><span>${L("Kutilayotgan naqd:", "Ожидаемая нал.:")}</span><span>${fmt(s.expected_cash)}</span></div>
    <div class="receipt-row"><span>${L("Haqiqiy naqd:", "Фактическая нал.:")}</span><b>${fmt(s.closing_cash || 0)}</b></div>
    <div class="receipt-total"><span>${L("KASSA FARQI:", "РАЗНИЦА КАССЫ:")}</span><span>${diffSign}${fmt(diff)}</span></div>
    <div class="receipt-foot">
      <div>${cfg.paper_width || '80mm'} · <b>SAMR Biliard</b> · samr.uz</div>
      <img src="https://api.qrserver.com/v1/create-qr-code/?size=84x84&data=https://samr.uz" alt="samr.uz" style="width:72px;height:72px;margin:8px auto 0;display:block;border-radius:4px;" />
    </div>
  `;
  openModal('modal-receipt');
}
async function closeCurrentShift() {
  try {
    const summary = await api('/api/shifts/close', { method: 'POST', body: JSON.stringify({ closing_cash: Number(document.getElementById('close-shift-cash').value || 0) }) });
    closeAllModals();
    showToast(L('Smena muvaffaqiyatli yopildi', 'Смена успешно закрыта'));
    await loadShift();
    showZReportReceipt(summary);
  } catch (err) {
    showToast(err.message);
  }
}

// Bar POS (Cashier)
async function loadBarPos() {
  await loadBar();
  renderBarPosPicker();
  renderBarCart();
}
function renderBarPosPicker() {
  const header = document.getElementById('bar-pos-header');
  const grid = document.getElementById('bar-pos-picker');
  const q = (document.getElementById('bar-pos-search')?.value || '').trim().toLowerCase();
  const activeItems = state.barItems.filter((i) => i.is_active);
  const isMobile = window.innerWidth <= 640;

  // Desktop: crisp 2-level Category Cards -> Products (unless searching)
  if (!isMobile) {
    if (q) {
      header.innerHTML = `<h4 style="margin:0;">${L('Qidiruv:', 'Поиск:')} "${esc(q)}"</h4>`;
      const matched = activeItems.filter((i) => (`${i.name} ${i.group_name || ''} ${i.barcode || ''}`).toLowerCase().includes(q));
      renderPosEntryCards(grid, buildPosEntries(matched), addToBarCart);
      return;
    }
    if (state.selectedPosCategoryId === null) {
      header.innerHTML = `<h4 style="margin:0;">${L('Kategoriyalar', 'Категории')}</h4>`;
      grid.innerHTML = state.barCategories.map((c) => {
        const cnt = activeItems.filter((i) => i.category_id === c.id).length;
        const n = (c.name || '').toLowerCase();
        const icon = n.includes('choy') || n.includes('kofe') ? '☕' : (n.includes('yegulik') || n.includes('gazak') || n.includes('sendvich') ? '🍔' : (n.includes('energetik') ? '⚡' : '🥤'));
        return `
          <button type="button" class="pos-card" onclick="setPosCategory(${c.id})">
            ${c.image_url ? `<img class="pos-card-img" src="${esc(c.image_url)}" alt="" onerror="this.outerHTML='<div class=\\'pos-card-img\\'>${icon}</div>'" />` : `<div class="pos-card-img">${icon}</div>`}
            <div class="pos-card-body">
              <div class="pos-card-title">${esc(c.name)}</div>
              <div class="pos-card-muted">${cnt} ${L('ta mahsulot', 'товар.')}</div>
            </div>
          </button>
        `;
      }).join('');
      return;
    }
    const cat = state.barCategories.find((c) => c.id === state.selectedPosCategoryId);
    header.innerHTML = `<button type="button" class="btn btn-outline btn-sm" onclick="setPosCategory(null)">← ${L('Orqaga', 'Назад')}</button><h4 style="margin:0;">${esc(cat ? cat.name : '')}</h4>`;
    const items = activeItems.filter((i) => i.category_id === state.selectedPosCategoryId);
    renderPosEntryCards(grid, buildPosEntries(items), addToBarCart);
    return;
  }

  // Mobile: horizontal category pills + 2-column product grid
  header.innerHTML = `<button type="button" class="mode-pill ${state.selectedPosCategoryId === null && !q ? 'selected' : ''}" onclick="setPosCategory(null)">${L('Barchasi', 'Все')} (${activeItems.length})</button>` +
    state.barCategories.map((c) => {
      const cnt = activeItems.filter((i) => i.category_id === c.id).length;
      return `<button type="button" class="mode-pill ${state.selectedPosCategoryId === c.id && !q ? 'selected' : ''}" onclick="setPosCategory(${c.id})">${esc(c.name)} (${cnt})</button>`;
    }).join('');

  let filtered = activeItems;
  if (q) {
    filtered = activeItems.filter((i) => (`${i.name} ${i.group_name || ''} ${i.barcode || ''}`).toLowerCase().includes(q));
  } else if (state.selectedPosCategoryId !== null) {
    filtered = activeItems.filter((i) => i.category_id === state.selectedPosCategoryId);
  }
  renderPosEntryCards(grid, buildPosEntries(filtered), addToBarCart);
}
function setPosCategory(catId) {
  state.selectedPosCategoryId = catId;
  renderBarPosPicker();
}
function handleBarSearchKey(e) {
  if (e.key !== 'Enter') return;
  const input = document.getElementById('bar-pos-search');
  const raw = (input?.value || '').trim();
  if (!raw) return;
  const q = raw.toLowerCase();
  const activeItems = state.barItems.filter((i) => i.is_active);
  const byBarcode = activeItems.find((i) => (i.barcode || '').trim().toLowerCase() === q);
  const match = byBarcode || (() => {
    const list = activeItems.filter((i) => (`${i.name} ${i.group_name || ''} ${i.barcode || ''}`).toLowerCase().includes(q));
    return list.length === 1 ? list[0] : null;
  })();
  if (match) {
    e.preventDefault();
    addToBarCart(match.id);
    if (input) input.value = '';
    renderBarPosPicker();
    showToast(`${match.name} savatga qo'shildi`);
  }
}
function addToBarCart(itemId) {
  const item = state.barItems.find((x) => x.id === itemId);
  if (!item || item.stock_qty <= 0) return showToast(L('Omborda qolmagan', 'Нет на складе'));
  const existing = state.barCart.find((c) => c.bar_item_id === itemId);
  if (existing) {
    if (existing.quantity >= item.stock_qty) return showToast(L('Omborda yetarli emas', 'Недостаточно на складе'));
    existing.quantity += 1;
  } else {
    state.barCart.push({ bar_item_id: item.id, name: item.name, price: item.price, quantity: 1 });
  }
  renderBarCart();
  if (window.innerWidth <= 900) renderBarPosPicker();
}
function decBarCart(itemId) {
  const existing = state.barCart.find((c) => c.bar_item_id === itemId);
  if (!existing) return;
  if (existing.quantity > 1) {
    existing.quantity -= 1;
  } else {
    state.barCart = state.barCart.filter((c) => c.bar_item_id !== itemId);
  }
  renderBarCart();
  if (window.innerWidth <= 900) renderBarPosPicker();
}
function removeFromBarCart(itemId) {
  state.barCart = state.barCart.filter((c) => c.bar_item_id !== itemId);
  renderBarCart();
  if (window.innerWidth <= 900) renderBarPosPicker();
}
function clearBarCart() {
  state.barCart = [];
  renderBarCart();
  closeBarCartSheet();
  if (window.innerWidth <= 900) renderBarPosPicker();
}
function openBarCartSheet() {
  if (!state.barCart.length) return;
  hideBarSheetPayments();
  document.getElementById('bar-cart-sheet-backdrop')?.classList.remove('hidden');
  document.getElementById('bar-cart-sheet')?.classList.remove('hidden');
}
function closeBarCartSheet() {
  document.getElementById('bar-cart-sheet-backdrop')?.classList.add('hidden');
  document.getElementById('bar-cart-sheet')?.classList.add('hidden');
}
function showBarSheetPayments() {
  if (!state.barCart.length) return;
  document.getElementById('bar-sheet-proceed-btn')?.classList.add('hidden');
  document.getElementById('bar-sheet-pay-step')?.classList.remove('hidden');
}
function hideBarSheetPayments() {
  document.getElementById('bar-sheet-proceed-btn')?.classList.remove('hidden');
  document.getElementById('bar-sheet-pay-step')?.classList.add('hidden');
}
function renderBarCart() {
  const el = document.getElementById('bar-pos-cart');
  const sheetEl = document.getElementById('bar-sheet-items');
  const fab = document.getElementById('bar-mobile-fab');
  const titleEl = document.getElementById('bmsc-title');
  const subEl = document.getElementById('bmsc-sub');
  const openBtn = document.getElementById('bmsc-open-btn');

  if (!state.barCart.length) {
    el.innerHTML = `<p style="color:var(--muted);font-size:13px;">${L("Savat bo'sh — mahsulot tanlang", "Корзина пуста — выберите товар")}</p>`;
    if (sheetEl) sheetEl.innerHTML = '';
    document.getElementById('bar-pos-total').textContent = fmt(0);
    const sheetTotal = document.getElementById('bar-sheet-total');
    if (sheetTotal) sheetTotal.textContent = fmt(0);
    if (fab) fab.classList.add('empty');
    if (titleEl) titleEl.textContent = L("Savat bo'sh", "Корзина пуста");
    if (subEl) subEl.textContent = L("Mahsulot tanlang", "Выберите товар");
    if (openBtn) openBtn.classList.add('hidden');
    closeBarCartSheet();
    return;
  }

  let total = 0;
  let qtySum = 0;
  const rowsHtml = state.barCart.map((c) => {
    total += c.price * c.quantity;
    qtySum += c.quantity;
    return `
      <div class="bar-order-row">
        <div style="min-width:0;">
          <div><b>${esc(c.name)}</b></div>
          <div style="font-size:11px;color:var(--muted);">${fmt(c.price)} × ${c.quantity}</div>
        </div>
        <span style="display:inline-flex;align-items:center;gap:6px;">
          <span class="qty-ctrl">
            <button type="button" class="qty-btn minus" onclick="decBarCart(${c.bar_item_id})">−</button>
            <span class="qty-val">${c.quantity}</span>
            <button type="button" class="qty-btn" onclick="addToBarCart(${c.bar_item_id})">+</button>
          </span>
          <b>${fmt(c.price * c.quantity)}</b>
          <button type="button" class="btn btn-ghost btn-sm" onclick="removeFromBarCart(${c.bar_item_id})" title="${L("O'chirish", "Удалить")}">✕</button>
        </span>
      </div>
    `;
  }).join('');
  el.innerHTML = rowsHtml;
  if (sheetEl) sheetEl.innerHTML = rowsHtml;
  document.getElementById('bar-pos-total').textContent = fmt(total);
  const sheetTotal = document.getElementById('bar-sheet-total');
  if (sheetTotal) sheetTotal.textContent = fmt(total);
  if (fab) fab.classList.remove('empty');
  if (titleEl) titleEl.textContent = `${qtySum} ${L('ta mahsulot', 'товар.')}`;
  if (subEl) subEl.textContent = fmt(total);
  if (openBtn) openBtn.classList.remove('hidden');
}
function setBarPosPayment(method) {
  document.getElementById('bar-pos-payment').value = method;
  document.querySelectorAll('#bar-pay-pills .mode-pill, #bar-sheet-pay-pills .mode-pill').forEach((b) => {
    b.classList.toggle('selected', b.dataset.pay === method);
  });
  toggleBarPosDebt();
}
function toggleBarPosDebt() {
  const isDebt = document.getElementById('bar-pos-payment').value === 'debt';
  document.getElementById('bar-pos-debt-fields').classList.toggle('hidden', !isDebt);
  document.getElementById('bar-sheet-debt-fields')?.classList.toggle('hidden', !isDebt);
}
let _lastIsMobileBar = window.innerWidth <= 900;
window.addEventListener('resize', () => {
  const nowMobile = window.innerWidth <= 900;
  if (nowMobile !== _lastIsMobileBar) {
    _lastIsMobileBar = nowMobile;
    if (document.getElementById('tab-bar-pos')?.classList.contains('active')) {
      renderBarPosPicker();
    }
  }
});
async function submitBarPosSale() {
  if (!ensureShiftOpenForAction()) return;
  if (state.busy) return;
  if (!state.barCart.length) return showToast(L("Savat bo'sh", "Корзина пуста"));
  state.busy = true;
  const method = document.getElementById('bar-pos-payment').value;
  try {
    const res = await api('/api/bar/sell', {
      method: 'POST',
      body: JSON.stringify({
        items: state.barCart.map((c) => ({ bar_item_id: c.bar_item_id, quantity: c.quantity })),
        payment_method: method,
        debtor_name: method === 'debt' ? document.getElementById('bar-pos-debtor-name').value.trim() : null,
        debtor_phone: method === 'debt' ? document.getElementById('bar-pos-debtor-phone').value.trim() : null,
      }),
    });
    state.barCart = [];
    document.getElementById('bar-pos-debtor-name').value = '';
    document.getElementById('bar-pos-debtor-phone').value = '';
    const sn = document.getElementById('bar-sheet-debtor-name'); if (sn) sn.value = '';
    const sp = document.getElementById('bar-sheet-debtor-phone'); if (sp) sp.value = '';
    closeBarCartSheet();
    await Promise.all([loadBarPos(), loadShift(), loadDebtSummary()]);
    showToast(`Sotildi: ${fmt(res.total_amount)}`);
    if (state.receiptConfig.auto_open) {
      showReceipt({
        id: `B-${res.id}`,
        title: 'Bar savdosi',
        ended_at: new Date().toISOString(),
        bar_amount: res.total_amount,
        bar_summary: res.items_summary,
        bar_items: res.bar_items || [],
        discount_amount: res.discount_amount || 0,
        total_amount: res.total_amount,
        payment_method: method,
      });
    }
  } catch (err) {
    showToast(err.message);
  } finally {
    state.busy = false;
  }
}

// Debtors (Cashier & Admin)
async function loadDebtors(q = '') {
  const rows = await api('/api/debtors' + (q ? `?q=${encodeURIComponent(q)}` : ''));
  const unpaid = rows.filter((d) => d.total_debt > 0);
  const totalDebt = unpaid.reduce((acc, d) => acc + d.total_debt, 0);
  document.getElementById('debtors-summary').innerHTML =
    `${L("Faol qarzdorlar:", "Активные должники:")} <b style="color:var(--text);">${unpaid.length}</b> · ${L("Jami qarz:", "Общий долг:")} <b style="color:var(--danger);">${fmt(totalDebt)}</b>`;

  const sorted = [...rows].sort((a, b) => (b.total_debt > 0) - (a.total_debt > 0));
  document.getElementById('debtors-tbody').innerHTML = sorted.length ? sorted.map((d) => `
    <tr>
      <td><b>${esc(d.full_name)}</b></td>
      <td>${esc(d.phone)}</td>
      <td style="color:${d.total_debt > 0 ? 'var(--danger)' : 'var(--primary)'}"><b>${fmt(d.total_debt)}</b></td>
      <td>${esc(d.notes || '—')}</td>
      <td>${d.total_debt <= 0 ? L('Yopilgan', 'Закрыт') : L('Qarzdor', 'Должник')}</td>
      <td>
        ${d.total_debt > 0 ? `<button class="btn btn-primary btn-sm" onclick="openPayDebtModal(${d.id}, '${esc(d.full_name)}', ${d.total_debt})">${L("To'lash", "Оплатить")}</button>` : ''}
      </td>
    </tr>
  `).join('') : `<tr><td colspan="6" style="text-align:center;padding:24px;color:var(--muted);">${L("Qarzdorlar yo'q", "Должников нет")}</td></tr>`;

  const mobileDebtors = document.getElementById('debtors-mobile-list');
  if (mobileDebtors) {
    mobileDebtors.innerHTML = sorted.length ? sorted.map((d) => `
      <div class="m-entity-card">
        <div class="m-entity-head">
          <div>
            <div class="m-entity-title">${esc(d.full_name)}</div>
            <div style="font-size:12px;color:var(--muted);margin-top:2px;">${esc(d.phone)}</div>
          </div>
          <div style="font-size:14.5px;font-weight:800;color:${d.total_debt > 0 ? 'var(--danger)' : 'var(--primary-bright)'};">${fmt(d.total_debt)}</div>
        </div>
        ${d.notes ? `<div style="font-size:12px;color:var(--muted);">${esc(d.notes)}</div>` : ''}
        ${d.total_debt > 0 ? `<div class="m-entity-actions"><button class="btn btn-primary btn-sm" onclick="openPayDebtModal(${d.id}, '${esc(d.full_name)}', ${d.total_debt})">${L("To'lash", "Оплатить")}</button></div>` : ''}
      </div>
    `).join('') : `<div class="m-entity-card" style="text-align:center;padding:20px;color:var(--muted);font-size:13px;">${L("Qarzdorlar yo'q", "Должников нет")}</div>`;
  }
}
let debtorSearchTimer = null;
document.getElementById('debtor-search').addEventListener('input', (e) => {
  clearTimeout(debtorSearchTimer);
  const val = e.target.value;
  debtorSearchTimer = setTimeout(() => loadDebtors(val), 250);
});
document.getElementById('add-debtor-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  try {
    await api('/api/debtors', {
      method: 'POST',
      body: JSON.stringify({
        full_name: document.getElementById('debtor-name').value.trim(),
        phone: document.getElementById('debtor-phone').value.trim(),
        amount: Number(document.getElementById('debtor-amount').value),
        notes: document.getElementById('debtor-notes').value || null,
      }),
    });
    closeAllModals();
    await Promise.all([loadDebtors(), loadDebtSummary()]);
    showToast('Qarz yozildi');
  } catch (err) {
    showToast(err.message);
  }
});
function openPayDebtModal(id, name, remaining) {
  if (!ensureShiftOpenForAction()) return;
  document.getElementById('pay-debtor-id').value = id;
  document.getElementById('pay-debt-title').textContent = `${name} — Qarz to'lovi`;
  document.getElementById('pay-debt-amount').value = remaining;
  openModal('modal-pay-debt');
}
document.getElementById('pay-debt-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const id = document.getElementById('pay-debtor-id').value;
  try {
    const res = await api(`/api/debtors/${id}/pay`, {
      method: 'POST',
      body: JSON.stringify({
        amount: Number(document.getElementById('pay-debt-amount').value),
        payment_method: document.getElementById('pay-debt-method').value,
      }),
    });
    closeAllModals();
    await Promise.all([loadDebtors(), loadDebtSummary(), loadShift()]);
    showToast(`To'lov qabul qilindi! Qoldiq: ${fmt(res.remaining_debt)}`);
  } catch (err) {
    showToast(err.message);
  }
});

// Reservations (Cashier — simple schedule table, independent from games)
async function loadReservations() {
  const rows = await api('/api/reservations');
  const loc = getLang() === 'ru' ? 'ru-RU' : 'uz-UZ';
  const statusMap = {
    confirmed: `<span class="badge badge-reserved">${L('Kutilmoqda', 'Ожидает')}</span>`,
    seated: `<span class="badge badge-occupied">${L('Keldi', 'Пришёл')}</span>`,
    cancelled: `<span class="badge badge-free">${L('Bekor qilindi', 'Отменена')}</span>`,
    no_show: `<span class="badge badge-free">${L('Kelmadi', 'Не пришёл')}</span>`,
  };
  document.getElementById('reservations-tbody').innerHTML = rows.length ? rows.map((r) => `
    <tr>
      <td><b>${esc(r.table_name)}</b></td>
      <td>${esc(r.customer_name)}</td>
      <td>${esc(r.phone)}</td>
      <td class="nowrap">${new Date(r.reserved_for).toLocaleString(loc)}</td>
      <td>${r.duration_minutes} ${L('daq', 'мин')}</td>
      <td class="nowrap">${fmt(r.prepayment)}</td>
      <td>${statusMap[r.status] || r.status}</td>
      <td class="nowrap">
        ${r.status === 'confirmed' ? `
          <button class="btn btn-primary btn-sm" onclick="setResStatus(${r.id}, 'seated')">${L('Keldi', 'Пришёл')}</button>
          <button class="btn btn-danger-soft btn-sm" onclick="setResStatus(${r.id}, 'cancelled')">${L('Bekor', 'Отмена')}</button>
        ` : ''}
      </td>
    </tr>
  `).join('') : `<tr><td colspan="8" style="text-align:center;padding:24px;color:var(--muted);">${L("Bronlar yo'q", "Броней нет")}</td></tr>`;
  const mobileRes = document.getElementById('reservations-mobile-list');
  if (mobileRes) {
    mobileRes.innerHTML = rows.length ? rows.map((r) => `
      <div class="m-entity-card">
        <div class="m-entity-head">
          <div>
            <div class="m-entity-title">${esc(r.table_name)} · ${esc(r.customer_name)}</div>
            <div style="font-size:12px;color:var(--muted);margin-top:2px;">${esc(r.phone)} · ${new Date(r.reserved_for).toLocaleString(loc)}</div>
          </div>
          ${statusMap[r.status] || r.status}
        </div>
        ${r.status === 'confirmed' ? `
          <div class="m-entity-actions">
            <button class="btn btn-primary btn-sm" onclick="setResStatus(${r.id}, 'seated')">${L('Keldi', 'Пришёл')}</button>
            <button class="btn btn-danger-soft btn-sm" onclick="setResStatus(${r.id}, 'cancelled')">${L('Bekor', 'Отмена')}</button>
          </div>
        ` : ''}
      </div>
    `).join('') : `<div class="m-entity-card" style="text-align:center;padding:20px;color:var(--muted);font-size:13px;">${L("Bronlar yo'q", "Броней нет")}</div>`;
  }
}
function openReservationModal() {
  document.getElementById('res-table-id').innerHTML = state.tables.map((t) => `<option value="${t.id}">${t.name}</option>`).join('');
  openModal('modal-add-reservation');
}
document.getElementById('add-reservation-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  try {
    await api('/api/reservations', {
      method: 'POST',
      body: JSON.stringify({
        table_id: Number(document.getElementById('res-table-id').value),
        customer_name: document.getElementById('res-name').value,
        phone: document.getElementById('res-phone').value,
        reserved_for: document.getElementById('res-time').value,
        duration_minutes: Number(document.getElementById('res-duration').value),
        prepayment: Number(document.getElementById('res-prepay').value || 0),
      }),
    });
    closeAllModals();
    await loadReservations();
    showToast('Bron yaratildi');
  } catch (err) {
    showToast(err.message);
  }
});
async function setResStatus(id, status) {
  await api(`/api/reservations/${id}/status`, { method: 'PATCH', body: JSON.stringify({ status }) });
  await Promise.all([loadReservations(), loadTables()]);
}

// Bar & Stock (Admin)
async function loadBar() {
  const [cats, items] = await Promise.all([api('/api/bar/categories'), api('/api/bar/items')]);
  state.barCategories = cats;
  state.barItems = items;

  const isAdmin = state.user && state.user.role === 'admin';
  const totalQty = items.reduce((a, i) => a + i.stock_qty, 0);
  const costVal = items.reduce((a, i) => a + (i.cost_price * i.stock_qty), 0);
  const sellVal = items.reduce((a, i) => a + (i.price * i.stock_qty), 0);
  const lowCount = items.filter((i) => i.low_stock).length;

  const summaryEl = document.getElementById('warehouse-summary');
  if (summaryEl) {
    summaryEl.innerHTML = `
      <div class="stat-card">
        <div class="stat-icon slate">📦</div>
        <div>
          <div class="stat-label">Jami mahsulotlar</div>
          <div class="stat-value">${items.length} xil</div>
          <div class="stat-sub">${totalQty} dona omborda</div>
        </div>
      </div>
      <div class="stat-card">
        <div class="stat-icon green">💰</div>
        <div>
          <div class="stat-label">Ombor qiymati (Tannarx)</div>
          <div class="stat-value green">${fmtNum(costVal)}</div>
          <div class="stat-sub">Sotuvda: ${fmtNum(sellVal)} so'm</div>
        </div>
      </div>
      <div class="stat-card">
        <div class="stat-icon ${lowCount > 0 ? 'red' : 'slate'}">⚠️</div>
        <div>
          <div class="stat-label">Kam qolgan mahsulotlar</div>
          <div class="stat-value ${lowCount > 0 ? 'red' : ''}">${lowCount} ta</div>
          <div class="stat-sub">${lowCount > 0 ? 'Zaxirani to\'ldiring!' : 'Hammasi yetarli'}</div>
        </div>
      </div>
    `;
  }

  const pillsEl = document.getElementById('bar-category-pills');
  if (pillsEl) {
    pillsEl.innerHTML = `<button class="mode-pill ${state.selectedBarCategoryId === null ? 'selected' : ''}" onclick="setBarCategory(null)">Barchasi (${items.length})</button>` +
      cats.map((c) => {
        const cnt = items.filter((i) => i.category_id === c.id).length;
        return `<span style="display:inline-flex;gap:4px;align-items:center;"><button class="mode-pill ${state.selectedBarCategoryId === c.id ? 'selected' : ''}" onclick="setBarCategory(${c.id})">${c.name} (${cnt})</button><button class="btn btn-outline btn-sm" style="padding:5px 7px;" onclick="openEditCategoryModal(${c.id})" title="Kategoriyani tahrirlash">✎</button></span>`;
      }).join('');
  }

  const visibleItems = state.selectedBarCategoryId === null
    ? items
    : items.filter((i) => i.category_id === state.selectedBarCategoryId);

  document.getElementById('bar-items-tbody').innerHTML = visibleItems.map((i) => `
    <tr>
      <td>${i.category_name}</td>
      <td>
        <div style="display:flex;align-items:center;gap:10px;">
          ${i.image_url ? `<img class="thumb-sm" src="${i.image_url}" alt="${i.name}" />` : `<div class="thumb-sm">🥤</div>`}
          <b>${i.name}</b>
        </div>
      </td>
      <td class="nowrap">${fmt(i.cost_price)}</td>
      <td class="nowrap">${fmt(i.price)}</td>
      <td class="nowrap" style="color:var(--primary-bright);">+${fmt(i.profit_per_unit)}</td>
      <td class="nowrap">
        <b>${i.stock_qty} ta</b>
        ${i.low_stock ? '<span class="badge badge-reserved" style="margin-left:4px;">Kam!</span>' : ''}
      </td>
      <td>${i.is_active ? '<span class="badge badge-occupied">Faol</span>' : '<span class="badge badge-free">Nofaol</span>'}</td>
      <td class="nowrap">
        <button class="btn btn-primary btn-sm" onclick="openStockMovementModal(${i.id}, 'in')">+ Kirim</button>
        <button class="btn btn-danger-soft btn-sm" onclick="openStockMovementModal(${i.id}, 'out')">- Chiqim</button>
        <button class="btn btn-outline btn-sm" onclick="openEditBarItemModal(${i.id})">✎</button>
      </td>
    </tr>
  `).join('');

  if (isAdmin) {
    const mvs = await api('/api/bar/stock-movements');
    const mvBody = document.getElementById('stock-movements-tbody');
    if (mvBody) {
      mvBody.innerHTML = mvs.map((m) => `
        <tr>
          <td class="nowrap">${new Date(m.created_at).toLocaleString('uz-UZ')}</td>
          <td><b>${m.item_name}</b></td>
          <td>${m.movement_type === 'in' ? '<span class="badge badge-occupied">Kirim (+)</span>' : '<span class="badge badge-reserved">Chiqim (-)</span>'}</td>
          <td class="nowrap"><b>${m.movement_type === 'in' ? '+' : '-'}${m.quantity} ta</b></td>
          <td class="nowrap">${m.unit_cost ? fmt(m.unit_cost) : '—'}</td>
          <td>${m.notes || '—'}</td>
          <td>${m.recorded_by}</td>
        </tr>
      `).join('');
    }
  }
}
function setBarCategory(catId) {
  state.selectedBarCategoryId = catId;
  loadBar();
}
function openStockMovementModal(itemId, type) {
  const item = state.barItems.find((x) => x.id === itemId);
  if (!item) return;
  document.getElementById('mv-item-id').value = item.id;
  document.getElementById('mv-type').value = type;
  document.getElementById('stock-mv-title').textContent = `${item.name} — ${type === 'in' ? 'Omborga kirim' : 'Ombordan chiqim (Spisanie)'}`;
  document.getElementById('mv-qty').value = type === 'in' ? 12 : 1;
  document.getElementById('mv-cost').value = item.cost_price || 0;
  document.getElementById('mv-cost-group').classList.toggle('hidden', type !== 'in');
  document.getElementById('mv-notes').value = '';
  openModal('modal-stock-movement');
}
document.getElementById('stock-movement-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const id = document.getElementById('mv-item-id').value;
  const type = document.getElementById('mv-type').value;
  try {
    await api(`/api/bar/items/${id}/stock-movement`, {
      method: 'POST',
      body: JSON.stringify({
        movement_type: type,
        quantity: Number(document.getElementById('mv-qty').value),
        unit_cost: type === 'in' ? Number(document.getElementById('mv-cost').value || 0) : null,
        notes: document.getElementById('mv-notes').value.trim() || null,
      }),
    });
    closeAllModals();
    await loadBar();
    showToast(type === 'in' ? 'Omborga kirim qilindi' : 'Ombordan chiqim qilindi');
  } catch (err) {
    showToast(err.message);
  }
});
function openEditBarItemModal(id) {
  const item = state.barItems.find((x) => x.id === id);
  if (!item) return;
  document.getElementById('edit-item-cat-id').innerHTML = state.barCategories.map((c) => `<option value="${c.id}">${esc(c.name)}</option>`).join('');
  document.getElementById('edit-item-cat-id').value = item.category_id;
  document.getElementById('edit-item-id').value = item.id;
  document.getElementById('edit-item-name').value = item.name;
  document.getElementById('edit-item-group').value = item.group_name || '';
  document.getElementById('edit-item-variant').value = item.variant_label || '';
  document.getElementById('edit-item-barcode').value = item.barcode || '';
  document.getElementById('edit-item-image-url').value = item.image_url || '';
  document.getElementById('edit-item-cost').value = item.cost_price;
  document.getElementById('edit-item-price').value = item.price;
  document.getElementById('edit-item-stock').value = item.stock_qty;
  document.getElementById('edit-item-min-stock').value = item.min_stock;
  document.getElementById('edit-item-active').value = item.is_active ? 'true' : 'false';
  openModal('modal-edit-bar-item');
}
document.getElementById('edit-bar-item-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const id = document.getElementById('edit-item-id').value;
  try {
    await api(`/api/bar/items/${id}`, {
      method: 'PUT',
      body: JSON.stringify({
        category_id: Number(document.getElementById('edit-item-cat-id').value),
        name: document.getElementById('edit-item-name').value,
        group_name: document.getElementById('edit-item-group').value.trim() || null,
        variant_label: document.getElementById('edit-item-variant').value.trim() || null,
        barcode: document.getElementById('edit-item-barcode').value.trim() || null,
        image_url: document.getElementById('edit-item-image-url').value.trim() || null,
        cost_price: Number(document.getElementById('edit-item-cost').value),
        price: Number(document.getElementById('edit-item-price').value),
        stock_qty: Number(document.getElementById('edit-item-stock').value),
        min_stock: Number(document.getElementById('edit-item-min-stock').value),
        is_active: document.getElementById('edit-item-active').value === 'true',
      }),
    });
    closeAllModals();
    await loadBar();
    showToast('Mahsulot yangilandi');
  } catch (err) {
    showToast(err.message);
  }
});
async function restockBarItem(id, current) {
  await api(`/api/bar/items/${id}`, { method: 'PUT', body: JSON.stringify({ stock_qty: current + 10 }) });
  await loadBar();
  showToast('Ombor yangilandi');
}
function openEditCategoryModal(id) {
  const cat = state.barCategories.find((c) => c.id === id);
  if (!cat) return;
  document.getElementById('edit-cat-id').value = cat.id;
  document.getElementById('edit-cat-name').value = cat.name;
  document.getElementById('edit-cat-image-url').value = cat.image_url || '';
  openModal('modal-edit-category');
}
document.getElementById('edit-category-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const id = document.getElementById('edit-cat-id').value;
  try {
    await api(`/api/bar/categories/${id}`, {
      method: 'PUT',
      body: JSON.stringify({
        name: document.getElementById('edit-cat-name').value,
        image_url: document.getElementById('edit-cat-image-url').value.trim() || null,
      }),
    });
    closeAllModals();
    await loadBar();
    showToast('Kategoriya yangilandi');
  } catch (err) {
    showToast(err.message);
  }
});
async function deleteCurrentCategory() {
  const id = document.getElementById('edit-cat-id').value;
  try {
    await api(`/api/bar/categories/${id}`, { method: 'DELETE' });
    if (state.selectedBarCategoryId === Number(id)) state.selectedBarCategoryId = null;
    closeAllModals();
    await loadBar();
    showToast("Kategoriya o'chirildi");
  } catch (err) {
    showToast(err.message);
  }
}
function openAddBarItemModal() {
  document.getElementById('item-cat-id').innerHTML = state.barCategories.map((c) => `<option value="${c.id}">${esc(c.name)}</option>`).join('');
  document.getElementById('item-name').value = '';
  document.getElementById('item-group').value = '';
  document.getElementById('item-variant').value = '';
  document.getElementById('item-barcode').value = '';
  document.getElementById('item-image-url').value = '';
  openModal('modal-add-bar-item');
}
document.getElementById('add-category-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  try {
    await api('/api/bar/categories', {
      method: 'POST',
      body: JSON.stringify({
        name: document.getElementById('cat-name').value,
        image_url: document.getElementById('cat-image-url').value.trim() || null,
      }),
    });
    document.getElementById('cat-name').value = '';
    document.getElementById('cat-image-url').value = '';
    closeAllModals();
    await loadBar();
    showToast("Kategoriya qo'shildi");
  } catch (err) {
    showToast(err.message);
  }
});
document.getElementById('add-bar-item-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  await api('/api/bar/items', {
    method: 'POST',
    body: JSON.stringify({
      category_id: Number(document.getElementById('item-cat-id').value),
      name: document.getElementById('item-name').value,
      group_name: document.getElementById('item-group').value.trim() || null,
      variant_label: document.getElementById('item-variant').value.trim() || null,
      barcode: document.getElementById('item-barcode').value.trim() || null,
      image_url: document.getElementById('item-image-url').value.trim() || null,
      cost_price: Number(document.getElementById('item-cost').value || 0),
      price: Number(document.getElementById('item-price').value),
      stock_qty: Number(document.getElementById('item-stock').value),
      min_stock: Number(document.getElementById('item-min-stock').value || 10),
    }),
  });
  closeAllModals();
  await loadBar();
  showToast("Mahsulot qo'shildi");
});

function showReceipt(r, forceNoAutoPrint = false) {
  const cfg = state.receiptConfig || {};
  const payText = {
    cash: L('Naqd pul', 'Наличные'),
    card: L('Plastik karta', 'Банковская карта'),
    transfer: 'Click / Payme',
    debt: L('Qarzga', 'В долг'),
  };
  const clubTitle = state.user && state.user.club_name ? state.user.club_name : 'SAMR Biliard';
  const clubCode = state.user && state.user.club_code ? `#${state.user.club_code}` : '';
  const dt = r.ended_at ? new Date(r.ended_at) : new Date();
  const dtStr = dt.toLocaleString(getLang() === 'ru' ? 'ru-RU' : 'uz-UZ');
  const cashierName = state.user && state.user.full_name ? state.user.full_name : L('Kassir', 'Кассир');
  const timeSpan = (r.started_at && r.ended_at)
    ? `${new Date(r.started_at).toLocaleTimeString('uz-UZ', { hour: '2-digit', minute: '2-digit' })} → ${dt.toLocaleTimeString('uz-UZ', { hour: '2-digit', minute: '2-digit' })}`
    : '';

  const modalEl = document.getElementById('modal-receipt');
  modalEl.classList.toggle('paper-58', cfg.paper_width === '58mm');
  modalEl.style.maxWidth = cfg.paper_width === '58mm' ? '300px' : '380px';

  const rows = [];
  let rowIdx = 1;
  if (r.table_amount !== undefined) {
    rows.push([
      `${rowIdx++}`,
      esc(r.title || L('Stol', 'Стол')),
      fmtDuration(r.duration_minutes || 0),
      '—',
      fmtNum(r.table_amount),
    ]);
  }
  if (r.bar_amount > 0) {
    if (Array.isArray(r.bar_items) && r.bar_items.length) {
      r.bar_items.forEach((it) => {
        const qty = Number(it.quantity || 1);
        const unit = Number(it.unit_price || 0);
        const lineTotal = Number(it.total_price || unit * qty);
        rows.push([
          `${rowIdx++}`,
          esc(it.name),
          `${qty}`,
          unit > 0 ? fmtNum(unit) : '—',
          fmtNum(lineTotal),
        ]);
      });
    } else if (r.bar_summary && r.bar_summary !== '—') {
      const groupedBar = groupBarSummary(r.bar_summary).split(',').map((item) => item.trim()).filter(Boolean);
      groupedBar.forEach((item) => {
        const m = item.match(/^(.*?)\s+x(\d+)$/i);
        if (m) {
          const name = m[1].trim();
          const qty = parseInt(m[2], 10);
          const found = (state.barItems || []).find((b) => b.name === name);
          const unit = found && found.price > 0 ? found.price : 0;
          rows.push([
            `${rowIdx++}`,
            esc(name),
            `${qty}`,
            unit > 0 ? fmtNum(unit) : '—',
            unit > 0 ? fmtNum(unit * qty) : '—',
          ]);
        } else {
          rows.push([`${rowIdx++}`, esc(item), '1', '—', '—']);
        }
      });
    } else {
      rows.push([`${rowIdx++}`, L('Bar', 'Бар'), '1', fmtNum(r.bar_amount), fmtNum(r.bar_amount)]);
    }
  }

  let extraHtml = '';
  const rSplit = calcLossSummary(r.losses || []);
  if (rSplit.length) {
    extraHtml += `<div class="receipt-divider"></div><div style="font-size:11px;font-weight:700;">${L(`Partiyalar (${r.losses.length}):`, `Партии (${r.losses.length}):`)}</div>`;
    extraHtml += rSplit.map((p) => `<div class="receipt-row"><span>${esc(p.player)} (${p.parts.join(', ')}):</span><b>${fmt(p.amount)}</b></div>`).join('');
  }
  if (Number(r.discount_amount) > 0) {
    extraHtml += `<div class="receipt-row"><span>${L("Chegirma:", "Скидка:")}</span><span>-${fmt(r.discount_amount)}</span></div>`;
  }

  const eightBallSvg = `<svg width="26" height="26" viewBox="0 0 64 64"><circle cx="32" cy="32" r="29" fill="#111827"/><circle cx="32" cy="30" r="13" fill="#fff"/><text x="32" y="36" text-anchor="middle" font-family="Arial" font-size="18" font-weight="900" fill="#111827">8</text></svg>`;
  const cuesSvg = `<svg width="34" height="34" viewBox="0 0 64 64"><line x1="10" y1="54" x2="54" y2="10" stroke="#111827" stroke-width="3.5" stroke-linecap="round"/><line x1="54" y1="54" x2="10" y2="10" stroke="#111827" stroke-width="3.5" stroke-linecap="round"/><circle cx="32" cy="32" r="14" fill="#111827"/><circle cx="32" cy="32" r="7" fill="#fff"/><text x="32" y="35.5" text-anchor="middle" font-family="Arial" font-size="10.5" font-weight="900" fill="#111827">8</text></svg>`;

  document.getElementById('receipt-content').innerHTML = `
    <div class="receipt-head" style="border-bottom:none;padding-bottom:4px;margin-bottom:4px;">
      <div class="receipt-8ball-row"><div class="receipt-8ball-line"></div>${eightBallSvg}<div class="receipt-8ball-line"></div></div>
      <div class="receipt-club" style="font-size:19px;letter-spacing:1.2px;">${esc(clubTitle)}</div>
      <div class="receipt-8ball-row" style="margin-top:2px;"><div class="receipt-8ball-line"></div><span style="font-size:9.5px;font-weight:700;text-transform:uppercase;">${esc(clubCode)} · ${L("BILLIARD CLUB", "БИЛЬЯРД КЛУБ")}</span><div class="receipt-8ball-line"></div></div>
      ${cfg.header_text ? `<div class="receipt-sub">${esc(cfg.header_text)}</div>` : ''}
      <div class="receipt-thanks">
        <div class="receipt-thanks-big">${L("Rahmat!", "Спасибо!")}</div>
        <div class="receipt-thanks-sub">${L("O'yin uchun tashakkur!", "Благодарим за игру!")}</div>
      </div>
    </div>
    <div class="receipt-divider"></div>
    <div class="receipt-row" style="font-size:11px;"><span>${L("Sotuv:", "Дата:")} ${dtStr}</span><b>${esc(r.title)}</b></div>
    <div class="receipt-row" style="font-size:11px;"><span>${L("Chek №:", "Чек №:")} #${esc(r.id)}</span><span>${L("Kassir:", "Кассир:")} ${esc(cashierName)}</span></div>
    ${timeSpan ? `<div style="font-size:11px;color:#374151;">${L("O'yin vaqti:", "Время игры:")} ${timeSpan}</div>` : ''}
    <div class="receipt-divider"></div>
    <table class="receipt-tbl">
      <thead><tr><th>№</th><th>${L("Xizmat / Nomi", "Услуга / Товар")}</th><th class="c">${L("Soni", "Кол")}</th><th class="r">${L("Narxi", "Цена")}</th><th class="r">${L("Jami", "Сумма")}</th></tr></thead>
      <tbody>${rows.map((cols) => `<tr><td>${cols[0]}</td><td>${cols[1]}</td><td class="c">${cols[2]}</td><td class="r">${cols[3]}</td><td class="r"><b>${cols[4]}</b></td></tr>`).join('')}</tbody>
    </table>
    ${extraHtml}
    <div class="receipt-divider"></div>
    <div class="receipt-total"><span>${L("Jami:", "ИТОГО:")}</span><span>${fmt(r.total_amount)}</span></div>
    <div class="receipt-row" style="font-size:11px;"><span>${L("To'lov turi:", "Способ оплаты:")}</span><b>${payText[r.payment_method] || esc(r.payment_method)}</b></div>
    <div class="receipt-divider"></div>
    <div class="receipt-bottom-box">
      <img src="https://api.qrserver.com/v1/create-qr-code/?size=84x84&data=https://samr.uz" alt="samr.uz" style="width:48px;height:48px;border-radius:4px;flex-shrink:0;" />
      <div class="receipt-bottom-sep"></div>
      <div style="flex:1;text-align:center;font-size:10.5px;font-style:italic;font-weight:700;line-height:1.25;">${esc(cfg.footer_text || L('Tashrifingiz uchun rahmat!', 'Спасибо за визит!'))}</div>
      ${cuesSvg}
    </div>
    <div class="receipt-8ball-row" style="margin-top:6px;margin-bottom:0;"><div class="receipt-8ball-line"></div><span style="font-size:9px;font-weight:700;">${esc(clubTitle.toUpperCase())} · ${cfg.paper_width || '80mm'}</span><div class="receipt-8ball-line"></div></div>
  `;
  openModal('modal-receipt');
  if (cfg.auto_print && !forceNoAutoPrint) {
    setTimeout(() => window.print(), 250);
  }
}

// Archive (Cashier: current shift; Admin: full archive + CSV)
function fmtPayBadge(method) {
  const map = {
    cash: '<span class="badge badge-occupied">Naqd</span>',
    card: '<span class="badge badge-info">Karta</span>',
    transfer: '<span class="badge badge-purple">Click / Payme</span>',
    debt: '<span class="badge badge-danger">Qarzga</span>',
    cancelled: '<span class="badge badge-free">Bekor qilingan</span>',
  };
  return map[method] || `<span class="badge badge-free">${esc(method || '—')}</span>`;
}
function fmtTimeSpan(startIso, endIso) {
  const s = new Date(startIso);
  const dStr = s.toLocaleDateString('uz-UZ');
  const sTime = `${String(s.getHours()).padStart(2, '0')}:${String(s.getMinutes()).padStart(2, '0')}`;
  if (!endIso) return `${dStr} · ${sTime}`;
  const e = new Date(endIso);
  const eTime = `${String(e.getHours()).padStart(2, '0')}:${String(e.getMinutes()).padStart(2, '0')}`;
  return `<b>${dStr}</b><div style="font-size:11.5px;color:var(--muted);">${sTime} → ${eTime}</div>`;
}
function setArchivePreset(preset) {
  const today = new Date();
  const iso = (d) => d.toISOString().slice(0, 10);
  const fromEl = document.getElementById('arch-from');
  const toEl = document.getElementById('arch-to');
  if (preset === 'today') {
    fromEl.value = iso(today);
    toEl.value = iso(today);
  } else if (preset === 'yesterday') {
    const y = new Date(today);
    y.setDate(y.getDate() - 1);
    fromEl.value = iso(y);
    toEl.value = iso(y);
  } else if (preset === '7days') {
    const w = new Date(today);
    w.setDate(w.getDate() - 6);
    fromEl.value = iso(w);
    toEl.value = iso(today);
  } else if (preset === 'month') {
    const m = new Date(today.getFullYear(), today.getMonth(), 1);
    fromEl.value = iso(m);
    toEl.value = iso(today);
  } else {
    fromEl.value = '';
    toEl.value = '';
  }
  document.querySelectorAll('#tab-archive .chips-row .mode-pill').forEach((b) => {
    b.classList.toggle('selected', b.getAttribute('onclick')?.includes(`'${preset}'`));
  });
  loadArchive();
}
function setArchiveSection(sec) {
  state.archiveSection = sec;
  document.querySelectorAll('[data-arch]').forEach((b) => b.classList.toggle('active', b.dataset.arch === sec));
  loadArchive();
}
function groupBarSummary(raw) {
  if (!raw || raw === '—') return '—';
  const counts = {};
  raw.split(',').forEach((part) => {
    const trimmed = part.trim();
    if (!trimmed) return;
    const m = trimmed.match(/^(.*?)\s+x(\d+)$/i);
    if (m) {
      const name = m[1].trim();
      counts[name] = (counts[name] || 0) + parseInt(m[2], 10);
    } else {
      counts[trimmed] = (counts[trimmed] || 0) + 1;
    }
  });
  const res = Object.entries(counts).map(([k, v]) => `${k} x${v}`).join(', ');
  return res || raw;
}

function ensureArchiveQuickBar() {
  const summaryEl = document.getElementById('archive-summary');
  if (!summaryEl || document.getElementById('arch-quick-bar')) return;
  const bar = document.createElement('div');
  bar.id = 'arch-quick-bar';
  bar.style.cssText = 'display:flex;flex-wrap:wrap;gap:8px;align-items:center;margin-bottom:12px;';
  bar.innerHTML = `
    <input id="arch-q-search" type="search" placeholder="${L("Qidirish: stol, kassir, bar, #ID...", "Поиск: стол, кассир, бар, #ID...")}" style="flex:1;min-width:200px;padding:8px 12px;border-radius:10px;border:1px solid var(--border);background:var(--surface);color:var(--text);font-size:13px;" oninput="renderArchiveSessionsFiltered()" />
    <select id="arch-q-pay" style="padding:8px 10px;border-radius:10px;border:1px solid var(--border);background:var(--surface);color:var(--text);font-size:13px;" onchange="renderArchiveSessionsFiltered()">
      <option value="">${L("Barcha to'lovlar", "Все оплаты")}</option>
      <option value="cash">${L("Naqd", "Наличные")}</option>
      <option value="card">${L("Karta", "Карта")}</option>
      <option value="debt">${L("Qarz", "Долг")}</option>
      <option value="cancelled">${L("Bekor qilingan", "Отменено")}</option>
    </select>
    <select id="arch-q-sort" style="padding:8px 10px;border-radius:10px;border:1px solid var(--border);background:var(--surface);color:var(--text);font-size:13px;" onchange="renderArchiveSessionsFiltered()">
      <option value="newest">${L("Yangi → Eski", "Новые → Старые")}</option>
      <option value="amount_desc">${L("Summa: Katta → Kichik", "Сумма: По убыванию")}</option>
      <option value="amount_asc">${L("Summa: Kichik → Katta", "Сумма: По возрастанию")}</option>
      <option value="dur_desc">${L("Vaqt: Ko'p → Kam", "Время: По убыванию")}</option>
    </select>
    <button type="button" class="btn btn-outline btn-sm" onclick="exportFilteredSessionsCsv()">📥 Excel (CSV)</button>
  `;
  summaryEl.parentNode.insertBefore(bar, summaryEl);
}

function exportFilteredSessionsCsv() {
  const rows = window._archSessions || [];
  if (!rows.length) return;
  const header = ['ID', 'Stol', 'Kassir', 'Boshlangan', 'Tugagan', 'Daqiqa', 'Stol haqi', 'Bar', 'Bar tarkibi', 'Jami', 'Tolov'];
  const lines = [header.join(',')];
  rows.forEach((s) => {
    const vals = [
      s.id,
      `"${String(s.table_name || '').replace(/"/g, '""')}"`,
      `"${String(s.started_by || '').replace(/"/g, '""')}"`,
      `"${s.started_at || ''}"`,
      `"${s.ended_at || ''}"`,
      s.duration_minutes || 0,
      s.table_amount || 0,
      s.bar_amount || 0,
      `"${groupBarSummary(s.bar_summary).replace(/"/g, '""')}"`,
      s.total_amount || 0,
      s.payment_method || '',
    ];
    lines.push(vals.join(','));
  });
  const blob = new Blob(['\uFEFF' + lines.join('\n')], { type: 'text/csv;charset=utf-8;' });
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = `arxiv_${new Date().toISOString().slice(0, 10)}.csv`;
  a.click();
}

function renderArchiveSessionsFiltered() {
  const allRows = window._archSessionsAll || [];
  const q = (document.getElementById('arch-q-search')?.value || '').trim().toLowerCase();
  const pay = document.getElementById('arch-q-pay')?.value || '';
  const sort = document.getElementById('arch-q-sort')?.value || 'newest';
  let rows = allRows.filter((s) => {
    const isCancelled = s.status === 'cancelled' || s.payment_method === 'cancelled';
    if (pay === 'cancelled' && !isCancelled) return false;
    if (pay && pay !== 'cancelled' && (isCancelled || s.payment_method !== pay)) return false;
    if (q) {
      const hay = `#${s.id} ${s.table_name} ${s.started_by} ${s.bar_summary} ${s.notes || ''}`.toLowerCase();
      if (!hay.includes(q)) return false;
    }
    return true;
  });
  if (sort === 'amount_desc') rows = [...rows].sort((a, b) => b.total_amount - a.total_amount);
  else if (sort === 'amount_asc') rows = [...rows].sort((a, b) => a.total_amount - b.total_amount);
  else if (sort === 'dur_desc') rows = [...rows].sort((a, b) => b.duration_minutes - a.duration_minutes);

  window._archSessions = rows;
  const activeRows = rows.filter((r) => r.status !== 'cancelled' && r.payment_method !== 'cancelled');
  const cancelledCount = rows.length - activeRows.length;
  const tSum = activeRows.reduce((a, r) => a + r.table_amount, 0);
  const bSum = activeRows.reduce((a, r) => a + r.bar_amount, 0);
  const totSum = activeRows.reduce((a, r) => a + r.total_amount, 0);
  const summaryEl = document.getElementById('archive-summary');
  if (summaryEl) {
    summaryEl.innerHTML = `
      <div class="stat-card"><div class="stat-icon slate">🎱</div><div><div class="stat-label">${L("O'yinlar soni", "Кол-во игр")}</div><div class="stat-value">${L(`${activeRows.length} ta`, `${activeRows.length}`)}</div>${cancelledCount ? `<div class="stat-sub" style="color:#fca5a5;">${L(`${cancelledCount} ta bekor`, `${cancelledCount} отмен.`)}</div>` : ''}</div></div>
      <div class="stat-card"><div class="stat-icon slate">⏱</div><div><div class="stat-label">${L("Stol haqi", "За стол")}</div><div class="stat-value">${fmtNum(tSum)}</div><div class="stat-sub">${L("so'm", "сум")}</div></div></div>
      <div class="stat-card"><div class="stat-icon slate">🍹</div><div><div class="stat-label">${L("Bar tushumi", "Выручка бара")}</div><div class="stat-value">${fmtNum(bSum)}</div><div class="stat-sub">${L("so'm", "сум")}</div></div></div>
      <div class="stat-card"><div class="stat-icon green">💰</div><div><div class="stat-label">${L("Jami summa", "Итого сумма")}</div><div class="stat-value green">${fmtNum(totSum)}</div><div class="stat-sub">${L("so'm", "сум")}</div></div></div>
    `;
  }
  const barTotals = {};
  rows.forEach((s) => {
    if (s.status === 'cancelled' || s.payment_method === 'cancelled') return;
    if (!s.bar_summary || s.bar_summary === '—') return;
    s.bar_summary.split(',').forEach((part) => {
      const trimmed = part.trim();
      if (!trimmed) return;
      const m = trimmed.match(/^(.*?)\s+x(\d+)$/i);
      if (m) {
        const name = m[1].trim();
        barTotals[name] = (barTotals[name] || 0) + parseInt(m[2], 10);
      } else {
        barTotals[trimmed] = (barTotals[trimmed] || 0) + 1;
      }
    });
  });
  let barTotalsEl = document.getElementById('arch-bar-totals');
  if (!barTotalsEl) {
    barTotalsEl = document.createElement('div');
    barTotalsEl.id = 'arch-bar-totals';
    barTotalsEl.style.cssText = 'display:flex;flex-wrap:wrap;gap:6px;margin-bottom:10px;font-size:12px;';
    const barEl = document.getElementById('arch-quick-bar');
    if (barEl) barEl.after(barTotalsEl);
  }
  const barEntries = Object.entries(barTotals).sort((a, b) => b[1] - a[1]);
  barTotalsEl.innerHTML = barEntries.length
    ? barEntries.map(([n, c]) => `<span style="background:var(--surface);border:1px solid var(--border);padding:3px 9px;border-radius:99px;">🍹 <b>${esc(n)}</b>: ${c} ta</span>`).join('')
    : '';
  const tbody = document.getElementById('archive-tbody');
  tbody.innerHTML = rows.length ? rows.map((s, idx) => {
    const isCancelled = s.status === 'cancelled' || s.payment_method === 'cancelled';
    const barNice = groupBarSummary(s.bar_summary);
    return `
      <tr>
        <td>#${s.id}</td>
        <td><b>${esc(s.table_name)}</b><div style="font-size:11px;color:var(--muted);">${esc(s.started_by)}</div></td>
        <td class="nowrap">${fmtTimeSpan(s.started_at, s.ended_at)}</td>
        <td class="nowrap">${s.duration_minutes} ${L("daq", "мин")}</td>
        <td class="nowrap">${isCancelled ? `<span style="text-decoration:line-through;opacity:0.55;">${fmt(s.table_amount)}</span>` : fmt(s.table_amount)}</td>
        <td><b>${fmt(s.bar_amount)}</b>${barNice !== '—' ? `<div style="font-size:11px;color:var(--muted);">${esc(barNice)}</div>` : ''}</td>
        <td class="nowrap"><b>${fmt(s.total_amount)}</b></td>
        <td>${fmtPayBadge(s.payment_method)}${isCancelled && s.notes ? `<div style="font-size:11px;color:#fca5a5;margin-top:3px;max-width:200px;line-height:1.35;">${esc(s.notes)}</div>` : ''}</td>
        <td><button class="btn btn-outline btn-sm" onclick="openArchiveSessionReceipt(${idx})">${L("Chek", "Чек")}</button></td>
      </tr>
    `;
  }).join('') : `<tr><td colspan="9" style="color:var(--muted);">${L("Ma'lumot topilmadi", "Данные не найдены")}</td></tr>`;
}

async function loadArchive() {
  const isAdmin = state.user && state.user.role === 'admin';
  const tblSel = document.getElementById('arch-table');
  if (isAdmin && tblSel && tblSel.options.length <= 1 && state.tables.length) {
    tblSel.innerHTML = `<option value="">Barchasi</option>` + state.tables.map((t) => `<option value="${t.id}">${esc(t.name)}</option>`).join('');
  }
  const params = new URLSearchParams();
  if (isAdmin) {
    const df = document.getElementById('arch-from').value;
    const dt = document.getElementById('arch-to').value;
    const tid = document.getElementById('arch-table').value;
    const pm = document.getElementById('arch-payment').value;
    if (df) params.set('date_from', df);
    if (dt) params.set('date_to', dt);
    if (tid) params.set('table_id', tid);
    if (pm) params.set('payment_method', pm);
  }
  const qs = params.toString() ? `?${params.toString()}` : '';
  const summaryEl = document.getElementById('archive-summary');
  const thead = document.getElementById('archive-thead');
  const tbody = document.getElementById('archive-tbody');
  const sec = state.archiveSection;

  if (sec === 'sessions') {
    const rows = await api(`/api/archive/sessions${qs}`);
    const activeRows = rows.filter((r) => r.status !== 'cancelled' && r.payment_method !== 'cancelled');
    const cancelledCount = rows.length - activeRows.length;
    const tSum = activeRows.reduce((a, r) => a + r.table_amount, 0);
    const bSum = activeRows.reduce((a, r) => a + r.bar_amount, 0);
    const totSum = activeRows.reduce((a, r) => a + r.total_amount, 0);
    summaryEl.innerHTML = `
      <div class="stat-card"><div class="stat-icon slate">🎱</div><div><div class="stat-label">${L("O'yinlar soni", "Кол-во игр")}</div><div class="stat-value">${L(`${activeRows.length} ta`, `${activeRows.length}`)}</div>${cancelledCount ? `<div class="stat-sub" style="color:#fca5a5;">${L(`${cancelledCount} ta bekor`, `${cancelledCount} отмен.`)}</div>` : ''}</div></div>
      <div class="stat-card"><div class="stat-icon slate">⏱</div><div><div class="stat-label">${L("Stol haqi", "За стол")}</div><div class="stat-value">${fmtNum(tSum)}</div><div class="stat-sub">${L("so'm", "сум")}</div></div></div>
      <div class="stat-card"><div class="stat-icon slate">🍹</div><div><div class="stat-label">${L("Bar tushumi", "Выручка бара")}</div><div class="stat-value">${fmtNum(bSum)}</div><div class="stat-sub">${L("so'm", "сум")}</div></div></div>
      <div class="stat-card"><div class="stat-icon green">💰</div><div><div class="stat-label">${L("Jami summa", "Итого сумма")}</div><div class="stat-value green">${fmtNum(totSum)}</div><div class="stat-sub">${L("so'm", "сум")}</div></div></div>
    `;
    window._archSessionsAll = rows;
    ensureArchiveQuickBar();
    thead.innerHTML = `<tr><th>#</th><th>${L("Stol", "Стол")}</th><th>${L("Sana va vaqt", "Дата и время")}</th><th>${L("Davomiyligi", "Длит.")}</th><th>${L("Stol haqi", "За стол")}</th><th>${L("Bar", "Бар")}</th><th>${L("Jami", "Итого")}</th><th>${L("To'lov", "Оплата")}</th><th>${L("Chek", "Чек")}</th></tr>`;
    renderArchiveSessionsFiltered();
  } else if (sec === 'bar') {
    const rows = await api(`/api/archive/bar-sales${qs}`);
    const totSum = rows.reduce((a, r) => a + r.total_amount, 0);
    summaryEl.innerHTML = `
      <div class="stat-card"><div class="stat-icon slate">🍹</div><div><div class="stat-label">${L("Bar savdolari", "Продажи бара")}</div><div class="stat-value">${rows.length}</div></div></div>
      <div class="stat-card"><div class="stat-icon green">💰</div><div><div class="stat-label">${L("Jami summa", "Итого сумма")}</div><div class="stat-value green">${fmtNum(totSum)}</div><div class="stat-sub">${L("so'm", "сум")}</div></div></div>
    `;
    window._archBarSales = rows;
    thead.innerHTML = `<tr><th>#</th><th>${L("Mahsulotlar", "Товары")}</th><th>${L("Summa", "Сумма")}</th><th>${L("To'lov", "Оплата")}</th><th>${L("Vaqt", "Время")}</th><th>${L("Chek", "Чек")}</th></tr>`;
    tbody.innerHTML = rows.length ? rows.map((r, idx) => `
      <tr>
        <td>#${r.id}</td><td>${esc(r.items_summary)}</td>
        <td class="nowrap"><b>${fmt(r.total_amount)}</b></td><td>${fmtPayBadge(r.payment_method)}</td>
        <td class="nowrap">${new Date(r.created_at).toLocaleString(getLang() === 'ru' ? 'ru-RU' : 'uz-UZ')}</td>
        <td><button class="btn btn-outline btn-sm" onclick="openArchiveBarReceipt(${idx})">${L("Chek", "Чек")}</button></td>
      </tr>
    `).join('') : `<tr><td colspan="6" style="color:var(--muted);">${L("Ma'lumot topilmadi", "Данные не найдены")}</td></tr>`;
  } else if (sec === 'debts') {
    const rows = await api(`/api/archive/debt-payments${qs}`);
    const totSum = rows.reduce((a, r) => a + r.amount, 0);
    summaryEl.innerHTML = `
      <div class="stat-card"><div class="stat-icon slate">📒</div><div><div class="stat-label">${L("To'lovlar soni", "Кол-во оплат")}</div><div class="stat-value">${rows.length}</div></div></div>
      <div class="stat-card"><div class="stat-icon green">💵</div><div><div class="stat-label">${L("Qaytarilgan qarz", "Возвращено долгов")}</div><div class="stat-value green">${fmtNum(totSum)}</div><div class="stat-sub">${L("so'm", "сум")}</div></div></div>
    `;
    thead.innerHTML = `<tr><th>#</th><th>${L("Qarzdor", "Должник")}</th><th>${L("Telefon", "Телефон")}</th><th>${L("To'langan summa", "Оплачено")}</th><th>${L("To'lov turi", "Способ")}</th><th>${L("Vaqt", "Время")}</th></tr>`;
    tbody.innerHTML = rows.length ? rows.map((r) => `
      <tr>
        <td>#${r.id}</td><td><b>${esc(r.debtor_name)}</b></td><td>${esc(r.phone)}</td>
        <td class="nowrap"><b>${fmt(r.amount)}</b></td><td>${fmtPayBadge(r.payment_method)}</td>
        <td class="nowrap">${new Date(r.created_at).toLocaleString(getLang() === 'ru' ? 'ru-RU' : 'uz-UZ')}</td>
      </tr>
    `).join('') : `<tr><td colspan="6" style="color:var(--muted);">${L("Ma'lumot topilmadi", "Данные не найдены")}</td></tr>`;
  } else if (sec === 'shifts' && isAdmin) {
    const rows = await api(`/api/archive/shifts${qs}`);
    const totSum = rows.reduce((a, r) => a + r.total_revenue, 0);
    summaryEl.innerHTML = `
      <div class="stat-card"><div class="stat-icon slate">🕒</div><div><div class="stat-label">${L("Smenalar soni", "Кол-во смен")}</div><div class="stat-value">${rows.length}</div></div></div>
      <div class="stat-card"><div class="stat-icon green">💰</div><div><div class="stat-label">${L("Jami tushum", "Общая выручка")}</div><div class="stat-value green">${fmtNum(totSum)}</div><div class="stat-sub">${L("so'm", "сум")}</div></div></div>
    `;
    thead.innerHTML = `<tr><th>${L("Smena", "Смена")}</th><th>${L("Ochgan", "Открыл")}</th><th>${L("Ochilgan vaqt", "Время открытия")}</th><th>${L("O'yinlar", "Игры")}</th><th>${L("Stol", "Стол")}</th><th>${L("Bar", "Бар")}</th><th>${L("Jami", "Итого")}</th><th>${L("Holat", "Статус")}</th></tr>`;
    tbody.innerHTML = rows.length ? rows.map((h) => `
      <tr>
        <td>#${h.id}</td><td>${esc(h.opened_by)}</td><td class="nowrap">${new Date(h.opened_at).toLocaleString(getLang() === 'ru' ? 'ru-RU' : 'uz-UZ')}</td>
        <td>${h.sessions_count}</td><td class="nowrap">${fmt(h.table_revenue)}</td><td class="nowrap">${fmt(h.bar_revenue)}</td>
        <td class="nowrap"><b>${fmt(h.total_revenue)}</b></td>
        <td>${h.status === 'open' ? `<span class="badge badge-occupied">${L("Ochiq", "Открыта")}</span>` : `<span class="badge badge-free">${L("Yopiq", "Закрыта")}</span>`}</td>
      </tr>
    `).join('') : `<tr><td colspan="8" style="color:var(--muted);">${L("Ma'lumot topilmadi", "Данные не найдены")}</td></tr>`;
  } else if (sec === 'stock' && isAdmin) {
    const rows = await api(`/api/archive/stock-movements${qs}`);
    summaryEl.innerHTML = `
      <div class="stat-card"><div class="stat-icon slate">📦</div><div><div class="stat-label">${L("Ombor harakatlari", "Движение склада")}</div><div class="stat-value">${rows.length}</div></div></div>
    `;
    thead.innerHTML = `<tr><th>${L("Vaqt", "Время")}</th><th>${L("Mahsulot", "Товар")}</th><th>${L("Turi", "Тип")}</th><th>${L("Soni", "Кол-во")}</th><th>${L("Narx", "Цена")}</th><th>${L("Izoh", "Прим.")}</th><th>${L("Xodim", "Сотрудник")}</th></tr>`;
    tbody.innerHTML = rows.length ? rows.map((m) => `
      <tr>
        <td class="nowrap">${new Date(m.created_at).toLocaleString(getLang() === 'ru' ? 'ru-RU' : 'uz-UZ')}</td>
        <td><b>${esc(m.item_name)}</b></td>
        <td>${m.movement_type === 'in' ? `<span class="badge badge-occupied">${L("Kirim (+)", "Приход (+)")}</span>` : `<span class="badge badge-reserved">${L("Chiqim (-)", "Расход (-)")}</span>`}</td>
        <td>${m.quantity} ${L("ta", "шт.")}</td><td class="nowrap">${m.unit_cost ? fmt(m.unit_cost) : '—'}</td>
        <td>${esc(m.notes || '—')}</td><td>${esc(m.recorded_by)}</td>
      </tr>
    `).join('') : `<tr><td colspan="7" style="color:var(--muted);">${L("Ma'lumot topilmadi", "Данные не найдены")}</td></tr>`;
  } else if (sec === 'audit' && isAdmin) {
    const rows = await api(`/api/archive/audit-logs${qs}`);
    summaryEl.innerHTML = `
      <div class="stat-card"><div class="stat-icon slate">🛡</div><div><div class="stat-label">${L("Qayd etilgan harakatlar", "Записанные действия")}</div><div class="stat-value">${rows.length}</div></div></div>
    `;
    thead.innerHTML = `<tr><th>${L("Vaqt", "Время")}</th><th>${L("Xodim", "Сотрудник")}</th><th>${L("Roli", "Роль")}</th><th>${L("Harakat", "Действие")}</th><th>${L("Tafsilotlar", "Детали")}</th></tr>`;
    tbody.innerHTML = rows.length ? rows.map((a) => `
      <tr>
        <td class="nowrap">${new Date(a.created_at).toLocaleString('uz-UZ')}</td>
        <td><b>${esc(a.user_name)}</b></td>
        <td>${a.user_role === 'admin' ? '<span class="badge badge-info">Admin</span>' : '<span class="badge badge-free">Kassir</span>'}</td>
        <td><b>${esc(a.action)}</b></td>
        <td>${esc(a.details || '—')}</td>
      </tr>
    `).join('') : `<tr><td colspan="5" style="color:var(--muted);">Ma'lumot topilmadi</td></tr>`;
  }
}
function openArchiveSessionReceipt(idx) {
  const s = (window._archSessions || [])[idx];
  if (!s) return;
  showReceipt({
    id: s.id,
    title: s.table_name,
    started_at: s.started_at,
    ended_at: s.ended_at || s.started_at,
    duration_minutes: s.duration_minutes,
    table_amount: s.table_amount,
    bar_amount: s.bar_amount,
    bar_summary: s.bar_summary,
    bar_items: s.bar_items || [],
    discount_amount: s.discount_amount || 0,
    total_amount: s.total_amount,
    payment_method: s.payment_method,
    losses: s.losses || [],
  });
}
function openArchiveBarReceipt(idx) {
  const r = (window._archBarSales || [])[idx];
  if (!r) return;
  showReceipt({
    id: `B-${r.id}`,
    title: 'Bar savdosi',
    ended_at: r.created_at,
    bar_amount: r.total_amount,
    bar_summary: r.items_summary,
    bar_items: r.bar_items || [],
    total_amount: r.total_amount,
    payment_method: r.payment_method,
  });
}

async function exportArchiveCsv() {
  const params = new URLSearchParams();
  const df = document.getElementById('arch-from').value;
  const dt = document.getElementById('arch-to').value;
  if (df) params.set('date_from', df);
  if (dt) params.set('date_to', dt);
  const qs = params.toString() ? `?${params.toString()}` : '';
  const res = await fetch(`/api/archive/export/csv${qs}`, {
    headers: { Authorization: `Bearer ${state.token}` },
  });
  if (!res.ok) return showToast('Yuklab olishda xatolik');
  const blob = await res.blob();
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = 'billiard_arxiv.csv';
  a.click();
  URL.revokeObjectURL(url);
}

// Reports (Admin)
async function loadReports() {
  const [analytics, history, susp] = await Promise.all([
    api('/api/shifts/analytics'),
    api('/api/shifts/history'),
    api('/api/shifts/audit-suspicious').catch(() => ({ cashier_summary: [], short_cancels: [], hourly_discounts: [], alerts: [] })),
  ]);
  document.getElementById('analytics-cards').innerHTML = `
    <div class="stat-card">
      <div class="stat-icon green">📈</div>
      <div>
        <div class="stat-label">Bugungi tushum</div>
        <div class="stat-value green">${fmtNum(analytics.today.total_revenue)}</div>
        <div class="stat-sub">Sof foyda: <b>${fmtNum(analytics.today.net_profit || 0)}</b> · Xarajat: ${fmtNum(analytics.today.expenses_total || 0)}</div>
      </div>
    </div>
    <div class="stat-card">
      <div class="stat-icon slate">📅</div>
      <div>
        <div class="stat-label">7 kunlik P&amp;L</div>
        <div class="stat-value">${fmtNum(analytics.last_7_days.net_profit || 0)}</div>
        <div class="stat-sub">Tushum: ${fmtNum(analytics.last_7_days.total_revenue)} · Tannarx: ${fmtNum(analytics.last_7_days.bar_cogs || 0)}</div>
      </div>
    </div>
    <div class="stat-card">
      <div class="stat-icon green">💎</div>
      <div>
        <div class="stat-label">Oylik Sof Foyda (P&amp;L)</div>
        <div class="stat-value green">${fmtNum(analytics.month.net_profit || 0)}</div>
        <div class="stat-sub">Tushum: ${fmtNum(analytics.month.total_revenue)} − Xarajat: ${fmtNum((analytics.month.bar_cogs || 0) + (analytics.month.expenses_total || 0))}</div>
      </div>
    </div>
    <div class="stat-card">
      <div class="stat-icon red">📒</div>
      <div>
        <div class="stat-label">Jami qarzdorlik</div>
        <div class="stat-value red">${fmtNum(state.debtSummary.total)}</div>
        <div class="stat-sub">${state.debtSummary.count} ta qarzdor</div>
      </div>
    </div>
  `;

  // 7-day bar chart & Payment breakdown
  const maxDay = Math.max(1, ...analytics.daily_chart.map((d) => d.total));
  const pb = analytics.payment_breakdown || { cash: 0, card: 0, transfer: 0, debt: 0 };
  const pbTotal = Math.max(1, pb.cash + pb.card + pb.transfer + pb.debt);
  const payRows = [
    { label: 'Naqd pul', val: pb.cash, color: 'var(--primary-bright)' },
    { label: 'Plastik karta', val: pb.card, color: '#38bdf8' },
    { label: "Click / Payme", val: pb.transfer, color: '#a78bfa' },
    { label: 'Qarzga yozilgan', val: pb.debt, color: '#f87171' },
  ];

  document.getElementById('reports-charts-row').innerHTML = `
    <div class="table-card">
      <div class="panel-header"><h3>Oxirgi 7 kunlik tushum dinamikasi</h3></div>
      <div class="bar-chart">
        ${analytics.daily_chart.map((d) => {
          const hPct = Math.max(4, Math.round((d.total / maxDay) * 100));
          const shortVal = d.total >= 1000 ? Math.round(d.total / 1000) + 'k' : d.total;
          return `
            <div class="bar-col">
              <div class="bar-val">${shortVal}</div>
              <div class="bar-fill" style="height:${hPct}%"></div>
              <div class="bar-lbl">${d.date}</div>
            </div>
          `;
        }).join('')}
      </div>
    </div>
    <div class="table-card">
      <div class="panel-header"><h3>Oylik to'lov turlari taqsimoti</h3></div>
      <div class="breakdown-list">
        ${payRows.map((p) => {
          const pct = Math.round((p.val / pbTotal) * 100);
          return `
            <div class="breakdown-item">
              <div class="top"><span>${p.label}</span><b>${fmt(p.val)} (${pct}%)</b></div>
              <div class="progress-track"><div class="progress-fill" style="width:${pct}%;background:${p.color}"></div></div>
            </div>
          `;
        }).join('')}
      </div>
    </div>
  `;

  document.getElementById('recent-sessions-tbody').innerHTML = analytics.recent_sessions.map((s) => `
    <tr>
      <td>#${s.id}</td><td>${s.table_name}</td>
      <td class="nowrap">${fmt(s.table_amount)}</td><td class="nowrap">${fmt(s.bar_amount)}</td>
      <td class="nowrap"><b>${fmt(s.total_amount)}</b></td><td>${s.payment_method}</td>
    </tr>
  `).join('');

  document.getElementById('shifts-history-tbody').innerHTML = history.map((h) => {
    const diff = h.closing_cash !== null ? (h.closing_cash - h.expected_cash) : null;
    const diffHtml = diff === null
      ? '—'
      : `<span style="color:${diff < 0 ? 'var(--danger)' : 'var(--primary-bright)'}">${diff >= 0 ? '+' : ''}${fmt(diff)}</span>`;
    return `
      <tr>
        <td>#${h.id}</td><td>${h.opened_by}</td><td class="nowrap">${new Date(h.opened_at).toLocaleString('uz-UZ')}</td>
        <td>${h.sessions_count}</td><td class="nowrap">${fmt(h.table_revenue)}</td><td class="nowrap">${fmt(h.bar_revenue)}</td>
        <td class="nowrap"><b>${fmt(h.total_revenue)}</b></td><td class="nowrap">${diffHtml}</td>
        <td>${h.status === 'open' ? '<span class="badge badge-occupied">Ochiq</span>' : '<span class="badge badge-free">Yopiq</span>'}</td>
      </tr>
    `;
  }).join('');

  const auditEl = document.getElementById('anti-theft-audit-card');
  if (auditEl) {
    const maxDisc = Math.max(1, ...(susp.hourly_discounts || []).map((x) => x.amount));
    const discBars = (susp.hourly_discounts || []).length
      ? susp.hourly_discounts.map((d) => {
          const pct = Math.max(10, Math.round((d.amount / maxDisc) * 100));
          return `<div class="bar-col"><div class="bar-val">${Math.round(d.amount / 1000)}k</div><div class="bar-fill" style="height:${pct}%;background:linear-gradient(180deg,#ef4444,#991b1b);"></div><div class="bar-lbl">${d.hour}</div></div>`;
        }).join('')
      : `<div style="color:var(--muted);font-size:13px;padding:12px;">Chegirma anomaliyalari yo'q ✅</div>`;
    const cashierRows = (susp.cashier_summary || []).length
      ? susp.cashier_summary.map((c) => `<tr><td><b>${esc(c.cashier)}</b></td><td><span style="color:#f87171;font-weight:700;">${c.short_cancels} ta</span></td><td>${c.total_cancels} ta</td></tr>`).join('')
      : `<tr><td colspan="3" style="color:var(--muted);text-align:center;">Shubhali bekor qilishlar yo'q ✅</td></tr>`;
    auditEl.innerHTML = `
      <div class="panel-header"><h3>🛡 Anti-o'g'irlik &amp; Shubhali amallar auditi (30 kun)</h3></div>
      <div class="charts-grid">
        <div>
          <div style="font-size:12px;color:#fca5a5;font-weight:700;margin-bottom:8px;">Chegirmalar soatlar bo'yicha (qizil grafik)</div>
          <div class="bar-chart" style="min-height:130px;">${discBars}</div>
        </div>
        <div>
          <div style="font-size:12px;color:#fca5a5;font-weight:700;margin-bottom:8px;">Kassirlar bo'yicha &lt;2 daqiqada bekor qilinganlar</div>
          <table class="data-table"><thead><tr><th>Kassir</th><th>&lt;2 daq bekor</th><th>Jami bekor</th></tr></thead><tbody>${cashierRows}</tbody></table>
        </div>
      </div>
    `;
  }
}

// Relays (Admin)
async function loadRelaysTab() {
  await loadTables();
  const [logs, tuya, alerts] = await Promise.all([
    api('/api/relays/logs'),
    api('/api/relays/tuya-config'),
    api('/api/relays/alerts').catch(() => []),
  ]);
  document.getElementById('tuya-access-id').value = tuya.access_id || '';
  document.getElementById('tuya-access-secret').value = '';
  document.getElementById('tuya-access-secret').placeholder = tuya.has_secret ? "Saqlangan (o'zgartirish uchun yozing)" : '2-kalitni kiriting';
  document.getElementById('tuya-region').value = tuya.region_url || 'https://openapi.tuyaeu.com';
  document.getElementById('tuya-enabled').value = tuya.is_enabled ? 'true' : 'false';
  if (document.getElementById('tuya-heartbeat')) document.getElementById('tuya-heartbeat').value = tuya.heartbeat_enabled === false ? 'false' : 'true';
  if (document.getElementById('tuya-tg-token')) {
    document.getElementById('tuya-tg-token').value = '';
    document.getElementById('tuya-tg-token').placeholder = tuya.has_owner_tg ? 'Saqlangan' : 'Bot token';
  }
  if (document.getElementById('tuya-tg-chat')) document.getElementById('tuya-tg-chat').value = tuya.owner_telegram_chat_id || '';
  const whHint = document.getElementById('tuya-tg-webhook-hint');
  if (whHint && state.user) {
    whHint.textContent = `Telegram bot webhook: https://biliard.samr.uz/api/public/telegram-webhook/${state.user.club_code}`;
  }

  const alertsBox = document.getElementById('anti-theft-alerts-box');
  if (alertsBox) {
    const unresolved = alerts.filter((a) => !a.is_resolved);
    if (unresolved.length) {
      alertsBox.style.display = 'block';
      alertsBox.innerHTML = `<div class="panel-header"><h3 style="color:#f87171;">🚨 Anti-o'g'irlik ogohlantirishlari (${unresolved.length})</h3></div>` +
        unresolved.slice(0, 8).map((a) => `
          <div style="display:flex;justify-content:space-between;align-items:center;gap:10px;padding:8px 0;border-bottom:1px solid var(--border);">
            <div><b style="color:#fca5a5;">${esc(a.message)}</b><div style="font-size:11.5px;color:var(--muted);">${new Date(a.created_at).toLocaleString('uz-UZ')}</div></div>
            <button class="btn btn-outline btn-sm" onclick="resolveAntiTheftAlert(${a.id})">✓ Ko'rildi</button>
          </div>
        `).join('');
    } else {
      alertsBox.style.display = 'none';
    }
  }

  const isTuyaActive = tuya.is_enabled && tuya.access_id;
  const banner = document.getElementById('tuya-banner');
  banner.classList.toggle('active', Boolean(isTuyaActive));
  document.getElementById('tuya-banner-title').textContent = isTuyaActive
    ? '✅ Tuya Wi-Fi relelar ulangan'
    : '💡 Simulyatsiya rejimi (Rele ulanmagan)';
  document.getElementById('tuya-banner-sub').textContent = isTuyaActive
    ? "O'yin boshlanganda va yopilganda stol chiroqlari avtomatik boshqariladi."
    : "Hozircha chiroqlar ekranda sinab ko'riladi. Haqiqiy relelarni ulash uchun o'ngdagi tugmani bosing.";

  const onCount = state.tables.filter((t) => t.light_on).length;
  document.getElementById('relay-counts').innerHTML = `
    <span>${onCount} ta yoniq</span>
    <span>${state.tables.length - onCount} ta o'chiq</span>
  `;

  document.getElementById('relay-cards-grid').innerHTML = state.tables.map((t) => {
    const connected = Boolean(t.tuya_device_id);
    return `
      <div class="billiard-card ${t.light_on ? 'light-active' : ''}">
        <div class="card-head">
          <div class="card-title-wrap">
            <div class="bulb-icon">${t.light_on ? '💡' : '🌑'}</div>
            <div>
              <div class="table-title">${t.name}</div>
              <div style="font-size:11.5px;color:var(--muted);">${connected ? `✅ Rele ulangan (...${t.tuya_device_id.slice(-5)})` : 'Rele ulanmagan'}</div>
            </div>
          </div>
          <span class="badge ${t.light_on ? 'badge-reserved' : 'badge-free'}">${t.light_on ? 'Yoniq' : "O'chiq"}</span>
        </div>
        <div class="card-actions" style="margin-top:8px;">
          <button class="btn ${t.light_on ? 'btn-outline' : 'btn-primary'} btn-sm" onclick="toggleRelay(${t.id}, ${!t.light_on})">
            ${t.light_on ? "🌑 Chiroqni o'chirish" : '💡 Chiroqni yoqish'}
          </button>
          <button class="btn btn-outline btn-sm" style="flex:0 0 auto;" onclick="openBindRelayModal(${t.id})" title="Rele ulash">⚙</button>
        </div>
      </div>
    `;
  }).join('');

  const triggerText = { session_start: "O'yin boshlandi", session_stop: "O'yin yopildi", manual: "Qo'lda" };
  document.getElementById('relay-logs-tbody').innerHTML = logs.map((l) => `
    <tr>
      <td class="nowrap">${new Date(l.created_at).toLocaleTimeString('uz-UZ')}</td>
      <td><b>${l.table_name}</b></td>
      <td>${l.action === 'ON' ? '💡 Yoqildi' : "🌑 O'chirildi"}</td>
      <td>${triggerText[l.trigger] || l.trigger}</td>
      <td>${l.success ? '✅ Bajarildi' : `❌ ${l.message}`}</td>
    </tr>
  `).join('');
}
function openTuyaSetupModal() {
  openModal('modal-tuya-setup');
}
function openBindRelayModal(tableId) {
  const t = state.tables.find((x) => x.id === tableId);
  if (!t) return;
  document.getElementById('bind-tbl-id').value = t.id;
  document.getElementById('bind-relay-title').textContent = `${t.name} — Rele va Datchik`;
  document.getElementById('bind-tuya-id').value = t.tuya_device_id || '';
  if (document.getElementById('bind-local-ip')) document.getElementById('bind-local-ip').value = t.tuya_local_ip || '';
  if (document.getElementById('bind-local-key')) {
    document.getElementById('bind-local-key').value = '';
    document.getElementById('bind-local-key').placeholder = t.has_local_key ? 'Saqlangan' : '16 belgili kalit';
  }
  if (document.getElementById('bind-pir-id')) document.getElementById('bind-pir-id').value = t.pir_sensor_id || '';
  openModal('modal-bind-relay');
}
document.getElementById('bind-relay-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const id = document.getElementById('bind-tbl-id').value;
  const payload = {
    tuya_device_id: document.getElementById('bind-tuya-id').value.trim() || null,
    tuya_local_ip: document.getElementById('bind-local-ip')?.value.trim() || null,
    pir_sensor_id: document.getElementById('bind-pir-id')?.value.trim() || null,
  };
  const lkey = document.getElementById('bind-local-key')?.value.trim();
  if (lkey) payload.tuya_local_key = lkey;
  await api(`/api/tables/${id}`, { method: 'PUT', body: JSON.stringify(payload) });
  closeAllModals();
  await loadRelaysTab();
  showToast('Stol relesi va datchigi saqlandi');
});
document.getElementById('tuya-config-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  await api('/api/relays/tuya-config', {
    method: 'PUT',
    body: JSON.stringify({
      access_id: document.getElementById('tuya-access-id').value.trim(),
      access_secret: document.getElementById('tuya-access-secret').value.trim() || null,
      region_url: document.getElementById('tuya-region').value,
      is_enabled: document.getElementById('tuya-enabled').value === 'true',
      heartbeat_enabled: document.getElementById('tuya-heartbeat')?.value !== 'false',
      owner_telegram_bot_token: document.getElementById('tuya-tg-token')?.value.trim() || null,
      owner_telegram_chat_id: document.getElementById('tuya-tg-chat')?.value.trim() || null,
    }),
  });
  closeAllModals();
  await loadRelaysTab();
  showToast('Tuya va Telegram sozlamalari saqlandi');
});
async function runHeartbeatCheck() {
  const res = await api('/api/relays/heartbeat', { method: 'POST' });
  showToast(res.alerts_triggered ? `🚨 ${res.alerts_triggered} ta dastursiz chiroq o'chirildi!` : '✅ Barcha bo‘sh stollar chirog‘i joyida');
  await loadRelaysTab();
}
async function resolveAntiTheftAlert(id) {
  await api(`/api/relays/alerts/${id}/resolve`, { method: 'POST' });
  await loadRelaysTab();
}
async function toggleRelay(tableId, turnOn) {
  const res = await api(`/api/relays/${tableId}/toggle`, { method: 'POST', body: JSON.stringify({ turn_on: turnOn }) });
  showToast(res.message);
  await loadRelaysTab();
}
async function turnOffAllLights() {
  const res = await api('/api/relays/all-off', { method: 'POST' });
  showToast(`${res.turned_off} ta stol chirog'i o'chirildi`);
  await loadRelaysTab();
}

// Users / Staff (Admin)
state.usersList = [];
function toggleRolePinVisibility(selectId, groupId, noteId) {
  const isCashier = document.getElementById(selectId).value === 'cashier';
  const group = document.getElementById(groupId);
  const note = document.getElementById(noteId);
  if (group) group.classList.toggle('hidden', !isCashier);
  if (note) note.classList.toggle('hidden', isCashier);
}
async function loadUsers() {
  const users = await api('/api/auth/users');
  state.usersList = users;
  document.getElementById('users-tbody').innerHTML = users.map((u) => `
    <tr>
      <td>#${u.id}</td>
      <td><b>${esc(u.username)}</b></td>
      <td>${esc(u.full_name)}</td>
      <td>${u.role === 'admin' ? '👑 Admin' : '💵 Kassir'}</td>
      <td>${u.role === 'admin' ? '<span style="color:var(--muted);font-size:12px;">🔒 Login/Parol</span>' : (u.has_pin ? '<span class="badge badge-occupied">Bor</span>' : '<span style="color:var(--muted);font-size:12px;">Yo\'q</span>')}</td>
      <td>${u.is_active ? '<span class="badge badge-occupied">Faol</span>' : '<span class="badge badge-free">Bloklangan</span>'}</td>
      <td class="nowrap">
        <button class="btn btn-outline btn-sm" onclick="openEditUserModal(${u.id})">⚙ Sozlash</button>
        ${u.id !== state.user.id ? `
          <button class="btn btn-outline btn-sm" onclick="toggleUserActive(${u.id}, ${!u.is_active})">${u.is_active ? 'Bloklash' : 'Faollashtirish'}</button>
        ` : ''}
      </td>
    </tr>
  `).join('');
}
function openEditUserModal(id) {
  const u = state.usersList.find((x) => x.id === id);
  if (!u) return;
  const isSelf = u.id === state.user.id;
  document.getElementById('edit-usr-id').value = u.id;
  document.getElementById('edit-usr-username').value = u.username;
  document.getElementById('edit-usr-fullname').value = u.full_name;
  document.getElementById('edit-usr-role').value = u.role;
  document.getElementById('edit-usr-role').disabled = isSelf;
  document.getElementById('edit-usr-active').value = String(!!u.is_active);
  document.getElementById('edit-usr-active').disabled = isSelf;
  document.getElementById('edit-usr-password').value = '';
  document.getElementById('edit-usr-pin').value = '';
  document.getElementById('edit-usr-clear-pin').checked = false;
  toggleRolePinVisibility('edit-usr-role', 'edit-usr-pin-group', 'edit-usr-pin-note');
  openModal('modal-edit-user');
}
document.getElementById('edit-user-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const id = document.getElementById('edit-usr-id').value;
  const role = document.getElementById('edit-usr-role').value;
  const pwd = document.getElementById('edit-usr-password').value;
  const pin = document.getElementById('edit-usr-pin').value.trim();
  const clearPin = document.getElementById('edit-usr-clear-pin').checked;
  try {
    await api(`/api/auth/users/${id}`, {
      method: 'PUT',
      body: JSON.stringify({
        username: document.getElementById('edit-usr-username').value.trim(),
        full_name: document.getElementById('edit-usr-fullname').value.trim(),
        role,
        is_active: document.getElementById('edit-usr-active').value === 'true',
        password: pwd || null,
        pin: role === 'cashier' && !clearPin ? (pin || null) : null,
        clear_pin: role === 'cashier' ? clearPin : false,
      }),
    });
    closeAllModals();
    await loadUsers();
    showToast('Xodim sozlamalari saqlandi');
  } catch (err) {
    showToast(err.message);
  }
});
async function toggleUserActive(userId, active) {
  await api(`/api/auth/users/${userId}`, { method: 'PUT', body: JSON.stringify({ is_active: active }) });
  await loadUsers();
  showToast(active ? 'Xodim faollashtirildi' : 'Xodim bloklandi');
}
document.getElementById('add-user-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const role = document.getElementById('usr-role').value;
  try {
    await api('/api/auth/users', {
      method: 'POST',
      body: JSON.stringify({
        full_name: document.getElementById('usr-fullname').value.trim(),
        username: document.getElementById('usr-username').value.trim(),
        password: document.getElementById('usr-password').value,
        pin: role === 'cashier' ? (document.getElementById('usr-pin').value.trim() || null) : null,
        role,
      }),
    });
    e.target.reset();
    toggleRolePinVisibility('usr-role', 'add-usr-pin-group', 'add-usr-pin-note');
    closeAllModals();
    await loadUsers();
    showToast("Yangi xodim qo'shildi");
  } catch (err) {
    showToast(err.message);
  }
});

document.getElementById('receipt-config-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  try {
    state.receiptConfig = await api('/api/receipt-config', {
      method: 'PUT',
      body: JSON.stringify({
        paper_width: document.getElementById('rcpt-width').value,
        auto_open: document.getElementById('rcpt-auto-open').value === 'true',
        auto_print: document.getElementById('rcpt-auto-print').value === 'true',
        printer_name: document.getElementById('rcpt-printer-name').value.trim() || 'Standart USB / Brauzer printer',
        header_text: document.getElementById('rcpt-header').value.trim(),
        footer_text: document.getElementById('rcpt-footer').value.trim() || 'Tashrifingiz uchun rahmat!',
      }),
    });
    showToast('Printer va chek sozlamalari saqlandi');
  } catch (err) {
    showToast(err.message);
  }
});
function testPrintReceipt() {
  showReceipt({
    id: 'TEST-01',
    title: 'Stol #1 (Sinov)',
    ended_at: new Date().toISOString(),
    duration_minutes: 85,
    table_amount: 70800,
    bar_amount: 20000,
    bar_summary: 'Fanta x2',
    bar_items: [{ name: 'Fanta', quantity: 2, unit_price: 10000, total_price: 20000 }],
    total_amount: 90800,
    payment_method: 'cash',
  }, true);
}

// Settings (Admin)
async function loadTariffs() {
  state.tariffs = await api('/api/tariffs');
}
async function loadSettings() {
  await Promise.all([loadTariffs(), loadTables()]);
  const typeLabel = { russian: 'Rus biliardi', pool: 'Pool', snooker: 'Snuker', vip: 'VIP Kabina' };
  document.getElementById('tariffs-grid').innerHTML = state.tariffs.map((t) => `
    <div class="tariff-card">
      <div class="tariff-card-head">
        <div>
          <div class="tariff-card-title">${esc(t.name)}</div>
          <div class="tariff-card-hours">Kunduz: ${t.day_start_hour}:00 – ${t.night_start_hour}:00</div>
        </div>
        <button class="btn btn-outline btn-sm" onclick="openEditTariffModal(${t.id})">✎ Tahrirlash</button>
      </div>
      <div class="tariff-prices">
        <div class="tariff-price-box">
          <div class="tariff-price-lbl">☀️ Kunduzgi</div>
          <div class="tariff-price-val">${fmt(t.day_rate)} so'm</div>
        </div>
        <div class="tariff-price-box night">
          <div class="tariff-price-lbl">🌙 Tungi</div>
          <div class="tariff-price-val">${fmt(t.night_rate)} so'm</div>
        </div>
      </div>
      <div class="tariff-card-meta">
        <span>Minimal: ${t.min_minutes || 0} daq</span>
        <span>Qadam: ${t.round_step_minutes || 1} daq</span>
      </div>
    </div>
  `).join('');

  document.getElementById('settings-tables-grid').innerHTML = state.tables.map((t) => `
    <div class="settings-table-card">
      <div class="settings-table-head">
        <div>
          <div class="settings-table-name">${esc(t.name)}</div>
          <span class="info-chip" style="margin-top:4px;display:inline-block;">${typeLabel[t.table_type] || t.table_type}</span>
        </div>
        <button class="btn btn-outline btn-sm" onclick="openEditTableModal(${t.id})">✎</button>
      </div>
      <div class="settings-table-rows">
        <div class="settings-table-row">
          <span>Tarif:</span>
          <b>${esc(t.tariff.name)}</b>
        </div>
        <div class="settings-table-row">
          <span>Soatbay:</span>
          <b>${fmt(t.tariff.day_rate)} / ${fmt(t.tariff.night_rate)}</b>
        </div>
        <div class="settings-table-row">
          <span>Chiroq / Rele:</span>
          <b>${t.tuya_device_id ? `Tuya ...${t.tuya_device_id.slice(-6)}` : (t.relay_url ? 'HTTP Rele' : 'Simulyatsiya')}</b>
        </div>
      </div>
    </div>
  `).join('');
}

async function loadReceiptSettingsTab() {
  await loadReceiptConfig();
  const cfg = state.receiptConfig || {};
  document.getElementById('rcpt-width').value = cfg.paper_width || '80mm';
  document.getElementById('rcpt-auto-open').value = cfg.auto_open ? 'true' : 'false';
  document.getElementById('rcpt-auto-print').value = cfg.auto_print ? 'true' : 'false';
  document.getElementById('rcpt-printer-name').value = cfg.printer_name || '';
  document.getElementById('rcpt-header').value = cfg.header_text || '';
  document.getElementById('rcpt-footer').value = cfg.footer_text || '';
  renderReceiptPreview();
}

function renderReceiptPreview() {
  const el = document.getElementById('receipt-live-preview');
  if (!el) return;
  const width = document.getElementById('rcpt-width')?.value || '80mm';
  const header = document.getElementById('rcpt-header')?.value.trim() || '';
  const footer = document.getElementById('rcpt-footer')?.value.trim() || 'Tashrifingiz uchun rahmat!';
  const clubName = (state.user && state.user.club_name) ? state.user.club_name : 'SAMR Biliard';
  const badge = document.getElementById('rcpt-preview-badge');
  if (badge) badge.textContent = width;
  el.style.maxWidth = width === '58mm' ? '230px' : '305px';
  el.innerHTML = `
    <div style="text-align:center;font-weight:900;font-size:17px;letter-spacing:1px;">${esc(clubName.toUpperCase())}</div>
    ${header ? `<div style="text-align:center;font-size:10.5px;color:#4b5563;margin-top:2px;">${esc(header)}</div>` : ''}
    <div style="text-align:center;font-weight:800;font-style:italic;font-size:14px;margin-top:4px;">Rahmat!</div>
    <div style="text-align:center;font-size:10px;color:#374151;">O'yin uchun tashakkur!</div>
    <div style="border-top:1px dashed #9ca3af;margin:6px 0;"></div>
    <table class="receipt-tbl" style="font-size:10.5px;">
      <thead><tr><th>№</th><th>Xizmat / Nomi</th><th class="c">Soni</th><th class="r">Narxi</th><th class="r">Jami</th></tr></thead>
      <tbody>
        <tr><td>1</td><td>Stol #1</td><td class="c">${fmtDuration(85)}</td><td class="r">50 000</td><td class="r"><b>70 800</b></td></tr>
        <tr><td>2</td><td>Fanta</td><td class="c">2</td><td class="r">10 000</td><td class="r"><b>20 000</b></td></tr>
      </tbody>
    </table>
    <div style="border-top:1px dashed #9ca3af;margin:6px 0;"></div>
    <div class="receipt-total" style="font-size:13.5px;padding:6px 8px;"><span>Jami:</span><span>90 800 so'm</span></div>
    <div style="border-top:1px dashed #9ca3af;margin:6px 0;"></div>
    <div style="text-align:center;font-size:10.5px;font-style:italic;font-weight:700;">${esc(footer)}</div>
  `;
}
function openEditTariffModal(id) {
  const t = state.tariffs.find((x) => x.id === id);
  if (!t) return;
  document.getElementById('edit-tariff-id').value = t.id;
  document.getElementById('edit-tariff-name').value = t.name;
  document.getElementById('edit-tariff-day').value = t.day_rate;
  document.getElementById('edit-tariff-night').value = t.night_rate;
  document.getElementById('edit-tariff-day-h').value = t.day_start_hour;
  document.getElementById('edit-tariff-night-h').value = t.night_start_hour;
  openModal('modal-edit-tariff');
}
document.getElementById('edit-tariff-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const id = document.getElementById('edit-tariff-id').value;
  await api(`/api/tariffs/${id}`, {
    method: 'PUT',
    body: JSON.stringify({
      name: document.getElementById('edit-tariff-name').value,
      day_rate: Number(document.getElementById('edit-tariff-day').value),
      night_rate: Number(document.getElementById('edit-tariff-night').value),
      day_start_hour: Number(document.getElementById('edit-tariff-day-h').value),
      night_start_hour: Number(document.getElementById('edit-tariff-night-h').value),
    }),
  });
  closeAllModals();
  await loadSettings();
  showToast('Tarif yangilandi');
});
function openEditTableModal(id) {
  const t = state.tables.find((x) => x.id === id);
  if (!t) return;
  document.getElementById('edit-tbl-id').value = t.id;
  document.getElementById('edit-tbl-name').value = t.name;
  document.getElementById('edit-tbl-type').value = t.table_type;
  document.getElementById('edit-tbl-tariff-id').innerHTML = state.tariffs.map((tr) => `<option value="${tr.id}">${tr.name}</option>`).join('');
  document.getElementById('edit-tbl-tariff-id').value = t.tariff.id;
  document.getElementById('edit-tbl-tuya-id').value = t.tuya_device_id || '';
  document.getElementById('edit-tbl-relay-url').value = t.relay_url || '';
  openModal('modal-edit-table');
}
document.getElementById('edit-table-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const id = document.getElementById('edit-tbl-id').value;
  await api(`/api/tables/${id}`, {
    method: 'PUT',
    body: JSON.stringify({
      name: document.getElementById('edit-tbl-name').value,
      table_type: document.getElementById('edit-tbl-type').value,
      tariff_id: Number(document.getElementById('edit-tbl-tariff-id').value),
      tuya_device_id: document.getElementById('edit-tbl-tuya-id').value.trim() || null,
      relay_url: document.getElementById('edit-tbl-relay-url').value.trim() || null,
    }),
  });
  closeAllModals();
  await loadSettings();
  showToast('Stol yangilandi');
});
document.getElementById('add-tariff-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  try {
    await api('/api/tariffs', {
      method: 'POST',
      body: JSON.stringify({
        name: document.getElementById('tariff-name').value,
        day_rate: Number(document.getElementById('tariff-day').value),
        night_rate: Number(document.getElementById('tariff-night').value),
        weekend_rate: Number(document.getElementById('tariff-weekend')?.value || 0) || null,
        day_start_hour: Number(document.getElementById('tariff-day-h').value),
        night_start_hour: Number(document.getElementById('tariff-night-h').value),
      }),
    });
    closeAllModals();
    await loadSettings();
    showToast("Tarif qo'shildi");
  } catch (err) {
    showToast(err.message);
  }
});
function openAddTableModal() {
  document.getElementById('tbl-tariff-id').innerHTML = state.tariffs.map((t) => `<option value="${t.id}">${t.name}</option>`).join('');
  openModal('modal-add-table');
}
document.getElementById('add-table-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  try {
    await api('/api/tables', {
      method: 'POST',
      body: JSON.stringify({
        name: document.getElementById('tbl-name').value,
        table_type: document.getElementById('tbl-type').value,
        tariff_id: Number(document.getElementById('tbl-tariff-id').value),
        tuya_device_id: document.getElementById('tbl-tuya-id').value.trim() || null,
        relay_url: document.getElementById('tbl-relay-url').value.trim() || null,
      }),
    });
    closeAllModals();
    await loadSettings();
    showToast("Yangi stol qo'shildi");
  } catch (err) {
    showToast(err.message);
  }
});

// SuperAdmin: Clubs (SaaS)
state.clubsList = [];
state.saasPlans = [];
async function loadClubs() {
  const [clubs, plans] = await Promise.all([api('/api/clubs'), api('/api/plans')]);
  state.clubsList = clubs;
  state.saasPlans = plans;
  const activeClubs = clubs.filter((c) => c.is_active && !c.expired);
  const blockedOrExp = clubs.length - activeClubs.length;
  const totalTables = clubs.reduce((a, c) => a + (c.tables_count || 0), 0);
  const activeTables = clubs.reduce((a, c) => a + (c.active_tables_count || 0), 0);
  const mrr = activeClubs.reduce((a, c) => a + (c.plan_price || 0), 0);
  document.getElementById('clubs-summary').innerHTML = `
    <div class="stat-card"><div class="stat-icon slate">🏢</div><div><div class="stat-label">Jami / Faol klublar</div><div class="stat-value">${clubs.length} / <span style="color:var(--primary-bright);">${activeClubs.length}</span></div><div class="stat-sub">${blockedOrExp} ta blok yoki tugagan</div></div></div>
    <div class="stat-card"><div class="stat-icon green">💎</div><div><div class="stat-label">Oylik SaaS tushum (MRR)</div><div class="stat-value green">${fmtNum(mrr)}</div><div class="stat-sub">so'm / oy</div></div></div>
    <div class="stat-card"><div class="stat-icon slate">🎱</div><div><div class="stat-label">Jami stollar</div><div class="stat-value">${totalTables} ta</div><div class="stat-sub">${activeTables} ta hozir o'yinda</div></div></div>
  `;
  renderClubsTable();
}
function copyClubCode(code) {
  navigator.clipboard?.writeText(code);
  showToast(`Klub ID nusxalandi: #${code}`);
}
async function downloadDbBackup() {
  try {
    const res = await fetch('/api/clubs/backup', {
      headers: { Authorization: `Bearer ${state.token}` },
    });
    if (!res.ok) throw new Error('Backup yuklashda xatolik');
    const blob = await res.blob();
    const disp = res.headers.get('Content-Disposition') || '';
    const match = disp.match(/filename="([^"]+)"/);
    const filename = match ? match[1] : `billiard_pro_backup_${Date.now()}.db`;
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    a.remove();
    URL.revokeObjectURL(url);
    showToast('Zaxira nusxa yuklab olindi');
  } catch (err) {
    showToast(err.message);
  }
}
async function exportDebtorsCsv() {
  try {
    const res = await fetch('/api/debtors/export-csv', {
      headers: { Authorization: `Bearer ${state.token}` },
    });
    if (!res.ok) throw new Error('CSV yuklashda xatolik');
    const blob = await res.blob();
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = 'qarzdorlar.csv';
    document.body.appendChild(a);
    a.click();
    a.remove();
    URL.revokeObjectURL(url);
    showToast('Qarzdorlar ro‘yxati yuklandi');
  } catch (err) {
    showToast(err.message);
  }
}
async function openBackupConfigModal() {
  const cfg = await api('/api/clubs/backup-config');
  document.getElementById('bkp-bot-token').value = '';
  document.getElementById('bkp-chat-id').value = cfg.telegram_chat_id || '';
  document.getElementById('bkp-auto-enabled').checked = !!cfg.auto_backup_enabled;
  document.getElementById('bkp-sync-key').value = cfg.backup_sync_key || '';
  document.getElementById('bkp-last-info').textContent = cfg.last_backup_at
    ? `Oxirgi backup: ${new Date(cfg.last_backup_at).toLocaleString('uz-UZ')} (${cfg.last_backup_status})`
    : 'Hali avtomatik backup yuborilmagan';
  openModal('modal-backup-config');
}
document.getElementById('backup-config-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  try {
    await api('/api/clubs/backup-config', {
      method: 'PUT',
      body: JSON.stringify({
        telegram_bot_token: document.getElementById('bkp-bot-token').value.trim(),
        telegram_chat_id: document.getElementById('bkp-chat-id').value.trim(),
        auto_backup_enabled: document.getElementById('bkp-auto-enabled').checked,
      }),
    });
    closeAllModals();
    showToast('Zaxira sozlamalari saqlandi');
  } catch (err) {
    showToast(err.message);
  }
});
async function sendBackupToTelegramNow() {
  try {
    await api('/api/clubs/backup/send-telegram', { method: 'POST' });
    showToast('Zaxira nusxa Telegramga yuborildi!');
    await openBackupConfigModal();
  } catch (err) {
    showToast(err.message);
  }
}
function renderClubsTable() {
  const q = (document.getElementById('club-search-input')?.value || '').trim().toLowerCase();
  const stFilter = document.getElementById('club-status-filter')?.value || 'all';
  const filtered = (state.clubsList || []).filter((c) => {
    const matchQ = !q || c.name.toLowerCase().includes(q) || c.club_code.includes(q) || (c.owner_phone || '').toLowerCase().includes(q);
    const isOk = c.is_active && !c.expired;
    const matchS = stFilter === 'all' || (stFilter === 'active' && isOk) || (stFilter === 'problem' && !isOk);
    return matchQ && matchS;
  });
  const grid = document.getElementById('clubs-grid');
  if (!grid) return;
  grid.innerHTML = filtered.length ? filtered.map((c) => {
    const subDate = new Date(c.subscription_until).toLocaleDateString('uz-UZ');
    const isProblem = !c.is_active || c.expired;
    const statusBadge = !c.is_active
      ? '<span class="badge badge-free">Bloklangan</span>'
      : (c.expired ? '<span class="badge badge-reserved">Muddati tugagan</span>' : '<span class="badge badge-occupied">Faol</span>');
    const daysHint = c.expired
      ? '<span style="color:var(--danger);">Tugagan</span>'
      : `<span style="color:${c.days_left <= 5 ? '#fbbf24' : 'var(--primary-bright)'};">${c.days_left} kun qoldi</span>`;
    return `
      <div class="club-card ${isProblem ? 'problem' : ''}">
        <div class="club-card-top">
          <div>
            <div style="display:flex;gap:6px;align-items:center;flex-wrap:wrap;">
              <button type="button" class="club-code-btn" onclick="copyClubCode('${esc(c.club_code)}')" title="ID ni nusxalash">#${esc(c.club_code)} 📋</button>
              <span class="info-chip">💎 ${esc(c.plan_name || 'Maxsus')}</span>
            </div>
            <div class="club-card-title">${esc(c.name)}</div>
            <div class="club-card-addr">📍 ${esc(c.address || 'Manzil kiritilmagan')}</div>
          </div>
          ${statusBadge}
        </div>
        <div class="club-card-meta">
          <div>
            <div class="club-meta-lbl">Telefon</div>
            <div class="club-meta-val">${esc(c.owner_phone || '—')}</div>
          </div>
          <div>
            <div class="club-meta-lbl">Stollar / Xodimlar</div>
            <div class="club-meta-val">${c.tables_count}/${c.max_tables || 50} stol · ${c.users_count || 0}/${c.max_users || 50} xodim</div>
          </div>
          <div>
            <div class="club-meta-lbl">Oylik to'lov</div>
            <div class="club-meta-val" style="color:var(--primary-bright);">${fmtNum(c.plan_price || 0)} so'm</div>
          </div>
          <div>
            <div class="club-meta-lbl">Obuna (${subDate})</div>
            <div class="club-meta-val">${daysHint}</div>
          </div>
        </div>
        <div class="club-card-actions">
          <button class="btn btn-outline btn-sm" onclick="openClubDetails(${c.id})">📊 Batafsil</button>
          <button class="btn btn-outline btn-sm" onclick="impersonateClub(${c.id})" title="Admin sifatida kirish">🔑 Kirish</button>
          <button class="btn btn-outline btn-sm" onclick="openEditClubModal(${c.id})">⚙ Sozlash</button>
          <button class="btn btn-primary btn-sm" onclick="extendClubSub(${c.id}, 30)">+30 kun</button>
          <button class="btn btn-outline btn-sm" onclick="toggleClubActive(${c.id}, ${!c.is_active})">${c.is_active ? 'Bloklash' : 'Yoqish'}</button>
          <button class="btn btn-ghost btn-sm" style="color:var(--danger);" onclick="deleteClub(${c.id}, '${esc(c.name)}')" title="Klubni o'chirish">🗑</button>
        </div>
      </div>
    `;
  }).join('') : `<div class="table-card" style="grid-column:1/-1;color:var(--muted);">Mos klub topilmadi</div>`;
}
async function openClubDetails(id) {
  try {
    const data = await api(`/api/clubs/${id}/details`);
    document.getElementById('club-det-title').textContent = `📊 ${data.club.name} (#${data.club.club_code})`;
    const usersHtml = data.users.map((u) => `
      <tr>
        <td><b>${esc(u.username)}</b></td>
        <td>${esc(u.full_name)}</td>
        <td>${u.role === 'admin' ? '👑 Admin' : '💵 Kassir'}</td>
        <td>${u.role === 'admin' ? '🔒 Parol' : (u.has_pin ? '✅ PIN' : '—')}</td>
        <td>${u.is_active ? '<span class="badge badge-occupied">Faol</span>' : '<span class="badge badge-free">Blok</span>'}</td>
      </tr>
    `).join('');
    const auditHtml = data.recent_audits.length ? data.recent_audits.map((a) => `
      <div style="display:flex;justify-content:space-between;gap:10px;padding:6px 0;border-bottom:1px solid var(--border);font-size:12px;">
        <div><b>${esc(a.action)}</b> · <span style="color:var(--muted);">${esc(a.username)}</span><div style="color:var(--muted);font-size:11px;">${esc(a.details || '')}</div></div>
        <div class="nowrap" style="color:var(--muted);font-size:11px;">${new Date(a.created_at).toLocaleString('uz-UZ')}</div>
      </div>
    `).join('') : '<div style="color:var(--muted);font-size:12px;">Hali harakatlar yo\'q</div>';
    document.getElementById('club-det-body').innerHTML = `
      <div class="stats-row" style="margin-bottom:14px;">
        <div class="stat-card"><div class="stat-icon slate">🎱</div><div><div class="stat-label">Yakunlangan o'yinlar</div><div class="stat-value">${data.stats.sessions_count} ta</div></div></div>
        <div class="stat-card"><div class="stat-icon green">💰</div><div><div class="stat-label">Umumiy tushum</div><div class="stat-value green">${fmtNum(data.stats.total_revenue)}</div><div class="stat-sub">so'm</div></div></div>
        <div class="stat-card"><div class="stat-icon red">📒</div><div><div class="stat-label">Qarzdorlik</div><div class="stat-value red">${fmtNum(data.stats.total_debt)}</div><div class="stat-sub">so'm</div></div></div>
      </div>
      <div style="font-weight:700;font-size:13px;margin-bottom:6px;">Xodimlar (${data.users.length})</div>
      <table class="data-table" style="margin-bottom:14px;">
        <thead><tr><th>Login</th><th>F.I.Sh.</th><th>Rol</th><th>Kirish</th><th>Holat</th></tr></thead>
        <tbody>${usersHtml}</tbody>
      </table>
      <div style="font-weight:700;font-size:13px;margin-bottom:6px;">Oxirgi harakatlar</div>
      <div>${auditHtml}</div>
    `;
    openModal('modal-club-details');
  } catch (err) {
    showToast(err.message);
  }
}
async function impersonateClub(id) {
  try {
    const res = await api(`/api/clubs/${id}/impersonate`, { method: 'POST' });
    localStorage.setItem('bp_super_token', state.token);
    state.token = res.access_token;
    state.user = res.user;
    localStorage.setItem('bp_token', state.token);
    await enterApp();
    showToast(`${res.user.club_name} admin paneliga kirdingiz`);
  } catch (err) {
    showToast(err.message);
  }
}
async function returnToSuperAdmin() {
  const superTok = localStorage.getItem('bp_super_token');
  if (!superTok) return;
  localStorage.removeItem('bp_super_token');
  state.token = superTok;
  localStorage.setItem('bp_token', state.token);
  await enterApp();
  showToast('SuperAdmin paneliga qaytdingiz');
}
async function deleteClub(clubId, name) {
  if (!confirm(`"${name}" klubini barcha ma'lumotlari bilan butunlay o'chirasizmi?`)) return;
  try {
    await api(`/api/clubs/${clubId}`, { method: 'DELETE' });
    await loadClubs();
    showToast("Klub o'chirildi");
  } catch (err) {
    showToast(err.message);
  }
}
function openAddClubModal() {
  const sel = document.getElementById('club-plan-id');
  if (sel) {
    sel.innerHTML = (state.saasPlans || []).map((p) => `<option value="${p.id}">${esc(p.name)} (${fmtNum(p.price_per_table)} so'm/stol · max ${p.max_tables})</option>`).join('');
  }
  updateAddClubPricePreview();
  openModal('modal-add-club');
}
function updateAddClubPricePreview() {
  const el = document.getElementById('club-price-preview');
  const sel = document.getElementById('club-plan-id');
  const cnt = Number(document.getElementById('club-tables-cnt')?.value || 0);
  if (!el || !sel) return;
  const p = (state.saasPlans || []).find((x) => String(x.id) === sel.value);
  if (!p) { el.textContent = ''; return; }
  const total = (p.monthly_price || 0) + (cnt * (p.price_per_table || 0));
  el.innerHTML = `Hisob: <b>${cnt} stol × ${fmtNum(p.price_per_table)}</b>${p.monthly_price ? ` + ${fmtNum(p.monthly_price)}` : ''} = <b>${fmtNum(total)} so'm / oy</b>`;
}
function openEditClubModal(id) {
  const c = (state.clubsList || []).find((x) => x.id === id);
  if (!c) return;
  document.getElementById('edit-club-id').value = c.id;
  document.getElementById('edit-club-title').textContent = `🏢 ${c.name} (#${c.club_code})`;
  document.getElementById('edit-club-code').value = c.club_code;
  document.getElementById('edit-club-name').value = c.name;
  document.getElementById('edit-club-phone').value = c.owner_phone || '';
  document.getElementById('edit-club-address').value = c.address || '';
  const planSel = document.getElementById('edit-club-plan-id');
  if (planSel) {
    planSel.innerHTML = `<option value="0">Maxsus (cheklovsiz)</option>` + (state.saasPlans || []).map((p) => `<option value="${p.id}">${esc(p.name)} (${fmtNum(p.price_per_table)} so'm/stol)</option>`).join('');
    planSel.value = String(c.plan_id || 0);
  }
  document.getElementById('edit-club-extend').value = '';
  document.getElementById('edit-club-set-days').value = '';
  document.getElementById('edit-club-admin-pass').value = '';
  openModal('modal-edit-club');
}
document.getElementById('edit-club-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const id = document.getElementById('edit-club-id').value;
  const ext = Number(document.getElementById('edit-club-extend').value || 0);
  const setDaysRaw = document.getElementById('edit-club-set-days').value.trim();
  const admPass = document.getElementById('edit-club-admin-pass').value;
  try {
    await api(`/api/clubs/${id}`, {
      method: 'PUT',
      body: JSON.stringify({
        club_code: document.getElementById('edit-club-code').value.trim(),
        name: document.getElementById('edit-club-name').value.trim(),
        owner_phone: document.getElementById('edit-club-phone').value.trim() || null,
        address: document.getElementById('edit-club-address').value.trim() || null,
        plan_id: Number(document.getElementById('edit-club-plan-id').value),
        extend_days: ext > 0 ? ext : null,
        set_days: setDaysRaw !== '' ? Number(setDaysRaw) : null,
        reset_admin_password: admPass || null,
      }),
    });
    closeAllModals();
    await loadClubs();
    showToast('Klub ma’lumotlari yangilandi');
  } catch (err) {
    showToast(err.message);
  }
});
async function extendClubSub(clubId, days) {
  await api(`/api/clubs/${clubId}`, { method: 'PUT', body: JSON.stringify({ extend_days: days }) });
  await loadClubs();
  showToast(`Obuna +${days} kunga uzaytirildi`);
}
async function toggleClubActive(clubId, active) {
  await api(`/api/clubs/${clubId}`, { method: 'PUT', body: JSON.stringify({ is_active: active }) });
  await loadClubs();
  showToast(active ? 'Klub faollashtirildi' : 'Klub bloklandi');
}
document.getElementById('add-club-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  try {
    const res = await api('/api/clubs', {
      method: 'POST',
      body: JSON.stringify({
        name: document.getElementById('club-name').value.trim(),
        owner_phone: document.getElementById('club-phone').value.trim() || null,
        address: document.getElementById('club-address').value.trim() || null,
        plan_id: Number(document.getElementById('club-plan-id')?.value || 0) || null,
        tables_count: Number(document.getElementById('club-tables-cnt').value || 6),
        subscription_days: Number(document.getElementById('club-sub-days').value || 30),
        admin_username: document.getElementById('club-adm-user').value.trim(),
        admin_password: document.getElementById('club-adm-pass').value,
        cashier_username: document.getElementById('club-cas-user').value.trim(),
        cashier_password: document.getElementById('club-cas-pass').value,
      }),
    });
    closeAllModals();
    if (state._pendingLeadId) {
      try {
        await api(`/api/clubs/leads/${state._pendingLeadId}`, { method: 'PUT', body: JSON.stringify({ status: 'connected' }) });
      } catch (_) {}
      state._pendingLeadId = null;
      if (window._currentTab === 'saas-leads') await loadSaasLeads();
    }
    await loadClubs();
    showToast(`Klub yaratildi! 5-xonali ID: ${res.club_code}`);
  } catch (err) {
    showToast(err.message);
  }
});

// SaaS Plans (SuperAdmin)
async function loadSaasPlans() {
  const plans = await api('/api/plans');
  state.saasPlans = plans;
  document.getElementById('saas-plans-grid').innerHTML = plans.map((p) => `
    <div class="club-card">
      <div class="club-card-top">
        <div>
          <span class="info-chip">${p.clubs_count} ta klub ulangan</span>
          <div class="club-card-title" style="margin-top:8px;">💎 ${esc(p.name)}</div>
          <div class="club-card-addr">${esc(p.description || '')}</div>
        </div>
        <div style="text-align:right;">
          <div style="font-size:18px;font-weight:800;color:var(--primary-bright);">${fmtNum(p.price_per_table)} so'm</div>
          <div style="font-size:11px;color:var(--muted);">1 stol / oy${p.monthly_price ? ` (+${fmtNum(p.monthly_price)} baza)` : ''}</div>
        </div>
      </div>
      <div class="club-card-meta">
        <div><div class="club-meta-lbl">Maksimal stollar</div><div class="club-meta-val">${p.max_tables} ta</div></div>
        <div><div class="club-meta-lbl">Maksimal xodimlar</div><div class="club-meta-val">${p.max_users} ta</div></div>
        <div><div class="club-meta-lbl">Tuya Wi-Fi Rele</div><div class="club-meta-val">${p.allow_tuya ? '✅ Ruxsat bor' : '❌ Yo\'q'}</div></div>
        <div><div class="club-meta-lbl">Excel Eksport</div><div class="club-meta-val">${p.allow_export ? '✅ Ruxsat bor' : '❌ Yo\'q'}</div></div>
      </div>
      <div class="club-card-actions">
        <button class="btn btn-outline btn-sm" style="flex:1;" onclick="openSaasPlanModal(${p.id})">✎ Tahrirlash</button>
        ${p.clubs_count === 0 ? `<button class="btn btn-ghost btn-sm" style="color:var(--danger);" onclick="deleteSaasPlan(${p.id}, '${esc(p.name)}')">🗑 O'chirish</button>` : ''}
      </div>
    </div>
  `).join('');
}
function openSaasPlanModal(id = null) {
  const p = id ? (state.saasPlans || []).find((x) => x.id === id) : null;
  document.getElementById('saas-plan-modal-title').textContent = p ? `💎 ${p.name} tarifini tahrirlash` : '💎 Yangi SaaS tarifi';
  document.getElementById('sp-id').value = p ? p.id : '';
  document.getElementById('sp-name').value = p ? p.name : '';
  document.getElementById('sp-price-per-table').value = p ? p.price_per_table : 50000;
  document.getElementById('sp-price').value = p ? p.monthly_price : 0;
  document.getElementById('sp-max-tables').value = p ? p.max_tables : 10;
  document.getElementById('sp-max-users').value = p ? p.max_users : 6;
  document.getElementById('sp-desc').value = p ? (p.description || '') : '';
  document.getElementById('sp-tuya').checked = p ? !!p.allow_tuya : false;
  document.getElementById('sp-export').checked = p ? !!p.allow_export : true;
  openModal('modal-saas-plan');
}
document.getElementById('saas-plan-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const id = document.getElementById('sp-id').value;
  const payload = {
    name: document.getElementById('sp-name').value.trim(),
    price_per_table: Number(document.getElementById('sp-price-per-table').value),
    monthly_price: Number(document.getElementById('sp-price').value),
    max_tables: Number(document.getElementById('sp-max-tables').value),
    max_users: Number(document.getElementById('sp-max-users').value),
    description: document.getElementById('sp-desc').value.trim() || null,
    allow_tuya: document.getElementById('sp-tuya').checked,
    allow_export: document.getElementById('sp-export').checked,
  };
  try {
    await api(id ? `/api/plans/${id}` : '/api/plans', {
      method: id ? 'PUT' : 'POST',
      body: JSON.stringify(payload),
    });
    closeAllModals();
    await loadSaasPlans();
    showToast(id ? 'SaaS tarifi yangilandi' : 'Yangi SaaS tarifi yaratildi');
  } catch (err) {
    showToast(err.message);
  }
});
async function deleteSaasPlan(id, name) {
  if (!confirm(`"${name}" tarifini o'chirasizmi?`)) return;
  try {
    await api(`/api/plans/${id}`, { method: 'DELETE' });
    await loadSaasPlans();
    showToast("Tarif o'chirildi");
  } catch (err) {
    showToast(err.message);
  }
}

// Billing (Admin & SuperAdmin)
function fmtBillingStatus(status) {
  const map = {
    paid: `<span class="badge badge-occupied">${L("To‘langan", "Оплачено")}</span>`,
    pending: `<span class="badge badge-reserved">${L("Kutilmoqda", "Ожидает")}</span>`,
    rejected: `<span class="badge badge-free">${L("Rad etilgan", "Отклонён")}</span>`,
  };
  return map[status] || status;
}
state.myBilling = null;
async function loadMyBilling() {
  const b = await api('/api/billing/my-status');
  state.myBilling = b;
  if (state.user && state.user.subscription_expired && b.days_left > 0) {
    state.user.subscription_expired = false;
    await enterApp();
    return;
  }
  document.getElementById('my-billing-summary').innerHTML = `
    <div class="stat-card"><div class="stat-icon slate">💎</div><div><div class="stat-label">${L("Tarif", "Тариф")}</div><div class="stat-value">${esc(b.plan_name)}</div><div class="stat-sub">${L(`${b.tables_count} ta stol`, `${b.tables_count} стол.`)}</div></div></div>
    <div class="stat-card"><div class="stat-icon green">💰</div><div><div class="stat-label">${L("Oylik to'lov", "Ежемесячно")}</div><div class="stat-value green">${fmtNum(b.monthly_price)}</div><div class="stat-sub">${L("so'm / oy", "сум / мес")}</div></div></div>
    <div class="stat-card"><div class="stat-icon ${b.expiring_soon ? 'red' : 'slate'}">📅</div><div><div class="stat-label">${L("Obuna muddati", "Срок подписки")}</div><div class="stat-value">${new Date(b.subscription_until).toLocaleDateString(getLang() === 'ru' ? 'ru-RU' : 'uz-UZ')}</div><div class="stat-sub">${L(`${b.days_left} kun qoldi`, `Осталось ${b.days_left} дн.`)}</div></div></div>
  `;
  updateMyInvoicePreview();
  document.getElementById('my-billing-tbody').innerHTML = b.payments.length ? b.payments.map((p) => `
    <tr>
      <td><b>${esc(p.invoice_code)}</b><div style="font-size:11px;color:var(--muted);">${p.days_added} ${L("kun", "дн.")}</div></td>
      <td class="nowrap"><b>${fmt(p.amount)}</b></td>
      <td>${esc(p.provider)}</td>
      <td>
        ${fmtBillingStatus(p.status)}
        ${p.status === 'pending' && p.payment_url ? `<div style="margin-top:6px;"><a href="${esc(p.payment_url)}" target="_blank" class="btn btn-primary btn-sm">${L("💳 To'lash →", "💳 Оплатить →")}</a></div>` : ''}
      </td>
    </tr>
  `).join('') : `<tr><td colspan="4" style="color:var(--muted);">${L("Hali to'lovlar yo'q", "Платежей пока нет")}</td></tr>`;
}
function updateMyInvoicePreview() {
  const b = state.myBilling;
  const el = document.getElementById('inv-amount-preview');
  if (!b || !el) return;
  const m = Number(document.getElementById('inv-months')?.value || 1);
  el.textContent = L(`Jami to'lov (${m} oy · ${m * 30} kun): ${fmt(b.monthly_price * m)}`, `Итого к оплате (${m} мес. · ${m * 30} дн.): ${fmt(b.monthly_price * m)}`);
}
document.getElementById('create-invoice-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  try {
    const res = await api('/api/billing/create-invoice', {
      method: 'POST',
      body: JSON.stringify({
        months: Number(document.getElementById('inv-months').value),
        provider: document.getElementById('inv-provider').value,
        note: document.getElementById('inv-note').value.trim() || null,
      }),
    });
    const box = document.getElementById('inv-result-box');
    box.classList.remove('hidden');
    if (res.payment_url) {
      box.innerHTML = `${L("Hisob:", "Счёт:")} <b>${esc(res.invoice_code)}</b> (${fmt(res.amount)})<br/><a href="${esc(res.payment_url)}" target="_blank" class="btn btn-primary btn-sm" style="margin-top:8px;display:inline-block;">${L("💳 To'lov sahifasiga o'tish →", "💳 Перейти к оплате →")}</a>`;
      window.open(res.payment_url, '_blank');
    } else {
      box.innerHTML = `${L("Hisob yaratildi:", "Счёт создан:")} <b>${esc(res.invoice_code)}</b><br/>${L("Summa:", "Сумма:")} <b>${fmt(res.amount)}</b><br/>${L("Karta:", "Карта:")} <code>${esc(res.card_number)}</code> (${esc(res.card_holder)})<br/><span style="color:var(--muted);font-size:11.5px;">${L(`O'tkazmadan so'ng SuperAdmin tasdiqlashi bilan +${res.days_added} kun qo'shiladi.`, `После перевода и подтверждения SuperAdmin будет добавлено +${res.days_added} дн.`)}</span>`;
    }
    await loadMyBilling();
    showToast(L('To‘lov hisobi yaratildi', 'Счёт на оплату создан'));
  } catch (err) {
    showToast(err.message);
  }
});

async function loadSaasBilling() {
  const data = await api('/api/billing/payments');
  document.getElementById('saas-billing-summary').innerHTML = `
    <div class="stat-card"><div class="stat-icon green">💰</div><div><div class="stat-label">${L("Jami SaaS tushum", "Общая выручка SaaS")}</div><div class="stat-value green">${fmtNum(data.total_paid)}</div><div class="stat-sub">${L("so'm", "сум")}</div></div></div>
    <div class="stat-card"><div class="stat-icon ${data.pending_count ? 'red' : 'slate'}">⏳</div><div><div class="stat-label">${L("Tasdiqlash kutilmoqda", "Ожидает подтверждения")}</div><div class="stat-value">${data.pending_count}</div></div></div>
  `;
  document.getElementById('saas-billing-tbody').innerHTML = data.items.length ? data.items.map((p) => `
    <tr>
      <td><b>${esc(p.invoice_code)}</b>${p.note ? `<div style="font-size:11px;color:var(--muted);">${esc(p.note)}</div>` : ''}</td>
      <td><b>${esc(p.club_name)}</b> <span style="color:var(--muted);">#${esc(p.club_code)}</span></td>
      <td class="nowrap"><b>${fmt(p.amount)}</b></td>
      <td class="nowrap">+${p.days_added} ${L("kun", "дн.")}</td>
      <td>${esc(p.provider)}</td>
      <td>${fmtBillingStatus(p.status)}</td>
      <td class="nowrap">${new Date(p.created_at).toLocaleString(getLang() === 'ru' ? 'ru-RU' : 'uz-UZ')}</td>
      <td class="nowrap">
        ${p.status === 'pending' ? `
          <button class="btn btn-primary btn-sm" onclick="approveSaasPayment(${p.id})">${L("✅ Tasdiqlash", "✅ Подтвердить")}</button>
          <button class="btn btn-outline btn-sm" onclick="rejectSaasPayment(${p.id})">✕</button>
        ` : '—'}
      </td>
    </tr>
  `).join('') : `<tr><td colspan="8" style="color:var(--muted);">${L("Hali to'lovlar yo'q", "Платежей пока нет")}</td></tr>`;
}
async function approveSaasPayment(id) {
  await api(`/api/billing/payments/${id}/approve`, { method: 'POST' });
  await loadSaasBilling();
  showToast(L('To‘lov tasdiqlandi va obuna uzaytirildi!', 'Платёж подтверждён и подписка продлена!'));
}
async function rejectSaasPayment(id) {
  await api(`/api/billing/payments/${id}/reject`, { method: 'POST' });
  await loadSaasBilling();
  showToast('To‘lov rad etildi');
}
async function openBillingConfigModal() {
  const cfg = await api('/api/billing/config');
  document.getElementById('bc-card').value = cfg.card_number || '';
  document.getElementById('bc-holder').value = cfg.card_holder || '';
  document.getElementById('bc-click-m').value = cfg.click_merchant_id || '';
  document.getElementById('bc-click-s').value = cfg.click_service_id || '';
  document.getElementById('bc-click-sec').value = '';
  document.getElementById('bc-payme-m').value = cfg.payme_merchant_id || '';
  document.getElementById('bc-payme-k').value = '';
  document.getElementById('bc-tc-desk').value = cfg.tezcheck_cash_desk_code || '';
  document.getElementById('bc-tc-token').value = '';
  document.getElementById('bc-tc-secret').value = '';
  openModal('modal-billing-config');
}
document.getElementById('billing-config-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  await api('/api/billing/config', {
    method: 'PUT',
    body: JSON.stringify({
      card_number: document.getElementById('bc-card').value.trim(),
      card_holder: document.getElementById('bc-holder').value.trim(),
      click_merchant_id: document.getElementById('bc-click-m').value.trim(),
      click_service_id: document.getElementById('bc-click-s').value.trim(),
      click_secret_key: document.getElementById('bc-click-sec').value.trim(),
      payme_merchant_id: document.getElementById('bc-payme-m').value.trim(),
      payme_key: document.getElementById('bc-payme-k').value.trim(),
      tezcheck_cash_desk_code: document.getElementById('bc-tc-desk').value.trim(),
      tezcheck_token: document.getElementById('bc-tc-token').value.trim(),
      tezcheck_webhook_secret: document.getElementById('bc-tc-secret').value.trim(),
    }),
  });
  closeAllModals();
  showToast('To‘lov tizimi sozlamalari saqlandi');
});

document.getElementById('change-password-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  try {
    await api('/api/auth/change-password', {
      method: 'POST',
      body: JSON.stringify({
        old_password: document.getElementById('chg-old-pass').value,
        new_password: document.getElementById('chg-new-pass').value,
      }),
    });
    closeAllModals();
    document.getElementById('chg-old-pass').value = '';
    document.getElementById('chg-new-pass').value = '';
    showToast('Parol muvaffaqiyatli yangilandi');
  } catch (err) {
    showToast(err.message);
  }
});

if (state.token) {
  enterApp();
} else if (IS_SUPER_DOMAIN) {
  showSuperDirectLogin();
} else if (new URLSearchParams(window.location.search).get('register') === '1') {
  showRegisterStep();
} else if (new URLSearchParams(window.location.search).get('demo') === '1') {
  (async () => {
    try {
      const data = await api('/api/clubs/lookup/10001');
      showCredentialsStep(data.club_code, data.name);
      switchAuthMode('password');
      document.getElementById('login-username').value = 'admin';
      document.getElementById('login-password').value = 'admin123';
      showToast('Demo klub (10001) tayyor — Kirish tugmasini bosing');
    } catch (_) {
      showClubStep();
    }
  })();
} else if (state.clubCode && state.clubName) {
  showCredentialsStep(state.clubCode, state.clubName);
}

// VIP Customers (Admin)
function renderVipTable() {
  const tbody = document.getElementById('vip-tbody');
  if (!tbody) return;
  const rows = state.vipCustomers || [];
  if (!rows.length) {
    tbody.innerHTML = `<tr><td colspan="8" style="text-align:center;color:var(--muted);padding:20px;">${L("Hozircha VIP mijozlar yo'q", "VIP клиентов пока нет")}</td></tr>`;
    return;
  }
  tbody.innerHTML = rows.map((v) => `
    <tr>
      <td><b>${esc(v.full_name)}</b></td>
      <td class="nowrap">${esc(v.phone)}</td>
      <td><span class="badge badge-occupied">-${v.discount_percent}%</span></td>
      <td>${esc(v.card_code || '—')}</td>
      <td>${v.visits_count}</td>
      <td class="nowrap">${fmt(v.total_spent)}</td>
      <td>${v.is_active ? '<span class="badge badge-occupied">Faol</span>' : '<span class="badge badge-free">Nofaol</span>'}</td>
      <td class="nowrap">
        <button class="btn btn-outline btn-sm" onclick="openEditVipModal(${v.id})">✎</button>
        <button class="btn btn-danger-soft btn-sm" onclick="deleteVipCustomer(${v.id})">✕</button>
      </td>
    </tr>
  `).join('');
}
function openAddVipModal() {
  document.getElementById('vip-edit-id').value = '';
  document.getElementById('vip-modal-title').textContent = L('Yangi VIP mijoz', 'Новый VIP клиент');
  document.getElementById('vip-name').value = '';
  document.getElementById('vip-phone').value = '';
  document.getElementById('vip-discount').value = 10;
  document.getElementById('vip-card-code').value = '';
  document.getElementById('vip-notes').value = '';
  openModal('modal-vip');
}
function openEditVipModal(id) {
  const v = (state.vipCustomers || []).find((x) => x.id === id);
  if (!v) return;
  document.getElementById('vip-edit-id').value = v.id;
  document.getElementById('vip-modal-title').textContent = L('VIP mijozni tahrirlash', 'Редактировать VIP клиента');
  document.getElementById('vip-name').value = v.full_name;
  document.getElementById('vip-phone').value = v.phone;
  document.getElementById('vip-discount').value = v.discount_percent;
  document.getElementById('vip-card-code').value = v.card_code || '';
  document.getElementById('vip-notes').value = v.notes || '';
  openModal('modal-vip');
}
document.getElementById('vip-form')?.addEventListener('submit', async (e) => {
  e.preventDefault();
  const id = document.getElementById('vip-edit-id').value;
  const payload = {
    full_name: document.getElementById('vip-name').value.trim(),
    phone: document.getElementById('vip-phone').value.trim(),
    discount_percent: Number(document.getElementById('vip-discount').value),
    card_code: document.getElementById('vip-card-code').value.trim() || null,
    notes: document.getElementById('vip-notes').value.trim() || null,
  };
  try {
    if (id) {
      await api(`/api/vip/${id}`, { method: 'PUT', body: JSON.stringify(payload) });
      showToast(L('VIP mijoz yangilandi', 'VIP клиент обновлён'));
    } else {
      await api('/api/vip', { method: 'POST', body: JSON.stringify(payload) });
      showToast(L('VIP mijoz qo‘shildi', 'VIP клиент добавлен'));
    }
    closeAllModals();
    await loadVipCustomers();
  } catch (err) {
    showToast(err.message);
  }
});
async function deleteVipCustomer(id) {
  if (!confirm(L('VIP mijozni o‘chirasizmi?', 'Удалить VIP клиента?'))) return;
  await api(`/api/vip/${id}`, { method: 'DELETE' });
  await loadVipCustomers();
}

// SuperAdmin: samr.uz Public Leads
async function loadSaasLeads() {
  try {
    state.saasLeads = await api('/api/clubs/leads');
    renderSaasLeads();
  } catch (err) {
    const tbody = document.getElementById('saas-leads-tbody');
    if (tbody) tbody.innerHTML = `<tr><td colspan="7" style="color:var(--danger);padding:16px;">${esc(err.message)}</td></tr>`;
  }
}
function renderSaasLeads() {
  const rows = state.saasLeads || [];
  const summaryEl = document.getElementById('saas-leads-summary');
  if (summaryEl) {
    const newCnt = rows.filter((r) => r.status === 'new').length;
    const contCnt = rows.filter((r) => r.status === 'contacted').length;
    const connCnt = rows.filter((r) => r.status === 'connected').length;
    summaryEl.innerHTML = `
      <div class="stat-card"><div class="stat-icon slate">📩</div><div><div class="stat-label">${L('Jami arizalar', 'Всего заявок')}</div><div class="stat-value">${rows.length}</div></div></div>
      <div class="stat-card"><div class="stat-icon red">🆕</div><div><div class="stat-label">${L('Yangi', 'Новые')}</div><div class="stat-value">${newCnt}</div></div></div>
      <div class="stat-card"><div class="stat-icon slate">📞</div><div><div class="stat-label">${L("Bog'lanildi", 'Связались')}</div><div class="stat-value">${contCnt}</div></div></div>
      <div class="stat-card"><div class="stat-icon green">✅</div><div><div class="stat-label">${L('Ulandi', 'Подключены')}</div><div class="stat-value green">${connCnt}</div></div></div>
    `;
  }
  const q = (document.getElementById('leads-search-input')?.value || '').trim().toLowerCase();
  const st = document.getElementById('leads-status-filter')?.value || 'all';
  const filtered = rows.filter((r) => {
    if (st !== 'all' && r.status !== st) return false;
    if (q && !(`${r.name} ${r.phone} ${r.product}`).toLowerCase().includes(q)) return false;
    return true;
  });
  const tbody = document.getElementById('saas-leads-tbody');
  if (!tbody) return;
  if (!filtered.length) {
    tbody.innerHTML = `<tr><td colspan="7" style="text-align:center;color:var(--muted);padding:20px;">${L("Hozircha arizalar yo‘q", "Заявок пока нет")}</td></tr>`;
    return;
  }
  const statusBadge = (s) => {
    if (s === 'connected') return `<span class="badge badge-occupied">${L('Ulandi', 'Подключён')}</span>`;
    if (s === 'contacted') return `<span class="badge badge-reserved">${L("Bog'lanildi", 'Связались')}</span>`;
    return `<span class="badge badge-free" style="color:#fde68a;border-color:rgba(245,158,11,0.4);">${L('Yangi', 'Новая')}</span>`;
  };
  tbody.innerHTML = filtered.map((r) => `
    <tr>
      <td class="nowrap" style="font-size:12px;color:var(--muted);">${(r.created_at || '').slice(0, 16).replace('T', ' ')}</td>
      <td><b>${esc(r.product)}</b></td>
      <td>${esc(r.name)}</td>
      <td class="nowrap"><a href="tel:${esc(r.phone)}" style="color:var(--primary-bright);font-weight:700;">${esc(r.phone)}</a></td>
      <td>${r.tables_count} ${L('ta', 'шт')}</td>
      <td>${statusBadge(r.status)}</td>
      <td class="nowrap">
        <button class="btn btn-primary btn-sm" onclick="openClubFromLead(${r.id})">${L('+ Klub ochish', '+ Создать клуб')}</button>
        <button class="btn btn-outline btn-sm" onclick="updateLeadStatus(${r.id}, 'contacted')">${L("Bog'lanildi", 'Связались')}</button>
        <button class="btn btn-danger-soft btn-sm" onclick="deleteSaasLead(${r.id})">✕</button>
      </td>
    </tr>
  `).join('');
}
function openClubFromLead(leadId) {
  const lead = (state.saasLeads || []).find((r) => r.id === leadId);
  if (!lead) return;
  state._pendingLeadId = leadId;
  openAddClubModal();
  document.getElementById('club-name').value = lead.name;
  document.getElementById('club-phone').value = lead.phone;
  document.getElementById('club-tables-cnt').value = lead.tables_count || 6;
  document.getElementById('club-sub-days').value = 7;
  updateAddClubPricePreview();
}
async function updateLeadStatus(id, status) {
  await api(`/api/clubs/leads/${id}`, { method: 'PUT', body: JSON.stringify({ status }) });
  await loadSaasLeads();
}
async function deleteSaasLead(id) {
  if (!confirm(L('Arizani o‘chirasizmi?', 'Удалить заявку?'))) return;
  await api(`/api/clubs/leads/${id}`, { method: 'DELETE' });
  await loadSaasLeads();
}

async function loadCashierRelease() {
  try {
    const r = await api('/api/superadmin/cashier-release');
    document.getElementById('cr-version').value = r.version || '1.1.0';
    document.getElementById('cr-min-version').value = r.min_version || '1.0.0';
    document.getElementById('cr-notes').value = r.notes || '';
    document.getElementById('cr-url').value = r.download_url || '';
    document.getElementById('cr-sha256').value = r.sha256 || '';
    const tbody = document.getElementById('cr-history-tbody');
    const list = r.releases || [];
    if (tbody) {
      tbody.innerHTML = list.length
        ? list.map((rel) => `
          <tr>
            <td><b>v${esc(rel.version)}</b></td>
            <td style="font-size:12px;color:var(--muted);">${esc(rel.notes || '-')}</td>
            <td>${rel.download_url ? `<a href="${esc(rel.download_url)}" target="_blank" style="color:var(--primary-bright);font-weight:600;">⬇ Yuklash</a>` : '-'}</td>
            <td><button class="btn btn-danger-soft btn-sm" onclick="deleteCashierRelease(${rel.id})">✕</button></td>
          </tr>
        `).join('')
        : '<tr><td colspan="4" style="text-align:center;color:var(--muted);">Hali versiya saqlanmagan</td></tr>';
    }
  } catch (e) {
    showToast(e.message, true);
  }
}

async function deleteCashierRelease(id) {
  if (!confirm('Ushbu versiyani tarixdan o‘chirasizmi?')) return;
  await api(`/api/superadmin/cashier-release/${id}`, { method: 'DELETE' });
  await loadCashierRelease();
}

async function saveCashierRelease() {
  const payload = {
    version: document.getElementById('cr-version').value.trim(),
    min_version: document.getElementById('cr-min-version').value.trim() || '1.0.0',
    notes: document.getElementById('cr-notes').value.trim(),
    download_url: document.getElementById('cr-url').value.trim(),
    sha256: document.getElementById('cr-sha256').value.trim(),
  };
  if (!payload.version) {
    showToast('Versiya raqamini kiriting!', true);
    return;
  }
  await api('/api/superadmin/cashier-release', {
    method: 'PUT',
    body: JSON.stringify(payload),
  });
  showToast('Kassir ilovasi yangilanishi saqlandi!');
  await loadCashierRelease();
}

async function uploadCashierReleaseFile() {
  const fileEl = document.getElementById('cr-file');
  const file = fileEl.files && fileEl.files[0];
  if (!file) {
    showToast('.zip yoki .exe faylni tanlang!', true);
    return;
  }
  const ver = document.getElementById('cr-version').value.trim() || '1.1.0';
  const notes = document.getElementById('cr-notes').value.trim();
  const fd = new FormData();
  fd.append('file', file);
  fd.append('version', ver);
  fd.append('notes', notes);
  showToast('Fayl yuklanmoqda, kuting...');
  const res = await fetch('/api/superadmin/cashier-release/upload', {
    method: 'POST',
    headers: { Authorization: `Bearer ${state.token}` },
    body: fd,
  });
  const data = await res.json();
  if (!res.ok) {
    showToast(data.detail || 'Yuklashda xatolik', true);
    return;
  }
  document.getElementById('cr-url').value = data.download_url || '';
  document.getElementById('cr-sha256').value = data.sha256 || '';
  showToast('Fayl yuklandi va SHA-256 hisoblandi!');
}
