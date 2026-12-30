'use strict';
(() => {
  const $ = id => document.getElementById(id);
  const bridge = window.webkit.messageHandlers.worksheet;
  const hasLibrary = $('picker').hasAttribute('data-library');
  const day = 86400000;
  const escape = v => String(v ?? '').replace(/[&<>"']/g,
    ch => ({'&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;'}[ch]));
  const distinct = values => [...new Set(values.filter(Boolean))];
  const status = m => m.mastery >= 3 ? '已掌握' : m.mastery >= 1 ? '待巩固' : '待复习';
  const dimensions = {time:'时间', source:'来源', grade:'年级', term:'册次', topic:'单元', status:'掌握程度', reason:'错因'};
  const panels = {time:['time'], source:['source'], grade:['grade','term'], topic:['topic'], status:['status','reason']};
  const fixed = {
    time:['7天内','30天内','本学期'], grade:['一年级','二年级','三年级','四年级','五年级','六年级'],
    term:['上册','下册'], status:['待复习','待巩固','已掌握']
  };
  let source, filters, visible, checked, menu, batchOrder, selectedBatch;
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
  const heights = new Map();
  let zoom = 1, manualZoom = false, dragIndex = null, resize = null, timer;

  function toast(text) {
    clearTimeout(timer);
    $('toast').textContent = text;
    $('toast').hidden = !text;
    timer = setTimeout(() => { $('toast').hidden = true; }, 3700);
  }
  function finish(message) {
    $('busy').hidden = true;
    $('picker').inert = $('preview').inert = false;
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
    $('busyMessage').textContent = request.action === 'library' ? '正在读取数学错题和配图…' :
      request.action === 'choose' ? '正在打开错题文件夹…' : '正在准备试卷…';
    $('cancelLibrary').hidden = request.action !== 'library';
    $('cancelLibrary').disabled = false;
    $('busy').hidden = false;
    $('picker').inert = $('preview').inert = true;
    bridge.postMessage(request);
  }
  $('cancelLibrary').onclick = () => {
    if (!source.pending || $('busy').hidden) return;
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
    source.items.sort((a,b) => a.pageNo - b.pageNo || a.questionNo.localeCompare(b.questionNo));
    $('source').textContent = data.name + (data.pending ? '' : ' · ' + data.items.length + ' 道数学题') +
      (data.library ? ' · 只读' : ' · 本机只读');
    $('library').hidden = !hasLibrary;
    $('library').textContent = data.library ? '刷新题库' : '家庭题库';
    $('historyButton').hidden = !data.batches.length;
    opts.image = imagePreference ?? (data.library && data.items.some(m => m.figures.length) ? '保持图片' : defaults.image);
    resetFilters(!data.library);
  }
  function openLibrary() {
    if (!hasLibrary || !$('busy').hidden || !$('preview').hidden) return;
    load({library:true, pending:true, name:'家庭题库', items:[], batches:[]});
    send({action:'library'});
  }
  function resetFilters(initial = false) {
    filters = Object.fromEntries(Object.keys(dimensions).map(k => [k,'']));
    if (initial) {
      filters.grade = mostCommon('grade');
      filters.term = mostCommon('term');
    }
    $('searchInput').value = '';
    openMenu('');
    refilter();
  }
  function matches(m, f) {
    const now = new Date();
    const termStart = new Date(now.getFullYear() - (now.getMonth() === 0 ? 1 : 0),
      now.getMonth() === 0 || now.getMonth() >= 8 ? 8 : 1, 1);
    if (f.time && m.createdAt < (f.time === '本学期' ? +termStart : +now - day * parseInt(f.time))) return false;
    if (['source','grade','term','topic'].some(k => f[k] && m[k] !== f[k])) return false;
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
    checked = new Set(visible.map(m => m.id));
    renderFilters();
    renderList();
  }
  function renderFilters() {
    $('filters').innerHTML = Object.entries(panels).map(([key,fields]) => {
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
    $('menu').innerHTML = panels[menu].map(k => {
      const values = distinct([...(fixed[k] || []), ...source.items.flatMap(m => k === 'reason' ? m.reasons : m[k])]);
      return `<h3>${dimensions[k]}</h3><div class="tiles">`+['',...values].map(v => {
        const count = source.items.filter(m => matches(m,{...filters,[k]:v})).length;
        return `<button class="${filters[k] === v ? 'on' : ''}" data-filter="${k}" data-value="${escape(v)}">
          ${escape(v || '全部')}<small>${count}</small></button>`;
      }).join('')+'</div>';
    }).join('') + '<div class="row"><span class="muted">符合条件 ' + visible.length + ' 题</span><button class="primary" id="done">确定</button></div>';
  }
  function renderList() {
    $('list').scrollTop = 0;
    if (source.library && !source.items.length) {
      const title = source.pending ? '正在读取家庭题库' : source.error ? '暂时无法读取家庭题库' : '当前孩子还没有数学错题';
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
          <div class="metaLine"><b>${escape(Paper.origin(m))}</b><span>${escape(m.topic)}</span>
            <span class="state ${m.mastery>=3?'done':m.mastery?'keep':''}">${status(m)}</span></div>
          <div class="stemRow"><div class="stem">${escape(m.question)}</div>
            ${m.figures.length ? '<div class="figures">'+m.figures.map(src =>
              '<img alt="题图" draggable="false" src="'+escape(src)+'">').join('')+'</div>' : ''}</div>
          <div class="details">${m.reasons.length?'<span class="reason">'+escape(m.reasons.join('、'))+'</span>':''}
          ${m.missingFigure?'<span class="reason">题图不完整</span>':''}
          ${m.missingSolutionFigure?'<span class="reason">解答图不完整</span>':''}
          <span>${escape(m.tags.filter(t=>t!==m.topic).join(' · '))}</span>
          <button aria-expanded="false" data-answer>查看答案</button></div>
          <div class="solution" hidden>${escape(m.answer || (m.solutionFigures?.length ? '' : '（待补）'))}${
            (m.solutionFigures || []).map(src => '<img alt="解答图" draggable="false" src="'+escape(src)+'">').join('')}</div>
        </div>
      </article>`).join('') || '<div class="empty"><h2>没有符合条件的错题</h2><p>试试其他关键词，或清除当前筛选。</p><button id="resetSearch">清除筛选</button></div>';
    selection();
  }
  function selection() {
    $('all').checked = checked.size > 0 && checked.size === visible.length;
    $('all').indeterminate = checked.size > 0 && checked.size < visible.length;
    $('all').disabled = !visible.length;
    $('generate').disabled = !checked.size;
    $('counter').innerHTML = '已选 <strong>' + checked.size + '</strong> / ' + visible.length + ' 题';
    const count = visible.filter(m => checked.has(m.id) && m.figures.length).length;
    $('tip').textContent = selectedBatch ? '已按历史记录选题' : count ? '含 ' + count + ' 道配图题' : '仅用于组卷，不计入复习';
  }

  $('choose').onclick = () => send({action:'choose'});
  $('library').onclick = openLibrary;
  $('historyButton').onclick = () => openMenu(menu==='history' ? '' : 'history');
  $('filters').onclick = e => {
    const key = e.target.closest('button')?.dataset.menu;
    if (key) openMenu(menu === key ? '' : key);
  };
  $('clear').onclick = () => resetFilters();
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
    if (menu && !e.target.closest('#menu,#filters,#historyButton')) openMenu('');
  });
  $('list').onclick = e => {
    if (e.target.id === 'demo') return load(demo());
    if (e.target.id === 'resetSearch') return resetFilters();
    const card = e.target.closest('.card');
    if (!card) return;
    if (e.target.closest('[data-answer]')) {
      const solution = card.querySelector('.solution'), button = card.querySelector('button');
      solution.hidden = !solution.hidden;
      button.textContent = solution.hidden ? '查看答案' : '收起答案';
      button.setAttribute('aria-expanded', String(!solution.hidden));
    } else if (e.target.tagName !== 'INPUT' && !window.getSelection().toString()) card.querySelector('input').click();
  };
  $('list').onchange = e => {
    const card = e.target.closest('.card'), id = visible[card.dataset.row].id;
    if (e.target.checked) checked.add(id); else checked.delete(id);
    card.classList.toggle('selected', e.target.checked);
    selection();
  };
  $('all').onchange = e => {
    checked = new Set(e.target.checked ? visible.map(m => m.id) : []);
    renderList();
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
  function applyOptions(next) {
    opts = next;
    imagePreference = opts.image;
    bridge.postMessage({action:'prefs',json:JSON.stringify(opts)});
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
  $('defaults').onclick = () => { heights.clear(); applyOptions({...defaults}); };
  $('resetSpace').onclick = () => { heights.clear(); refresh(); };
  $('options').onclick = () => {
    $('settings').hidden = !$('settings').hidden;
    $('options').setAttribute('aria-expanded', String(!$('settings').hidden));
  };

  function start() {
    if (!checked.size) return;
    const chosen = visible.filter(m => checked.has(m.id));
    const order = new Map(batchOrder.map((id,i) => [id,i]));
    items = chosen.sort((a,b) => (order.get(a.id) ?? Infinity) - (order.get(b.id) ?? Infinity));
    const date = new Date(), pad = n => String(n).padStart(2,'0');
    const grade = filters.grade || (distinct(items.map(m => m.grade)).length === 1 && items[0].grade) || '';
    const term = filters.term || (distinct(items.map(m => m.term)).length === 1 && items[0].term) || '';
    name = grade + term + '数学-' + date.getFullYear() + '-' + pad(date.getMonth()+1) + '-' + pad(date.getDate());
    summary = [date.getFullYear()+'年'+(date.getMonth()+1)+'月'+date.getDate()+'日','数学',
      [grade,term].filter(Boolean).join('·'),filters.topic,filters.status,filters.source].filter(Boolean).join(' · ');
    $('summary').textContent = name + ' · ' + items.length + ' 题';
    $('picker').hidden = true;
    $('preview').hidden = false;
    $('settings').hidden = innerWidth < 920;
    $('options').setAttribute('aria-expanded',String(!$('settings').hidden));
    manualZoom = false;
    heights.clear();
    $('stage').scrollTop = 0;
    refresh();
  }
  function back() {
    version++;
    $('picker').hidden = false;
    $('preview').hidden = true;
    $('pages').replaceChildren();
    items = [];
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
      const result = await Paper.layout(items,opts,heights,summary);
      if (request !== version) return;
      const root = $('pages');
      root.className = result.cls;
      root.replaceChildren(...result.pages);
      root.inert = false;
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
      if (Number.isInteger(focusIndex)) root.querySelectorAll('.q')[focusIndex]?.focus({preventScroll:true});
    } catch {
      if (request !== version) return;
      $('pages').replaceChildren();
      $('pageCount').textContent = '排版失败';
      notice('请核对题图，或切换到转文字后重试。');
    }
  }
  function output(action) {
    if ($('preview').hidden) return toast('请先生成 A4 预览');
    if (!ready || resize) return toast('请先确认排版完成且无溢出');
    send({action, name, html:Paper.serialize($('pages'),name,action==='html' || action==='link')});
  }
  document.querySelectorAll('[data-output]').forEach(button => {
    button.onclick = () => output(button.dataset.output);
  });

  function reorder(from, to) {
    if (from == null || from === to || to < 0 || to >= items.length) return;
    items.splice(to,0,items.splice(from,1)[0]);
    refresh(to);
  }
  const paper = $('pages');
  paper.ondragstart = e => {
    const block = e.target.closest('.q');
    if (!block || e.target.closest('.space') || resize) return e.preventDefault();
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
    if (e.detail >= 2) { heights.delete(id); refresh(index); return; }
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
    if (e.type !== 'pointercancel') heights.set(id,Math.round(space.offsetHeight * 25.4 / 96));
    refresh(index);
  }
  paper.onpointerup = paper.onpointercancel = paper.onlostpointercapture = endResize;
  paper.ondblclick = e => {
    if (!e.target.matches('.space')) return;
    const index = Number(e.target.closest('.q').dataset.index);
    heights.delete(items[index].id);
    refresh(index);
  };
  document.addEventListener('keydown', e => {
    if (!$('busy').hidden) return;
    if (e.key === 'Escape') {
      if (menu) openMenu('');
      else if (!$('preview').hidden) back();
    } else if (e.altKey && ['ArrowUp','ArrowDown'].includes(e.key) && e.target.matches('.q')) {
      e.preventDefault();
      const index = Number(e.target.dataset.index);
      reorder(index,index+(e.key === 'ArrowUp' ? -1 : 1));
    }
  });
  window.worksheet = {load,preferences,finish,openLibrary,print:() => output('print')};
  if (hasLibrary) load({library:true, pending:true, name:'家庭题库', items:[], batches:[]});
  else load(demo());
})();
