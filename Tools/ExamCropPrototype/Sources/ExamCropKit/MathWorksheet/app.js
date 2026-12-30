'use strict';
(() => {
  const $ = id => document.getElementById(id);
  const bridge = window.webkit.messageHandlers.worksheet;
  const hasLibrary = $('picker').hasAttribute('data-library');
  const day = 86400000;
  const escape = v => String(v ?? '').replace(/[&<>"']/g,
    ch => ({'&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;'}[ch]));
  const distinct = values => [...new Set(values.filter(Boolean))];
  const status = m => m.studyStatus || (m.mastery >= 3 ? '已掌握' : m.mastery >= 1 ? '待巩固' : '待复习');
  const dimensions = {subject:'科目',time:'时间', source:'来源', grade:'年级', term:'册次', topic:'单元', status:'掌握程度', reason:'错因'};
  const panels = {time:['time'], source:['source'], grade:['grade','term'], topic:['topic'], status:['status','reason']};
  const fixed = {
    time:['7天内','30天内','本学期'], grade:['一年级','二年级','三年级','四年级','五年级','六年级'],
    term:['上册','下册'], status:['待复习','待巩固','已掌握']
  };
  let source, filters, visible, checked, menu, batchOrder, selectedBatch, weakPresets = [];
  const defaults = {showQ:true, showA:false, answerPos:'end', gap:'少间距', cols:'双栏', image:'转文字', size:'标准'};
  const choices = [
    ['content','显示内容',{showQ:'题目',showA:'答案'}],
    ['answerPos','答案位置',{end:'统一放到最后',after:'跟在题目后'}],
    ['gap','题目间距',['无间距','少间距','大间距']],
    ['cols','排列方式',['双栏','单栏']],
    ['image','图片内容',['转文字','保持图片']],
    ['size','字号大小',['标准','大号']]
  ];
  let opts = {...defaults}, items = [], version = 0, ready = false, name, summary, imagePreference;
  let heights = new Map(), figureEdits = new Map();
  const undoStack = [], redoStack = [];
  let zoom = 1, manualZoom = false, dragIndex = null, resize = null, timer;
  let selectedFigure = null, figureGesture = null, pendingFigures = null;

  // Question text and image data are immutable. History holds references and layout values only.
  function snapshot(label) {
    return {label, items:items.slice(), opts:{...opts}, heights:new Map(heights), figures:new Map(figureEdits), selectedFigure};
  }
  function historyControls() {
    for (const [id,stack,verb,shortcut] of [['undo',undoStack,'撤销','⌘Z'],['redo',redoStack,'重做','⇧⌘Z']]) {
      $(id).disabled = !stack.length;
      $(id).title = verb + (stack.at(-1)?.label || '') + '  ' + shortcut;
    }
  }
  function remember(label) {
    undoStack.push(snapshot(label));
    if (undoStack.length > 60) undoStack.shift();
    redoStack.length = 0;
    historyControls();
  }
  function clearDraft() {
    undoStack.length = redoStack.length = 0;
    heights.clear();
    figureEdits.clear();
    selectedFigure = figureGesture = null;
    $('figureBox').hidden = $('figureBar').hidden = true;
    historyControls();
  }
  function saveOptions() {
    imagePreference = opts.image;
    bridge.postMessage({action:'prefs',json:JSON.stringify(opts)});
  }
  function historyStep(redo = false) {
    if ($('preview').hidden || !$('busy').hidden || resize || figureGesture || dragIndex != null) return;
    const prior = (redo ? redoStack : undoStack).pop();
    if (!prior) return;
    (redo ? undoStack : redoStack).push(snapshot(prior.label));
    const changed = Object.keys(defaults).some(k => opts[k] !== prior.opts[k]);
    items = prior.items;
    opts = prior.opts;
    heights = prior.heights;
    figureEdits = prior.figures;
    selectedFigure = prior.selectedFigure;
    if (changed) saveOptions();
    historyControls();
    refresh();
  }
  $('undo').onclick = () => historyStep();
  $('redo').onclick = () => historyStep(true);

  function toast(text) {
    clearTimeout(timer);
    $('toast').textContent = text;
    $('toast').hidden = !text;
    timer = setTimeout(() => { $('toast').hidden = true; }, 3700);
  }
  function finish(message) {
    $('busy').hidden = true;
    $('picker').inert = $('preview').inert = false;
    if (pendingFigures) {
      const {rows,complete} = pendingFigures;
      pendingFigures = null;
      if (!rows) return toast(message || '已停止读取题图，已保留选题');
      const byID = new Map(rows.map(row => [row.id,row]));
      for (const item of source.items) {
        const row = byID.get(item.id);
        if (row && item.deferredFigures) Object.assign(item,row,{deferredFigures:false});
      }
      complete();
      return;
    }
    if (source.pending) {
      source.pending = false;
      source.error = message || '已停止读取，点「刷新题库」重试。';
      renderList();
      return;
    }
    toast(message);
  }
  function send(request) {
    if (!$('busy').hidden) return;
    $('busyMessage').textContent = request.action === 'library' ? '正在读取作业台题库和家庭错题…' :
      request.action === 'figures' ? '正在载入所选题目的配图…' :
      request.action === 'choose' ? '正在打开错题文件夹…' : '正在准备试卷…';
    $('cancelLibrary').hidden = !['library','figures'].includes(request.action);
    $('cancelLibrary').disabled = false;
    $('busy').hidden = false;
    $('picker').inert = $('preview').inert = true;
    bridge.postMessage(request);
  }
  function loadFigures(rows,complete) {
    const ids = rows.filter(m => m.deferredFigures).map(m => m.id);
    if (!ids.length) return complete();
    if (!$('busy').hidden) return;
    pendingFigures = {complete};
    send({action:'figures',ids:JSON.stringify(ids)});
  }
  function receiveFigures(rows) {
    if (pendingFigures && Array.isArray(rows)) pendingFigures.rows = rows;
  }
  $('cancelLibrary').onclick = () => {
    if (!(source.pending || pendingFigures) || $('busy').hidden) return;
    $('cancelLibrary').disabled = true;
    $('busyMessage').textContent = '正在取消…';
    bridge.postMessage({action:'cancelLibrary'});
  };

  // Synthetic examples only. A folder replaces these items in memory for this window.
  function demo() {
    const rows = [
      ['混合运算','计算下面各题，写出计算过程。\n① 72 ÷ 8 ＋ 36　　　② 90 － 6 × 7','① 45　② 48','运算顺序'],
      ['长度单位','一根彩带长 3 米，做一个蝴蝶结用去 45 厘米。做完 4 个后，还剩多少厘米？','300 － 45 × 4 ＝ 120（厘米）','单位换算'],
      ['两位数乘一位数','图书角有 4 层书架，每层放 26 本书。借出 18 本之后，还剩多少本书？','26 × 4 － 18 ＝ 86（本）','审题不清'],
      ['混合运算','在 ○ 里填上“＞”“＜”或“＝”。\n48 ÷ 6 ＋ 2 ○ 48 ÷（6 ＋ 2）','＞','运算顺序'],
      ['长方形的周长','一幅长方形画长 35 厘米，宽 24 厘米。用一根丝带沿画的四周围一圈，至少需要多长的丝带？','（35 ＋ 24）× 2 ＝ 118（厘米）','概念没懂'],
      ['两位数乘一位数','一盒铅笔有 12 支。学校买了 7 盒，平均分给 4 个小组，每组分到多少支？','12 × 7 ÷ 4 ＝ 21（支）','粗心算错'],
      ['长度单位','一条小路长 1 千米。已经铺好 680 米，还差多少米才能铺完？','1000 － 680 ＝ 320（米）','单位换算'],
      ['时间与计算','电影从下午 2 时 35 分开始，放映了 85 分钟。电影结束时是几时几分？','下午 4 时整。','时间换算'],
      ['长方形的周长','一个正方形花坛的周长是 48 米，它的边长是多少米？','48 ÷ 4 ＝ 12（米）','概念没懂'],
      ['时间与计算','公交车每隔 12 分钟发一班，早上 7 时发出第一班。第三班车几点发出？','早上 7 时 24 分。','审题不清']
    ];
    const examples = rows.map(([topic,question,answer,reason], i) => ({
      id:'demo-'+i, grade:'三年级', term:'上册', subject:'数学', topic, question, answer,
      createdAt:Date.now() - day * (2*i+1), source:i%3 === 2 ? '课堂练习' : '作业', book:'',
      pageNo:Math.floor(i/3)+1, questionNo:String(i%3+1), tags:[topic], reasons:[reason],
      mastery:[0,1,0,3][i%4], figures:[], myAnswer:''
    }));
    return {name:'演示题', items:examples, batches:[]};
  }

  function mostCommon(key) {
    const counts = new Map();
    for (const m of source.items) if (m[key]) counts.set(m[key], (counts.get(m[key]) || 0) + 1);
    return [...counts].sort((a,b) => b[1]-a[1])[0]?.[0] || '';
  }
  function load(data) {
    source = data;
    checked = new Set();
    const compareNumbers = new Intl.Collator('zh-Hans',{numeric:true}).compare;
    source.items.sort((a,b) => a.pageNo - b.pageNo || (source.library ?
      compareNumbers(a.questionNo,b.questionNo) : a.questionNo.localeCompare(b.questionNo)));
    $('bankTitle').textContent = data.library ? '选题组卷' : '数学错题本';
    $('source').textContent = (data.library ? '当前孩子' : data.name) + (data.pending ? '' : ' · 共 ' + data.items.length + ' 题') +
      (data.library ? ' · 只读' : ' · 本机只读');
    $('libraryNotice').hidden = !data.notice;
    $('libraryNotice').textContent = data.notice || '';
    $('library').hidden = !hasLibrary;
    $('library').textContent = data.library ? '刷新题库' : '返回题库';
    $('historyButton').hidden = !data.batches.length;
    opts.image = imagePreference ?? (data.library && data.items.some(m => m.hasQuestionFigure || m.figures.length) ? '保持图片' : defaults.image);
    resetFilters(!data.library);
  }
  function openLibrary() {
    if (!hasLibrary || !$('busy').hidden || !$('preview').hidden) return;
    load({library:true, pending:true, name:'家庭题库', items:[], batches:[]});
    send({action:'library'});
  }
  function resetFilters(initial = false, library = '') {
    if (source.library && !library) library = source.workbenchAvailable === false ? '家庭错题本' : '作业台题库';
    filters = {library, ...Object.fromEntries(Object.keys(dimensions).map(k => [k,'']))};
    if (initial) {
      filters.grade = mostCommon('grade');
      filters.term = mostCommon('term');
    }
    $('searchInput').value = '';
    openMenu('');
    refilter();
  }
  function matches(m, f) {
    if (f.library === '错题' && !m.isMistake) return false;
    if (f.library === '家庭错题本' && !m.libraries?.includes(f.library)) return false;
    if (f.library === '已选' && !checked.has(m.id)) return false;
    const now = new Date();
    const termStart = new Date(now.getFullYear() - (now.getMonth() === 0 ? 1 : 0),
      now.getMonth() === 0 || now.getMonth() >= 8 ? 8 : 1, 1);
    if (f.time && m.createdAt < (f.time === '本学期' ? +termStart : +now - day * parseInt(f.time))) return false;
    if (['subject','source','grade','term','topic'].some(k => f[k] && m[k] !== f[k])) return false;
    if (f.reason && !m.reasons.includes(f.reason)) return false;
    if (f.status && status(m) !== f.status) return false;
    const q = $('searchInput').value.trim().toLowerCase();
    return !q || [m.question, m.answer, m.myAnswer, m.tags.join(' '), m.topic, Paper.origin(m)]
      .join(' ').toLowerCase().includes(q);
  }
  function refilter() {
    selectedBatch = null;
    batchOrder = [];
    visible = source.items.filter(m => matches(m,filters));
    if (!source.library) checked = new Set(visible.map(m => m.id));
    renderFilters();
    renderList();
  }
  function renderOrigins() {
    const root = $('origins');
    root.hidden = !(source.library && source.items.length);
    if (root.hidden) return;
    const groups = [
      ['家庭错题本',source.items.filter(m => m.libraries?.includes('家庭错题本')).length],
      ['已选',checked.size]
    ];
    if (source.workbenchAvailable !== false) {
      groups.unshift(['作业台题库',source.items.length], ['错题',source.items.filter(m => m.isMistake).length]);
    }
    root.innerHTML = groups.map(([label,count]) =>
      `<button data-library="${label}" aria-pressed="${filters.library===label}">${label}<span>${count}</span></button>`
    ).join('') + '<small>当前 '+visible.length+' 题</small>';
  }
  function computeWeakPresets() {
    if (!source.library || !source.items.length) return [];
    const activeSubject = filters.subject || '';
    const groups = new Map();
    for (const m of source.items) {
      if (activeSubject && m.subject !== activeSubject) continue;
      if (!m.isMistake || status(m) === '已掌握') continue;
      const label = (m.kpName || m.topic || '').trim();
      if (!label) continue;
      const key = `${m.subject || ''}::${m.kpId || label}`;
      let g = groups.get(key);
      if (!g) {
        g = {key, subject:m.subject || '', kpId:m.kpId || '', label, mistakeIds:[], freshIds:[]};
        groups.set(key, g);
      }
      g.mistakeIds.push(m.id);
    }
    if (!groups.size) return [];
    for (const m of source.items) {
      if (m.isMistake || status(m) !== '未练习') continue;
      const label = (m.kpName || m.topic || '').trim();
      if (!label) continue;
      const key = `${m.subject || ''}::${m.kpId || label}`;
      const g = groups.get(key);
      if (g && g.freshIds.length < 3) g.freshIds.push(m.id);
    }
    return [...groups.values()]
      .sort((a,b) => b.mistakeIds.length - a.mistakeIds.length || b.freshIds.length - a.freshIds.length)
      .slice(0, 5);
  }
  function renderWeakPresets() {
    const root = $('weakPresets');
    if (!root) return;
    weakPresets = computeWeakPresets();
    root.hidden = !weakPresets.length;
    if (root.hidden) return;
    const multiSubject = distinct(weakPresets.map(w => w.subject)).length > 1;
    root.innerHTML = '<span class="weakLabel">按薄弱点一键组卷：</span>' + weakPresets.map((w, i) => {
      const title = (multiSubject && w.subject ? w.subject + '·' : '') + w.label;
      const meta = w.freshIds.length ? `${w.mistakeIds.length}错+${w.freshIds.length}新` : `${w.mistakeIds.length}错`;
      return `<button data-weak-index="${i}" title="一键选入该薄弱点未掌握错题及同考点新题">${escape(title)}<span>${meta}</span></button>`;
    }).join('');
  }
  function renderFilters() {
    renderOrigins();
    renderWeakPresets();
    const groups = source.library ? [['subject',['subject']], ...Object.entries(panels)] : Object.entries(panels);
    $('filters').innerHTML = groups.map(([key,fields]) => {
      const selected = fields.map(k => filters[k]).filter(Boolean).join(key === 'grade' ? '' : ' · ');
      const label = selected && selected.length <= 7 ? selected : dimensions[key];
      return `<button data-menu="${key}" aria-expanded="${menu===key}" class="${selected?'on':''}"
        title="${escape(selected || dimensions[key])}">${escape(label)}</button>`;
    }).join('');
    if (menu && menu !== 'history') renderMenu();
  }
  function openMenu(key) {
    menu = key;
    $('menu').hidden = !key;
    $('menu').classList.toggle('history', key === 'history');
    $('historyButton').setAttribute('aria-expanded', String(key === 'history'));
    if (key === 'history') {
      $('menu').innerHTML = '<h3>按历史题序重新组卷</h3><p class="muted">历史记录仅包含选题，按当前设置重新排版。</p>' +
        source.batches.map((b,i) => `<button class="batch" data-batch="${i}"><span>${new Date(b.at).toLocaleString('zh-CN',{hour12:false})}</span><small>${b.ids.length} 题　→</small></button>`).join('');
    }
    if (key) $('menu').scrollTop = 0;
    if (filters) renderFilters();
  }
  function renderMenu() {
    const fields = menu === 'subject' ? ['subject'] : panels[menu];
    $('menu').innerHTML = fields.map(k => {
      const otherFilters = {...filters, [k]:''};
      const counts = new Map((fixed[k] || []).map(value => [value,0]));
      let total = 0;
      for (const m of source.items) {
        const included = matches(m,otherFilters);
        if (included) total++;
        const values = k === 'reason' ? distinct(m.reasons) : [k === 'status' ? status(m) : m[k]];
        for (const value of values) if (value) counts.set(value,(counts.get(value) || 0) + Number(included));
      }
      const values = [...counts.keys()];
      return `<h3>${dimensions[k]}</h3><div class="tiles">`+['',...values].map(v => {
        const count = v ? counts.get(v) : total;
        return `<button class="${filters[k] === v ? 'on' : ''}" data-filter="${k}" data-value="${escape(v)}">
          ${escape(v || '全部')}<small>${count}</small></button>`;
      }).join('')+'</div>';
    }).join('') + '<div class="row"><span class="muted">符合条件 ' + visible.length + ' 题</span><button class="primary" id="done">确定</button></div>';
  }
  function renderList() {
    $('list').scrollTop = 0;
    if (source.library && !source.items.length) {
      const title = source.pending ? '正在读取题库' : source.error ? '暂时无法读取题库' : '当前孩子的题库暂无题目';
      const detail = source.error || (source.pending ? '' : '可以先打开本机错题文件夹组卷。');
      $('list').innerHTML = '<div class="empty"><h2>'+title+'</h2><p>'+escape(detail)+'</p>' +
        (source.pending ? '' : '<button id="demo">试用演示题</button>')+'</div>';
      selection();
      return;
    }
    $('list').innerHTML = visible.map((m,i) => `
      <article class="card${checked.has(m.id)?' selected':''}" data-row="${i}">
        <input type="checkbox" aria-label="选择第 ${i+1} 题" ${checked.has(m.id)?'checked':''}>
        <div class="content">
          <div class="metaLine">${source.library?'<b class="subject">'+escape(m.subject)+'</b>':''}<b>${escape(Paper.origin(m))}</b><span>${escape(m.topic)}</span>
            ${m.libraries?.length ? '<span class="libraryTag">'+escape(m.libraries.join(' · '))+'</span>' : ''}
            <span class="state ${m.mastery>=3?'done':m.mastery?'keep':''}">${escape(status(m))}</span></div>
          <div class="stemRow"><div class="stem">${escape(m.question)}</div>
            ${m.figures.length ? '<div class="figures">'+m.figures.map(src =>
              '<img alt="题图" draggable="false" src="'+escape(src)+'">').join('')+'</div>' : ''}</div>
          <div class="details">${m.reasons.length?'<span class="reason">'+escape(m.reasons.join('、'))+'</span>':''}
          ${m.missingFigure?'<span class="reason">题图不完整</span>':''}
          ${m.missingSolutionFigure?'<span class="reason">解答图不完整</span>':''}
          <span>${escape(m.tags.filter(t=>t!==m.topic).join(' · '))}</span>
          ${m.deferredFigures && m.hasQuestionFigure?'<button data-fetch>查看题图</button>':''}
          <button aria-expanded="false" data-answer>查看答案</button></div>
          <div class="solution" hidden>${escape(m.answer || (m.solutionFigures?.length ? '' : '（待补）'))}${
            (m.solutionFigures || []).map(src => '<img alt="解答图" draggable="false" src="'+escape(src)+'">').join('')}</div>
        </div>
      </article>`).join('') || (filters.library==='已选' && !checked.size ?
        '<div class="empty"><h2>还没有选题</h2><button id="resetSearch">去题库选题</button></div>' :
        '<div class="empty"><h2>没有符合条件的题目</h2><p>试试其他关键词，或清除当前筛选。</p><button id="resetSearch">清除筛选</button></div>');
    selection();
  }
  function selection() {
    const n = visible.reduce((acc,m)=>acc+Number(checked.has(m.id)),0);
    $('all').checked = n > 0 && n === visible.length;
    $('all').indeterminate = n > 0 && n < visible.length;
    $('all').disabled = !visible.length;
    $('allLabel').textContent = source.library ? '全选当前' : '全选';
    $('generate').disabled = !checked.size;
    $('clearSelected').hidden = !source.library || !checked.size;
    $('counter').innerHTML = '已选 <strong>' + checked.size + '</strong>' + (source.library ? '' : ' / ' + visible.length) + ' 题';
    const count = source.items.filter(m => checked.has(m.id) && (m.figures.length || m.hasQuestionFigure)).length;
    $('tip').textContent = selectedBatch ? '已按历史记录选题' : count ? '含 ' + count + ' 道配图题' :
      source.library && source.items.length ? '切换科目保留已选题目' : '仅用于组卷，不计入复习';
    renderOrigins();
  }

  $('choose').onclick = () => send({action:'choose'});
  $('library').onclick = openLibrary;
  $('origins').onclick = e => {
    const button = e.target.closest('button');
    if (!button || filters.library === button.dataset.library) return;
    openMenu('');
    filters.library = button.dataset.library;
    if (filters.library === '已选') {
      for (const field of Object.keys(dimensions)) filters[field] = '';
      $('searchInput').value = '';
    }
    refilter();
  };
  if ($('weakPresets')) {
    $('weakPresets').onclick = e => {
      const button = e.target.closest('button');
      if (!button) return;
      const preset = weakPresets[Number(button.dataset.weakIndex)];
      if (!preset) return;
      openMenu('');
      const pickedMistakes = preset.mistakeIds.slice(0, 6);
      const pickedFresh = preset.freshIds.slice(0, 3);
      checked = new Set([...pickedMistakes, ...pickedFresh]);
      for (const field of Object.keys(dimensions)) filters[field] = '';
      $('searchInput').value = '';
      filters.library = '已选';
      refilter();
      const extra = pickedFresh.length ? ` + ${pickedFresh.length} 道同考点新题` : '';
      toast(`已一键选入「${preset.label}」${pickedMistakes.length} 道错题${extra}，点右下角生成 A4 预览！`);
    };
  }
  $('historyButton').onclick = () => openMenu(menu==='history' ? '' : 'history');
  $('filters').onclick = e => {
    const key = e.target.closest('button')?.dataset.menu;
    if (key) openMenu(menu === key ? '' : key);
  };
  $('clear').onclick = () => resetFilters(false,filters.library);
  $('searchInput').oninput = refilter;
  $('menu').onclick = e => {
    const button = e.target.closest('button');
    if (!button) return;
    const {filter, value, batch} = button.dataset;
    if (filter) {
      filters[filter] = value;
      refilter();
    } else if (batch != null) {
      resetFilters();
      selectedBatch = source.batches[batch];
      batchOrder = distinct(selectedBatch.ids);
      checked = new Set(batchOrder);
      renderList();
    } else openMenu('');
  };
  document.addEventListener('pointerdown', e => {
    if (menu && !e.target.closest('#menu,#filters,#historyButton,#origins')) openMenu('');
  });
  $('list').onclick = e => {
    if (e.target.id === 'demo') return load(demo());
    if (e.target.id === 'resetSearch') return resetFilters(false,filters.library === '已选' && !checked.size ? '' : filters.library);
    const card = e.target.closest('.card');
    if (!card) return;
    const row = card.dataset.row, m = visible[row];
    const answer = e.target.closest('[data-answer]');
    if (m.deferredFigures && (e.target.closest('[data-fetch]') || (answer && m.hasSolutionFigure))) {
      return loadFigures([m],() => {
        const y = $('list').scrollTop;
        renderList();
        $('list').scrollTop = y;
        if (answer && !m.deferredFigures) $('list').querySelector(`[data-row="${row}"] [data-answer]`).click();
      });
    }
    if (answer) {
      const solution = card.querySelector('.solution'), button = card.querySelector('[data-answer]');
      solution.hidden = !solution.hidden;
      button.textContent = solution.hidden ? '查看答案' : '收起答案';
      button.setAttribute('aria-expanded', String(!solution.hidden));
    } else if (e.target.tagName !== 'INPUT' && !window.getSelection().toString()) card.querySelector('input').click();
  };
  $('list').onchange = e => {
    const card = e.target.closest('.card'), id = visible[card.dataset.row].id;
    if (e.target.checked) checked.add(id); else checked.delete(id);
    card.classList.toggle('selected', e.target.checked);
    if (filters.library==='已选') refilter();
    else selection();
  };
  $('all').onchange = e => {
    for (const m of visible) {
      if (e.target.checked) checked.add(m.id);
      else checked.delete(m.id);
    }
    if (filters.library==='已选') refilter();
    else renderList();
  };
  $('clearSelected').onclick = () => {
    checked.clear();
    refilter();
  };
  function controls() {
    $('controls').innerHTML = choices.map(([key,label,options]) => {
      const toggle = key === 'content';
      const entries = Array.isArray(options) ? options.map(s => [s,s]) : Object.entries(options);
      return `<h3>${label}</h3><div class="options" role="group" aria-label="${label}">` +
        entries.map(([v,text]) => {
          const on = toggle ? opts[v] : opts[key] === v;
          const disabled = key === 'answerPos' && !(opts.showA && opts.showQ);
          return `<button data-key="${key}" data-option="${v}" aria-pressed="${on}"
            class="${toggle?'toggle ':''}${on?'on':''}" ${disabled?'disabled':''}>${text}</button>`;
        }).join('')+'</div>';
    }).join('');
    $('resetSpace').disabled = !heights.size || !opts.showQ;
  }
  function applyOptions(next, reset = false) {
    const changed = Object.keys(defaults).some(k => opts[k] !== next[k]);
    if (!changed && !(reset && (heights.size || figureEdits.size))) return;
    remember(reset ? '恢复默认' : '打印设置');
    if (reset) { heights.clear(); figureEdits.clear(); }
    opts = next;
    saveOptions();
    refresh();
  }
  function preferences(saved) {
    if (!saved || typeof saved !== 'object') return;
    for (const key of ['showQ','showA']) if (typeof saved[key] === 'boolean') opts[key] = saved[key];
    if (!opts.showQ && !opts.showA) opts.showQ = true;
    for (const [key,,options] of choices.slice(1)) {
      if ((Array.isArray(options) ? options : Object.keys(options)).includes(saved[key])) opts[key] = saved[key];
    }
    if (saved.image === opts.image) imagePreference = opts.image;
    if (!$('preview').hidden) refresh();
  }
  $('controls').onclick = e => {
    const button = e.target.closest('button');
    if (!button) return;
    const {key,option} = button.dataset, next = {...opts};
    if (key === 'content') {
      next[option] = !next[option];
      if (!next.showA && !next.showQ) next[option==='showQ'?'showA':'showQ'] = true;
      if (!next.showA) next.answerPos = 'end';
    } else next[key] = option;
    applyOptions(next);
  };
  $('defaults').onclick = () => applyOptions({...defaults},true);
  $('resetSpace').onclick = () => { remember('重置作答区'); heights.clear(); refresh(); };
  $('options').onclick = () => {
    $('settings').hidden = !$('settings').hidden;
    $('options').setAttribute('aria-expanded', String(!$('settings').hidden));
  };

  function start() {
    if (!checked.size) return;
    const chosen = source.items.filter(m => checked.has(m.id));
    if (chosen.some(m=>m.deferredFigures)) {
      return loadFigures(chosen,() => {
        if (chosen.some(m=>m.deferredFigures)) return toast('未能读取全部配图，请刷新后重试。');
        const y = $('list').scrollTop;
        renderList();
        $('list').scrollTop = y;
        start();
      });
    }
    const order = new Map((source.library ? [...checked] : batchOrder).map((id,i) => [id,i]));
    items = chosen.sort((a,b) => (order.get(a.id) ?? Infinity) - (order.get(b.id) ?? Infinity));
    const date = new Date(), pad = n => String(n).padStart(2,'0');
    const shared = key => items.every(m => m[key]===items[0][key]) ? items[0][key] || '' : '';
    const grade = shared('grade'), term = shared('term');
    const subject = shared('subject') || '综合';
    const subjects = distinct(items.map(m=>m.subject));
    const filterSummary = source.library ? [] : [filters.topic,filters.status,filters.source];
    name = grade + term + subject + '-' + date.getFullYear() + '-' + pad(date.getMonth()+1) + '-' + pad(date.getDate());
    summary = [date.getFullYear()+'年'+(date.getMonth()+1)+'月'+date.getDate()+'日',subjects.join('、') || subject,
      [grade,term].filter(Boolean).join('·'),...filterSummary].filter(Boolean).join(' · ');
    $('summary').textContent = name + ' · ' + items.length + ' 题';
    $('picker').hidden = true;
    $('preview').hidden = false;
    bridge.postMessage({action:'preview',visible:'true'});
    $('settings').hidden = innerWidth < 920;
    $('options').setAttribute('aria-expanded',String(!$('settings').hidden));
    manualZoom = false;
    clearDraft();
    $('stage').scrollTop = 0;
    refresh();
  }
  function back() {
    if (figureGesture || resize) return;
    version++;
    $('picker').hidden = false;
    $('preview').hidden = true;
    bridge.postMessage({action:'preview',visible:'false'});
    $('pages').replaceChildren();
    items = [];
    clearDraft();
    dragIndex = resize = null;
    ready = false;
    $('generate').focus();
  }
  $('generate').onclick = start;
  $('back').onclick = back;

  function fit() {
    const pages = $('pages');
    if ($('preview').hidden || !pages.childElementCount) return;
    if (!manualZoom) zoom = Math.min(1, Math.max(.3, ($('stage').clientWidth - 38)/pages.offsetWidth));
    pages.style.transform = 'scale(' + zoom + ')';
    $('sizer').style.width = Math.ceil(pages.offsetWidth * zoom)+'px';
    $('sizer').style.height = Math.ceil(pages.offsetHeight * zoom)+'px';
    $('scale').textContent = Math.round(zoom*100)+'%';
    $('smaller').disabled = zoom <= .3;
    $('larger').disabled = zoom >= 1.6;
    placeFigureBox();
  }
  function changeZoom(delta) {
    const before = zoom;
    manualZoom = !!delta;
    zoom = Math.max(.3, Math.min(1.6, zoom + delta));
    fit();
    $('stage').scrollTop *= zoom / before;
  }
  $('smaller').onclick = () => changeZoom(-.1);
  $('larger').onclick = () => changeZoom(.1);
  $('scale').onclick = () => changeZoom(0);
  new ResizeObserver(fit).observe($('stage'));

  function enableOutput(value) {
    ready = value;
    document.querySelectorAll('[data-output]').forEach(button => button.disabled = !ready);
  }
  function notice(error) {
    const n = $('notice');
    n.replaceChildren();
    const missing = opts.showQ && opts.image === '转文字' && items.filter(m => m.figures.length).length;
    const incomplete = items.flatMap((m,i) => ((opts.showQ && m.missingFigure) ||
      (opts.showA && m.missingSolutionFigure)) ? [i+1] : []);
    if (error) n.textContent = error;
    else if (incomplete.length) n.textContent = '第 ' + incomplete.slice(0,5).join('、') +
      (incomplete.length > 5 ? ' 等' : '') + ' 题配图不完整，请在打印前核对。';
    if (!error && missing) {
      n.append('仅使用现有题干，' + missing + ' 道题的配图将隐藏。');
      const show = document.createElement('button');
      show.textContent = '保持图片';
      show.onclick = () => applyOptions({...opts,image:'保持图片'});
      n.append(show);
    }
    n.hidden = !n.textContent;
  }
  async function refresh(focusIndex) {
    const request = ++version;
    controls();
    enableOutput(false);
    $('pageCount').textContent = '正在排版…';
    $('pages').inert = true;
    try {
      const result = await Paper.layout(items,opts,heights,summary,figureEdits);
      if (request !== version) return;
      const root = $('pages');
      root.className = result.cls;
      root.replaceChildren(...result.pages);
      root.inert = false;
      for (const img of root.querySelectorAll('img[data-figure-key]')) {
        img.title = '拖动配图调整位置，拉右下角等比缩放';
        img.tabIndex = 0;
      }
      $('figureBar').hidden = !root.querySelector('img[data-figure-key]');
      if (!activeImage()) selectedFigure = null;
      for (const block of root.querySelectorAll('.q')) {
        block.draggable = true;
        block.tabIndex = 0;
        block.title = '拖动换序，或按 Option + 上下方向键移动';
        const space = block.querySelector('.space');
        space.title = '上下拖动调整留白，双击重置';
      }
      $('pageCount').textContent = 'A4 · 共 ' + result.pages.length + ' 页';
      notice(result.error);
      fit();
      enableOutput(!result.error);
      if (selectedFigure && !Number.isInteger(focusIndex)) {
        activeImage()?.scrollIntoView({block:'nearest',inline:'nearest'});
      }
      if (Number.isInteger(focusIndex)) root.querySelectorAll('.q')[focusIndex]?.focus({preventScroll:true});
    } catch {
      if (request !== version) return;
      $('pages').replaceChildren();
      $('figureBar').hidden = $('figureBox').hidden = true;
      $('pageCount').textContent = '排版失败';
      notice('请核对题图，或切换到转文字后重试。');
    }
  }
  function output(action) {
    if ($('preview').hidden) return toast('请先生成 A4 预览');
    if (!ready || resize || figureGesture) return toast('请先确认排版完成且无溢出');
    send({action, name, html:Paper.serialize($('pages'),name,action==='html' || action==='link')});
  }
  document.querySelectorAll('[data-output]').forEach(button => {
    button.onclick = () => output(button.dataset.output);
  });

  function reorder(from, to) {
    if (from == null || from === to || to < 0 || to >= items.length) return;
    selectedFigure = null;
    remember('题目换序');
    items.splice(to,0,items.splice(from,1)[0]);
    refresh(to);
  }
  const paper = $('pages');
  const stage = $('stage');
  function activeImage() {
    if (selectedFigure == null) return null;
    return [...paper.querySelectorAll('img[data-figure-key]')].find(img => img.dataset.figureKey === selectedFigure);
  }
  function figureValues(img) {
    const saved = figureEdits.get(img.dataset.figureKey);
    if (saved) return Paper.limitFigure(img, saved);
    const width = img.getBoundingClientRect().width * 100 / img.parentElement.getBoundingClientRect().width;
    return {width, left:0, top:0};
  }
  // Keep the frame and resize handle outside the document being measured or printed.
  function placeFigureBox() {
    const img = activeImage();
    $('figureHint').hidden = !!img;
    $('figureBox').hidden = $('figureCommands').hidden = !img;
    if (!img) return;
    const r = img.getBoundingClientRect(), s = $('sizer').getBoundingClientRect();
    Object.assign($('figureBox').style, {left:r.left-s.left+'px',top:r.top-s.top+'px',width:r.width+'px',height:r.height+'px'});
    $('figureWidth').textContent = Math.round(r.width * 100 / img.parentElement.getBoundingClientRect().width)+'%';
    $('figureTitle').textContent = '第 '+ (Number(img.closest('[data-index]').dataset.index)+1) +' 题 · '+img.alt;
    $('figureCommands').querySelector('[data-figure=reset]').disabled = !figureEdits.has(selectedFigure);
  }
  function selectFigure(img) {
    selectedFigure = img?.dataset.figureKey ?? null;
    placeFigureBox();
  }
  const different = (a,b) => ['width','left','top'].some(k => Math.abs(a[k]-b[k]) > .01);
  function adjustFigure(action) {
    const img = activeImage();
    if (!img || figureGesture || paper.inert) return;
    if (action === 'done') return selectFigure(null);
    const original = figureValues(img);
    if (action === 'reset') {
      if (!figureEdits.has(selectedFigure)) return;
      remember('配图复位');
      figureEdits.delete(selectedFigure);
    } else {
      const edit = {...original};
      if (action === 'smaller' || action === 'larger') {
        const width = Paper.limitFigure(img,{...edit,width:edit.width+(action==='larger'?5:-5)}).width;
        // Resizing from the toolbar preserves the left, center or right anchor.
        const anchor = edit.width >= 99.99 ? .5 : edit.left/(100-edit.width);
        edit.left = (100-width)*anchor;
        edit.width = width;
      } else if (action === 'left') edit.left = 0;
      else if (action === 'center') edit.left = (100-edit.width)/2;
      else if (action === 'right') edit.left = 100-edit.width;
      else if (action === 'ArrowLeft') edit.left -= 1;
      else if (action === 'ArrowRight') edit.left += 1;
      else if (action === 'ArrowUp') edit.top -= 1;
      else if (action === 'ArrowDown') edit.top += 1;
      const bounded = Paper.limitFigure(img,edit);
      if (!different(original,bounded)) return;
      remember('配图调整');
      figureEdits.set(selectedFigure,bounded);
    }
    refresh();
  }
  $('figureCommands').onclick = e => {
    const button = e.target.closest('button');
    if (button) adjustFigure(button.dataset.figure);
  };
  stage.onpointerdown = e => {
    if (e.button !== 0 || figureGesture || resize || paper.inert) return;
    const scaling = e.target === $('figureHandle');
    const img = scaling ? activeImage() : e.target.closest('img[data-figure-key]');
    selectFigure(img);
    if (!img) return;
    e.preventDefault();
    const q = img.closest('.q');
    if (q) q.draggable = false;
    const bounds = img.getBoundingClientRect();
    figureGesture = {img, pid:e.pointerId, scaling, x:e.clientX, y:e.clientY, bounds,
      column:img.parentElement.getBoundingClientRect().width, before:figureValues(img)};
    stage.setPointerCapture(e.pointerId);
  };
  stage.onpointermove = e => {
    const g = figureGesture;
    if (!g || e.pointerId !== g.pid) return;
    const dx = e.clientX-g.x, dy = e.clientY-g.y;
    if (!g.after && Math.hypot(dx,dy)<2) return;
    const edit = {...g.before};
    if (g.scaling) {
      const {width:w,height:h} = g.bounds;
      edit.width = Math.min(100-edit.left, edit.width*(1+(w*dx+h*dy)/(w*w+h*h)));
    } else {
      edit.left += dx*100/g.column;
      const center = (100-edit.width)/2;
      if (Math.abs(edit.left-center)*g.column/100 < 4) edit.left = center;
      edit.top += dy/zoom*25.4/96;
    }
    g.after = Paper.applyFigure(g.img,edit);
    placeFigureBox();
  };
  function finishFigure(cancel) {
    const g = figureGesture;
    if (!g) return;
    figureGesture = null;
    const q = g.img.closest('.q');
    if (q) q.draggable = true;
    if (stage.hasPointerCapture(g.pid)) stage.releasePointerCapture(g.pid);
    if (!g.after) return;
    if (!cancel && different(g.before,g.after)) {
      remember(g.scaling ? '配图缩放' : '配图移动');
      figureEdits.set(selectedFigure,g.after);
    }
    refresh();
  }
  stage.onpointerup = stage.onpointercancel = stage.onlostpointercapture = e => {
    if (figureGesture?.pid === e.pointerId) finishFigure(e.type !== 'pointerup');
  };
  paper.addEventListener('focusin', e => {
    if (e.target.matches('img[data-figure-key]')) selectFigure(e.target);
  });
  paper.ondragstart = e => {
    const block = e.target.closest('.q');
    if (!block || e.target.closest('.space, img') || resize || figureGesture) return e.preventDefault();
    dragIndex = Number(block.dataset.index);
    e.dataTransfer.effectAllowed = 'move';
    e.dataTransfer.setData('text/plain',String(dragIndex));
    block.classList.add('dragging');
  };
  paper.ondragover = e => {
    if (dragIndex == null) return;
    e.preventDefault();
    e.dataTransfer.dropEffect = 'move';
    e.target.closest('.q')?.classList.add('over');
  };
  paper.ondragleave = e => e.target.closest('.q')?.classList.remove('over');
  paper.ondragend = () => {
    dragIndex = null;
    paper.querySelectorAll('.over,.dragging').forEach(block => block.classList.remove('over','dragging'));
  };
  document.addEventListener('dragover',e => e.preventDefault());
  document.addEventListener('drop',e => e.preventDefault());
  paper.ondrop = e => {
    e.preventDefault();
    const target = e.target.closest('.q');
    if (target) reorder(dragIndex, Number(target.dataset.index));
    dragIndex = null;
  };
  paper.onpointerdown = e => {
    if (e.button !== 0 || !e.target.matches('.space')) return;
    e.preventDefault();
    const block = e.target.closest('.q');
    const index = Number(block.dataset.index);
    const id = items[index].id;
    if (e.detail >= 2) return resetHeight(index);
    e.target.setPointerCapture(e.pointerId);
    resize = {id, index, space:e.target, y:e.clientY, height:e.target.offsetHeight, pid:e.pointerId};
  };
  paper.onpointermove = e => {
    if (!resize || e.pointerId !== resize.pid) return;
    const delta = (e.clientY - resize.y)/zoom;
    if (!resize.moved && Math.abs(delta)<2) return;
    resize.moved = true;
    resize.space.style.height = Math.max(24, Math.min(1000,resize.height+delta))+'px';
  };
  function endResize(e) {
    if (!resize || e.pointerId !== resize.pid) return;
    const {id,index,space,moved} = resize;
    resize = null;
    if (!moved) return;
    const height = Math.round(space.offsetHeight * 25.4 / 96);
    if (e.type !== 'pointercancel' && heights.get(id) !== height) {
      remember('作答区调整');
      heights.set(id,height);
    }
    refresh(index);
  }
  paper.onpointerup = paper.onpointercancel = paper.onlostpointercapture = endResize;
  function resetHeight(index) {
    if (!heights.has(items[index].id)) return;
    remember('恢复作答区');
    heights.delete(items[index].id);
    refresh(index);
  }
  paper.ondblclick = e => {
    if (e.target.matches('.space')) resetHeight(Number(e.target.closest('.q').dataset.index));
  };
  document.addEventListener('keydown', e => {
    if (!$('busy').hidden) return;
    if (!$('preview').hidden && (e.metaKey || e.ctrlKey) && !e.altKey && e.key.toLowerCase() === 'z' &&
        !e.target.matches('input,textarea,[contenteditable]')) {
      e.preventDefault();
      historyStep(e.shiftKey);
    } else if (e.key === 'Escape') {
      if (menu) openMenu('');
      else if (figureGesture) finishFigure(true);
      else if (selectedFigure) selectFigure(null);
      else if (!$('preview').hidden) back();
    } else if (selectedFigure && !e.altKey && !e.metaKey && !e.ctrlKey &&
        ['ArrowUp','ArrowDown','ArrowLeft','ArrowRight','+','-','='].includes(e.key)) {
      e.preventDefault();
      adjustFigure(e.key === '-' ? 'smaller' : ['+','='].includes(e.key) ? 'larger' : e.key);
    } else if (e.altKey && ['ArrowUp','ArrowDown'].includes(e.key) && e.target.matches('.q')) {
      e.preventDefault();
      const index = Number(e.target.dataset.index);
      reorder(index,index+(e.key === 'ArrowUp' ? -1 : 1));
    }
  });
  window.worksheet = {load,receiveFigures,preferences,finish,openLibrary,historyStep,print:() => output('print')};
  if (hasLibrary) load({library:true, pending:true, name:'家庭题库', items:[], batches:[]});
  else load(demo());
})();
