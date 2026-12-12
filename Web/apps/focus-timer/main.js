    import { RitualRegistry, subjectColor } from './rituals/registry.js';
    import { OrchardRenderer } from './orchard/renderer.js';
    import { DabingYardRenderer, DABING_SCARF_STYLES } from './orchard/dabing_yard.js';
    import { FOCUS_COMPANION_WHISPERS } from './orchard/dabing_sprite.js';
    import { callBridge, emitPetEvent, onHostLifecycleEvent } from './bridge.js';
    import { createFocusOutboxSync } from './focus-sync.js';
    import { createHoldToTalkController } from './mic-controller.js';

    const XIAOYA_DEFAULT_SERVER_URL = 'http://127.0.0.1:8090';
    const XIAOYA_LS_SERVER_KEY = 'xiaomi_growth_server_url';
    const XIAOYA_LS_TOKEN_KEY = 'xiaomi_growth_token';
    const XIAOYA_LS_SOUND_KEY = 'xiaomi_growth_sound_enabled';

    function normalizeServerUrl(raw) {
      const s = String(raw || '').trim().replace(/\/+$/, '');
      if (!s) return XIAOYA_DEFAULT_SERVER_URL;
      if (/^https?:\/\//i.test(s)) return s;
      return 'http://' + s;
    }

    let serverBaseUrl = normalizeServerUrl((() => {
      try { return localStorage.getItem(XIAOYA_LS_SERVER_KEY); } catch (_) { return ''; }
    })());
    let authTokenCache = (() => {
      try { return localStorage.getItem(XIAOYA_LS_TOKEN_KEY) || ''; } catch (_) { return ''; }
    })();
    let sseAbortController = null;
    let sseReconnectTimer = null;
    let xiaoyaDocRevision = 0;
    let xiaoyaSaveChain = Promise.resolve();
    let dabingSyncState = {
      scarfId: 'classic',
      unlockedScarves: ['classic'],
      completedSessionsCount: 0,
    };

    function updateDabingSyncState(patch) {
      if (!patch || typeof patch !== 'object') return false;
      const nextScarf = typeof patch.scarfId === 'string' && patch.scarfId.trim()
        ? patch.scarfId.trim()
        : dabingSyncState.scarfId;
      const nextUnlocked = Array.isArray(patch.unlockedScarves)
        ? Array.from(new Set(patch.unlockedScarves.filter((s) => typeof s === 'string' && s.trim()))).sort()
        : dabingSyncState.unlockedScarves;
      const nextCompleted = typeof patch.completedSessionsCount === 'number' && Number.isFinite(patch.completedSessionsCount)
        ? Math.max(dabingSyncState.completedSessionsCount, Math.floor(patch.completedSessionsCount))
        : dabingSyncState.completedSessionsCount;

      const changed =
        nextScarf !== dabingSyncState.scarfId ||
        nextCompleted !== dabingSyncState.completedSessionsCount ||
        nextUnlocked.length !== dabingSyncState.unlockedScarves.length ||
        nextUnlocked.some((id, idx) => id !== dabingSyncState.unlockedScarves[idx]);

      if (!changed) return false;
      dabingSyncState = {
        scarfId: nextScarf,
        unlockedScarves: nextUnlocked.length > 0 ? nextUnlocked : ['classic'],
        completedSessionsCount: nextCompleted,
      };
      persistXiaoyaDocument();
      return true;
    }

    function getAuthToken() {
      if (authTokenCache) return authTokenCache;
      try { return localStorage.getItem(XIAOYA_LS_TOKEN_KEY) || ''; } catch (_) { return ''; }
    }

    function resolveApiUrl(path) {
      const s = String(path || '');
      if (/^https?:\/\//i.test(s)) return s;
      if (s.startsWith('/api/')) return serverBaseUrl + s;
      if (s.startsWith('/')) return '.' + s;
      return s;
    }

    function persistXiaoyaDocument() {
      try {
        localStorage.setItem(XIAOYA_LS_SERVER_KEY, serverBaseUrl);
        localStorage.setItem(XIAOYA_LS_TOKEN_KEY, authTokenCache);
        localStorage.setItem(XIAOYA_LS_SOUND_KEY, soundEnabled ? '1' : '0');
      } catch (_) {}
      const snapshot = {
        schema: 'xiaoai-growth.v1',
        serverBaseUrl,
        authToken: authTokenCache,
        soundEnabled,
        pendingFocus: typeof pendingFocus !== 'undefined' ? Array.from(pendingFocus.values()) : [],
        dabingSync: dabingSyncState,
      };
      xiaoyaSaveChain = xiaoyaSaveChain.then(async () => {
        try {
          const res = await callBridge('app.saveDocument', {
            document: snapshot,
            expectedRevision: xiaoyaDocRevision,
          });
          if (typeof res?.savedRevision === 'number') {
            xiaoyaDocRevision = res.savedRevision;
          }
        } catch (err) {
          if (err?.code === 'CONFLICT') {
            try {
              const latest = await callBridge('app.getDocument', {});
              if (typeof latest?.revision === 'number') xiaoyaDocRevision = latest.revision;
              const retry = await callBridge('app.saveDocument', {
                document: snapshot,
                expectedRevision: xiaoyaDocRevision,
              });
              if (typeof retry?.savedRevision === 'number') {
                xiaoyaDocRevision = retry.savedRevision;
              }
            } catch (_) {}
          }
        }
      });
      return xiaoyaSaveChain;
    }

    function persistXiaoyaConfig() {
      return persistXiaoyaDocument();
    }

    function persistXiaoyaOutbox() {
      return persistXiaoyaDocument();
    }

    const registry = new RitualRegistry();
    let soundEnabled = true;
    let stageScale = 1;
    let currentScreen = 'SETUP';
    let studySubTab = 'lobby'; // lobby | vocab | dictation | garden | hanzi
    let selectedMinutes = 20;
    let selectedGoal = '专注学习';
    let activeHomework = null;
    let showDoneHomework = false;

    // Live server state
    let homeworkItems = [];
    let policyConfig = {
      overtimePolicy: 'grace',
      overtimeGraceMin: 5,
      defaultRewardEnabled: true,
      requireTimerForReward: true,
      requireParentConfirm: true,
      minCheckSec: 15,
      checkItems: [
        '写字是否工整、卷面整洁？',
        '有没有漏题、错别字或算错的地方？',
        '题目要求、单位和步骤都仔细检查了吗？',
      ],
    };
    const queuedGiftApprovals = [];
    let activeGiftApproval = null;
    let checkModalState = null;
    let overview = null;
    let quoteIndex = 0;
    let petVoiceIndex = [];
    let currentAudio = null;

    // Study & Vocab state
    let vocabSummary = { bookTitle: '剑桥 PET 核心词库 (2024)', totalWords: 0, learnedWords: 0, masteredWords: 0, newCount: 0, reviewCount: 0, totalToday: 0, accent: 'uk' };
    let vocabConfig = { activeBookId: null, accent: 'uk', readExample: true };
    let studySummary = { total: 0, dueToday: 0, dueTotal: 0, newCount: 0, growingCount: 0, masteredCount: 0 };
    let studyConfig = { reviewMode: 'self_check', repeatCount: 2, readContext: true };
    let studyItems = [];
    let gardenFilter = 'all';

    // Focus timer state
    let session = null;
    let lastCompletedSession = null;
    let visionEnabled = false;
    let visionStream = null;
    let visionTimer = null;

    function ico(name, cls = 'ico-sm') {
      return `<svg class="ico ${cls}"><use href="#i-${name}"/></svg>`;
    }

    function esc(v) {
      return String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
    }

    function fmtClock(ms) {
      const s = Math.max(0, Math.ceil((ms || 0) / 1000));
      return `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;
    }

    function toast(msg) {
      const el = document.getElementById('stage-toast');
      el.textContent = msg;
      el.classList.add('show');
      clearTimeout(window._stToast);
      window._stToast = setTimeout(() => el.classList.remove('show'), 2300);
    }

    async function apiWithMeta(path, opts = {}) {
      const headers = Object.assign({ 'Content-Type': 'application/json' }, opts.headers || {});
      const tok = getAuthToken();
      if (tok) headers['X-Auth-Token'] = tok;
      const resp = await fetch(resolveApiUrl(path), Object.assign({}, opts, { headers, cache: 'no-store' }));
      let data = null;
      try {
        data = await resp.json();
      } catch (_) {
        data = null;
      }
      return { status: resp.status, ok: resp.ok, data };
    }

    async function api(path, opts = {}) {
      const headers = Object.assign({ 'Content-Type': 'application/json' }, opts.headers || {});
      const tok = getAuthToken();
      if (tok) headers['X-Auth-Token'] = tok;
      const resp = await fetch(resolveApiUrl(path), Object.assign({}, opts, { headers, cache: 'no-store' }));
      return resp.json();
    }

    function stopAudio() {
      if (currentAudio) {
        try { currentAudio.pause(); } catch (_) {}
        currentAudio = null;
      }
    }

    function playUrlAudio(url) {
      return new Promise((resolve) => {
        if (!soundEnabled) { resolve(false); return; }
        stopAudio();
        const tok = getAuthToken();
        const headers = tok ? { 'X-Auth-Token': tok } : {};
        fetch(resolveApiUrl(url), { headers })
          .then((r) => (r.ok ? r.blob() : Promise.reject(new Error('audio'))))
          .then((blob) => {
            const objUrl = URL.createObjectURL(blob);
            const a = new Audio(objUrl);
            currentAudio = a;
            a.onended = () => { URL.revokeObjectURL(objUrl); if (currentAudio === a) currentAudio = null; resolve(true); };
            a.onerror = () => { URL.revokeObjectURL(objUrl); if (currentAudio === a) currentAudio = null; resolve(false); };
            a.play().catch(() => resolve(false));
          })
          .catch(() => resolve(false));
      });
    }

    // =========================================================================
    // STAGE SCALING (Exact 1280x800) & TOOLBAR
    // =========================================================================
    const bezelEl = document.getElementById('bezel');
    const stageEl = document.getElementById('stage');
    function fitStage() {
      const wrap = document.getElementById('viewport-wrap');
      if (!wrap) return;
      const availW = Math.max(240, wrap.clientWidth);
      const availH = Math.max(180, wrap.clientHeight);
      stageScale = Math.min(availW / 1280, availH / 800);
      const logicalW = Math.max(1280, Math.round(availW / stageScale));
      const logicalH = Math.max(800, Math.round(availH / stageScale));
      bezelEl.style.width = `${logicalW}px`;
      bezelEl.style.height = `${logicalH}px`;
      stageEl.style.width = `${logicalW}px`;
      stageEl.style.height = `${logicalH}px`;
      bezelEl.style.transform = `translate(-50%, -50%) scale(${stageScale})`;
      const ritualCanvas = document.getElementById('ritual-canvas');
      if (ritualCanvas && (ritualCanvas.width !== logicalW || ritualCanvas.height !== logicalH)) {
        ritualCanvas.width = logicalW;
        ritualCanvas.height = logicalH;
      }
    }
    window.addEventListener('resize', fitStage);
    window.addEventListener('xiaoya:displaymodechange', fitStage);
    if (typeof ResizeObserver !== 'undefined') {
      const ro = new ResizeObserver(() => fitStage());
      ro.observe(document.getElementById('viewport-wrap'));
    }
    fitStage();

    function syncSoundToggleButton() {
      const btn = document.getElementById('btn-sound-toggle');
      if (!btn) return;
      btn.innerHTML = `${ico(soundEnabled ? 'volume' : 'volume-off', 'ico-xs')}<span>音效与语音：${soundEnabled ? '开' : '关'}</span>`;
    }
    document.getElementById('btn-sound-toggle')?.addEventListener('click', () => {
      soundEnabled = !soundEnabled;
      registry.sfx.setMuted(!soundEnabled);
      if (archOrchardRenderer) archOrchardRenderer.setSoundEnabled(soundEnabled);
      syncSoundToggleButton();
      persistXiaoyaConfig();
    });

    const dimEl = document.getElementById('dim-overlay');
    document.getElementById('btn-sim-dim').addEventListener('click', () => {
      navigate('SETUP');
      dimEl.classList.add('active');
    });
    dimEl.addEventListener('click', () => dimEl.classList.remove('active'));

    // =========================================================================
    // NAVIGATION & DOCK
    // =========================================================================
    function navigate(screenName) {
      if (currentScreen === 'HANZI' && screenName !== 'HANZI') {
        stopAudio();
        clearVocabTimers();
        clearDictTimers();
      }
      currentScreen = screenName;
      ['SETUP', 'HOMEWORK', 'ACTIVE', 'REVIEW', 'HANZI', 'ARCHIVE'].forEach((k) => {
        document.getElementById(`screen-${k}`).hidden = k !== screenName;
      });
      const dockActive = (screenName === 'ACTIVE' || screenName === 'REVIEW') ? 'SETUP' : screenName;
      document.querySelectorAll('.dock-btn[data-nav]').forEach((b) => {
        b.classList.toggle('active', b.dataset.nav === dockActive);
      });
      if (screenName === 'ARCHIVE') loadOverview();
      if (screenName === 'HOMEWORK') loadHomework();
      if (screenName === 'HANZI') {
        loadStudySummary();
        loadVocabSummary();
      }
      sendHeartbeat();
    }

    document.querySelectorAll('.dock-btn[data-nav]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const target = btn.dataset.nav;
        if (target === 'SETUP' && session) navigate('ACTIVE');
        else if (target === 'HANZI') {
          navigate('HANZI');
          openStudySubTab('lobby');
        } else {
          navigate(target);
        }
      });
    });
    document.getElementById('dock-tree-anchor').addEventListener('click', () => navigate('SETUP'));
    function syncSettingsModalUI() {
      const urlInput = document.getElementById('xy-server-url');
      const tokInput = document.getElementById('xy-auth-token');
      if (urlInput) urlInput.value = serverBaseUrl;
      if (tokInput) tokInput.value = authTokenCache;
      document.querySelectorAll('#xy-server-presets .xy-preset-btn').forEach((btn) => {
        btn.classList.toggle('active', normalizeServerUrl(btn.dataset.url) === serverBaseUrl);
      });
      syncSoundToggleButton();
    }
    document.querySelectorAll('#xy-server-presets .xy-preset-btn').forEach((btn) => {
      btn.addEventListener('click', () => {
        const urlInput = document.getElementById('xy-server-url');
        if (urlInput) urlInput.value = btn.dataset.url || XIAOYA_DEFAULT_SERVER_URL;
        document.querySelectorAll('#xy-server-presets .xy-preset-btn').forEach((b) => {
          b.classList.toggle('active', b === btn);
        });
      });
    });
    document.getElementById('btn-open-settings').addEventListener('click', () => {
      syncSettingsModalUI();
      document.getElementById('settings-modal').hidden = false;
    });
    document.getElementById('btn-close-settings').addEventListener('click', () => {
      document.getElementById('settings-modal').hidden = true;
    });
    document.getElementById('btn-save-settings')?.addEventListener('click', async () => {
      const urlInput = document.getElementById('xy-server-url');
      const tokInput = document.getElementById('xy-auth-token');
      serverBaseUrl = normalizeServerUrl(urlInput?.value);
      authTokenCache = String(tokInput?.value || '').trim();
      await persistXiaoyaConfig();
      document.getElementById('settings-modal').hidden = true;
      toast(`已切换至 ${serverBaseUrl}，正在同步…`);
      restartServerConnections();
    });
    document.getElementById('home-goal-pill').addEventListener('click', () => navigate('HOMEWORK'));

    // =========================================================================
    // SCREEN 1: CLOCK, QUOTES, ZEN HALO POTTED XIAOYA TREE & VOICE
    // =========================================================================
    let colonTick = true;
    function updateClocks() {
      const now = new Date();
      const hh = String(now.getHours()).padStart(2, '0');
      const mm = String(now.getMinutes()).padStart(2, '0');
      document.getElementById('home-hour').textContent = hh;
      document.getElementById('home-minute').textContent = mm;
      const activeClock = document.getElementById('active-wall-clock');
      if (activeClock) activeClock.textContent = `${hh}:${mm}`;
      colonTick = !colonTick;
      document.getElementById('home-colon').classList.toggle('dim', !colonTick);
      const wds = ['星期日', '星期一', '星期二', '星期三', '星期四', '星期五', '星期六'];
      document.getElementById('home-date').textContent = `${now.getMonth() + 1}月${now.getDate()}日 · ${wds[now.getDay()]}`;
      const periodEl = document.getElementById('home-period');
      if (periodEl) {
        const h = now.getHours();
        periodEl.textContent = h < 12 ? '上午' : h < 18 ? '下午' : '晚上';
      }
    }
    updateClocks();
    setInterval(updateClocks, 1000);

    document.getElementById('home-quote-card').addEventListener('click', () => {
      const list = (overview && overview.quotes && overview.quotes.length)
        ? overview.quotes
        : [
            { tag: '来自家长的悄悄话', text: '每一次安静坐下来，小树都会悄悄长出一片新叶子。' },
            { tag: '小芽鼓励你', text: '把大任务拆成一小步一小步，不知不觉就能完成啦！' },
          ];
      quoteIndex = (quoteIndex + 1) % list.length;
      document.getElementById('home-quote-tag').textContent = list[quoteIndex].tag || '来自家长的悄悄话';
      document.getElementById('home-quote-text').textContent = list[quoteIndex].text;
    });

    fetch('./pet-voices/pet_voice_index.json')
      .then((r) => (r.ok ? r.json() : {}))
      .then((data) => {
        if (Array.isArray(data)) petVoiceIndex = data;
        else if (data && typeof data === 'object') petVoiceIndex = Object.entries(data).map(([text, file]) => ({ text, file }));
      })
      .catch(() => {});

    let voiceCursor = 0;
    function speakPet(preferPraise = false) {
      if (!petVoiceIndex.length) return;
      const entry = preferPraise
        ? petVoiceIndex[Math.min(9, petVoiceIndex.length - 1)]
        : petVoiceIndex[voiceCursor % petVoiceIndex.length];
      voiceCursor += 1;
      const bubble = document.getElementById('pet-bubble');
      bubble.textContent = entry.text || '小芽为你加油！';
      bubble.classList.add('show');
      clearTimeout(window._petBubbleTimer);
      window._petBubbleTimer = setTimeout(() => bubble.classList.remove('show'), 3600);
      if (soundEnabled && entry.file) {
        stopAudio();
        const url = `./pet-voices/${entry.file.endsWith('.wav') ? entry.file : entry.file + '.wav'}`;
        currentAudio = new Audio(url);
        currentAudio.play().catch(() => {});
      }
    }
    document.getElementById('btn-celebrate-replay').addEventListener('click', () => {
      if (soundEnabled) registry.sfx.play('celebrate');
      speakPet(true);
    });

    // Independent 2.5D Orchard Renderer mount (mirrors Android OrchardSceneView 1:1)
    let orchardSnapshot = null;
    let starsState = { balance: 0, earnedToday: 0, dailyCap: 4, energyPerStar: 3, config: {} };
    let lastStarSettlement = null;
    let pendingSeedFeedId = null;
    let spendingStar = false;

    async function loadStars() {
      try {
        const res = await api('/api/v1/stars/state');
        if (res && res.ok) {
          starsState = res;
          renderForestStarBar();
          renderReviewStars();
        }
      } catch (_) {}
    }

    async function spendFocusStar(targetType = 'primary', targetId = null) {
      if (spendingStar) return;
      if (Number(starsState.balance || 0) < 1) {
        toast('手上暂时没有专注小星星，完成专注就能攒到啦');
        return;
      }
      spendingStar = true;
      renderForestStarBar();
      renderReviewStars();
      try {
        const reqId = `ws_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;
        const payload = { requestId: reqId, count: 1, targetType };
        if (targetType === 'seed' && targetId != null) payload.targetId = targetId;
        const res = await api('/api/v1/stars/spend', { method: 'POST', body: JSON.stringify(payload) });
        if (!res || !res.ok) {
          const msg = res?.error === 'orchard_full'
            ? '小森林已经种满啦，可以把小星星留着喂主树哦'
            : res?.error === 'insufficient_stars'
              ? '手上小星星不够啦'
              : '喂星失败，请重试';
          toast(msg);
          loadStars();
          return;
        }
        starsState.balance = Number(res.balance || 0);
        if (res.orchard) applyOrchardSnapshot(res.orchard);
        else loadOrchard();
        const gained = Number(res.energyGranted || starsState.energyPerStar || 3);
        if (orchardRenderer) orchardRenderer.playEnergyPulse(gained);
        if (archOrchardRenderer) archOrchardRenderer.playEnergyPulse(gained);
        if (revOrchardRenderer) revOrchardRenderer.playEnergyPulse(gained);
        if (soundEnabled && registry && registry.sfx) registry.sfx.play(res.leveledUp || (res.sproutedTrees || []).length ? 'celebrate' : 'pop');
        if (res.sproutedTrees && res.sproutedTrees.length) {
          toast(`新树苗破土啦！欢迎 ${res.sproutedTrees[0].name}`);
        } else if (res.leveledUp) {
          const pt = (res.orchard && res.orchard.primaryTree) || {};
          toast(`升级啦！小树升到 Lv.${pt.stage || res.newStage} ${pt.stageName || ''}（+${gained} 能量）`);
        } else if (targetType === 'seed') {
          toast(`给休眠果种喂了 1 颗小星星，+${gained} 点发芽能量！`);
        } else {
          toast(`给小树喂了 1 颗小星星，+${gained} 点成长能量！`);
        }
      } catch (_) {
        toast('喂星失败，请检查局域网连接');
      } finally {
        spendingStar = false;
        renderForestStarBar();
        renderReviewStars();
      }
    }

    function openSeedFeedModal(fruit) {
      pendingSeedFeedId = fruit.id;
      const need = Math.max(1, Number(fruit.sproutNeeded || 1));
      const perStar = Number(starsState.energyPerStar || 3);
      document.getElementById('star-seed-title').textContent = `给这颗${fruit.fruitName || '果'}种喂 1 颗小星星？`;
      document.getElementById('star-seed-desc').textContent =
        `这颗果种还差 ${need} 点能量破土长出新树苗。你手上现有 ${starsState.balance || 0} 颗专注小星星，1 颗可直接注入 +${perStar} 点发芽能量（100% 定向，不分流）。`;
      document.getElementById('btn-star-seed-confirm-lbl').textContent = `喂 1 颗小星星（+${perStar} 发芽能量）`;
      document.getElementById('star-seed-modal').hidden = false;
    }

    document.getElementById('btn-star-seed-cancel').addEventListener('click', () => {
      pendingSeedFeedId = null;
      document.getElementById('star-seed-modal').hidden = true;
    });
    document.getElementById('btn-star-seed-confirm').addEventListener('click', () => {
      const fid = pendingSeedFeedId;
      pendingSeedFeedId = null;
      document.getElementById('star-seed-modal').hidden = true;
      if (fid != null) spendFocusStar('seed', fid);
    });

    const orchardFruitDialog = document.getElementById('orchard-fruit-dialog');
    let pendingFruitChoice = null;
    orchardFruitDialog.addEventListener('close', () => {
      const choice = pendingFruitChoice;
      pendingFruitChoice = null;
      const action = orchardFruitDialog.returnValue;
      if (choice && (action === 'pick' || action === 'drop')) {
        updateOrchardFruit(choice.fruit, choice.inPanorama, action);
      }
    });

    async function updateOrchardFruit(fruit, inPanorama, action) {
      const drop = action === 'drop';
      const body = JSON.stringify(drop ? {} : { expectedState: fruit.state });
      let message;
      try {
        const res = await api(`/api/v1/orchard/fruits/${fruit.id}/${action}`, { method: 'POST', body });
        if (res?.ok && res.state) {
          if (!drop) {
            const renderer = inPanorama ? archOrchardRenderer : orchardRenderer;
            renderer?.playPickAnimation(fruit);
            if (soundEnabled && registry && registry.sfx) registry.sfx.play('pop');
          }
          applyOrchardSnapshot(res.state);
          message = drop ? '果子已落地，可以攒能量育苗啦！' : `摘下一颗${fruit.fruitName || '熟果'}，放进果篮啦！`;
        } else {
          message = res?.error === 'orchard_full'
            ? '小森林种满啦，可以把熟果摘进果篮。'
            : '果子状态可能已更新，请再试一次。';
          await loadOrchard();
        }
      } catch (_) {
        message = '操作未确认，请刷新后再试。';
      }
      if (inPanorama) toast(message); else showPetBubble(message);
    }

    function handleOrchardFruitTap(fruit, inPanorama = false) {
      if (!fruit) return;
      const summary = orchardSnapshot?.summary || {};
      const atCapacity = Number(summary.treeCount || 1) >= Number(summary.maxTrees || 9);
      if (fruit.state === 'RIPE' && !atCapacity) {
        if (orchardFruitDialog.open) return;
        pendingFruitChoice = { fruit, inPanorama };
        orchardFruitDialog.returnValue = '';
        orchardFruitDialog.showModal();
        return;
      }
      if (fruit.state === 'RIPE' || (fruit.state === 'FALLEN' && atCapacity)) {
        updateOrchardFruit(fruit, inPanorama, 'pick');
        return;
      }
      if (fruit.state === 'FALLEN') {
        if (Number(starsState.balance || 0) >= 1) {
          openSeedFeedModal(fruit);
          return;
        }
        if (soundEnabled && registry && registry.sfx) registry.sfx.play('tick');
        const need = Math.max(1, Number(fruit.sproutNeeded || 1));
        const hint = `这颗${fruit.fruitName || '果'}种还在休息，再攒 ${need} 颗学习能量就能破土长出新小苗啦`;
        if (inPanorama) toast(hint); else showPetBubble(hint);
      }
    }

    const treeCanvas = document.getElementById('tree-canvas');
    const orchardRenderer = new OrchardRenderer(treeCanvas, {
      onFruitTapped: (fruit) => handleOrchardFruitTap(fruit, false),
      onTreeTapped: () => {
        speakPet();
      },
    });
    orchardRenderer.setHomePresentation(true);
    document.getElementById('btn-home-voice').addEventListener('click', () => speakPet());

    function showPetBubble(text) {
      const bubble = document.getElementById('pet-bubble');
      if (!bubble || !text) return;
      bubble.textContent = text;
      bubble.classList.add('show');
      clearTimeout(showPetBubble._t);
      showPetBubble._t = setTimeout(() => bubble.classList.remove('show'), 3600);
    }

    function applyOrchardSnapshot(snap) {
      if (!snap || !snap.primaryTree) return;
      orchardSnapshot = snap;
      if (snap.dabing && typeof snap.dabing === 'object') {
        updateDabingSyncState({
          scarfId: snap.dabing.equippedScarf || 'classic',
          unlockedScarves: Array.isArray(snap.dabing.unlockedScarves) ? snap.dabing.unlockedScarves : ['classic'],
        });
      }
      orchardRenderer.setSnapshot(snap);
      if (archOrchardRenderer) archOrchardRenderer.setSnapshot(snap);
      if (revOrchardRenderer) revOrchardRenderer.setSnapshot(snap);
      if (activeOrchardRenderer) activeOrchardRenderer.setSnapshot(snap);
      const pt = snap.primaryTree;
      const cfg = snap.config || {};
      const fruits = snap.fruits || [];
      const summary = snap.summary || {};
      const stage = Number(pt.stage || 1);
      const energy = Number(pt.energy || 0);
      const pct = stage >= 6 ? 100 : Math.max(4, Math.min(100, Math.round(Number(pt.stageProgress || 0) * 100)));

      document.getElementById('home-tree-lv').textContent = `Lv.${stage}`;
      document.getElementById('home-tree-name').textContent = stage >= 6 ? (pt.speciesName || pt.stageName) : (pt.stageName || '破土嫩芽');
      const barEl = document.getElementById('home-tree-bar');
      barEl.style.width = `${pct}%`;
      barEl.style.background = stage >= 6 ? '#f59e0b' : 'var(--green)';

      const ripeCnt = fruits.filter((f) => f.treeId === pt.id && f.state === 'RIPE').length;
      const fruitHint = Number(summary.treeCount || 1) < Number(summary.maxTrees || 9)
        ? '轻点可采摘或育苗' : '轻点可摘进果篮';
      const fallenList = fruits.filter((f) => f.state === 'FALLEN');
      let sub = '';
      if (stage >= 6) {
        if (ripeCnt > 0 && fallenList.length > 0) {
          sub = `枝头 ${ripeCnt} 颗熟果，${fruitHint} · 地面 ${fallenList.length} 颗果种待学习发芽`;
        } else if (ripeCnt > 0) {
          const fName = (pt.species && pt.species.fruitName) || '熟果';
          sub = `枝头挂着 ${ripeCnt} 颗${fName}，${fruitHint}`;
        } else if (fallenList.length > 0) {
          const need = Math.max(1, Number(fallenList[0].sproutNeeded || cfg.sproutEnergyCost || 20));
          sub = `地上有 ${fallenList.length} 颗休眠果种 · 再攒 ${need} 颗学习能量破土发芽`;
        } else {
          const nextFruit = Math.max(1, Number(cfg.fruitEnergyCost || 15) - Number(pt.fruitCycleEnergy || 0));
          sub = `果园共 ${summary.treeCount || 1} 棵树 · 再攒 ${nextFruit} 颗学习能量结新果`;
        }
      } else if (fallenList.length > 0) {
        sub = `已吸收 ${energy} 颗能量 · 再攒 ${Math.max(1, Number(pt.remainingToNext || 1))} 颗${pt.nextHint || '成长'}（果种蓄能中）`;
      } else {
        sub = `已吸收 ${energy} 颗学习能量 · 再攒 ${Math.max(1, Number(pt.remainingToNext || 1))} 颗${pt.nextHint || '成长'}`;
      }
      document.getElementById('home-tree-sub').textContent = sub;
      renderArchive();
    }

    let archTab = 'footprints';
    let archOrchardRenderer = null;
    let revOrchardRenderer = null;
    let activeOrchardRenderer = null;
    function ensureActiveOrchard() {
      if (!activeOrchardRenderer) {
        const c = document.getElementById('active-tree-canvas');
        if (c) {
          activeOrchardRenderer = new OrchardRenderer(c, {
            onFruitTapped: (fruit) => handleOrchardFruitTap(fruit, false),
            onTreeTapped: () => speakPet(true),
          });
          activeOrchardRenderer.setFocusCompanion(true);
        }
      }
      if (activeOrchardRenderer && orchardSnapshot) activeOrchardRenderer.setSnapshot(orchardSnapshot);
      if (activeOrchardRenderer && session) activeOrchardRenderer.setMood(session.state);
    }
    function ensureReviewRenderer() {
      if (!revOrchardRenderer) {
        const c = document.getElementById('rev-tree-canvas');
        if (c) {
          revOrchardRenderer = new OrchardRenderer(c, { onTreeTapped: () => speakPet(true) });
          revOrchardRenderer.setCelebrationCompanion(true);
        }
      }
      if (revOrchardRenderer && orchardSnapshot) revOrchardRenderer.setSnapshot(orchardSnapshot);
    }

    function fruitSvgIcon(sp, unlocked) {
      const col = unlocked ? (sp.fruitColor || '#e05246') : '#b8c9bf';
      const hi = unlocked ? (sp.fruitHighlight || '#fda4af') : '#dce8e0';
      const bg = unlocked ? `${col}22` : 'rgba(22,56,48,0.08)';
      const stem = unlocked ? '#6c4d35' : '#9fb2a7';
      const leaf = unlocked ? '#2aa468' : '#a6bab0';
      const sh = sp.fruitShape || 'round';
      let inner = '';
      if (sh === 'twin') {
        inner = `
          <path d="M18 30 Q23 14 27 11 Q32 15 36 31" fill="none" stroke="${leaf}" stroke-width="2.4" stroke-linecap="round"/>
          <circle cx="18" cy="32" r="7.5" fill="${col}"/>
          <circle cx="35" cy="34" r="7.2" fill="${col}"/>
          <circle cx="15.5" cy="29.5" r="2.2" fill="rgba(255,255,255,0.6)"/>
          <circle cx="32.5" cy="31.5" r="2" fill="rgba(255,255,255,0.55)"/>`;
      } else if (sh === 'pear') {
        inner = `
          <line x1="27" y1="9" x2="27" y2="16" stroke="${stem}" stroke-width="2.2" stroke-linecap="round"/>
          <path d="M27 14 C34 15 35 23 39 29 C41 38 34 42 27 42 C20 42 13 38 15 29 C19 23 20 15 27 14 Z" fill="${col}"/>
          <ellipse cx="22.5" cy="29" rx="2.6" ry="4" fill="rgba(255,255,255,0.55)"/>`;
      } else if (sh === 'peach') {
        inner = `
          <ellipse cx="33" cy="14" rx="5" ry="3.2" transform="rotate(-18 33 14)" fill="${leaf}"/>
          <path d="M27 41 C41 34 41 17 31 16 C28.5 15.8 27 18.5 27 18.5 C27 18.5 25.5 15.8 23 16 C13 17 13 34 27 41 Z" fill="${col}"/>
          <ellipse cx="22" cy="24" rx="3.4" ry="2.8" transform="rotate(-20 22 24)" fill="${hi}" opacity="0.65"/>`;
      } else if (sh === 'star') {
        inner = `
          <polygon points="27,11 31.3,20.4 41.6,21.5 34,28.5 36.1,38.6 27,33.5 17.9,38.6 20,28.5 12.4,21.5 22.7,20.4" fill="${col}"/>
          <circle cx="24.5" cy="24" r="3" fill="rgba(255,255,255,0.65)"/>`;
      } else {
        inner = `
          <line x1="27" y1="10" x2="27" y2="18" stroke="${stem}" stroke-width="2.2" stroke-linecap="round"/>
          <ellipse cx="32" cy="14" rx="4.5" ry="2.8" transform="rotate(-16 32 14)" fill="${leaf}"/>
          <circle cx="27" cy="29" r="12.5" fill="${col}"/>
          <ellipse cx="22.5" cy="24.5" rx="3.2" ry="2.2" transform="rotate(-22 22.5 24.5)" fill="rgba(255,255,255,0.58)"/>`;
      }
      return `<svg viewBox="0 0 54 54" width="54" height="54"><circle cx="27" cy="28" r="24" fill="${bg}"/>${inner}</svg>`;
    }

    function stickerSvg(kind) {
      if (kind === 'flower') {
        return `<svg width="46" height="46" viewBox="0 0 48 48"><circle cx="24" cy="24" r="22" fill="#e1f5e9"/><circle cx="24" cy="15" r="5.5" fill="#34d399"/><circle cx="32.5" cy="21" r="5.5" fill="#34d399"/><circle cx="29.3" cy="31" r="5.5" fill="#34d399"/><circle cx="18.7" cy="31" r="5.5" fill="#34d399"/><circle cx="15.5" cy="21" r="5.5" fill="#34d399"/><circle cx="24" cy="24" r="5.2" fill="#fbbf24"/></svg>`;
      }
      if (kind === 'today') {
        return `<svg width="46" height="46" viewBox="0 0 48 48"><circle cx="24" cy="24" r="22" fill="#fef3d6"/><path d="M24 34V22" stroke="#d97706" stroke-width="2.6" stroke-linecap="round"/><path d="M24 24c-8 0-8-8-1-8" fill="none" stroke="#d97706" stroke-width="2.4" stroke-linecap="round"/><path d="M24 27c8 0 8-8 1-8" fill="none" stroke="#d97706" stroke-width="2.4" stroke-linecap="round"/></svg>`;
      }
      if (kind === 'rest') {
        return `<svg width="46" height="46" viewBox="0 0 48 48"><circle cx="24" cy="24" r="22" fill="rgba(22,56,48,0.06)"/><path d="M16 25a8 8 0 0 1 16 0" fill="none" stroke="#9bb0a5" stroke-width="2.2" stroke-linecap="round"/></svg>`;
      }
      return `<svg width="46" height="46" viewBox="0 0 48 48"><circle cx="24" cy="24" r="19" fill="none" stroke="rgba(22,56,48,0.16)" stroke-width="1.8" stroke-dasharray="5 4"/></svg>`;
    }

    function badgeSvg(kind, fg, unlocked) {
      const c = unlocked ? fg : '#8ea398';
      if (kind === 'star') return `<svg width="26" height="26" viewBox="0 0 24 24" fill="${c}"><path d="M12 2l2.6 5.6 6.1.7-4.5 4.2 1.2 6.1L12 15.6 6.6 18.6l1.2-6.1-4.5-4.2 6.1-.7z"/></svg>`;
      if (kind === 'fruit') return `<svg width="26" height="26" viewBox="0 0 24 24"><circle cx="12" cy="14" r="6.5" fill="${c}"/><path d="M12 7.5V4.5" stroke="${unlocked ? '#6c4d35' : c}" stroke-width="2" stroke-linecap="round"/></svg>`;
      if (kind === 'forest') return `<svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 20v-5"/><path d="M7 15.5h10l-3.2-4.5h1.8L12 5 8.4 11h1.8L7 15.5z"/></svg>`;
      if (kind === 'book') return `<svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="2" stroke-linecap="round"><rect x="6" y="4.5" width="12" height="15" rx="2"/><path d="M9.5 9h5M9.5 13h5"/></svg>`;
      if (kind === 'sun') return `<svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="2" stroke-linecap="round"><circle cx="12" cy="12" r="3.8"/><path d="M12 2.5v2.5M12 19v2.5M4.9 4.9l1.8 1.8M17.3 17.3l1.8 1.8M2.5 12H5M19 12h2.5M4.9 19.1l1.8-1.8M17.3 6.7l1.8-1.8"/></svg>`;
      if (kind === 'basket') return `<svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M5.5 11h13l-1.5 7.5h-10z"/><path d="M8.5 11a3.5 3.5 0 0 1 7 0"/></svg>`;
      if (kind === 'bolt') return `<svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M13 3.5L6.5 13H12l-1 7.5L17.5 11H12z"/></svg>`;
      return `<svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="${c}" stroke-width="2" stroke-linecap="round"><path d="M12 19.5v-8"/><path d="M12 13c-5.5 0-5.5-5.5-1-5.5"/><path d="M12 14.5c5.5 0 5.5-5.5 1-5.5"/></svg>`;
    }

    function setArchiveTab(tab) {
      archTab = tab === 'forest' ? 'forest' : 'footprints';
      document.querySelectorAll('#arch-tabs .arch-tab-btn').forEach((b) => {
        b.classList.toggle('active', b.dataset.archTab === archTab);
      });
      document.getElementById('arch-footprints-panel').hidden = archTab !== 'footprints';
      document.getElementById('arch-forest-panel').hidden = archTab !== 'forest';
      if (archTab === 'forest') {
        if (!archOrchardRenderer) {
          const canvas = document.getElementById('arch-orchard-canvas');
          archOrchardRenderer = new DabingYardRenderer(canvas, {
            onFruitTapped: (fruit) => handleOrchardFruitTap(fruit, true),
            onSeedTapped: (fruit) => {
              if (!fruit) return;
              if (Number(starsState.balance || 0) > 0) {
                openSeedFeedModal(fruit);
              } else {
                toast(`这颗${fruit.fruitName || '果'}种还差 ${Math.max(1, Number(fruit.sproutNeeded || 1))} 点能量发芽，专注攒小星星来喂它吧！`);
              }
            },
            onDabingPetted: () => handleDabingPet(),
            onStatusChange: (txt) => {
              const el = document.getElementById('dabing-status-pill');
              if (el && txt) el.textContent = txt;
            },
            onFollowChange: (following) => {
              const btn = document.getElementById('btn-dabing-follow');
              if (btn) btn.classList.toggle('active', !!following);
            },
            onSitChange: (sitting) => {
              const btn = document.getElementById('btn-dabing-sit');
              if (btn) {
                btn.classList.toggle('active', !!sitting);
                btn.textContent = sitting ? '站起' : '坐下';
              }
            },
            onAutoRoamChange: (roaming) => {
              const btn = document.getElementById('btn-dabing-roam');
              if (btn) btn.classList.toggle('active', !!roaming);
            },
          });
          archOrchardRenderer.setSoundEnabled(soundEnabled);
        }
        if (orchardSnapshot) archOrchardRenderer.setSnapshot(orchardSnapshot);
        renderForestPanel();
        renderForestStarBar();
      }
    }

    function renderForestStarBar() {
      const bal = Number(starsState.balance || 0);
      const perStar = Number(starsState.energyPerStar || 3);
      const lbl = document.getElementById('arch-star-balance-lbl');
      const btn = document.getElementById('btn-arch-feed-star');
      const btnLbl = document.getElementById('btn-arch-feed-star-lbl');
      if (lbl) lbl.textContent = `手上小星星 ${bal} 颗`;
      if (btnLbl) btnLbl.textContent = `给小树用 1 颗（+${perStar} 能量）`;
      if (btn) btn.disabled = spendingStar || bal < 1;
    }

    document.getElementById('btn-arch-feed-star').addEventListener('click', () => spendFocusStar('primary', null));
    document.getElementById('btn-rev-feed-star').addEventListener('click', () => spendFocusStar('primary', null));
    document.getElementById('btn-rev-to-forest').addEventListener('click', () => {
      activeHomework = null;
      navigate('ARCHIVE');
      setArchiveTab('forest');
    });

    function fmtZhDur(ms) {
      const sec = Math.max(0, Math.round(Math.abs(ms || 0) / 1000));
      const m = Math.floor(sec / 60);
      const s = sec % 60;
      if (m > 0 && s > 0) return `${m} 分 ${s} 秒`;
      if (m > 0) return `${m} 分钟`;
      return `${s} 秒`;
    }

    document.getElementById('btn-rev-toggle-detail').addEventListener('click', () => {
      const dr = document.getElementById('rev-detail-drawer');
      if (!dr) return;
      dr.hidden = !dr.hidden;
      document.getElementById('btn-rev-toggle-detail').textContent = dr.hidden ? '看看详情' : '收起详情';
    });

    function mergeRainbowSegments(rawSegs) {
      const out = [];
      for (const seg of rawSegs || []) {
        const s = typeof seg.state === 'number' ? seg.state : Number(seg.s || 0);
        const start = typeof seg.start === 'number' ? seg.start : 0;
        const end = typeof seg.end === 'number' ? seg.end : (start + Number(seg.d || 0));
        const dur = Math.max(0, end - start);
        if (dur <= 0) continue;
        if (out.length && out[out.length - 1].s === s) {
          out[out.length - 1].end = end;
          out[out.length - 1].dur += dur;
        } else {
          out.push({ s, start, end, dur });
        }
      }
      return out;
    }

    function renderReviewStars() {
      ensureReviewRenderer();
      const bal = Number(starsState.balance || 0);
      const perStar = Number(starsState.energyPerStar || 3);
      const pt = (orchardSnapshot && orchardSnapshot.primaryTree) || {};
      const lv = Number(pt.stage || 1);
      const stName = pt.stageName || '破土嫩芽';
      const pct = lv >= 6 ? 100 : Math.max(5, Math.min(100, Math.round(Number(pt.stageProgress || 0) * 100)));
      const stageEl = document.getElementById('rev-tree-stage');
      const barEl = document.getElementById('rev-tree-bar');
      const subEl = document.getElementById('rev-tree-sub');
      if (stageEl) stageEl.textContent = `Lv.${lv} ${stName}`;
      if (barEl) barEl.style.width = `${pct}%`;
      if (subEl) {
        subEl.textContent = lv >= 6
          ? `已硕果成熟 · 累计吸收 ${pt.energy || 0} 点能量`
          : `再攒 ${Math.max(1, Number(pt.remainingToNext || 1))} 点能量就能${pt.nextHint || '升级'}啦`;
      }

      const feedBtn = document.getElementById('btn-rev-feed-star');
      const feedLbl = document.getElementById('btn-rev-feed-star-lbl');
      if (feedBtn) {
        feedBtn.hidden = bal < 1;
        feedBtn.disabled = spendingStar || bal < 1;
      }
      if (feedLbl) feedLbl.textContent = `给小芽喂 1 颗（+${perStar} 能量）`;

      const payload = (lastCompletedSession && lastCompletedSession.payload) || { totals: [0, 0, 0], total: 0, planned: 0, longest: 0, segments: [] };
      const st = lastStarSettlement;
      const merged = mergeRainbowSegments(payload.segments || []);
      const localDistCnt = merged.filter((x) => x.s === 1 && x.dur >= 3000).length;
      const localBrkCnt = merged.filter((x) => x.s === 2 && x.dur >= 3000).length;
      const distCnt = (st && st.fullDistractedCount != null) ? Number(st.fullDistractedCount) : localDistCnt;
      const brkCnt = (st && st.fullBreakCount != null) ? Number(st.fullBreakCount) : localBrkCnt;
      const focusMs = st ? Number(st.fullFocusMs || 0) : Number((payload.totals && payload.totals[0]) || 0);
      const distMs = st ? Number(st.fullDistractedMs || 0) : Number((payload.totals && payload.totals[1]) || 0);
      const plannedMs = st ? Number(st.plannedMs || 0) : Number(payload.planned || 0);
      const plannedMin = Math.max(1, Math.round(plannedMs / 60000));

      // 1) Left star visual slots (no cold "0 stars" phrasing)
      const net = st ? Number(st.netStars || 0) : 0;
      const slotCount = Math.max(2, net);
      const slotsEl = document.getElementById('rev-star-slots');
      if (slotsEl) {
        slotsEl.innerHTML = Array.from({ length: slotCount }, (_, idx) => {
          const lit = idx < net;
          return `<span class="rev-star-slot${lit ? ' lit' : ''}"><svg class="ico ico-md"><use href="#i-star"/></svg></span>`;
        }).join('');
      }
      const capEl = document.getElementById('rev-star-slot-caption');
      if (capEl) {
        if (!st) capEl.textContent = '联网后小芽帮你点亮小星星';
        else if (net >= 2) capEl.textContent = `太亮啦！点亮 ${net} 颗金色小星星`;
        else if (net === 1) capEl.textContent = '点亮 1 颗金色小星星！';
        else if (st.cappedByDailyLimit) capEl.textContent = `今天 ${starsState.dailyCap || 4} 颗小星星已经装满啦`;
        else capEl.textContent = '下次坐满这一轮来点亮小星星哦';
      }

      // 2) Card 1: 这轮我超棒 (kid-friendly praise + rainbow bar)
      const praiseEl = document.getElementById('rev-praise-headline');
      if (praiseEl) {
        if (st && st.fullPlannedCoverage && st.baselineSessionId && st.focusDeltaMs >= 60000) {
          praiseEl.textContent = `比上次同样 ${plannedMin} 分钟多专心了 ${fmtZhDur(st.focusDeltaMs)}，进步超大！`;
        } else if (st && st.fullPlannedCoverage) {
          praiseEl.textContent = `稳稳专心了 ${fmtZhDur(focusMs)}，整轮坚持下来太棒啦！`;
        } else if (focusMs >= 180000) {
          praiseEl.textContent = `专心投入了 ${fmtZhDur(focusMs)}，迈出超棒的一步！`;
        } else {
          praiseEl.textContent = `先专心热身了 ${fmtZhDur(focusMs)}，敢开始就很棒啦！`;
        }
      }

      const barWrap = document.getElementById('rev-rainbow-bar');
      const noteEl = document.getElementById('rev-rainbow-note');
      if (barWrap) {
        const totalDur = Math.max(1, merged.reduce((a, b) => a + b.dur, 0));
        if (!merged.length) {
          barWrap.innerHTML = '<div class="rev-rainbow-seg s0" style="flex:1;"></div>';
        } else {
          const names = ['专心写作业', '走了会儿小神', '停下来休息了一下'];
          barWrap.innerHTML = merged.map((seg, idx) => {
            const pctW = Math.max(2, (seg.dur / totalDur) * 100);
            return `<div class="rev-rainbow-seg s${seg.s}" data-seg-idx="${idx}" style="width:${pctW.toFixed(1)}%;" title="${names[seg.s]} ${fmtZhDur(seg.dur)}"></div>`;
          }).join('');
          barWrap.querySelectorAll('.rev-rainbow-seg').forEach((el) => {
            el.addEventListener('click', () => {
              const seg = merged[Number(el.dataset.segIdx)];
              if (!seg || !noteEl) return;
              const startM = Math.floor(seg.start / 60000);
              noteEl.textContent = `第 ${startM + 1} 分钟左右：${names[seg.s]} ${fmtZhDur(seg.dur)}`;
            });
          });
        }
      }
      if (noteEl) {
        const longestMs = Number(payload.longest || 0);
        noteEl.textContent = longestMs >= 60000
          ? `最久一口气连着专心了 ${fmtZhDur(longestMs)}（轻点彩虹带可看每段）`
          : '绿=专心 · 黄=走神 · 蓝=等一下（轻点彩虹带可看每段）';
      }

      const drawer = document.getElementById('rev-detail-drawer');
      if (drawer) {
        drawer.textContent =
          `本轮计时 ${fmtZhDur(payload.total || 0)} · 有效专注 ${fmtZhDur(focusMs)} · 走神 ${distCnt} 次（${fmtZhDur(distMs)}）· 中断 ${brkCnt} 次`;
      }

      // 3) Card 2: 小芽的悄悄提醒 (1 single warm, concrete, actionable note)
      const tipCard = document.getElementById('rev-tip-card');
      const tipBody = document.getElementById('rev-tip-body');
      let warnStyle = false;
      let tipText = '这一轮从头稳到尾，几乎没分心，小芽都要向你学习啦！';
      if (st && Number(st.deductionStar || 0) > 0) {
        warnStyle = true;
        if (st.distractedDeltaMs != null && st.distractedDeltaMs >= 60000) {
          tipText = `这轮走神比上次多了 ${fmtZhDur(st.distractedDeltaMs)}，有颗星星先帮你存着；下轮感觉飘神时深呼吸 1 秒拉回来，就能拿满哦！`;
        } else {
          tipText = `这轮中途停下来 ${brkCnt} 次，有颗星星先帮你存着；下次开计时前先喝口水、准备好文具，就能一口气拿满啦！`;
        }
      } else if (distCnt >= 1 || distMs >= 30000) {
        warnStyle = true;
        tipText = `中间飘了 ${Math.max(1, distCnt)} 次小神（一共 ${fmtZhDur(distMs)}），下次察觉分心时深呼吸 1 秒把注意力拉回来，会更稳哦！`;
      } else if (brkCnt >= 2) {
        warnStyle = true;
        tipText = `中途停下来 ${brkCnt} 次，下次开计时前先喝好水、削好铅笔，一口气写完更畅快！`;
      } else if (st && !st.fullPlannedCoverage && net === 0) {
        tipText = `这轮提前停下啦，下次试着跟着倒计时坐满 ${plannedMin} 分钟，就能把金色小星星收入口袋！`;
      }
      if (tipCard) tipCard.classList.toggle('gentle-warn', warnStyle);
      if (tipBody) tipBody.textContent = tipText;

      // 4) Card 3: 我的小星星口袋
      const headEl = document.getElementById('rev-star-headline');
      const badgesEl = document.getElementById('rev-star-badges');
      const reasonsEl = document.getElementById('rev-star-reasons');
      if (headEl) {
        headEl.textContent = bal > 0
          ? `小星星口袋里现在有 ${bal} 颗`
          : '小星星口袋正在等你装满';
      }
      if (badgesEl) {
        const pills = [];
        if (st && st.completionStar > 0) pills.push(`<span class="rev-star-badge">完成星 +${st.completionStar}</span>`);
        if (st && st.progressStar > 0) pills.push(`<span class="rev-star-badge">进步星 +${st.progressStar}</span>`);
        if (st && st.cappedByDailyLimit) pills.push(`<span class="rev-star-badge">今日已领满 ${starsState.dailyCap || 4} 颗</span>`);
        if (!pills.length && st) pills.push('<span class="rev-star-badge" style="background:#eef6f0;color:#2c5f4c;">下轮继续点亮</span>');
        badgesEl.innerHTML = pills.join('');
      }
      if (reasonsEl) {
        if (bal > 0) {
          reasonsEl.textContent = `每颗小星星可以直接给小芽或草地果种 +${perStar} 点能量，现在就能顺手喂 1 颗，也可以留着去小森林用！`;
        } else {
          reasonsEl.textContent = `每颗小星星都能给小芽 +${perStar} 点能量，下次认真坐满一轮就能把小星星装进口袋啦！`;
        }
      }
    }

    document.getElementById('arch-tabs').addEventListener('click', (ev) => {
      const btn = ev.target.closest('.arch-tab-btn');
      if (!btn) return;
      setArchiveTab(btn.dataset.archTab);
    });

    async function handleDabingPet() {
      try {
        const res = await api('/api/v1/orchard/dabing/pet', { method: 'POST', body: '{}' });
        if (res?.ok && res.state) {
          applyOrchardSnapshot(res.state);
        }
      } catch (_) {}
    }

    function getScarfStyle(scarfId) {
      return DABING_SCARF_STYLES.find((s) => s.id === scarfId) || DABING_SCARF_STYLES[0];
    }

    async function handleDabingScarf(scarfId) {
      try {
        const res = await api('/api/v1/orchard/dabing/scarf', {
          method: 'POST',
          body: JSON.stringify({ scarfId }),
        });
        const style = getScarfStyle(scarfId);
        if (res?.ok && res.state) {
          applyOrchardSnapshot(res.state);
          if (archOrchardRenderer) archOrchardRenderer.reactToScarf(scarfId, !!res.unlockedNow);
          if (soundEnabled && registry && registry.sfx) registry.sfx.play(res.unlockedNow ? 'celebrate' : 'pop');
          toast(res.unlockedNow
            ? `用 1 颗果子给大饼染好「${style?.name || scarfId}」围巾啦！亲密 +3`
            : `大饼换上「${style?.name || scarfId}」围巾啦！`);
        } else if (res?.error === 'insufficient_fruit') {
          toast(`果篮里还没有足够的「${style?.name || scarfId}」对应果子，先去摘 1 颗来染色吧！`);
        } else {
          toast('更换围巾失败，请重试');
        }
      } catch (_) {
        toast('网络开小差了，稍后再试');
      }
    }

    async function handleDabingSnack(speciesId) {
      try {
        const res = await api('/api/v1/orchard/dabing/snack', {
          method: 'POST',
          body: JSON.stringify({ speciesId }),
        });
        if (res?.ok && res.state) {
          applyOrchardSnapshot(res.state);
          if (archOrchardRenderer) archOrchardRenderer.reactToSnack(speciesId);
          if (soundEnabled && registry && registry.sfx) registry.sfx.play('pop');
          const gain = Number(res.affectionGain || 2);
          emitPetEvent({
            event: 'snack.reward',
            message: `咔嚓咔嚓！${res.fruitName || '果园果子'}零食真香～`,
            rewardXp: Math.min(5, Math.max(1, gain)),
          });
          toast(`喂大饼吃了 1 颗${res.fruitName || '果子'}零食，大饼超开心！亲密 +${gain}`);
        } else if (res?.error === 'insufficient_fruit') {
          toast('果篮里这种果子已经吃光啦，等结新果再摘吧！');
        } else {
          toast('喂零食失败，请重试');
        }
      } catch (_) {
        toast('网络开小差了，稍后再试');
      }
    }

    document.querySelectorAll('[data-yard-zone]').forEach((btn) => {
      btn.addEventListener('click', () => {
        if (archOrchardRenderer) archOrchardRenderer.jumpToZone(btn.dataset.yardZone);
      });
    });
    document.getElementById('btn-dabing-follow').addEventListener('click', () => {
      if (archOrchardRenderer) archOrchardRenderer.toggleFollowPet();
    });
    document.getElementById('btn-dabing-zoom-in').addEventListener('click', () => {
      if (archOrchardRenderer) archOrchardRenderer.zoomBy(0.16);
    });
    document.getElementById('btn-dabing-zoom-out').addEventListener('click', () => {
      if (archOrchardRenderer) archOrchardRenderer.zoomBy(-0.16);
    });
    document.getElementById('btn-dabing-scarf-toggle').addEventListener('click', (ev) => {
      ev.stopPropagation();
      const drawer = document.getElementById('dabing-scarf-drawer');
      const btn = ev.currentTarget;
      if (!drawer) return;
      const willOpen = drawer.hidden;
      drawer.hidden = !willOpen;
      btn.classList.toggle('open', willOpen);
    });
    document.getElementById('arch-orchard-canvas').addEventListener('pointerdown', () => {
      const drawer = document.getElementById('dabing-scarf-drawer');
      const btn = document.getElementById('btn-dabing-scarf-toggle');
      if (drawer && !drawer.hidden) {
        drawer.hidden = true;
        if (btn) btn.classList.remove('open');
      }
    });
    document.getElementById('dabing-act-bar').addEventListener('click', (ev) => {
      const btn = ev.target.closest('[data-dabing-act]');
      if (!btn || !archOrchardRenderer) return;
      const act = btn.dataset.dabingAct;
      if (act === 'roam') archOrchardRenderer.toggleAutoRoam();
      else if (act === 'ball') archOrchardRenderer.tossBall();
      else if (act === 'dish') archOrchardRenderer.sendDogToDish();
      else if (act === 'bed') archOrchardRenderer.sendDogToBed();
      else if (act === 'home') archOrchardRenderer.sendDogHomeToSleep();
      else if (act === 'jump') archOrchardRenderer.triggerDogJump();
      else if (act === 'sit') archOrchardRenderer.toggleDogSit();
    });
    document.getElementById('dabing-scarf-list').addEventListener('click', (ev) => {
      const btn = ev.target.closest('[data-scarf-id]');
      if (!btn) return;
      handleDabingScarf(btn.dataset.scarfId);
    });
    document.getElementById('arch-atlas-grid').addEventListener('click', (ev) => {
      const card = ev.target.closest('.atlas-card.feedable[data-species-id]');
      if (!card) return;
      handleDabingSnack(card.dataset.speciesId);
    });

    function renderForestPanel() {
      const snap = orchardSnapshot;
      if (!snap) return;
      const summary = snap.summary || {};
      const catalog = snap.speciesCatalog || [];
      const trees = snap.trees || [];
      const basket = snap.basket || [];
      const dabing = snap.dabing || {};
      const availMap = dabing.availableBasket || {};
      const equippedScarf = dabing.equippedScarf || 'classic';
      const unlockedScarves = new Set(dabing.unlockedScarves || ['classic']);
      const pt = snap.primaryTree || trees[0] || { speciesName: '青红苹果树', stage: 1, remainingToNext: 30, nextHint: '抽枝长叶' };

      const whisperEl = document.getElementById('arch-pano-whisper');
      if (whisperEl) {
        if (summary.ripeFruitCount > 0) {
          whisperEl.textContent = Number(summary.treeCount || 1) < Number(summary.maxTrees || 9)
            ? '点一下熟果，可以摘进果篮，也可以落地育苗。'
            : '小森林种满啦，点一下熟果就能摘进果篮。';
        } else if (Number(pt.stage || 1) >= 6) {
          whisperEl.textContent = '小树正在攒能量结新果，拖动画布带大饼逛逛院子吧！';
        } else {
          whisperEl.textContent = `${pt.speciesName || '小树'}：再浇 ${Math.max(1, Number(pt.remainingToNext || 1))} 颗学习能量就能${pt.nextHint || '长大'}啦！`;
        }
      }

      const chipsEl = document.getElementById('arch-orchard-chips');
      if (chipsEl) {
        chipsEl.innerHTML = [
          `<span class="arch-chip" style="background:rgba(223,243,229,0.94);color:#087b58;">种下 ${summary.treeCount || 1}/${summary.maxTrees || 9} 棵树</span>`,
          `<span class="arch-chip" style="background:rgba(254,243,214,0.94);color:#9a580c;">果篮余 ${Number(dabing.totalAvailableFruits || 0)} / 摘 ${summary.totalPickedFruits || 0}</span>`,
        ].join('');
      }

      const affEl = document.getElementById('dabing-affection-pill');
      if (affEl) affEl.textContent = `亲密 ${Number(dabing.affection || 0)}`;

      const activeStyle = getScarfStyle(equippedScarf);
      const activeDot = document.getElementById('dabing-active-scarf-dot');
      if (activeDot && activeStyle) activeDot.style.background = activeStyle.main;

      const scarfListEl = document.getElementById('dabing-scarf-list');
      if (scarfListEl) {
        scarfListEl.innerHTML = DABING_SCARF_STYLES.map((st) => {
          const isEq = equippedScarf === st.id;
          const isUnl = unlockedScarves.has(st.id);
          const avail = st.speciesId ? Number(availMap[st.speciesId] || 0) : 0;
          const badge = isEq ? '已戴' : (isUnl ? '换戴' : (avail > 0 ? '可染1果' : '需1果'));
          return `
            <button type="button" class="dabing-scarf-btn${isUnl ? ' unlocked' : ''}${isEq ? ' equipped' : ''}" data-scarf-id="${esc(st.id)}">
              <span class="dabing-scarf-dot" style="background:${esc(st.main)};"></span>
              <span>${esc(st.name)} · ${esc(badge)}</span>
            </button>
          `;
        }).join('');
      }

      const gridEl = document.getElementById('arch-atlas-grid');
      if (!gridEl) return;
      gridEl.innerHTML = catalog.map((sp) => {
        const treeCnt = trees.filter((t) => t.speciesId === sp.id).length;
        const bItem = basket.find((b) => b.speciesId === sp.id);
        const pickedCnt = bItem ? Number(bItem.pickedCount || 0) : 0;
        const availCnt = Number(availMap[sp.id] || 0);
        const unlocked = treeCnt > 0 || pickedCnt > 0;
        const feedable = availCnt > 0;
        const title = unlocked ? (sp.fruitName || sp.name) : (sp.rare ? '稀有星光果' : '神秘果树');
        const sub = unlocked
          ? (treeCnt > 0 ? `${sp.name} · ${treeCnt}棵` : sp.name)
          : (sp.rare ? '小森林惊喜' : '落地果发芽解锁');
        const pillText = feedable
          ? `余 ${availCnt} · 喂大饼`
          : (pickedCnt > 0 ? `累计摘 ${pickedCnt}` : (unlocked ? '成长结果中' : (sp.rare ? '彩蛋' : '待相遇')));
        const pillStyle = feedable
          ? 'background:#fef3d6;color:#9a580c;'
          : (pickedCnt > 0 ? 'background:#f3f4f6;color:#64748b;' : (unlocked ? 'background:#e4f5eb;color:#087b58;' : 'background:rgba(22,56,48,0.08);color:#8aa095;'));
        return `
          <div class="atlas-card${unlocked ? '' : ' locked'}${feedable ? ' feedable' : ''}" data-species-id="${esc(sp.id)}" title="${feedable ? '点击喂大饼吃 1 颗零食' : esc(sub)}">
            <div class="atlas-icon">${fruitSvgIcon(sp, unlocked)}</div>
            <div class="atlas-info">
              <div class="atlas-name">${esc(title)}</div>
              <div class="atlas-pill" style="${pillStyle}">${esc(pillText)}</div>
            </div>
          </div>
        `;
      }).join('');
    }

    async function loadOrchard() {
      try {
        const res = await api('/api/v1/orchard/state');
        if (res && res.primaryTree) applyOrchardSnapshot(res);
      } catch (_) {}
    }

    const homeMinutesInput = document.getElementById('home-minutes');
    const homeStartButton = document.getElementById('btn-home-start');
    const homeDurationPresets = document.querySelectorAll('#dur-chips .dur-chip');

    function homeDurationMinutes() {
      const text = homeMinutesInput.value.trim().replace(/[０-９]/g, digit =>
        String(digit.charCodeAt(0) - '０'.charCodeAt(0))
      );
      if (!/^[0-9]+$/.test(text)) return null;
      const minutes = Number(text);
      return minutes >= 1 && minutes <= 120 ? minutes : null;
    }

    function updateHomeDuration() {
      const minutes = homeDurationMinutes();
      homeMinutesInput.setAttribute('aria-invalid', String(minutes === null));
      homeStartButton.disabled = minutes === null;
      document.getElementById('btn-home-start-lbl').textContent =
        minutes === null ? '请输入 1–120 的整分钟' : `开始 ${minutes} 分钟`;
      homeDurationPresets.forEach(button => {
        const selected = Number(button.dataset.mins) === minutes;
        button.classList.toggle('active', selected);
        button.setAttribute('aria-pressed', String(selected));
      });
    }

    homeDurationPresets.forEach(button => button.addEventListener('click', () => {
      homeMinutesInput.value = button.dataset.mins;
      updateHomeDuration();
    }));
    homeMinutesInput.addEventListener('focus', () => homeMinutesInput.select());
    homeMinutesInput.addEventListener('input', updateHomeDuration);
    homeMinutesInput.addEventListener('keydown', event => {
      if (event.key !== 'Enter' || event.isComposing) return;
      event.preventDefault();
      homeStartButton.click();
    });
    homeStartButton.addEventListener('click', () => {
      const minutes = homeDurationMinutes();
      if (minutes === null) return;
      selectedMinutes = minutes;
      homeMinutesInput.value = String(minutes);
      const nextTodo = homeworkItems.find((x) => x.status === 'todo');
      if (nextTodo && !activeHomework) {
        activeHomework = nextTodo;
        selectedGoal = nextTodo.title;
      }
      startFocusSession(selectedMinutes, selectedGoal, activeHomework);
    });
    updateHomeDuration();

    // =========================================================================
    // SCREEN 2: HOMEWORK (2-Column Grid — 1:1 Android HomeworkView)
    // =========================================================================
    async function loadHomework() {
      try {
        const res = await api('/api/v1/homework/today');
        homeworkItems = res.items || [];
        if (res.ritualConfig) {
          registry.setConfig(res.ritualConfig);
          policyConfig = Object.assign({}, policyConfig, res.ritualConfig);
        }
        window.__hwDayPlan = res.dayPlan || { loadMode: 'standard', batchReviewStatus: 'collecting', eveningMood: '' };
        window.__hwSleepState = res.sleepState || null;
        renderHomework();
        queuePendingGifts(res.pendingRewards);
      } catch (e) { console.error(e); }
    }

    let warmUpExpandedAll = false;
    function isWeekendSpeaker() {
      const d = new Date().getDay();
      return d === 0 || d === 6;
    }
    function isBeforeCutoffSpeaker(hhmm) {
      const m = /^(\d{2}):(\d{2})$/.exec(String(hhmm || '20:30').trim());
      const cut = m ? Number(m[1]) * 60 + Number(m[2]) : (20 * 60 + 30);
      const now = new Date();
      return now.getHours() * 60 + now.getMinutes() < cut;
    }

    function renderHomework() {
      const dayPlan = window.__hwDayPlan || { loadMode: 'standard', batchReviewStatus: 'collecting', eveningMood: '' };
      const sleepSt = window.__hwSleepState || null;
      const batchMode = (policyConfig.reviewRewardMode || 'batch_evening') === 'batch_evening';
      const isZeroDebt = (st) => ['exempted', 'offset_by_school', 'deferred_weekend'].includes(st);
      const isCore = (x) => (x.tier || 'core') === 'core' || x.tier === 'school';

      const visibleAll = homeworkItems.filter((x) => !isZeroDebt(x.status));
      const coreTodo = visibleAll.filter((x) => x.status === 'todo');
      const corePending = visibleAll.filter((x) => x.status === 'pending_review');
      const coreDone = visibleAll.filter((x) => x.status === 'done');
      const doneFold = visibleAll.filter((x) => x.status === 'done' || (batchMode && x.status === 'pending_review'));

      const coreTotal = coreTodo.length + corePending.length + coreDone.length;
      const coreProg = batchMode ? (coreDone.length + corePending.length) : coreDone.length;
      const remainCore = batchMode ? coreTodo.length : (coreTodo.length + corePending.length);
      const isExemptDay = dayPlan.loadMode === 'exempt';
      const isPensDown = !!(sleepSt && sleepSt.isPensDown);

      // Dock badge
      const badge = document.getElementById('dock-hw-badge');
      badge.hidden = coreTotal === 0;
      badge.classList.toggle('clear', coreTotal > 0 && remainCore === 0);
      badge.textContent = remainCore === 0 ? '0' : String(remainCore);

      // Home goal pill
      const nextTodo = coreTodo[0];
      if (isPensDown) {
        selectedGoal = '晚安阅读';
        document.getElementById('home-goal-text').textContent = `${sleepSt.pensDownTime || '21:00'} 停笔收工啦`;
      } else if (nextTodo) {
        selectedGoal = nextTodo.title;
        document.getElementById('home-goal-text').textContent = nextTodo.title;
      } else if (coreTotal > 0 && remainCore === 0) {
        selectedGoal = '自由专注';
        document.getElementById('home-goal-text').textContent = `今日作业 ${coreTotal} 项全通关`;
      } else {
        selectedGoal = '专注学习';
        document.getElementById('home-goal-text').textContent = '专注学习';
      }

      document.getElementById('sp-hw-sub').textContent = isPensDown
        ? `${sleepSt.pensDownTime || '21:00'} 停笔时间到，安心收工啦`
        : isExemptDay && coreTotal === 0
          ? '今晚轻松休息，好好放松吧'
          : remainCore > 0
            ? (dayPlan.loadMode === 'light' ? `今天减半 · 还剩 ${remainCore} 项` : `今天还剩 ${remainCore} 项就完成啦`)
            : (coreTotal > 0
              ? (batchMode && corePending.length > 0 ? '作业已全部自查，等爸爸/妈妈统一确认' : '今日作业全部通关啦')
              : '今天还没有布置任务');
      document.getElementById('sp-hw-done-lbl').textContent = showDoneHomework
        ? `隐藏已完成 · ${doneFold.length}`
        : (batchMode && corePending.length > 0 ? `已完成/自查 · ${doneFold.length}` : `已完成 · ${doneFold.length}`);
      document.getElementById('sp-hw-progress-bar').style.width = `${isExemptDay && coreTotal === 0 ? 100 : (coreTotal ? Math.round((coreProg / coreTotal) * 100) : 0)}%`;
      document.getElementById('sp-all-clear').hidden = true;

      const listEl = document.getElementById('sp-hw-list');
      const hasRewards = registry.enabledPlugins().length > 0;

      const renderCard = (item, isStretch, showIce) => {
        const isDone = item.status === 'done';
        const isPending = item.status === 'pending_review';
        const col = subjectColor(item.subject || '其他');
        const showGift = !isDone && !batchMode && hasRewards && item.effectiveRewardEnabled !== false;
        const rejectTag = !isDone && !isPending && item.reviewNote
          ? `<span class="sp-tag coral">${esc(item.reviewNote)}</span>`
          : '';
        const isSelfPass = item.completionMode === 'self_pass';
        return `
          <div class="hw-card ${isDone ? 'done' : isPending ? 'pending' : ''}" style="${isStretch ? 'border-style:dashed;background:#fafcf9;' : ''}">
            <div>
              <div class="hw-card-top">
                <div class="hw-subj-meta" style="color:${col};">
                  <span class="hw-subj-dot" style="background:${col};"></span>
                  <span>${esc(item.subject || '其他')} · ${item.estMinutes} 分钟</span>
                  ${isStretch ? '<span class="sp-tag blue" style="padding:2px 8px;font-size:12px;">选做加餐</span>' : ''}
                  ${isPending ? `<span class="sp-tag amber" style="padding:2px 8px;font-size:12px;">${batchMode ? '已自查 · 待统一确认' : '等待家长验收'}</span>` : ''}
                  ${rejectTag}
                </div>
                ${showGift ? `<span class="hw-gift-ico" title="按时完成可解锁小惊喜">${ico('gift', 'ico-sm')}</span>` : ''}
              </div>
              <div class="hw-card-title" style="margin-top:10px;">${esc(item.title)}</div>
            </div>
            <div class="hw-card-actions">
              ${isDone
                ? `<button class="hw-btn-check" style="grid-column:1 / -1;" data-hw-undo="${item.id}">${ico('refresh', 'ico-sm')}<span>恢复为待办</span></button>`
                : isPending
                  ? `<button class="hw-btn-check" style="grid-column:1 / -1;border-color:rgba(217,119,6,0.35);color:#b45309;background:#fef8ec;" data-hw-undo="${item.id}">${ico('refresh', 'ico-sm')}<span>撤回再改</span></button>`
                  : `<button class="hw-btn-focus" data-hw-focus="${item.id}">${ico('play', 'ico-xs')}<span>去专注</span></button>
                     <button class="hw-btn-check" data-hw-done="${item.id}">${ico('check', 'ico-sm')}<span>${isSelfPass ? '读完收工' : '写完检查'}</span></button>`}
            </div>
            ${(!isDone && !isPending && showIce)
              ? `<div style="margin-top:10px;"><button class="sp-pill-btn" data-hw-ice="${item.id}" style="height:34px;padding:0 14px;font-size:13px;background:#eaf7f0;color:#146c50;border:none;">先试 2 分钟热身起步</button></div>`
              : ''}
          </div>
        `;
      };

      const moodBarHtml = () => {
        const moods = [['easy', '轻松有劲'], ['ok', '刚刚好'], ['tired', '有点累']];
        return `<div style="display:flex;align-items:center;justify-content:center;gap:10px;margin-top:16px;flex-wrap:wrap;">
          <span style="font-size:14px;color:var(--muted);">今天感觉：</span>
          ${moods.map(([k, lbl]) => `<button class="sp-pill-btn ${dayPlan.eveningMood === k ? 'primary' : ''}" data-hw-mood="${k}" style="height:36px;padding:0 16px;font-size:14px;">${lbl}</button>`).join('')}
        </div>`;
      };

      if (showDoneHomework) {
        listEl.innerHTML = doneFold.length
          ? `<div class="hw-grid-2">${doneFold.map((it) => renderCard(it, false, false)).join('')}</div>`
          : '<div style="margin:48px auto;text-align:center;color:var(--muted);">暂无已完成或已自查的作业</div>';
        return;
      }

      if (isPensDown) {
        listEl.innerHTML = `<div style="margin:24px auto;text-align:center;padding:38px;background:#fffaf0;border-radius:28px;border:1.5px solid rgba(217,119,6,0.3);max-width:680px;">
          <div style="color:#b45309;margin-bottom:10px;">${ico('book', 'ico-xl')}</div>
          <div style="font-size:26px;font-weight:700;margin-bottom:8px;">${esc(sleepSt.pensDownTime || '21:00')} 准时停笔 · 今晚收工啦！</div>
          <div style="font-size:15.5px;color:var(--muted);line-height:1.6;">未写完的也不用着急、不算欠债，快收拾书包洗漱或安静看会儿闲书吧。</div>
          ${moodBarHtml()}
        </div>`;
        return;
      }

      const preHintHtml = (sleepSt && sleepSt.isPrePensDownHint)
        ? `<div style="margin-bottom:14px;padding:11px 18px;border-radius:16px;background:#fef6e4;color:#9a580c;font-size:14.5px;font-weight:600;">还有 ${sleepSt.minutesUntilPensDown} 分钟到 ${esc(sleepSt.pensDownTime || '21:00')} 停笔时间，收尾手头这一项就准备收书包吧</div>`
        : '';

      const activeCore = batchMode ? coreTodo : [...coreTodo, ...corePending];
      if (isExemptDay && coreTotal === 0) {
        listEl.innerHTML = `${preHintHtml}<div style="margin:28px auto;text-align:center;padding:38px;background:#fff;border-radius:28px;border:1px solid var(--border);max-width:640px;">
          <div style="font-size:26px;font-weight:700;margin-bottom:8px;">今晚轻松休息！</div>
          <div style="font-size:15.5px;color:var(--muted);">好好放松或看本喜欢的课外书，零欠债明天再出发。</div>
          ${moodBarHtml()}
        </div>`;
        return;
      }

      if (!homeworkItems.length) {
        listEl.innerHTML = `<div style="margin:60px auto;text-align:center;padding:38px;background:#fff;border-radius:26px;border:1px dashed var(--border-strong);max-width:560px;">
          <div style="color:var(--green);margin-bottom:10px;">${ico('clipboard', 'ico-xl')}</div>
          <div style="font-size:22px;margin-bottom:8px;">今天还没有布置任务</div>
          <div style="font-size:15px;color:var(--muted);margin-bottom:18px;">家长可在 PC 后台（/admin）导入推荐学习计划或添加常态任务。</div>
          <button class="sp-pill-btn primary" id="btn-empty-seed" style="height:44px;padding:0 24px;">填入 4 项示例任务</button>
        </div>`;
        const b = document.getElementById('btn-empty-seed');
        if (b) b.addEventListener('click', seedDemoHomework);
        return;
      }

      if (!activeCore.length) {
        listEl.innerHTML = `${preHintHtml}<div style="margin:12px auto 18px;text-align:center;padding:32px;background:#fff;border-radius:26px;border:1px solid rgba(16,185,129,0.28);max-width:740px;">
          <div style="font-size:26px;font-weight:700;color:var(--ink);margin-bottom:8px;">今日作业稳稳通关！</div>
          <div style="font-size:15.5px;color:var(--muted);">${batchMode && corePending.length > 0 ? '已完成全部自查，等爸爸/妈妈在手机上一次确认后解锁通关小惊喜' : '小芽为你骄傲，可以安心休息或自由玩耍啦'}</div>
          ${moodBarHtml()}
        </div>`;
        return;
      }

      // Weekend AM/PM/Reading blocks
      const hasSlots = activeCore.some((x) => ['am', 'pm', 'reading'].includes(x.daySlot));
      if (policyConfig.weekendBlocksEnabled !== false && isWeekendSpeaker() && hasSlots) {
        const secs = [['am', '上午高效块'], ['pm', '下午高效块'], ['reading', '周末自由阅读'], ['any', '其他待办']];
        listEl.innerHTML = preHintHtml + secs.map(([k, lbl]) => {
          const g = activeCore.filter((x) => (x.daySlot || 'any') === k);
          if (!g.length) return '';
          return `<div style="font-size:16px;font-weight:700;color:#24594a;margin:8px 4px 10px;">${lbl} · ${g.length} 项</div><div class="hw-grid-2" style="margin-bottom:14px;">${g.map((it) => renderCard(it, false, false)).join('')}</div>`;
        }).join('');
        return;
      }

      // Weekday unstarted 2-choice warmup stage
      const unstarted = coreDone.length === 0 && corePending.length === 0;
      if (!isWeekendSpeaker() && policyConfig.warmUpChoiceEnabled !== false && unstarted && !warmUpExpandedAll && activeCore.length >= 2) {
        let first = activeCore[0];
        activeCore.forEach((it) => { if (it.estMinutes < first.estMinutes) first = it; });
        const second = activeCore.find((it) => it.id !== first.id && it.subject !== first.subject) || activeCore.find((it) => it.id !== first.id);
        const pair = second ? [first, second] : [first];
        listEl.innerHTML = `${preHintHtml}<div style="display:flex;align-items:center;justify-content:space-between;gap:12px;padding:16px 20px;margin-bottom:16px;border-radius:22px;background:#f2faf5;border:1px solid rgba(8,123,88,0.18);">
          <div><div style="font-size:19px;font-weight:700;color:var(--ink);">今晚第一棒 · 选一项热身开局</div><div style="font-size:13.5px;color:var(--muted);margin-top:3px;">自己决定先攻哪一项；不想动笔时点「先试 2 分钟」就能轻松起步</div></div>
          <button class="sp-pill-btn" id="btn-warmup-all" style="height:36px;padding:0 16px;font-size:13.5px;">看全部作业 (${activeCore.length})</button>
        </div><div class="hw-grid-2">${pair.map((it) => renderCard(it, false, true)).join('')}</div>`;
        const wa = document.getElementById('btn-warmup-all');
        if (wa) wa.addEventListener('click', () => { warmUpExpandedAll = true; renderHomework(); });
        return;
      }

      listEl.innerHTML = `${preHintHtml}<div class="hw-grid-2">${activeCore.map((it) => renderCard(it, false, unstarted)).join('')}</div>`;
    }

    document.getElementById('btn-hw-toggle-done').addEventListener('click', () => {
      showDoneHomework = !showDoneHomework;
      renderHomework();
    });
    document.getElementById('btn-hw-refresh').addEventListener('click', () => { loadHomework(); toast('已刷新今日作业'); });

    async function seedDemoHomework() {
      const demos = [
        { title: '生字抄写与组词', subject: '语文', estMinutes: 15 },
        { title: '口算练习第 24 页', subject: '数学', estMinutes: 20, overtimePolicy: 'strict' },
        { title: '自然拼读跟读 Unit 4', subject: '英语', estMinutes: 15 },
        { title: '睡前课外阅读', subject: '阅读', estMinutes: 20, overtimePolicy: 'unlimited' },
      ];
      for (const d of demos) await api('/api/v1/homework/items', { method: 'POST', body: JSON.stringify(d) });
      toast('已填入 4 项示例作业');
      loadHomework();
    }

    document.getElementById('sp-hw-list').addEventListener('click', async (ev) => {
      const iceBtn = ev.target.closest('button[data-hw-ice]');
      if (iceBtn) {
        const item = homeworkItems.find((x) => x.id === Number(iceBtn.dataset.hwIce));
        if (!item) return;
        api('/api/v1/homework/day-plan', { method: 'POST', body: JSON.stringify({ markStarted: true }) }).catch(() => {});
        activeHomework = item;
        selectedMinutes = 2;
        selectedGoal = `${item.title} · 2分钟热身`;
        startFocusSession(2, selectedGoal, item);
        toast('先试 2 分钟，轻松动笔就算成功起步！');
        return;
      }
      const moodBtn = ev.target.closest('button[data-hw-mood]');
      if (moodBtn) {
        const mVal = moodBtn.dataset.hwMood;
        if (window.__hwDayPlan) window.__hwDayPlan.eveningMood = mVal;
        renderHomework();
        await api('/api/v1/homework/day-plan', { method: 'POST', body: JSON.stringify({ eveningMood: mVal }) }).catch(() => {});
        toast('已记下今天的感受，照顾好状态最重要');
        return;
      }
      const focusBtn = ev.target.closest('button[data-hw-focus]');
      if (focusBtn) {
        const item = homeworkItems.find((x) => x.id === Number(focusBtn.dataset.hwFocus));
        if (!item) return;
        api('/api/v1/homework/day-plan', { method: 'POST', body: JSON.stringify({ markStarted: true }) }).catch(() => {});
        activeHomework = item;
        selectedMinutes = item.estMinutes || 20;
        selectedGoal = item.title;
        startFocusSession(selectedMinutes, item.title, item);
        return;
      }
      const doneBtn = ev.target.closest('button[data-hw-done]');
      if (doneBtn) {
        const item = homeworkItems.find((x) => x.id === Number(doneBtn.dataset.hwDone));
        if (item) {
          if (item.completionMode === 'self_pass') {
            const res = await api(`/api/v1/homework/items/${item.id}/submit`, { method: 'POST', body: '{}' });
            await loadHomework();
            if (soundEnabled) registry.sfx.play('chime');
            toast(`完成「${item.title}」啦！` + (res.energyAwarded ? `小树吸收 +${res.energyAwarded} 能量` : ''));
            return;
          }
          openSelfCheck(item);
        }
        return;
      }
      const undoBtn = ev.target.closest('button[data-hw-undo]');
      if (undoBtn) {
        await api(`/api/v1/homework/items/${undoBtn.dataset.hwUndo}`, { method: 'POST', body: JSON.stringify({ status: 'todo' }) });
        toast('已恢复为待完成');
        loadHomework();
      }
    });

    // Self-check modal & Surprise micro-game rewards
    const handledRewardIds = new Set();
    function checkAllClearCelebration() {
      const remaining = homeworkItems.filter((x) => x.status !== 'done').length;
      if (remaining === 0 && homeworkItems.length > 0) {
        if (soundEnabled) registry.sfx.play('celebrate');
        emitPetEvent({
          event: 'milestone.achieved',
          message: '今日作业全部通关啦！大饼为你欢呼！',
          rewardXp: 5,
          priority: 'high',
        });
        toast('今日作业全部通关啦！');
        speakPet(true);
      }
    }

    function renderQueuedGift() {
      const pill = document.getElementById('queued-gift-pill');
      const next = queuedGiftApprovals[0];
      pill.hidden = !next || !!activeGiftApproval || (!next.pluginId && !registry.enabledPlugins().length);
      if (next) {
        document.getElementById('queued-gift-text').textContent = next.pluginId
          ? '小惊喜已拆开，点这里重试领取'
          : `「${next.item.title.slice(0, 10)}」验收通过！点这里拆小惊喜`;
      }
    }

    function playNextGift(manual = false) {
      const next = queuedGiftApprovals[0];
      if (!next || activeGiftApproval || (!manual && (session || next.pluginId))) return;
      if (!next.pluginId && !registry.enabledPlugins().length) return;
      queuedGiftApprovals.shift();
      activeGiftApproval = next;
      renderQueuedGift();
      const acknowledge = async ({ pluginId }) => {
        try {
          const res = await api(`/api/v1/homework/items/${next.item.id}`, {
            method: 'POST',
            body: JSON.stringify({ ritualUsed: pluginId || 'claimed' }),
          });
          if (!res.ok && res.error !== 'not_found') throw new Error('claim');
        } catch (_) {
          queuedGiftApprovals.unshift({ item: next.item, pluginId: pluginId || 'claimed' });
          toast('领取小惊喜失败，请重试');
        } finally {
          activeGiftApproval = null;
          renderQueuedGift();
        }
        await loadHomework();
        checkAllClearCelebration();
        playNextGift();
      };
      if (next.pluginId) {
        acknowledge(next);
      } else {
        registry.sfx.setMuted(!soundEnabled);
        registry.launch({ container: stageEl, task: next.item, preview: false, onDone: acknowledge });
      }
    }

    function queuePendingGifts(items) {
      for (const item of items || []) {
        if (!item || item.rewardClaimed || handledRewardIds.has(item.id)) continue;
        handledRewardIds.add(item.id);
        queuedGiftApprovals.push({ item });
      }
      renderQueuedGift();
      playNextGift();
    }

    async function handleApprovedHomework(approval) {
      if (!approval || !approval.item) return;
      const { item, grantSurprise, reason } = approval;
      if (grantSurprise) {
        queuePendingGifts([item]);
        return;
      }
      if (handledRewardIds.has(item.id) || item.rewardClaimed) return;
      if (soundEnabled) registry.sfx.play('chime');
      await loadHomework();
      toast(reason === 'overtime'
        ? `验收通过！「${item.title}」本次超时错过了小惊喜，下次抓紧哦`
        : reason === 'no_timer'
          ? '验收通过！下次记得点「去专注」计时来解锁小惊喜哦'
          : `家长验收通过，「${item.title}」已完成`);
      checkAllClearCelebration();
    }

    document.getElementById('queued-gift-pill').addEventListener('click', () => playNextGift(true));

    function closeSelfCheck() {
      if (checkModalState && checkModalState.timer) clearInterval(checkModalState.timer);
      checkModalState = null;
      document.getElementById('self-check-modal').hidden = true;
    }

    function updateSelfCheckButton() {
      if (!checkModalState) return;
      const allChecked = checkModalState.checked.every(Boolean);
      const timeReady = checkModalState.remainSec <= 0;
      const btn = document.getElementById('btn-chk-submit');
      const timerPill = document.getElementById('chk-timer-pill');
      timerPill.hidden = timeReady;
      timerPill.textContent = `仔细检查中 ${checkModalState.remainSec}s`;
      btn.disabled = !(allChecked && timeReady);
      const needsParent = policyConfig.requireParentConfirm !== false;
      if (!allChecked) btn.textContent = '请先逐项勾选检查清单';
      else if (!timeReady) btn.textContent = `再仔细检查 ${checkModalState.remainSec} 秒…`;
      else btn.textContent = needsParent ? '我检查好啦，请爸爸/妈妈验收' : '检查完成，划掉任务';
    }

    function openSelfCheck(item) {
      if (!item || item.status !== 'todo') return;
      closeSelfCheck();
      const bySubj = policyConfig.checkItemsBySubject || {};
      const subj = item.subject || '其他';
      const items = (Array.isArray(bySubj[subj]) && bySubj[subj].length)
        ? bySubj[subj]
        : (policyConfig.checkItems && policyConfig.checkItems.length ? policyConfig.checkItems : ['写字是否工整、卷面整洁？', '有没有漏题或算错的地方？']);
      const minSec = Math.max(0, Number(policyConfig.minCheckSec) || 0);
      checkModalState = { item, items, checked: items.map(() => false), remainSec: minSec, timer: null };
      document.getElementById('chk-subj-badge').textContent = `${subj}作业自查清单`;
      document.getElementById('chk-task-title').textContent = `检查「${item.title}」`;
      const noticeEl = document.getElementById('chk-policy-notice');
      const rc = item.rewardCheck || {};
      if (rc.reason === 'no_timer') {
        noticeEl.hidden = false;
        noticeEl.textContent = '提示：这项作业未开启「去专注」计时，提交验收后不会触发小惊喜哦。';
      } else if (rc.reason === 'overtime') {
        noticeEl.hidden = false;
        noticeEl.textContent = '提示：这项作业已超出宽限时间，检查完提交即可稳稳划掉。';
      } else {
        noticeEl.hidden = true;
      }
      document.getElementById('chk-list').innerHTML = items.map((text, idx) => `
        <div class="chk-row" data-chk-idx="${idx}">
          <span class="chk-box">${ico('check', 'ico-xs')}</span>
          <span>${esc(text)}</span>
        </div>
      `).join('');
      document.getElementById('self-check-modal').hidden = false;
      updateSelfCheckButton();
      if (minSec > 0) {
        checkModalState.timer = setInterval(() => {
          if (!checkModalState) return;
          checkModalState.remainSec = Math.max(0, checkModalState.remainSec - 1);
          updateSelfCheckButton();
          if (checkModalState.remainSec <= 0) { clearInterval(checkModalState.timer); checkModalState.timer = null; }
        }, 1000);
      }
    }

    document.getElementById('chk-list').addEventListener('click', (ev) => {
      const row = ev.target.closest('.chk-row');
      if (!row || !checkModalState) return;
      const idx = Number(row.dataset.chkIdx);
      checkModalState.checked[idx] = !checkModalState.checked[idx];
      row.classList.toggle('checked', checkModalState.checked[idx]);
      if (soundEnabled && checkModalState.checked[idx]) registry.sfx.play('tick');
      updateSelfCheckButton();
    });
    document.getElementById('btn-chk-cancel').addEventListener('click', closeSelfCheck);
    document.getElementById('btn-chk-submit').addEventListener('click', async () => {
      if (!checkModalState) return;
      const targetItem = checkModalState.item;
      closeSelfCheck();
      const last = lastCompletedSession;
      const body = last && last.homeworkId === targetItem.id ? homeworkFocusPayload(last.payload) : {};
      const res = await api(`/api/v1/homework/items/${targetItem.id}/submit`, {
        method: 'POST', body: JSON.stringify(body),
      }).catch(() => null);
      if (!res || !res.ok) {
        toast('作业提交失败，请重试');
        loadHomework();
        return;
      }
      await loadHomework();
      if (res.awaitingParent) {
        if (soundEnabled) registry.sfx.play('chime');
        toast('已提交！请爸爸/妈妈在手机或电脑上确认验收');
      } else {
        handleApprovedHomework({ item: res.item, grantSurprise: !!(res.rewardCheck && res.rewardCheck.eligible), reason: res.rewardCheck ? res.rewardCheck.reason : 'ok' });
      }
    });

    // =========================================================================
    // SCREEN 3: ACTIVE FOCUS & REVIEW & WEBCAM VISION
    // =========================================================================
    function startFocusSession(minutes, goal, hwItem = null) {
      const targetMs = Math.max(1, Number(minutes) || 20) * 60000;
      const now = Date.now();
      activeHomework = hwItem || activeHomework;
      session = {
        id: `web_${now}`,
        goal: goal || '专注学习',
        homeworkId: activeHomework ? activeHomework.id : null,
        homeworkTitle: activeHomework ? activeHomework.title : null,
        startedAt: now,
        plannedMs: targetMs,
        targetMs,
        state: 0,
        stateChangedAt: now,
        totals: [0, 0, 0],
        segments: [],
        longestFocusMs: 0,
        curFocusRunMs: 0,
      };
      publishDesktopActivity();
      emitPetEvent({
        event: 'focus.started',
        message: `嘘～大饼乖乖陪你专注「${String(session.goal || '学习').slice(0, 18)}」`,
        priority: 'high',
      });
      document.getElementById('active-goal-text').textContent = session.goal;
      ensureActiveOrchard();
      updateFocusButtons();
      navigate('ACTIVE');
      toast(`开始专注：${session.goal}`);
    }

    function setFocusState(nextState, fromRemote = false) {
      if (!session) return;
      const ns = Math.max(0, Math.min(2, Number(nextState) || 0));
      if (session.state === ns) return;
      const now = Date.now();
      const dt = Math.max(0, now - session.stateChangedAt);
      session.totals[session.state] += dt;
      session.segments.push({ s: session.state, d: dt });
      if (session.state === 0) {
        session.curFocusRunMs += dt;
        session.longestFocusMs = Math.max(session.longestFocusMs, session.curFocusRunMs);
      } else {
        session.curFocusRunMs = 0;
      }
      session.state = ns;
      session.stateChangedAt = now;
      updateFocusButtons();
      sendHeartbeat();
      if (!fromRemote) api('/api/v1/vision/manual', { method: 'POST', body: JSON.stringify({ state: ns }) }).catch(() => {});
    }

    function updateFocusButtons() {
      if (!session) return;
      document.querySelectorAll('.state-btn[data-fstate]').forEach((b) => {
        b.classList.toggle('active', Number(b.dataset.fstate) === session.state);
      });
      const names = ['专注中', '走神了', '等一下'];
      const bgs = ['#e2f5ea', '#fdf0d8', '#e7f0fb'];
      const cols = ['#0b6e4f', '#b45309', '#0369a1'];
      const borders = ['rgba(8,123,88,0.28)', 'rgba(180,83,9,0.28)', 'rgba(3,105,161,0.28)'];
      const dots = ['#10b981', '#f59e0b', '#0ea5e9'];
      const badge = document.getElementById('ring-state-badge');
      badge.textContent = `•  ${names[session.state]}`;
      badge.style.background = bgs[session.state];
      badge.style.color = cols[session.state];
      badge.style.borderColor = borders[session.state];
      const goalDot = document.getElementById('active-goal-dot');
      if (goalDot) goalDot.style.background = dots[session.state];
      const whisper = document.getElementById('active-whisper');
      if (whisper) whisper.textContent = FOCUS_COMPANION_WHISPERS[session.state] || FOCUS_COMPANION_WHISPERS[0];
      if (activeOrchardRenderer) activeOrchardRenderer.setMood(session.state);
    }

    document.querySelectorAll('.state-btn[data-fstate]').forEach((b) => b.addEventListener('click', () => setFocusState(Number(b.dataset.fstate))));
    document.getElementById('ring-stage').addEventListener('click', () => { if (session) setFocusState(session.state === 0 ? 1 : 0); });
    const btnActiveHanzi = document.getElementById('btn-active-hanzi');
    if (btnActiveHanzi) btnActiveHanzi.addEventListener('click', () => { navigate('HANZI'); openStudySubTab('hanzi'); });

    function homeworkFocusPayload(payload) {
      return { addFocusMs: payload.totals[0], addElapsedMs: payload.total, sessionId: payload.id };
    }

    const focusOutboxPrefix = 'xiaomi_growth_pending_focus_';
    const pendingFocus = new Map();

    const focusOutbox = createFocusOutboxSync({
      pendingFocus,
      storage: typeof localStorage !== 'undefined' ? localStorage : null,
      outboxPrefix: focusOutboxPrefix,
      requestApi: apiWithMeta,
      homeworkPayload: homeworkFocusPayload,
      persistOutbox: persistXiaoyaOutbox,
      onSessionAccepted: (id, result) => {
        if (result.starSettlement && lastCompletedSession && lastCompletedSession.payload.id === id) {
          lastStarSettlement = result.starSettlement;
        }
        if (typeof result.starBalance === 'number') {
          starsState.balance = result.starBalance;
        }
      },
      onAuthRequired: () => {
        const statusEl = document.getElementById('rev-save-status');
        if (statusEl) {
          statusEl.hidden = false;
          statusEl.textContent = '需要重新配对后再同步，本地记录已安全保留';
        }
      },
      onRejected: (diag) => {
        toast(`一条记录因业务校验被拒（${diag.reason}），诊断已保留`);
      },
      onFlushFinished: () => {
        const statusEl = document.getElementById('rev-save-status');
        if (statusEl) {
          statusEl.hidden = pendingFocus.size === 0;
          if (pendingFocus.size) {
            statusEl.textContent = '记录待同步，请保留浏览器数据';
          }
        }
        const lanPill = document.getElementById('dock-lan-pill');
        const lanText = document.getElementById('dock-lan-text');
        if (lanPill && lanText && !lanPill.classList.contains('offline')) {
          lanText.textContent = pendingFocus.size ? '待同步' : '已连';
        }
      },
    });

    function readPendingFocus() {
      return focusOutbox.readPendingFocus();
    }

    function enqueueFocus(entry) {
      return focusOutbox.enqueueFocus(entry);
    }

    function flushPendingFocus() {
      return focusOutbox.flushPendingFocus();
    }

    async function finishFocusSession() {
      if (!session) return;
      const now = Date.now();
      const dt = Math.max(0, now - session.stateChangedAt);
      session.totals[session.state] += dt;
      session.segments.push({ s: session.state, d: dt });
      if (session.state === 0) {
        session.curFocusRunMs += dt;
        session.longestFocusMs = Math.max(session.longestFocusMs, session.curFocusRunMs);
      }
      const totalMs = session.totals[0] + session.totals[1] + session.totals[2];
      const early = totalMs < session.plannedMs;
      const energyCells = Math.max(1, Math.round(session.totals[0] / 300000));
      const d = new Date();
      const dayKey = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
      let offset = 0;
      const segments = session.segments.map(({ s, d }) => {
        const start = offset;
        offset += d;
        return { state: s, start, end: offset };
      });
      const payload = { id: session.id, goal: session.goal, created: now, dayKey, planned: session.plannedMs, total: totalMs, longest: session.longestFocusMs, early, totals: session.totals, energyCells, segments };
      lastCompletedSession = { payload, homeworkId: session.homeworkId, homeworkTitle: session.homeworkTitle };
      stopVisionCapture();
      session = null;
      publishDesktopActivity();
      document.getElementById('dock-live-timer').hidden = true;
      lastStarSettlement = null;
      updateDabingSyncState({
        completedSessionsCount: (dabingSyncState.completedSessionsCount || 0) + 1,
      });
      emitPetEvent({
        event: 'focus.completed',
        message: early
          ? `「${String(payload.goal || '专注').slice(0, 16)}」先告一段落，大饼给你加油！`
          : `太棒啦！完成「${String(payload.goal || '专注').slice(0, 16)}」，大饼为你欢呼！`,
        rewardXp: early ? 2 : 5,
        priority: 'high',
      });
      enqueueFocus(lastCompletedSession);
      await flushPendingFocus();
      document.getElementById('rev-title').textContent = early
        ? `「${payload.goal}」先告一段落啦`
        : `太棒了！「${payload.goal}」完成啦`;
      document.getElementById('rev-subtitle').textContent = `小芽已经喝到本轮 +${energyCells} 点基础成长能量啦`;
      const detDrawer = document.getElementById('rev-detail-drawer');
      if (detDrawer) detDrawer.hidden = true;
      const detBtn = document.getElementById('btn-rev-toggle-detail');
      if (detBtn) detBtn.textContent = '看看详情';
      const hwItem = lastCompletedSession.homeworkId && homeworkItems.find((x) => x.id === lastCompletedSession.homeworkId && x.status === 'todo');
      document.getElementById('rev-hw-prompt').hidden = !hwItem;
      document.getElementById('rev-normal-actions').hidden = !!hwItem;
      if (hwItem) document.getElementById('rev-hw-question').textContent = `「${hwItem.title}」这项作业写完了吗？`;
      if (soundEnabled) registry.sfx.play('chime');
      navigate('REVIEW');
      renderReviewStars();
      loadOverview();
      loadHomework();
      loadOrchard();
      loadStars();
    }

    function cancelFocusSession() {
      stopVisionCapture();
      session = null;
      publishDesktopActivity();
      emitPetEvent({
        event: 'focus.interrupted',
        priority: 'high',
      });
      document.getElementById('dock-live-timer').hidden = true;
      navigate('SETUP');
      toast('已取消本轮计时');
    }

    document.getElementById('btn-finish-session').addEventListener('click', () => finishFocusSession());
    document.getElementById('btn-cancel-session').addEventListener('click', cancelFocusSession);
    document.getElementById('btn-rev-to-home').addEventListener('click', () => { activeHomework = null; navigate('SETUP'); });
    document.getElementById('btn-rev-to-hw').addEventListener('click', () => { activeHomework = null; navigate('HOMEWORK'); });
    document.getElementById('btn-rev-hw-keep').addEventListener('click', () => { activeHomework = null; navigate('HOMEWORK'); });
    document.getElementById('btn-rev-hw-finish').addEventListener('click', () => {
      const targetId = lastCompletedSession && lastCompletedSession.homeworkId;
      activeHomework = null;
      navigate('HOMEWORK');
      setTimeout(() => {
        const item = homeworkItems.find((x) => x.id === targetId && x.status === 'todo');
        if (item) openSelfCheck(item);
      }, 180);
    });

    const ringCanvas = document.getElementById('ring-canvas');
    const ringCtx = ringCanvas.getContext('2d');
    const activeProgCanvas = document.getElementById('active-progress-canvas');
    const activeProgCtx = activeProgCanvas ? activeProgCanvas.getContext('2d') : null;
    function tickFocusRing() {
      if (session) {
        const now = Date.now();
        const curDt = Math.max(0, now - session.stateChangedAt);
        const liveTotals = [session.totals[0], session.totals[1], session.totals[2]];
        liveTotals[session.state] += curDt;
        const elapsed = liveTotals[0] + liveTotals[1] + liveTotals[2];
        const remaining = session.targetMs - elapsed;
        const overtime = remaining <= 0;
        const clockEl = document.getElementById('ring-clock');
        const otEl = document.getElementById('ring-overtime-note');
        const hintEl = document.getElementById('ring-hint');
        const dockPill = document.getElementById('dock-live-timer');
        const finish = document.getElementById('btn-finish-session');
        const clock = overtime ? '+' + fmtClock(-remaining) : fmtClock(Math.ceil(remaining / 1000) * 1000);
        dockPill.hidden = false;
        clockEl.textContent = clock;
        clockEl.style.color = overtime ? '#047857' : 'var(--ink)';
        dockPill.textContent = clock;
        dockPill.style.background = overtime ? '#059669' : '#087b58';
        otEl.hidden = !overtime;
        hintEl.hidden = overtime;
        if (!overtime) {
          const targetLabel = session.targetMs > session.plannedMs
            ? '已延时'
            : `共 ${Math.round(session.plannedMs / 60000)} 分钟`;
          const elapsedText = `已进行 ${fmtClock(elapsed)} · ${targetLabel}`;
          if (hintEl.textContent !== elapsedText) hintEl.textContent = elapsedText;
        } else {
          const policy = activeHomework?.effectiveOvertimePolicy;
          const grace = Number(activeHomework?.effectiveOvertimeGraceMin ?? -1);
          const hasReward = activeHomework?.effectiveRewardEnabled && policy !== 'unlimited' && grace >= 0;
          const rewardRemaining = (policy === 'strict' ? 0 : grace * 60000) - (elapsed - session.plannedMs);
          const missed = hasReward && rewardRemaining <= 0;
          const note = !hasReward ? '已超时 · 完成后手动结束' : missed ? '本项小惊喜已错过 · 完成后手动结束' :
            '已超时 · 距小惊喜失效还有 ' + fmtClock(rewardRemaining);
          otEl.classList.toggle('missed', !!missed);
          if (otEl.textContent !== note) otEl.textContent = note;
        }
        // Update right-column live frosted stats card
        const focusEl = document.getElementById('active-stat-focus');
        const ratioEl = document.getElementById('active-stat-ratio');
        const distEl = document.getElementById('active-stat-distracted');
        const brkEl = document.getElementById('active-stat-break');
        const progTotalEl = document.getElementById('active-progress-total');
        if (focusEl) focusEl.textContent = fmtClock(liveTotals[0]);
        if (ratioEl) ratioEl.textContent = `${elapsed > 0 ? Math.round((liveTotals[0] * 100) / elapsed) : 100}%`;
        if (distEl) distEl.textContent = fmtClock(liveTotals[1]);
        if (brkEl) brkEl.textContent = fmtClock(liveTotals[2]);
        if (progTotalEl) progTotalEl.textContent = fmtClock(session.targetMs);

        finish.classList.toggle('overtime-finish', overtime);
        const finishLabel = overtime ? '结束并保存' : '结束本轮';
        if (finish.lastElementChild.textContent !== finishLabel) finish.lastElementChild.textContent = finishLabel;

        // High-DPI circular ring timer matching Android & iPadOS
        const dpr = Math.min(2, window.devicePixelRatio || 1);
        const rw = 348;
        if (ringCanvas.width !== Math.round(rw * dpr)) {
          ringCanvas.width = Math.round(rw * dpr);
          ringCanvas.height = Math.round(rw * dpr);
        }
        ringCtx.setTransform(dpr, 0, 0, dpr, 0, 0);
        const cx = rw / 2, cy = rw / 2, r = rw * 0.428;
        const colors = ['#10b981', '#f59e0b', '#0ea5e9'];
        const tint = (overtime && session.state === 0) ? '#059669' : (colors[session.state] || '#10b981');
        ringCtx.clearRect(0, 0, rw, rw);
        const bgGrad = ringCtx.createRadialGradient(cx, cy, 0, cx, cy, r);
        bgGrad.addColorStop(0, (overtime && session.state === 0) ? 'rgba(5, 150, 105, 0.14)' : session.state === 1 ? 'rgba(245, 158, 11, 0.13)' : session.state === 2 ? 'rgba(14, 165, 233, 0.13)' : 'rgba(16, 185, 129, 0.13)');
        bgGrad.addColorStop(1, 'rgba(255, 255, 255, 0.02)');
        ringCtx.fillStyle = bgGrad;
        ringCtx.beginPath();
        ringCtx.arc(cx, cy, r, 0, Math.PI * 2);
        ringCtx.fill();

        ringCtx.lineWidth = rw * 0.041;
        ringCtx.strokeStyle = remaining <= 0 ? 'rgba(16, 185, 129, 0.18)' : 'rgba(20, 53, 45, 0.09)';
        ringCtx.beginPath();
        ringCtx.arc(cx, cy, r, 0, Math.PI * 2);
        ringCtx.stroke();

        // 60 subtle minute ticks
        for (let i = 0; i < 60; i++) {
          const a = (i * Math.PI) / 30 - Math.PI / 2;
          const dotR = i % 5 === 0 ? 1.8 : 0.72;
          ringCtx.fillStyle = i % 5 === 0 ? 'rgba(20, 53, 45, 0.16)' : 'rgba(20, 53, 45, 0.09)';
          ringCtx.beginPath();
          ringCtx.arc(cx + Math.cos(a) * r * 0.892, cy + Math.sin(a) * r * 0.892, dotR, 0, Math.PI * 2);
          ringCtx.fill();
        }

        const segs = [...session.segments, { s: session.state, d: curDt }];
        const denom = Math.max(session.targetMs, elapsed);
        let angle = -Math.PI / 2;
        ringCtx.lineCap = 'round';
        ringCtx.lineWidth = rw * 0.039;
        segs.forEach((seg) => {
          const span = Math.min(Math.PI * 2, (seg.d / denom) * Math.PI * 2);
          if (span <= 0.001) return;
          ringCtx.strokeStyle = (overtime && seg.s === 0) ? '#059669' : colors[seg.s] || '#10b981';
          ringCtx.beginPath();
          ringCtx.arc(cx, cy, r, angle, angle + span);
          ringCtx.stroke();
          angle += span;
        });

        // Glowing leading progress knob
        const headA = Math.min(1, elapsed / Math.max(1, session.targetMs)) * Math.PI * 2 - Math.PI / 2;
        const hx = cx + Math.cos(headA) * r;
        const hy = cy + Math.sin(headA) * r;
        ringCtx.fillStyle = 'rgba(255,255,255,0.45)';
        ringCtx.beginPath(); ringCtx.arc(hx, hy, 11, 0, Math.PI * 2); ringCtx.fill();
        ringCtx.fillStyle = tint;
        ringCtx.beginPath(); ringCtx.arc(hx, hy, 8.5, 0, Math.PI * 2); ringCtx.fill();
        ringCtx.fillStyle = '#fff';
        ringCtx.beginPath(); ringCtx.arc(hx, hy, 4.8, 0, Math.PI * 2); ringCtx.fill();

        // Bottom live 3-color progress bar
        if (activeProgCtx && activeProgCanvas) {
          const pw = activeProgCanvas.clientWidth || 740;
          const ph = 14;
          if (activeProgCanvas.width !== Math.round(pw * dpr)) {
            activeProgCanvas.width = Math.round(pw * dpr);
            activeProgCanvas.height = Math.round(ph * dpr);
          }
          activeProgCtx.setTransform(dpr, 0, 0, dpr, 0, 0);
          activeProgCtx.clearRect(0, 0, pw, ph);
          activeProgCtx.save();
          activeProgCtx.beginPath();
          activeProgCtx.roundRect(0, 0, pw, ph, ph / 2);
          activeProgCtx.clip();
          activeProgCtx.fillStyle = 'rgba(22, 56, 48, 0.08)';
          activeProgCtx.fillRect(0, 0, pw, ph);
          let px = 0;
          segs.forEach((seg) => {
            const segW = (seg.d / denom) * pw;
            if (segW <= 0.2) return;
            activeProgCtx.fillStyle = (overtime && seg.s === 0) ? '#059669' : (colors[seg.s] || '#10b981');
            activeProgCtx.fillRect(px, 0, Math.max(1.5, segW), ph);
            px += segW;
          });
          activeProgCtx.restore();
        }
      }
      requestAnimationFrame(tickFocusRing);
    }
    requestAnimationFrame(tickFocusRing);

    async function toggleVisionCapture() {
      if (visionEnabled) { stopVisionCapture(); return; }
      if (!navigator.mediaDevices || typeof navigator.mediaDevices.getUserMedia !== 'function') {
        toast('当前 WebView 安全上下文暂未暴露摄像头接口，可轻触圆环手动切换状态');
        return;
      }
      try {
        const stream = await navigator.mediaDevices.getUserMedia({ video: { width: 320, height: 240 } });
        if (sleepActive) {
          stream.getTracks().forEach((track) => track.stop());
          return;
        }
        visionStream = stream;
        const vid = document.getElementById('webcam-video');
        vid.srcObject = visionStream;
        visionEnabled = true;
        document.getElementById('btn-toggle-vision').textContent = '关闭观察';
        document.getElementById('vision-pill-text').textContent = '伴学观察：已开启（仅内存分析）';
        const c = document.createElement('canvas'); c.width = 320; c.height = 240;
        const cctx = c.getContext('2d');
        visionTimer = setInterval(async () => {
          if (!session || !visionEnabled) return;
          cctx.drawImage(vid, 0, 0, 320, 240);
          const b64 = c.toDataURL('image/jpeg', 0.65).split(',')[1] || '';
          const res = await api('/api/v1/vision/frame', { method: 'POST', body: JSON.stringify({ jpegBase64: b64, goal: session.goal, sessionId: session.id, currentState: session.state }) }).catch(() => null);
          if (res && res.ok && res.analysis && visionEnabled && !sleepActive) {
            document.getElementById('vision-pill-text').textContent = `伴学观察：${res.analysis.reason || res.analysis.label}`;
            if (typeof res.appliedState === 'number') setFocusState(res.appliedState, true);
          }
        }, 5000);
      } catch (err) {
        const name = err?.name || '';
        if (name === 'NotFoundError' || name === 'DevicesNotFoundError') {
          toast('未检测到可用摄像头（当前设备无摄像头，可轻触圆环手动切换状态）');
        } else if (name === 'NotAllowedError' || name === 'PermissionDeniedError') {
          toast('摄像头权限未授予，请在系统设置 → 隐私与安全性 → 摄像头中允许小芽学习桌面');
        } else {
          toast(`未能访问摄像头（${name || '未知错误'}）`);
        }
      }
    }
    function stopVisionCapture() {
      visionEnabled = false;
      clearInterval(visionTimer);
      if (visionStream) { visionStream.getTracks().forEach((t) => t.stop()); visionStream = null; }
      document.getElementById('btn-toggle-vision').textContent = '开启观察';
      document.getElementById('vision-pill-text').textContent = '伴学观察：未开启';
    }
    document.getElementById('btn-toggle-vision').addEventListener('click', toggleVisionCapture);

    // =========================================================================
    // SCREEN 4: STUDY HUB — 2x2 LOBBY + VOCAB + DICTATION + GARDEN + HANZI
    // =========================================================================
    function updateStudyBadges() {
      const vToday = Number(vocabSummary.totalToday || 0);
      const sDue = Number(studySummary.dueToday || 0);
      const totalBadge = vToday + sDue;
      const bEl = document.getElementById('dock-study-badge');
      bEl.hidden = totalBadge <= 0;
      bEl.textContent = String(totalBadge);

      const accName = (vocabSummary.accent || vocabConfig.accent || 'uk') === 'us' ? '美音' : '英音';
      document.getElementById('hub-vocab-badge').textContent = `今日 ${vToday} 词 · ${accName}`;
      document.getElementById('hub-vocab-book').textContent = vocabSummary.bookTitle || '剑桥 PET 核心词库 (2024)';
      document.getElementById('hub-dict-badge').textContent = `${sDue} 颗待照料`;
      document.getElementById('hub-garden-badge').textContent = `共 ${studySummary.total || 0} 颗知识种子`;
    }

    async function loadVocabSummary() {
      try {
        const res = await api('/api/v1/vocab/books');
        if (res.config) vocabConfig = Object.assign({}, vocabConfig, res.config);
        if (res.summary) vocabSummary = Object.assign({}, vocabSummary, res.summary);
        updateStudyBadges();
        if (studySubTab === 'vocab' && vocabState.stage === 'ready') renderVocabView();
      } catch (_) {}
    }

    async function loadStudySummary() {
      try {
        const res = await api('/api/v1/study/items');
        studyItems = res.items || [];
        if (res.summary) studySummary = Object.assign({}, studySummary, res.summary);
        if (res.config) studyConfig = Object.assign({}, studyConfig, res.config);
        updateStudyBadges();
        if (studySubTab === 'garden') renderGarden();
        if (studySubTab === 'dictation' && dictState.stage === 'ready') renderDictationView();
      } catch (_) {}
    }

    function openStudySubTab(tab) {
      stopAudio();
      clearVocabTimers();
      clearDictTimers();
      studySubTab = tab;
      ['lobby', 'vocab', 'dictation', 'garden', 'hanzi'].forEach((k) => {
        document.getElementById(`study-sub-${k}`).hidden = k !== tab;
      });
      const leftEl = document.getElementById('study-topbar-left');
      const titles = {
        vocab: '背单词 · 自然拼读',
        dictation: '今日听写',
        garden: '错字花园',
        hanzi: '问生字',
      };
      if (tab === 'lobby') {
        leftEl.innerHTML = '<h2>学字词</h2><span class="page-head-sub">选一张卡片，开始今天的语文与英语字词练习</span>';
        loadVocabSummary();
        loadStudySummary();
      } else {
        leftEl.innerHTML = `
          <button class="sp-pill-btn" id="btn-back-study-lobby" style="height:40px;padding:0 16px;">
            ${ico('chev-l', 'ico-sm')}<span>返回学字词</span>
          </button>
          <h2 style="font-size:25px;">${titles[tab] || '学字词'}</h2>
        `;
        document.getElementById('btn-back-study-lobby').addEventListener('click', () => openStudySubTab('lobby'));
        if (tab === 'vocab') {
          vocabState.requestId = null;
          vocabState.stage = 'ready';
          renderVocabView();
          loadVocabSummary();
        }
        else if (tab === 'dictation') { dictState.stage = 'ready'; renderDictationView(); loadStudySummary(); }
        else if (tab === 'garden') { renderGarden(); loadStudySummary(); }
        else if (tab === 'hanzi' && !currentHanzi) { lookupHanzi('蝶').catch(() => {}); }
      }
    }

    document.getElementById('study-sub-lobby').addEventListener('click', (ev) => {
      const card = ev.target.closest('[data-study-open]');
      if (card) openStudySubTab(card.dataset.studyOpen);
    });
    document.getElementById('btn-study-refresh').addEventListener('click', () => {
      loadVocabSummary();
      loadStudySummary();
      toast('已刷新学字词数据');
    });

    // -------------------------------------------------------------------------
    // SUB 4: ENGLISH PHONICS VOCAB VIEW (1:1 Android VocabView)
    // -------------------------------------------------------------------------
    const vocabState = {
      stage: 'ready', // ready | learn | chunk | dictation | check | submitting | retry | summary
      mode: 'adaptive',
      bookId: null,
      requestId: null,
      queue: [],
      idx: 0,
      dictSubset: [],
      results: {},
      chosenTileIdx: [],
      wrongAttempt: false,
      chunkFeedback: '',
      chunkSolved: false,
      audioStatus: '',
      autoPace: false,
      autoRemain: 0,
      autoTimer: null,
      seqGen: 0,
      summaryRes: null,
    };

    function clearVocabTimers() {
      vocabState.seqGen += 1;
      clearInterval(vocabState.autoTimer);
      vocabState.autoTimer = null;
      vocabState.autoRemain = 0;
    }

    async function startVocabQueue(mode = 'adaptive', extraParams = {}) {
      clearVocabTimers();
      stopAudio();
      const queueGeneration = vocabState.seqGen;
      const qs = new URLSearchParams({ mode });
      if (extraParams.count) qs.set('count', String(extraParams.count));
      if (extraParams.scope) qs.set('scope', String(extraParams.scope));
      if (Array.isArray(extraParams.wordIds) && extraParams.wordIds.length) {
        qs.set('wordIds', extraParams.wordIds.join(','));
      }
      try {
        const res = await api(`/api/v1/vocab/daily?${qs.toString()}`);
        if (vocabState.seqGen !== queueGeneration) return;
        if (!res.ok) throw new Error('vocab_queue');
        if (res.summary) vocabSummary = Object.assign({}, vocabSummary, res.summary);
        if (res.config) vocabConfig = Object.assign({}, vocabConfig, res.config);
        updateStudyBadges();
        const items = res.items || [];
        if (!items.length) {
          toast('当前词书今天已经全部完成啦');
          vocabState.stage = 'ready';
          renderVocabView();
          return;
        }
        vocabState.requestId = Array.from(crypto.getRandomValues(new Uint8Array(16)),
          (byte) => byte.toString(16).padStart(2, '0')).join('');
        vocabState.mode = mode;
        vocabState.bookId = (res.book && res.book.id) || vocabConfig.activeBookId;
        vocabState.queue = items;
        vocabState.idx = 0;
        vocabState.dictSubset = [];
        vocabState.results = {};
        enterCurrentVocabWord();
      } catch (e) {
        toast('加载单词队列失败');
      }
    }

    function enterCurrentVocabWord() {
      clearVocabTimers();
      if (vocabState.idx >= vocabState.queue.length) {
        if (vocabState.dictSubset.length > 0) {
          vocabState.stage = 'check';
          renderVocabView();
        } else {
          submitVocabSession();
        }
        return;
      }
      const w = vocabState.queue[vocabState.idx];
      vocabState.chosenTileIdx = [];
      vocabState.wrongAttempt = false;
      vocabState.chunkFeedback = '';
      vocabState.chunkSolved = false;
      vocabState.audioStatus = '';
      if (w.taskType === 'dictation') {
        if (!vocabState.dictSubset.some((x) => x.id === w.id)) vocabState.dictSubset.push(w);
        vocabState.stage = 'dictation';
        renderVocabView();
        playVocabDictationCadence(w);
      } else if (vocabState.mode === 'chunks') {
        vocabState.stage = 'chunk';
        renderVocabView();
        playVocabWordAudio(w, 'word');
      } else {
        vocabState.stage = 'learn';
        renderVocabView();
        playVocabWordAudio(w, 'word');
      }
    }

    async function playVocabWordAudio(w, mode = 'word') {
      const acc = vocabConfig.accent || vocabSummary.accent || 'uk';
      const qs = new URLSearchParams({ accent: acc, mode });
      if (mode === 'sentence') qs.set('wordId', String(w.id));
      else qs.set('word', w.word);
      return playUrlAudio(`/api/v1/vocab/audio?${qs.toString()}`);
    }

    async function playVocabDictationCadence(w) {
      const gen = ++vocabState.seqGen;
      const setSt = (s) => {
        if (vocabState.seqGen !== gen) return;
        vocabState.audioStatus = s;
        const el = document.getElementById('vc-audio-status');
        if (el) el.textContent = s;
      };
      setSt('正在朗读标准发音…');
      await playVocabWordAudio(w, 'word');
      if (vocabState.seqGen !== gen) return;
      await new Promise((r) => setTimeout(r, 700));
      if (vocabState.seqGen !== gen) return;
      if (vocabConfig.readExample !== false && w.example) {
        setSt('正在朗读英语例句…');
        await playVocabWordAudio(w, 'sentence');
        if (vocabState.seqGen !== gen) return;
        await new Promise((r) => setTimeout(r, 600));
        if (vocabState.seqGen !== gen) return;
      }
      setSt('再听一遍单词…');
      await playVocabWordAudio(w, 'word');
      if (vocabState.seqGen !== gen) return;
      setSt('写好后点击右下角继续');
      if (vocabState.autoPace) {
        vocabState.autoRemain = 12;
        renderAutoBtn();
        vocabState.autoTimer = setInterval(() => {
          if (vocabState.seqGen !== gen) { clearInterval(vocabState.autoTimer); return; }
          vocabState.autoRemain -= 1;
          renderAutoBtn();
          if (vocabState.autoRemain <= 0) {
            clearInterval(vocabState.autoTimer);
            vocabState.idx += 1;
            enterCurrentVocabWord();
          }
        }, 1000);
      }
    }

    function renderAutoBtn() {
      const btn = document.getElementById('btn-vc-autopace');
      if (!btn) return;
      btn.innerHTML = vocabState.autoPace
        ? `${ico('clock', 'ico-xs')}<span>${vocabState.autoRemain > 0 ? `自动切词 ${vocabState.autoRemain}s` : '自动切词：开'}</span>`
        : `${ico('pause', 'ico-xs')}<span>手动切词</span>`;
    }

    async function submitVocabSession() {
      const { requestId, bookId, mode, results, stage } = vocabState;
      if (!requestId || stage === 'submitting' || stage === 'summary') return;
      clearVocabTimers();
      stopAudio();
      vocabState.stage = 'submitting';
      renderVocabView();
      try {
        const res = await api('/api/v1/vocab/sessions/complete', {
          method: 'POST',
          body: JSON.stringify({ requestId, bookId, mode, results }),
        });
        if (!res.ok || !res.session) throw new Error('vocab_submit');
        if (vocabState.requestId !== requestId) return;
        vocabState.summaryRes = res.session;
        vocabState.stage = 'summary';
        emitPetEvent({
          event: 'task.completed',
          message: `完成一轮英语自然拼读（拼对 ${res.session.correctCount || 0}/${res.session.totalCount || 0} 词）！`,
          rewardXp: 4,
          priority: 'normal',
        });
        if (currentScreen === 'HANZI' && studySubTab === 'vocab' && soundEnabled) registry.sfx.play('celebrate');
        renderVocabView();
        loadVocabSummary();
        loadHomework();
        loadOverview();
      } catch (e) {
        if (vocabState.requestId !== requestId) return;
        vocabState.stage = 'retry';
        renderVocabView();
      }
    }

    function renderVocabView() {
      const root = document.getElementById('study-sub-vocab');
      const accLabel = (vocabConfig.accent || vocabSummary.accent || 'uk') === 'us' ? '美音' : '英音 · 剑桥标准发音';

      if (vocabState.stage === 'ready') {
        root.innerHTML = `
          <div class="study-stage-card">
            <div class="vocab-ready-wrap">
              <div class="vocab-hero-circle">${ico('book', 'ico-xl')}</div>
              <div style="font-size:32px;color:var(--ink);">${esc(vocabSummary.bookTitle || '剑桥 PET 核心词库 (2024)')}</div>
              <div style="font-size:18px;color:var(--muted);">今日计划：${vocabSummary.newCount || 0} 个拼读新词 · ${vocabSummary.reviewCount || 0} 个待默写复习</div>
              <div style="display:flex;gap:12px;flex-wrap:wrap;justify-content:center;">
                <span class="sp-tag blue">${ico('volume', 'ico-xs')}<span>${accLabel}</span></span>
                <span class="sp-tag sage">${ico('sprout', 'ico-xs')}<span>已掌握 ${vocabSummary.masteredWords || 0} / ${vocabSummary.totalWords || 0}</span></span>
              </div>
              <button class="vocab-cta-big" data-vc-start="adaptive">${ico('play', 'ico-sm')}<span>智能开始今日背词</span></button>
              <div class="vocab-sub-modes">
                <button class="sp-pill-btn blue-soft" data-vc-start="chunks">${ico('grid', 'ico-xs')}<span>只练拼读音节块</span></button>
                <button class="sp-pill-btn soft" data-vc-start="dictation">${ico('headphones', 'ico-xs')}<span>直接纸笔默写</span></button>
                <button class="sp-pill-btn amber-soft" data-vc-start="quiz">${ico('sparkles', 'ico-xs')}<span>整本随机抽测 10 词</span></button>
              </div>
            </div>
          </div>
        `;
        return;
      }

      if (vocabState.stage === 'learn') {
        const w = vocabState.queue[vocabState.idx];
        const pct = Math.round(((vocabState.idx + 1) / vocabState.queue.length) * 100);
        root.innerHTML = `
          <div class="study-stage-card">
            <div class="session-top-row">
              <div style="display:flex;align-items:center;gap:10px;">
                <span style="font-size:17px;">第 ${vocabState.idx + 1} / ${vocabState.queue.length} 个</span>
                <span class="sp-tag sage">自然拼读拆解</span>
              </div>
              <span class="sp-tag blue">${esc(w.stageName || '新词')}</span>
            </div>
            <div class="session-bar-bg"><div class="session-bar-fg" style="width:${pct}%;background:var(--emerald);"></div></div>
            <div class="session-center">
              <div style="display:flex;align-items:center;gap:12px;flex-wrap:wrap;justify-content:center;">
                ${(w.chunks || [w.word]).map((c) => `<span class="chunk-pill-lg">${esc(c)}</span>`).join('<span style="font-size:28px;color:#94a3b8;">·</span>')}
              </div>
              <div style="font-size:26px;color:var(--ink);margin-top:6px;">${esc(w.meaning || '')}</div>
              ${w.phonicsTip ? `<span class="sp-tag amber" style="font-size:15px;padding:6px 16px;">${esc(w.phonicsTip)}</span>` : ''}
              ${w.example ? `<div style="font-size:17px;color:#1d4e89;max-width:740px;">“${esc(w.example)}”</div>` : ''}
            </div>
            <div class="session-bottom">
              <div style="display:flex;gap:10px;">
                <button class="sp-pill-btn soft" style="height:48px;padding:0 22px;font-size:16px;" data-vc-play="word">${ico('volume', 'ico-sm')}<span>再听一遍</span></button>
                ${w.example ? `<button class="sp-pill-btn blue-soft" style="height:48px;padding:0 22px;font-size:16px;" data-vc-play="sentence">${ico('book', 'ico-sm')}<span>听例句</span></button>` : ''}
              </div>
              <button class="sp-pill-btn primary" style="height:50px;padding:0 32px;font-size:17.5px;" data-vc-to-chunk>
                <span>记住了，拼一拼</span>${ico('chev-r', 'ico-sm')}
              </button>
            </div>
          </div>
        `;
        return;
      }

      if (vocabState.stage === 'chunk') {
        const w = vocabState.queue[vocabState.idx];
        const chunks = w.chunks || [w.word];
        const tiles = (w.tiles && w.tiles.length) ? w.tiles : chunks;
        const pct = Math.round(((vocabState.idx + 1) / vocabState.queue.length) * 100);
        root.innerHTML = `
          <div class="study-stage-card">
            <div class="session-top-row">
              <div style="display:flex;align-items:center;gap:10px;">
                <span style="font-size:17px;">第 ${vocabState.idx + 1} / ${vocabState.queue.length} 个</span>
                <span class="sp-tag blue">听音拼出正确音节块</span>
              </div>
              <span class="sp-tag">${esc(w.meaning || '')}</span>
            </div>
            <div class="session-bar-bg"><div class="session-bar-fg" style="width:${pct}%;"></div></div>
            <div class="session-center">
              <button class="wave-btn" data-vc-play="word" title="再听一遍">${ico('wave', 'ico-xl')}</button>
              <div style="display:flex;gap:12px;flex-wrap:wrap;justify-content:center;">
                ${chunks.map((_, si) => {
                  const tIdx = vocabState.chosenTileIdx[si];
                  const val = tIdx != null ? tiles[tIdx] : '';
                  return `<button class="chunk-slot-box ${val ? 'filled' : ''}" data-vc-slot="${si}">${esc(val)}</button>`;
                }).join('')}
              </div>
              <div style="min-height:24px;font-size:16px;color:${vocabState.chunkSolved ? 'var(--green-deep)' : '#c2410c'};">${esc(vocabState.chunkFeedback)}</div>
              <div style="display:flex;gap:12px;flex-wrap:wrap;justify-content:center;max-width:840px;">
                ${tiles.map((t, ti) => `
                  <button class="chunk-tile-btn ${vocabState.chosenTileIdx.includes(ti) ? 'used' : ''}" data-vc-tile="${ti}">${esc(t)}</button>
                `).join('')}
              </div>
            </div>
            <div class="session-bottom">
              <button class="sp-pill-btn soft" style="height:46px;padding:0 20px;" data-vc-play="word">${ico('volume', 'ico-sm')}<span>再听发音</span></button>
              ${vocabState.chunkSolved
                ? `<button class="sp-pill-btn primary" style="height:48px;padding:0 30px;font-size:17px;" data-vc-next><span>下一个</span>${ico('chev-r', 'ico-sm')}</button>`
                : `<button class="sp-pill-btn" style="height:46px;padding:0 20px;" data-vc-clear-slots>清空重拼</button>`}
            </div>
          </div>
        `;
        return;
      }

      if (vocabState.stage === 'dictation') {
        const w = vocabState.queue[vocabState.idx];
        const pct = Math.round(((vocabState.idx + 1) / vocabState.queue.length) * 100);
        const blanksHtml = (w.chunks || [w.word]).map((c) => `<span>${'_ '.repeat(c.replace(/\s+/g, '').length).trim()}</span>`).join('<span style="font-size:24px;">·</span>');
        const isLast = vocabState.idx === vocabState.queue.length - 1;
        root.innerHTML = `
          <div class="study-stage-card">
            <div class="session-top-row">
              <div style="display:flex;align-items:center;gap:10px;">
                <span style="font-size:17px;">第 ${vocabState.idx + 1} / ${vocabState.queue.length} 个</span>
                <span class="sp-tag blue">纸笔默写 · 听音写在本子上</span>
              </div>
              <button class="sp-pill-btn" id="btn-vc-autopace" data-vc-toggle-auto style="height:34px;padding:0 14px;font-size:13.5px;">
                ${ico('pause', 'ico-xs')}<span>手动切词</span>
              </button>
            </div>
            <div class="session-bar-bg"><div class="session-bar-fg" style="width:${pct}%;"></div></div>
            <div class="session-center">
              <button class="wave-btn" data-vc-play="word" title="再听一遍">${ico('wave', 'ico-xl')}</button>
              <div class="blank-letters">${blanksHtml}</div>
              <div style="font-size:26px;color:var(--ink);">${esc(w.meaning || '')}</div>
              <div id="vc-audio-status" style="font-size:15px;color:var(--muted);min-height:22px;">${esc(vocabState.audioStatus)}</div>
            </div>
            <div class="session-bottom">
              <div style="display:flex;gap:10px;">
                <button class="sp-pill-btn soft" style="height:50px;padding:0 24px;font-size:16.5px;" data-vc-play="word">${ico('volume', 'ico-sm')}<span>再听一遍</span></button>
                ${w.example ? `<button class="sp-pill-btn blue-soft" style="height:50px;padding:0 24px;font-size:16.5px;" data-vc-play="sentence">${ico('book', 'ico-sm')}<span>听例句</span></button>` : ''}
              </div>
              <button class="sp-pill-btn amber" style="height:52px;padding:0 32px;font-size:18px;" data-vc-dict-next>
                ${ico('check', 'ico-sm')}<span>${isLast ? '写完啦，亮卡核对' : '写好啦，下一个'}</span>
              </button>
            </div>
          </div>
        `;
        renderAutoBtn();
        return;
      }

      if (vocabState.stage === 'check') {
        const gradedCount = vocabState.dictSubset.filter((w) => vocabState.results[w.id]).length;
        const allGraded = gradedCount === vocabState.dictSubset.length;
        root.innerHTML = `
          <div class="check-banner">
            <span style="font-size:17px;">对照音节拼写核对默写本（写错的词下次会先用拼块修补哦）</span>
            <span class="sp-tag">已核对 ${gradedCount} / ${vocabState.dictSubset.length}</span>
          </div>
          <div class="check-scroll">
            ${vocabState.dictSubset.map((w) => {
              const g = vocabState.results[w.id] || '';
              return `
                <div class="check-row-card">
                  <div>
                    <div style="display:flex;align-items:baseline;gap:14px;flex-wrap:wrap;">
                      <span style="font-size:32px;color:var(--ink);">${esc((w.chunks || [w.word]).join(' · '))}</span>
                      <span style="font-size:17px;color:var(--muted);">${esc(w.meaning || '')}</span>
                    </div>
                    ${w.phonicsTip ? `<div style="font-size:14px;color:#b45309;margin-top:4px;">${esc(w.phonicsTip)}</div>` : ''}
                  </div>
                  <div style="display:flex;gap:10px;flex:none;">
                    <button class="grade-btn ok ${g === 'correct' ? 'selected' : ''}" data-vc-grade="${w.id}" data-val="correct">${ico('check', 'ico-sm')}<span>一模一样</span></button>
                    <button class="grade-btn miss ${g === 'wrong' ? 'selected' : ''}" data-vc-grade="${w.id}" data-val="wrong">${ico('refresh', 'ico-sm')}<span>差一点点</span></button>
                  </div>
                </div>
              `;
            }).join('')}
          </div>
          <div style="display:flex;justify-content:flex-end;margin-top:14px;">
            <button class="sp-pill-btn primary" style="height:50px;padding:0 34px;font-size:17.5px;" data-vc-submit ${allGraded ? '' : 'disabled'}>
              ${ico('check', 'ico-sm')}<span>提交核对成绩</span>
            </button>
          </div>
        `;
        return;
      }

      if (vocabState.stage === 'submitting' || vocabState.stage === 'retry') {
        const retry = vocabState.stage === 'retry';
        root.innerHTML = `
          <div class="study-stage-card">
            <div class="vocab-ready-wrap">
              <div role="status" style="font-size:26px;">${retry ? '背词成绩提交失败' : '正在提交背词成绩…'}</div>
              ${retry ? '<button class="sp-pill-btn primary" data-vc-submit>重试提交</button>' : ''}
            </div>
          </div>
        `;
        return;
      }

      if (vocabState.stage === 'summary') {
        const s = vocabState.summaryRes || { totalCount: 0, correctCount: 0, energyAwarded: 0 };
        root.innerHTML = `
          <div class="study-stage-card">
            <div class="vocab-ready-wrap">
              <div class="vocab-hero-circle" style="background:#e2f5ea;color:var(--green-deep);">${ico('sparkles', 'ico-xl')}</div>
              <div style="font-size:30px;">本轮英语自然拼读完成！</div>
              <div style="font-size:18px;color:var(--muted);">共练习 ${s.totalCount} 词 · 拼对 ${s.correctCount} 词 · 收获 +${s.energyAwarded || 0} 成长能量</div>
              ${s.linkedHomework ? '<span class="sp-tag sage">已自动划掉今日作业本「每日自然拼读背单词」</span>' : ''}
              <div style="display:flex;gap:14px;margin-top:12px;">
                <button class="sp-pill-btn" style="height:48px;padding:0 26px;font-size:16.5px;" data-vc-back-lobby>返回学字词</button>
                <button class="sp-pill-btn primary" style="height:48px;padding:0 30px;font-size:16.5px;" data-vc-start="adaptive">继续练习下一轮</button>
              </div>
            </div>
          </div>
        `;
      }
    }

    document.getElementById('study-sub-vocab').addEventListener('click', (ev) => {
      const startBtn = ev.target.closest('[data-vc-start]');
      if (startBtn) {
        const m = startBtn.dataset.vcStart;
        startVocabQueue(m, m === 'quiz' ? { count: 10, scope: 'book' } : {});
        return;
      }
      const playBtn = ev.target.closest('[data-vc-play]');
      if (playBtn && vocabState.queue[vocabState.idx]) {
        playVocabWordAudio(vocabState.queue[vocabState.idx], playBtn.dataset.vcPlay);
        return;
      }
      if (ev.target.closest('[data-vc-to-chunk]')) {
        vocabState.stage = 'chunk';
        renderVocabView();
        return;
      }
      const tileBtn = ev.target.closest('[data-vc-tile]');
      if (tileBtn && !vocabState.chunkSolved) {
        const w = vocabState.queue[vocabState.idx];
        const chunks = w.chunks || [w.word];
        const tiles = (w.tiles && w.tiles.length) ? w.tiles : chunks;
        const ti = Number(tileBtn.dataset.vcTile);
        if (vocabState.chosenTileIdx.length < chunks.length) {
          vocabState.chosenTileIdx.push(ti);
          if (vocabState.chosenTileIdx.length === chunks.length) {
            const built = vocabState.chosenTileIdx.map((i) => tiles[i]).join('');
            const target = chunks.join('');
            if (built.toLowerCase() === target.toLowerCase()) {
              vocabState.chunkSolved = true;
              vocabState.chunkFeedback = '拼对啦！发音和音节完全吻合';
              vocabState.results[w.id] = vocabState.wrongAttempt ? 'wrong' : 'correct';
              if (soundEnabled) registry.sfx.play('chime');
              playVocabWordAudio(w, 'word');
            } else {
              vocabState.wrongAttempt = true;
              vocabState.chunkFeedback = '再听一遍发音，调整一下音节顺序哦';
              if (soundEnabled) registry.sfx.play('tick');
              setTimeout(() => { vocabState.chosenTileIdx = []; renderVocabView(); }, 520);
            }
          }
          renderVocabView();
        }
        return;
      }
      const slotBtn = ev.target.closest('[data-vc-slot]');
      if (slotBtn && !vocabState.chunkSolved) {
        vocabState.chosenTileIdx.splice(Number(slotBtn.dataset.vcSlot), 1);
        renderVocabView();
        return;
      }
      if (ev.target.closest('[data-vc-clear-slots]')) {
        vocabState.chosenTileIdx = [];
        vocabState.chunkFeedback = '';
        renderVocabView();
        return;
      }
      if (ev.target.closest('[data-vc-next]') || ev.target.closest('[data-vc-dict-next]')) {
        vocabState.idx += 1;
        enterCurrentVocabWord();
        return;
      }
      if (ev.target.closest('[data-vc-toggle-auto]')) {
        vocabState.autoPace = !vocabState.autoPace;
        clearInterval(vocabState.autoTimer);
        vocabState.autoRemain = 0;
        renderAutoBtn();
        return;
      }
      const gradeBtn = ev.target.closest('[data-vc-grade]');
      if (gradeBtn) {
        vocabState.results[Number(gradeBtn.dataset.vcGrade)] = gradeBtn.dataset.val;
        renderVocabView();
        return;
      }
      if (ev.target.closest('[data-vc-submit]')) {
        submitVocabSession();
        return;
      }
      if (ev.target.closest('[data-vc-back-lobby]')) {
        openStudySubTab('lobby');
      }
    });

    // -------------------------------------------------------------------------
    // SUB 2: CHINESE DICTATION VIEW
    // -------------------------------------------------------------------------
    const dictState = {
      stage: 'ready', // ready | playing | check | waiting | summary
      session: null,
      idx: 0,
      grades: {},
      audioStatus: '',
      seqGen: 0,
      summaryRes: null,
    };

    function clearDictTimers() { dictState.seqGen += 1; }

    async function startDictationSession() {
      clearDictTimers();
      stopAudio();
      try {
        const res = await api('/api/v1/study/dictations/start', { method: 'POST', body: '{}' });
        if (!res.ok || !res.session) {
          toast('今天没有待温故听写的字词啦');
          return;
        }
        dictState.session = res.session;
        if (res.config) studyConfig = Object.assign({}, studyConfig, res.config);
        dictState.idx = 0;
        dictState.grades = {};
        dictState.stage = 'playing';
        renderDictationView();
        playCurrentDictationItem();
      } catch (e) {
        toast('暂时没有可听写的字词');
      }
    }

    async function playDictItemAudio(it, mode = 'word') {
      return playUrlAudio(`/api/v1/study/audio?itemId=${encodeURIComponent(it.id)}&mode=${encodeURIComponent(mode)}`);
    }

    async function playCurrentDictationItem() {
      const sess = dictState.session;
      if (!sess || !sess.items || !sess.items[dictState.idx]) return;
      const it = sess.items[dictState.idx];
      const gen = ++dictState.seqGen;
      const setSt = (s) => {
        if (dictState.seqGen !== gen) return;
        dictState.audioStatus = s;
        const el = document.getElementById('dc-audio-status');
        if (el) el.textContent = s;
      };
      setSt('正在播报标准读音…');
      await playDictItemAudio(it, 'word');
      if (dictState.seqGen !== gen) return;
      if (studyConfig.readContext !== false && it.contextSentence) {
        await new Promise((r) => setTimeout(r, 600));
        if (dictState.seqGen !== gen) return;
        setSt('正在朗读语境短句…');
        await playDictItemAudio(it, 'context');
        if (dictState.seqGen !== gen) return;
      }
      if ((studyConfig.repeatCount || 2) >= 2) {
        await new Promise((r) => setTimeout(r, 600));
        if (dictState.seqGen !== gen) return;
        setSt('再听一遍读音…');
        await playDictItemAudio(it, 'word');
      }
      setSt('写完后点击右下角继续');
    }

    async function submitDictationGrades(forceParent = false) {
      if (!dictState.session) return;
      clearDictTimers();
      stopAudio();
      try {
        const res = await api(`/api/v1/study/dictations/${dictState.session.id}/submit`, {
          method: 'POST',
          body: JSON.stringify({ results: forceParent ? {} : dictState.grades }),
        });
        const sess = res.session || {};
        if (sess.awaitingParent) {
          dictState.stage = 'waiting';
          toast('已提交给爸爸/妈妈核对听写本');
        } else {
          dictState.summaryRes = sess;
          dictState.stage = 'summary';
          if (soundEnabled) registry.sfx.play('celebrate');
        }
        renderDictationView();
        loadStudySummary();
        loadHomework();
      } catch (e) { toast('提交听写失败'); }
    }

    function renderDictationView() {
      const root = document.getElementById('study-sub-dictation');
      if (dictState.stage === 'ready') {
        const due = studySummary.dueToday || 0;
        root.innerHTML = `
          <div class="study-stage-card">
            <div class="vocab-ready-wrap">
              <div class="vocab-hero-circle" style="background:#e2f5ea;color:var(--green-deep);">${ico('headphones', 'ico-xl')}</div>
              <div style="font-size:30px;">今日语文错字听写</div>
              <div style="font-size:18px;color:var(--muted);">${due > 0 ? `今天共有 ${due} 颗知识种子到期，准备好纸笔就能开始` : '今天的错字都已经温故完成啦！'}</div>
              <span class="sp-tag sage">${studyConfig.reviewMode === 'parent_required' ? '家长核对模式' : '孩子自核 + 家长可复核'}</span>
              <button class="vocab-cta-big" data-dc-start ${due > 0 ? '' : 'disabled'}>${ico('play', 'ico-sm')}<span>开始今日听写</span></button>
            </div>
          </div>
        `;
        return;
      }

      if (dictState.stage === 'playing') {
        const items = dictState.session.items || [];
        const it = items[dictState.idx];
        const pct = Math.round(((dictState.idx + 1) / items.length) * 100);
        const charLen = Math.max(1, Math.min(6, Array.from(it.text || '').length));
        const isLast = dictState.idx === items.length - 1;
        root.innerHTML = `
          <div class="study-stage-card">
            <div class="session-top-row">
              <div style="display:flex;align-items:center;gap:10px;">
                <span style="font-size:17px;">第 ${dictState.idx + 1} / ${items.length} 词</span>
                <span class="sp-tag sage">${esc(it.subject || '语文')} · 纸笔听写</span>
              </div>
            </div>
            <div class="session-bar-bg"><div class="session-bar-fg" style="width:${pct}%;background:var(--emerald);"></div></div>
            <div class="session-center">
              <button class="wave-btn" data-dc-play="word">${ico('wave', 'ico-xl')}</button>
              <div class="dict-blank-boxes">${Array.from({ length: charLen }).map(() => '<div class="dict-box"></div>').join('')}</div>
              <div id="dc-audio-status" style="font-size:15.5px;color:var(--muted);min-height:22px;">${esc(dictState.audioStatus)}</div>
            </div>
            <div class="session-bottom">
              <div style="display:flex;gap:10px;">
                <button class="sp-pill-btn soft" style="height:50px;padding:0 24px;font-size:16.5px;" data-dc-play="word">${ico('volume', 'ico-sm')}<span>再听一遍</span></button>
                ${it.contextSentence ? `<button class="sp-pill-btn blue-soft" style="height:50px;padding:0 24px;font-size:16.5px;" data-dc-play="context">${ico('book', 'ico-sm')}<span>听语境短句</span></button>` : ''}
              </div>
              <button class="sp-pill-btn amber" style="height:52px;padding:0 32px;font-size:18px;" data-dc-next>
                ${ico('check', 'ico-sm')}<span>${isLast ? (studyConfig.reviewMode === 'parent_required' ? '写完啦，交家长核对' : '写完啦，亮大字核对') : '写好啦，下一词'}</span>
              </button>
            </div>
          </div>
        `;
        return;
      }

      if (dictState.stage === 'check') {
        const items = dictState.session.items || [];
        const cnt = items.filter((it) => dictState.grades[it.id]).length;
        root.innerHTML = `
          <div class="check-banner">
            <span style="font-size:17px;">对照标准大字核对听写本，轻点大字可看笔顺动画</span>
            <span class="sp-tag">已核对 ${cnt} / ${items.length}</span>
          </div>
          <div class="check-scroll">
            ${items.map((it) => {
              const g = dictState.grades[it.id] || '';
              return `
                <div class="check-row-card">
                  <div data-open-stroke="${esc(it.text)}" data-stroke-tip="${esc(it.memoryTip || '')}" style="cursor:pointer;">
                    <div style="display:flex;align-items:baseline;gap:14px;">
                      <span style="font-size:34px;color:var(--ink);">${esc(it.text)}</span>
                      <span style="font-size:16px;color:var(--green);">${esc(it.pinyin || '')}</span>
                    </div>
                    ${it.memoryTip ? `<div style="font-size:14px;color:#b45309;margin-top:4px;">${esc(it.memoryTip)}</div>` : ''}
                  </div>
                  <div style="display:flex;gap:10px;flex:none;">
                    <button class="grade-btn ok ${g === 'correct' ? 'selected' : ''}" data-dc-grade="${it.id}" data-val="correct">${ico('check', 'ico-sm')}<span>一模一样</span></button>
                    <button class="grade-btn miss ${g === 'wrong' ? 'selected' : ''}" data-dc-grade="${it.id}" data-val="wrong">${ico('refresh', 'ico-sm')}<span>差一点点</span></button>
                  </div>
                </div>
              `;
            }).join('')}
          </div>
          <div style="display:flex;justify-content:flex-end;margin-top:14px;">
            <button class="sp-pill-btn primary" style="height:50px;padding:0 34px;font-size:17.5px;" data-dc-submit ${cnt === items.length ? '' : 'disabled'}>
              ${ico('check', 'ico-sm')}<span>提交核对结果</span>
            </button>
          </div>
        `;
        return;
      }

      if (dictState.stage === 'waiting') {
        root.innerHTML = `
          <div class="study-stage-card">
            <div class="vocab-ready-wrap">
              <div class="vocab-hero-circle" style="background:#fef5e7;color:#b45309;">${ico('clock', 'ico-xl')}</div>
              <div style="font-size:28px;">听写本已提交，等待爸爸/妈妈核对</div>
              <div style="font-size:16.5px;color:var(--muted);">家长可在手机或 PC 后台一键勾选写对/写错，核对后自动结算小树能量。</div>
              <button class="sp-pill-btn primary" style="height:48px;padding:0 28px;" data-dc-back>返回学字词</button>
            </div>
          </div>
        `;
        return;
      }

      if (dictState.stage === 'summary') {
        const s = dictState.summaryRes || { totalCount: 0, correctCount: 0, energyAwarded: 0 };
        root.innerHTML = `
          <div class="study-stage-card">
            <div class="vocab-ready-wrap">
              <div class="vocab-hero-circle" style="background:#e2f5ea;color:var(--green-deep);">${ico('sparkles', 'ico-xl')}</div>
              <div style="font-size:30px;">今日听写完成！</div>
              <div style="font-size:18px;color:var(--muted);">共听写 ${s.totalCount} 词 · 写对 ${s.correctCount} 词 · 收获 +${s.energyAwarded || 0} 成长能量</div>
              <button class="sp-pill-btn primary" style="height:48px;padding:0 30px;" data-dc-back>返回学字词</button>
            </div>
          </div>
        `;
      }
    }

    document.getElementById('study-sub-dictation').addEventListener('click', (ev) => {
      if (ev.target.closest('[data-dc-start]')) { startDictationSession(); return; }
      const pBtn = ev.target.closest('[data-dc-play]');
      if (pBtn && dictState.session) {
        const it = (dictState.session.items || [])[dictState.idx];
        if (it) playDictItemAudio(it, pBtn.dataset.dcPlay);
        return;
      }
      if (ev.target.closest('[data-dc-next]')) {
        const items = (dictState.session && dictState.session.items) || [];
        if (dictState.idx + 1 < items.length) {
          dictState.idx += 1;
          renderDictationView();
          playCurrentDictationItem();
        } else if (studyConfig.reviewMode === 'parent_required') {
          submitDictationGrades(true);
        } else {
          clearDictTimers();
          stopAudio();
          dictState.stage = 'check';
          renderDictationView();
        }
        return;
      }
      const gBtn = ev.target.closest('[data-dc-grade]');
      if (gBtn) {
        dictState.grades[Number(gBtn.dataset.dcGrade)] = gBtn.dataset.val;
        renderDictationView();
        return;
      }
      if (ev.target.closest('[data-dc-submit]')) { submitDictationGrades(false); return; }
      if (ev.target.closest('[data-dc-back]')) { openStudySubTab('lobby'); return; }
      const st = ev.target.closest('[data-open-stroke]');
      if (st) openStrokeModal(st.dataset.openStroke, st.dataset.strokeTip || '');
    });

    // -------------------------------------------------------------------------
    // SUB 3: STUDY GARDEN STICKER WALL + INSTANT STROKE MODAL (1:1 emu_e2e_study/hanzi)
    // -------------------------------------------------------------------------
    function renderGarden() {
      const all = studyItems || [];
      const due = all.filter((x) => x.isDue);
      const mastered = all.filter((x) => x.masteryLevel >= 4);
      document.getElementById('gf-all').textContent = `全部 ${all.length}`;
      document.getElementById('gf-due').textContent = `今日待温故 ${due.length}`;
      document.getElementById('gf-mastered').textContent = `已开花 ${mastered.length}`;
      document.querySelectorAll('#garden-filters [data-gfilter]').forEach((b) => {
        b.className = b.dataset.gfilter === gardenFilter ? 'sp-pill-btn primary' : 'sp-pill-btn';
      });
      const shown = gardenFilter === 'due' ? due : gardenFilter === 'mastered' ? mastered : all;
      const grid = document.getElementById('garden-grid');
      if (!shown.length) {
        grid.innerHTML = '<div style="grid-column:1 / -1;text-align:center;padding:50px;background:#fff;border-radius:24px;border:1px solid var(--border);color:var(--muted);font-size:17px;">花园里还没有对应阶段的知识种子</div>';
        return;
      }
      grid.innerHTML = shown.map((it) => `
        <div class="seed-card" data-seed-id="${it.id}" data-seed-text="${esc(it.text)}" data-seed-tip="${esc(it.memoryTip || '')}">
          <button class="seed-audio-btn" data-seed-audio="${it.id}" title="听标准读音">${ico('volume', 'ico-sm')}</button>
          <div class="seed-text">${esc(it.text)}</div>
          <div class="seed-py">${esc(it.pinyin || it.subject || '')}</div>
          <span class="sp-tag sage" style="margin-top:4px;">${ico('sprout', 'ico-xs')}<span>${esc(it.stageName || '新种子')}</span></span>
        </div>
      `).join('');
    }

    document.getElementById('garden-filters').addEventListener('click', (ev) => {
      const b = ev.target.closest('[data-gfilter]');
      if (!b) return;
      gardenFilter = b.dataset.gfilter;
      renderGarden();
    });
    document.getElementById('garden-grid').addEventListener('click', (ev) => {
      const aBtn = ev.target.closest('button[data-seed-audio]');
      if (aBtn) {
        ev.stopPropagation();
        playUrlAudio(`/api/v1/study/audio?itemId=${encodeURIComponent(aBtn.dataset.seedAudio)}&mode=word`);
        return;
      }
      const card = ev.target.closest('.seed-card');
      if (card) {
        const text = card.dataset.seedText || '';
        if (/[\u4e00-\u9fff]/.test(text)) {
          openStrokeModal(text, card.dataset.seedTip || '');
        } else {
          playUrlAudio(`/api/v1/study/audio?itemId=${encodeURIComponent(card.dataset.seedId)}&mode=word`);
        }
      }
    });

    let modalStrokeTimer = null;
    let modalChars = [];
    let modalCharIdx = 0;

    function closeStrokeModal() {
      clearInterval(modalStrokeTimer);
      document.getElementById('stroke-modal').hidden = true;
    }
    document.getElementById('btn-sm-close').addEventListener('click', closeStrokeModal);
    document.getElementById('stroke-modal').addEventListener('click', (ev) => {
      if (ev.target.id === 'stroke-modal') closeStrokeModal();
    });
    document.getElementById('sm-mizige').addEventListener('click', () => {
      if (modalChars[modalCharIdx]) playModalStrokeChar(modalChars[modalCharIdx]);
    });

    async function openStrokeModal(wordText, memoryTip = '') {
      const res = await api(`/api/v1/hanzi/lookup?q=${encodeURIComponent(wordText)}`).catch(() => null);
      if (!res || !res.ok || !(res.chars && res.chars.length)) {
        toast('未找到该汉字的笔顺数据');
        return;
      }
      modalChars = res.chars;
      modalCharIdx = 0;
      document.getElementById('sm-title').textContent = `标准笔顺 · ${wordText}`;
      const tipEl = document.getElementById('sm-tip');
      tipEl.hidden = !memoryTip;
      tipEl.textContent = memoryTip ? `巧记口诀：${memoryTip}` : '';
      renderModalCharTabs();
      playModalStrokeChar(modalChars[0]);
      document.getElementById('stroke-modal').hidden = false;
    }

    function renderModalCharTabs() {
      const wrap = document.getElementById('sm-chars');
      wrap.innerHTML = modalChars.map((c, idx) => {
        const py = Array.isArray(c.pinyin) ? c.pinyin[0] : (c.pinyin || '');
        return `<button class="sp-pill-btn ${idx === modalCharIdx ? 'soft' : ''}" data-sm-idx="${idx}" aria-pressed="${idx === modalCharIdx}" style="height:34px;padding:0 14px;">${esc(c.char)} ${esc(py)}</button>`;
      }).join('');
    }
    document.getElementById('sm-chars').addEventListener('click', (ev) => {
      const b = ev.target.closest('[data-sm-idx]');
      if (!b) return;
      modalCharIdx = Number(b.dataset.smIdx);
      renderModalCharTabs();
      playModalStrokeChar(modalChars[modalCharIdx]);
    });

    function renderHanziWords(listId, ch) {
      const list = document.getElementById(listId);
      const words = ch.wordsLevel === 'elementary' && Array.isArray(ch.words) ? ch.words.slice(0, 4) : [];
      list.replaceChildren(...words.map(word => {
        const chip = document.createElement('li');
        chip.textContent = word;
        return chip;
      }));
      const section = list.closest('.hanzi-words');
      section.querySelector('.hanzi-word-empty').hidden = words.length > 0;
      section.hidden = false;
    }

    function playModalStrokeChar(ch) {
      clearInterval(modalStrokeTimer);
      renderHanziWords('sm-word-list', ch);
      const strokes = ch.strokes || [];
      const py = Array.isArray(ch.pinyin) ? ch.pinyin[0] : (ch.pinyin || '');
      document.getElementById('sm-counter').textContent = `「${ch.char}」${py} · 共 ${strokes.length} 画（轻点米字格重播）`;
      const ghost = document.getElementById('sm-ghost-group');
      const drawn = document.getElementById('sm-drawn-group');
      ghost.setAttribute('transform', 'translate(0, 900) scale(1, -1)');
      drawn.setAttribute('transform', 'translate(0, 900) scale(1, -1)');
      ghost.innerHTML = strokes.map((d) => `<path d="${d}" fill="#e2ece5" />`).join('');
      let step = 0;
      const draw = () => {
        drawn.innerHTML = strokes.slice(0, step + 1).map((d, i) => `<path d="${d}" fill="${i === step ? '#dc502c' : '#14352d'}" />`).join('');
      };
      draw();
      modalStrokeTimer = setInterval(() => {
        step += 1;
        if (step >= strokes.length) { clearInterval(modalStrokeTimer); return; }
        draw();
      }, 620);
    }

    // -------------------------------------------------------------------------
    // SUB 1: HANZI HELPER (Stroke Player + Mac Mic)
    // -------------------------------------------------------------------------
    let currentHanzi = null;
    let strokeAnimTimer = null;

    async function lookupHanzi(q) {
      const query = (q || '').trim();
      if (!query) return;
      const res = await api(`/api/v1/hanzi/lookup?q=${encodeURIComponent(query)}`);
      if (!res.ok) { toast(res.error || '未找到该汉字'); return; }
      applyHanziResult(res);
    }

    function applyHanziResult(res) {
      const chars = res.chars || [];
      if (!chars.length) { toast('未找到笔顺数据'); return; }
      const candsEl = document.getElementById('hz-candidates');
      candsEl.innerHTML = chars.map((c, idx) => `<button class="sp-pill-btn" data-hz-idx="${idx}" style="height:36px;padding:0 14px;font-size:17px;">${esc(c.char)}</button>`).join('');
      const selectChar = (index) => {
        candsEl.querySelectorAll('button').forEach((button, i) => {
          button.classList.toggle('soft', i === index);
          button.setAttribute('aria-pressed', String(i === index));
        });
        showHanziChar(chars[index]);
      };
      candsEl.querySelectorAll('button').forEach((b) => b.addEventListener('click', () => selectChar(Number(b.dataset.hzIdx))));
      selectChar(0);
    }

    function showHanziChar(ch) {
      currentHanzi = ch;
      renderHanziWords('hz-word-list', ch);
      document.getElementById('hz-char-big').textContent = ch.char;
      document.getElementById('hz-pinyin').textContent = Array.isArray(ch.pinyin) ? ch.pinyin.join(' / ') : (ch.pinyin || '');
      document.getElementById('hz-meta').textContent = `部首：${ch.radical || '--'} · 共 ${(ch.strokes || []).length} 画`;
      document.getElementById('hz-def').textContent = ch.definition || '点击左侧「重播笔顺」或任意步骤格查看规范笔顺。';
      const strokes = ch.strokes || [];
      const grid = document.getElementById('hz-step-grid');
      grid.innerHTML = strokes.map((_, idx) => {
        const paths = strokes.slice(0, idx + 1).map((d, j) => `<path d="${d}" fill="${j === idx ? '#dc502c' : '#1b3d33'}" />`).join('');
        return `<div class="step-cell" data-step="${idx}"><svg viewBox="0 0 1024 1024" width="68" height="68"><g transform="translate(0, 900) scale(1, -1)">${paths}</g></svg><span>第 ${idx + 1} 笔</span></div>`;
      }).join('');
      grid.querySelectorAll('.step-cell').forEach((cell) => cell.addEventListener('click', () => playHanziStrokes(Number(cell.dataset.step))));
      playHanziStrokes(0);
    }

    function playHanziStrokes(startIdx = 0) {
      if (!currentHanzi) return;
      clearInterval(strokeAnimTimer);
      const strokes = currentHanzi.strokes || [];
      const ghost = document.getElementById('hz-ghost-group');
      const drawn = document.getElementById('hz-drawn-group');
      ghost.setAttribute('transform', 'translate(0, 900) scale(1, -1)');
      drawn.setAttribute('transform', 'translate(0, 900) scale(1, -1)');
      ghost.innerHTML = strokes.map((d) => `<path d="${d}" fill="#e2ece5" />`).join('');
      let step = startIdx;
      const renderStep = () => {
        document.getElementById('hz-stroke-counter').textContent = `第 ${Math.min(step + 1, strokes.length)} / ${strokes.length} 笔`;
        drawn.innerHTML = strokes.slice(0, step + 1).map((d, i) => `<path d="${d}" fill="${i === step ? '#dc502c' : '#14352d'}" />`).join('');
      };
      renderStep();
      strokeAnimTimer = setInterval(() => {
        step += 1;
        if (step >= strokes.length) { clearInterval(strokeAnimTimer); return; }
        renderStep();
      }, 640);
    }

    document.getElementById('btn-hz-search').addEventListener('click', () => lookupHanzi(document.getElementById('hz-input').value));
    document.getElementById('hz-input').addEventListener('keydown', (e) => { if (e.key === 'Enter') lookupHanzi(e.target.value); });
    document.getElementById('btn-hz-replay').addEventListener('click', () => playHanziStrokes(0));
    document.getElementById('hz-mizige').addEventListener('click', () => playHanziStrokes(0));

    const micBtn = document.getElementById('btn-hz-mic');
    function encodeWavBase64(chunks, sampleRate) {
      const total = chunks.reduce((s, c) => s + c.length, 0);
      const buf = new ArrayBuffer(44 + total * 2);
      const v = new DataView(buf);
      const ws = (off, s) => { for (let i = 0; i < s.length; i++) v.setUint8(off + i, s.charCodeAt(i)); };
      ws(0, 'RIFF'); v.setUint32(4, 36 + total * 2, true); ws(8, 'WAVE'); ws(12, 'fmt ');
      v.setUint32(16, 16, true); v.setUint16(20, 1, true); v.setUint16(22, 1, true);
      v.setUint32(24, sampleRate, true); v.setUint32(28, sampleRate * 2, true);
      v.setUint16(32, 2, true); v.setUint16(34, 16, true); ws(36, 'data'); v.setUint32(40, total * 2, true);
      let off = 44;
      chunks.forEach((c) => { for (let i = 0; i < c.length; i++) { const s = Math.max(-1, Math.min(1, c[i])); v.setInt16(off, s < 0 ? s * 0x8000 : s * 0x7fff, true); off += 2; } });
      let bin = '';
      const bytes = new Uint8Array(buf);
      for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
      return btoa(bin);
    }

    const micController = createHoldToTalkController({
      getUserMedia:
        navigator.mediaDevices && typeof navigator.mediaDevices.getUserMedia === 'function'
          ? (constraints) => navigator.mediaDevices.getUserMedia(constraints)
          : null,
      createAudioContext: (opts) => new (window.AudioContext || window.webkitAudioContext)(opts),
      encodeWavBase64,
      onUnsupported: () => {
        toast('当前 WebView 安全上下文暂未暴露麦克风接口，可直接输入汉字查询');
      },
      onRecordingStateChange: (recording) => {
        micBtn.classList.toggle('recording', recording);
        micBtn.innerHTML = recording
          ? `${ico('mic', 'ico-sm')}<span>正在听…松开发送</span>`
          : `${ico('mic', 'ico-sm')}<span>按住说话</span>`;
      },
      onRecognizeAudio: async (wavB64) => {
        toast('正在识别语音…');
        const res = await api('/api/v1/hanzi/ask', { method: 'POST', body: JSON.stringify({ audioBase64: wavB64 }) });
        if (!res.ok) { toast(res.error || '语音识别未就绪'); return; }
        if (res.transcript) document.getElementById('hz-input').value = res.transcript;
        applyHanziResult(res);
      },
      onError: (err) => {
        const name = err?.name || '';
        if (name === 'NotFoundError' || name === 'DevicesNotFoundError') {
          toast('未检测到可用麦克风（可直接输入文字查字）');
        } else if (name === 'NotAllowedError' || name === 'PermissionDeniedError') {
          toast('麦克风权限未授予，请在系统设置 → 隐私与安全性 → 麦克风中允许小芽学习桌面');
        } else {
          toast(`语音查字失败（${name || '未知错误'}），可直接输入汉字查询`);
        }
      },
    });

    micBtn.addEventListener('pointerdown', (e) => {
      if (e.button !== 0 && e.pointerType === 'mouse') return;
      micController.startPress();
    });
    micBtn.addEventListener('pointerup', () => micController.endPress({ cancel: false }));
    micBtn.addEventListener('pointercancel', () => micController.cancel());
    micBtn.addEventListener('pointerleave', () => {
      if (micController.hasActivePress()) micController.endPress({ cancel: false });
    });
    document.addEventListener('visibilitychange', () => {
      if (document.hidden && micController.hasActivePress()) {
        micController.cancel();
      }
    });

    // =========================================================================
    // SCREEN 5: ARCHIVE & OVERVIEW
    // =========================================================================
    async function loadOverview() {
      try {
        overview = await api('/api/v1/overview');
        if (overview.quotes && overview.quotes.length) {
          const q = overview.quotes[quoteIndex % overview.quotes.length];
          document.getElementById('home-quote-tag').textContent = q.tag || '来自家长的悄悄话';
          document.getElementById('home-quote-text').textContent = q.text;
        }
        renderArchive();
      } catch (_) {}
    }

    function renderArchive() {
      const w = (overview && overview.week) || {};
      const t = (overview && overview.today) || {};
      const life = (overview && overview.lifetime) || {};
      const pet = (overview && overview.pet) || {};
      const oSum = (orchardSnapshot && orchardSnapshot.summary) || (overview && overview.orchardSummary) || {};

      const streak = Number(w.streakDays || t.streakDays || 0);
      const activeDays = Number(w.activeDays || 0);
      const weekFocusMin = Math.round(Number(w.totalFocusMs || 0) / 60000);
      const totalEnergy = Math.max(Number(oSum.totalEnergy || 0), Number(pet.totalEnergy || 0));
      const totalSessions = Number(life.totalSessions || 0);
      const totalFocusMin = Number(life.totalFocusMinutes || weekFocusMin);
      const picked = Number(oSum.totalPickedFruits || 0);
      const speciesCnt = Number(oSum.unlockedSpeciesCount || 1);
      const hasStudy = Number((vocabSummary && vocabSummary.learnedWords) || 0) > 0
        || Number((studySummary && studySummary.masteredCount) || 0) > 0
        || Number((studySummary && studySummary.growingCount) || 0) > 0;

      const pillEl = document.getElementById('arch-streak-pill');
      if (pillEl) pillEl.textContent = streak > 0 ? `已经连续打卡 ${streak} 天啦` : '今天一起来点亮第一朵小花吧';
      const titleEl = document.getElementById('arch-streak-title');
      if (titleEl) titleEl.textContent = streak > 0 ? `连续坚持 ${streak} 天啦！` : '新的一周开始啦！';
      const descEl = document.getElementById('arch-streak-desc');
      if (descEl) descEl.textContent = activeDays > 0 ? '每天安静学习一点点，小森林就会悄悄长大哦' : '完成今天的第一轮学习，点亮你的第一朵小花吧';
      const mfEl = document.getElementById('arch-mini-focus');
      if (mfEl) mfEl.textContent = `${weekFocusMin} 分`;
      const mdEl = document.getElementById('arch-mini-days');
      if (mdEl) mdEl.textContent = `${activeDays} / 7 天`;
      const meEl = document.getElementById('arch-mini-energy');
      if (meEl) meEl.textContent = `${totalEnergy} 颗`;

      // Mon..Sun Blooming Flower Sticker Book
      const DOW = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
      const todayKey = t.dayKey || new Date().toISOString().slice(0, 10);
      const days = Array.isArray(w.days) && w.days.length === 7
        ? w.days
        : DOW.map((lbl, idx) => ({ dayKey: '', label: lbl, rounds: 0, focusMs: 0 }));
      const rowEl = document.getElementById('arch-sticker-row');
      if (rowEl) {
        rowEl.innerHTML = days.slice(0, 7).map((d, i) => {
          const isDone = Number(d.rounds || 0) > 0;
          const isToday = d.dayKey && d.dayKey === todayKey;
          const isPast = d.dayKey && d.dayKey < todayKey;
          const cls = isDone ? 'done' : (isToday ? 'today' : '');
          const kind = isDone ? 'flower' : (isToday ? 'today' : (isPast ? 'rest' : 'future'));
          const mins = Math.round(Number(d.focusMs || 0) / 60000);
          const foot = isDone ? (mins > 0 ? `${mins} 分` : '已打卡') : (isToday ? '今天加油' : (isPast ? '休息日' : '待点亮'));
          return `
            <div class="fp-day ${cls}">
              <span class="dow">${DOW[i]}</span>
              ${stickerSvg(kind)}
              <span class="mins">${foot}</span>
            </div>
          `;
        }).join('');
      }

      // 8 Child Milestones (1:1 Android GrowthArchiveView)
      const milestones = [
        { icon: 'sprout', title: '初露新芽', desc: '完成第 1 次安静专注', bg: '#dff4e8', fg: '#0b875b', unlocked: totalSessions >= 1 || totalEnergy >= 1, cur: Math.min(1, totalSessions), target: 1, unit: '次' },
        { icon: 'star', title: '连学 3 天小达人', desc: '连续 3 天给小树浇能量', bg: '#fef3d6', fg: '#d97706', unlocked: streak >= 3, cur: Math.min(3, streak), target: 3, unit: '天' },
        { icon: 'fruit', title: '第一颗熟果', desc: '亲手摘下树上的成熟果子', bg: '#fde8e8', fg: '#e05246', unlocked: picked >= 1, cur: Math.min(1, picked), target: 1, unit: '颗' },
        { icon: 'forest', title: '小森林园丁', desc: '种出 2 种不同的果树', bg: '#e0f2fe', fg: '#0284c7', unlocked: speciesCnt >= 2, cur: Math.min(2, speciesCnt), target: 2, unit: '种' },
        { icon: 'book', title: '字词小能手', desc: '完成英语跟读或语文听写', bg: '#ede9fe', fg: '#7c3aed', unlocked: hasStudy, cur: hasStudy ? 1 : 0, target: 1, unit: '次' },
        { icon: 'sun', title: '一周满花奖', desc: '单周点亮 7 朵成长小花', bg: '#fef3c7', fg: '#d97706', unlocked: activeDays >= 7, cur: Math.min(7, activeDays), target: 7, unit: '天' },
        { icon: 'basket', title: '果篮满满', desc: '累计亲手采摘 10 颗果子', bg: '#fee2e2', fg: '#dc2626', unlocked: picked >= 10, cur: Math.min(10, picked), target: 10, unit: '颗' },
        { icon: 'bolt', title: '专注小达人', desc: '累计安静专注达到 300 分钟', bg: '#dcfce7', fg: '#15803d', unlocked: totalFocusMin >= 300, cur: Math.min(300, totalFocusMin), target: 300, unit: '分' },
      ];
      const litCnt = milestones.filter((x) => x.unlocked).length;
      const sumEl = document.getElementById('arch-badge-summary');
      if (sumEl) sumEl.textContent = `已点亮 ${litCnt} / ${milestones.length} 枚 · 详细周报与记录已同步至家长端`;
      const gridEl = document.getElementById('arch-badge-grid');
      if (gridEl) {
        gridEl.innerHTML = milestones.map((ms) => {
          const pct = Math.max(5, Math.min(100, Math.round((ms.cur / Math.max(1, ms.target)) * 100)));
          const footer = ms.unlocked
            ? `<span class="fp-badge-lit">已点亮</span>`
            : `<div class="fp-prog-row"><div class="fp-prog-track"><div class="fp-prog-fill" style="width:${pct}%;"></div></div><span class="fp-prog-txt">${ms.cur}/${ms.target} ${ms.unit}</span></div>`;
          return `
            <div class="fp-badge-card${ms.unlocked ? '' : ' locked'}">
              <div class="fp-badge-ico" style="background:${ms.unlocked ? ms.bg : 'rgba(22,56,48,0.07)'};">${badgeSvg(ms.icon, ms.fg, ms.unlocked)}</div>
              <div class="fp-badge-body">
                <div class="fp-badge-t">${esc(ms.title)}</div>
                <div class="fp-badge-d">${esc(ms.desc)}</div>
                ${footer}
              </div>
            </div>
          `;
        }).join('');
      }

      if (archTab === 'forest') renderForestPanel();
    }

    // =========================================================================
    // HEARTBEAT & REAL-TIME SSE COMMAND EXECUTOR (Including vocab_quiz!)
    // =========================================================================
    const processedCmds = new Set();

    async function executeCommand(cmd) {
      if (!cmd || processedCmds.has(cmd.id)) return;
      processedCmds.add(cmd.id);
      const p = cmd.payload || {};
      if (cmd.type === 'start') {
        startFocusSession(p.minutes || 20, p.goal || '家长发起的专注');
      } else if (cmd.type === 'state') {
        if (session) setFocusState(p.state, true);
      } else if (cmd.type === 'extend') {
        if (session && p.sessionId === session.id && p.expectedTargetMs === session.targetMs &&
            Number.isSafeInteger(p.targetMs) && p.targetMs > session.targetMs) {
          session.targetMs = p.targetMs;
        }
      } else if (cmd.type === 'finish') {
        if (session) await finishFocusSession();
      } else if (cmd.type === 'reset') {
        if (session) cancelFocusSession();
      } else if (cmd.type === 'quote' && p.text) {
        document.getElementById('home-quote-tag').textContent = p.tag || '来自家长的悄悄话';
        document.getElementById('home-quote-text').textContent = p.text;
        toast(`收到悄悄话：${p.text}`);
      } else if (cmd.type === 'hanzi' && p.query) {
        navigate('HANZI');
        openStudySubTab('hanzi');
        document.getElementById('hz-input').value = p.query;
        lookupHanzi(p.query);
      } else if (cmd.type === 'vocab_quiz') {
        navigate('HANZI');
        openStudySubTab('vocab');
        await startVocabQueue(p.mode || 'quiz', {
          count: p.count || 10,
          scope: p.scope || 'book',
          wordIds: Array.isArray(p.wordIds) ? p.wordIds : [],
        });
      }
      await api(`/api/v1/device/commands/${cmd.id}/ack`, { method: 'POST', body: '{}' }).catch(() => {});
      sendHeartbeat();
    }

    async function sendHeartbeat() {
      const now = Date.now();
      let remainingMs = 0, elapsedMs = 0, targetMs = selectedMinutes * 60000, goal = selectedGoal, state = 0;
      if (session) {
        elapsedMs = session.totals[0] + session.totals[1] + session.totals[2] + (now - session.stateChangedAt);
        remainingMs = session.targetMs - elapsedMs;
        targetMs = session.targetMs; goal = session.goal; state = session.state;
      }
      try {
        const res = await api('/api/v1/device/heartbeat', {
          method: 'POST',
          body: JSON.stringify({ page: currentScreen, running: !!session, state, elapsedMs, remainingMs, targetMs,
            sessionId: session?.id || '', plannedMs: session?.plannedMs || 0, goal, client: 'web-speaker-1280x800' }),
        });
        if (!res.ok) throw new Error('heartbeat');
        flushPendingFocus();
        document.getElementById('dock-lan-pill').classList.remove('offline');
        document.getElementById('dock-lan-text').textContent = '已连';
        if (res && Array.isArray(res.commands)) {
          for (const c of res.commands) await executeCommand(c);
        }
        if (res && res.sleepConfig) applySleepSync(res.sleepConfig, res.sleepState);
      } catch (_) {
        document.getElementById('dock-lan-pill').classList.add('offline');
        document.getElementById('dock-lan-text').textContent = pendingFocus.size ? '待同步' : '重连中';
      }
    }

    async function connectEvents() {
      if (sseReconnectTimer) { clearTimeout(sseReconnectTimer); sseReconnectTimer = null; }
      if (sseAbortController) { try { sseAbortController.abort(); } catch (_) {} }
      const controller = new AbortController();
      sseAbortController = controller;
      try {
        const headers = { Accept: 'text/event-stream' };
        const tok = getAuthToken();
        if (tok) headers['X-Auth-Token'] = tok;
        const resp = await fetch(resolveApiUrl('/api/v1/events'), { headers, cache: 'no-store', signal: controller.signal });
        if (!resp.ok) throw new Error('sse');
        const reader = resp.body.getReader();
        const decoder = new TextDecoder();
        let buf = '';
        while (true) {
          const { done, value } = await reader.read();
          if (done) break;
          buf += decoder.decode(value, { stream: true });
          let idx;
          while ((idx = buf.indexOf('\n\n')) >= 0) {
            const frame = buf.slice(0, idx);
            buf = buf.slice(idx + 2);
            if (!frame.startsWith('data: ')) continue;
            const ev = JSON.parse(frame.slice(6));
            if (Array.isArray(ev.commands)) {
              for (const c of ev.commands) await executeCommand(c);
            }
            if (ev.homeworkUpdated) loadHomework();
            if (ev.studyUpdated || ev.dictationReviewed || ev.dictationCompleted) loadStudySummary();
            if (ev.vocabUpdated || ev.vocabConfig) loadVocabSummary();
            if (ev.ritualConfig) {
              registry.setConfig(ev.ritualConfig);
              policyConfig = Object.assign({}, policyConfig, ev.ritualConfig);
              renderHomework();
              renderQueuedGift();
              playNextGift();
            }
            if (Array.isArray(ev.pendingRewards)) queuePendingGifts(ev.pendingRewards);
            if (ev.homeworkApproved) handleApprovedHomework(ev.homeworkApproved);
            if (ev.homeworkRejected && ev.homeworkRejected.item) {
              loadHomework();
              toast(`家长提示：${ev.homeworkRejected.note || '再仔细检查一下哦'}`);
            }
            if (ev.sleepConfig) applySleepSync(ev.sleepConfig, ev.sleepState);
            if (ev.orchardUpdated) loadOrchard();
            if (ev.starsUpdated) loadStars();
            if (typeof ev.starBalance === 'number') {
              starsState.balance = ev.starBalance;
              renderForestStarBar();
              renderReviewStars();
            }
          }
        }
      } catch (_) {}
      if (sseAbortController === controller) {
        sseReconnectTimer = setTimeout(connectEvents, 1500);
      }
    }

    // =========================================================================
    // BEDTIME SLEEP SCREEN-OFF CURTAIN (Gentle-Lock + 4s Peek + 5s Parent Hold)
    // =========================================================================
    let sleepConfig = null;
    let sleepActive = false;
    let sleepPeekTimer = null;
    let sleepHoldTimer = null;
    let preSleepHintShownKey = '';
    const sleepCurtainEl = document.getElementById('sleep-curtain');

    function parseHHMM(s, fb) {
      const m = String(s || fb).match(/^(\d{2}):(\d{2})$/);
      return m ? (Number(m[1]) * 60 + Number(m[2])) : 0;
    }

    function evalLocalSleep(cfg) {
      const now = new Date();
      const nowMs = now.getTime();
      if (Number(cfg?.manualSleepUntilMs || 0) > nowMs) {
        const wake = new Date(Number(cfg.manualSleepUntilMs));
        const wakeLabel = `${String(wake.getHours()).padStart(2, '0')}:${String(wake.getMinutes()).padStart(2, '0')}`;
        return { isSleeping: true, isPreHint: false, wakeLabel };
      }
      if (!cfg || !cfg.enabled) return { isSleeping: false, isPreHint: false, wakeLabel: '07:00' };
      const nowMin = now.getHours() * 60 + now.getMinutes();
      const wd = now.getDay(); // 0=Sun..6=Sat
      const isWeekend = (wd === 0 || wd === 6);
      const prevWd = (wd + 6) % 7;
      const prevIsWe = (prevWd === 0 || prevWd === 6);
      const nextWd = (wd + 1) % 7;
      const nextIsWe = (nextWd === 0 || nextWd === 6);

      const todaySleepS = isWeekend ? (cfg.weekendSleep || '22:00') : (cfg.weekdaySleep || '21:30');
      const todayWakeS = isWeekend ? (cfg.weekendWake || '07:30') : (cfg.weekdayWake || '07:00');
      const prevSleepS = prevIsWe ? (cfg.weekendSleep || '22:00') : (cfg.weekdaySleep || '21:30');
      const nextWakeS = nextIsWe ? (cfg.weekendWake || '07:30') : (cfg.weekdayWake || '07:00');

      const tSleep = parseHHMM(todaySleepS, '21:30');
      const tWake = parseHHMM(todayWakeS, '07:00');
      const pSleep = parseHHMM(prevSleepS, '21:30');

      let inWindow = false;
      let wakeLabel = todayWakeS;
      if (pSleep > tWake && nowMin < tWake) { inWindow = true; wakeLabel = todayWakeS; }
      else if (tSleep < tWake && nowMin >= tSleep && nowMin < tWake) { inWindow = true; wakeLabel = todayWakeS; }
      else if (tSleep > tWake && nowMin >= tSleep) { inWindow = true; wakeLabel = nextWakeS; }

      const tempWakeOk = Number(cfg.tempWakeUntilMs || 0) > nowMs;
      const deferFocus = cfg.deferIfFocusing !== false && !!session;
      const hintMin = Number(cfg.preSleepHintMin != null ? cfg.preSleepHintMin : 5);
      const diff = tSleep - nowMin;
      const isPreHint = !inWindow && hintMin > 0 && diff > 0 && diff <= hintMin;

      return {
        isSleeping: inWindow && !tempWakeOk && !deferFocus,
        isPreHint,
        minutesUntilSleep: diff,
        wakeLabel,
      };
    }

    function applySleepSync(cfg) {
      sleepConfig = cfg || null;
      refreshSleepCurtain();
    }

    function refreshSleepCurtain() {
      const st = evalLocalSleep(sleepConfig);
      const now = new Date();
      document.getElementById('sleep-peek-clock').textContent =
        `${String(now.getHours()).padStart(2, '0')}:${String(now.getMinutes()).padStart(2, '0')}`;
      document.getElementById('sleep-peek-msg').textContent = `小芽睡着啦，${st.wakeLabel} 见`;

      if (st.isPreHint) {
        const key = `${now.toDateString()}_${st.minutesUntilSleep}`;
        if (preSleepHintShownKey !== key) {
          preSleepHintShownKey = key;
          toast(`还有 ${st.minutesUntilSleep} 分钟小芽就要睡觉啦，快收拾书桌吧`);
        }
      }

      if (st.isSleeping !== sleepActive) {
        sleepActive = st.isSleeping;
        sleepCurtainEl.classList.toggle('active', sleepActive);
        if (sleepActive) {
          stopAudio();
          stopVisionCapture();
          clearVocabTimers();
          clearDictTimers();
          if (!session && currentScreen !== 'SETUP') navigate('SETUP');
        } else {
          sleepCurtainEl.classList.remove('peeking');
          clearTimeout(sleepPeekTimer);
        }
      }
    }

    sleepCurtainEl.addEventListener('pointerdown', () => {
      if (!sleepActive) return;
      sleepCurtainEl.classList.add('peeking');
      clearTimeout(sleepPeekTimer);
      sleepPeekTimer = setTimeout(() => sleepCurtainEl.classList.remove('peeking'), 4000);
      clearTimeout(sleepHoldTimer);
      sleepHoldTimer = setTimeout(async () => {
        try {
          const res = await api('/api/v1/sleep/temp-wake', { method: 'POST', body: JSON.stringify({ minutes: 15 }) });
          if (res.sleepConfig) applySleepSync(res.sleepConfig);
          toast('家长长按解锁：已临时唤醒 15 分钟');
        } catch (_) {}
      }, 5000);
    });
    const clearSleepHold = () => { clearTimeout(sleepHoldTimer); };
    sleepCurtainEl.addEventListener('pointerup', clearSleepHold);
    sleepCurtainEl.addEventListener('pointerleave', clearSleepHold);
    sleepCurtainEl.addEventListener('pointercancel', clearSleepHold);

    setInterval(refreshSleepCurtain, 2000);

    let reportedDesktopActivity = null;
    let desktopActivityInFlight = false;
    async function publishDesktopActivity() {
      const active = session !== null;
      if (desktopActivityInFlight || reportedDesktopActivity === active) return;
      desktopActivityInFlight = true;
      try {
        await callBridge('app.setDesktopActivity', { active });
        reportedDesktopActivity = active;
      } catch {
        // Retry on lifecycle resume or the next desktop status update.
      } finally {
        desktopActivityInFlight = false;
      }
      if (reportedDesktopActivity === active && active !== (session !== null)) {
        publishDesktopActivity();
      }
    }

    let lastPublishedSummaryKey = '';
    function publishXiaoyaSummary() {
      try {
        const now = Date.now();
        let summary;
        if (session) {
          const totalElapsed = Math.max(0, now - session.startedAtMs);
          const remainingMs = Math.max(0, (session.plannedMs || 0) - totalElapsed);
          const stateLabel = session.state === 0 ? '专注中' : session.state === 1 ? '走神提醒' : '休息中';
          summary = {
            title: session.goal || selectedGoal || '小米成长',
            subtitle: `${stateLabel} · 计划 ${Math.round((session.plannedMs || 0) / 60000)} 分钟`,
            badge: stateLabel,
            tone: session.state === 0 ? 'accent' : session.state === 1 ? 'warning' : 'neutral',
            clockAnchor: session.state === 0 && remainingMs > 0
              ? { mode: 'countdown', targetEpochMs: now + remainingMs, label: '剩余' }
              : undefined,
          };
        } else {
          const totalHw = Array.isArray(homeworkItems) ? homeworkItems.length : 0;
          const doneHw = Array.isArray(homeworkItems)
            ? homeworkItems.filter((h) => h.status === 'done' || h.status === 'approved').length
            : 0;
          const stageLabel = document.getElementById('home-tree-lv')?.textContent || 'Lv.1';
          const isOffline = document.getElementById('dock-lan-pill')?.classList.contains('offline');
          const subtitle = totalHw > 0
            ? `今日作业 ${doneHw}/${totalHw} · ${selectedGoal}`
            : `小芽 ${stageLabel} · 准备开始 ${selectedMinutes} 分钟专注`;
          summary = {
            title: '小米成长',
            subtitle,
            badge: isOffline ? (pendingFocus.size ? '待同步' : '离线') : '已连',
            tone: isOffline ? 'warning' : (totalHw > 0 && doneHw === totalHw ? 'success' : 'neutral'),
            progress: totalHw > 0 ? { current: doneHw, total: totalHw } : undefined,
          };
        }
        const key = JSON.stringify({
          t: summary.title,
          sub: summary.subtitle,
          b: summary.badge,
          tn: summary.tone,
          p: summary.progress || null,
          a: summary.clockAnchor?.mode || '',
        });
        if (key === lastPublishedSummaryKey) return;
        lastPublishedSummaryKey = key;
        callBridge('app.publishSummary', { summary }).catch(() => {});
      } catch (_) {}
    }

    function restartServerConnections() {
      loadHomework();
      loadOverview();
      loadOrchard();
      loadStars();
      loadVocabSummary();
      loadStudySummary();
      sendHeartbeat();
      connectEvents();
      setTimeout(publishXiaoyaSummary, 300);
    }

    async function hydrateXiaoyaStorage() {
      try {
        const res = await callBridge('app.getDocument', {});
        if (typeof res?.revision === 'number') {
          xiaoyaDocRevision = res.revision;
        }
        const doc = res?.document;
        if (doc && typeof doc === 'object') {
          if (typeof doc.serverBaseUrl === 'string' && doc.serverBaseUrl.trim()) {
            serverBaseUrl = normalizeServerUrl(doc.serverBaseUrl);
          }
          if (typeof doc.authToken === 'string') {
            authTokenCache = doc.authToken;
          }
          if (typeof doc.soundEnabled === 'boolean') {
            soundEnabled = doc.soundEnabled;
            registry.sfx.setMuted(!soundEnabled);
            if (archOrchardRenderer) archOrchardRenderer.setSoundEnabled(soundEnabled);
            syncSoundToggleButton();
          }
          const items = doc.pendingFocus;
          if (Array.isArray(items)) {
            for (const entry of items) {
              if (entry?.payload?.id && !pendingFocus.has(entry.payload.id)) {
                pendingFocus.set(entry.payload.id, entry);
              }
            }
          }
          if (doc.dabingSync && typeof doc.dabingSync === 'object') {
            const ds = doc.dabingSync;
            dabingSyncState = {
              scarfId: typeof ds.scarfId === 'string' && ds.scarfId.trim() ? ds.scarfId.trim() : 'classic',
              unlockedScarves: Array.isArray(ds.unlockedScarves) && ds.unlockedScarves.length > 0
                ? Array.from(new Set(ds.unlockedScarves.filter((s) => typeof s === 'string' && s.trim()))).sort()
                : ['classic'],
              completedSessionsCount: Math.max(0, Math.floor(Number(ds.completedSessionsCount) || 0)),
            };
          }
        }
      } catch (_) {}
    }

    onHostLifecycleEvent((ev) => {
      if (ev?.type === 'lifecycle.willClose' || ev?.type === 'lifecycle.suspend') {
        micController.cancel();
        persistXiaoyaDocument();
        publishXiaoyaSummary();
      } else if (ev?.type === 'lifecycle.resume' || ev?.type === 'lifecycle.displayModeChanged') {
        fitStage();
        publishDesktopActivity();
        if (ev?.type === 'lifecycle.resume') sendHeartbeat();
      }
    });

    // Boot
    (async () => {
      await callBridge('app.ready', { sdkVersion: '2.0.0' }).catch(() => {});
      await hydrateXiaoyaStorage();
      publishDesktopActivity();
      fitStage();
      restartServerConnections();
      setInterval(sendHeartbeat, 4000);
      setInterval(() => {
        publishXiaoyaSummary();
        publishDesktopActivity();
      }, 3000);
    })();
