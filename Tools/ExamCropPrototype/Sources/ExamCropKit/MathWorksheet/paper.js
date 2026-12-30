// The preview and the standalone document share a fixed sheet. Only the viewer scales.
const Paper = (() => {
  const css = `
    .paper { width:210mm; color:#1b1a17; font:15px/1.65 "Microsoft YaHei","PingFang SC",sans-serif }
    .paper * { box-sizing:border-box }
    .paper.big { font-size:17px }
    .paper .page { position:relative; width:210mm; height:297mm; padding:12mm 14mm 16mm; background:white; overflow:hidden }
    .paper .pbody { display:flex; gap:8mm; position:relative; flex:1; min-height:0 }
    .paper .page { display:flex; flex-direction:column }
    .paper .col { flex:1 1 0; min-width:0; overflow-wrap:anywhere }
    .paper.two .pbody::after { content:""; position:absolute; top:0; bottom:0; left:50%; width:1px; background:#d8d1c1 }
    .paper .pfoot { position:absolute; left:0; right:0; bottom:6mm; text-align:center; font-size:10px; color:#888 }
    .paper .hdr { flex:none; margin-bottom:6mm }
    .paper h1 { font-size:21px; font-weight:bold; letter-spacing:normal; margin:0 0 4px; text-align:center }
    .paper h2 { font-size:15px; margin:0 0 6px }
    .paper .sub { text-align:center; font-size:11.5px; color:#666; margin:0 0 6px }
    .paper .units { text-align:center; font-size:11.5px; color:#666; margin:0; padding-bottom:8px; border-bottom:1px solid #e6e1d5 }
    .paper .meta { font-size:12px; color:#777; margin-bottom:2px }
    .paper .text { font-family:"Kaiti SC","KaiTi","STKaiti",serif; font-size:17px; line-height:1.8 }
    .paper.big .text { font-size:19px }
    .paper img { max-width:100%; max-height:48mm; width:auto; height:auto; display:block; margin:4px 0; border:1px solid #ddd }
    .paper .space { height:18mm; border-bottom:1px dashed #bbb }
    .paper.tight .space { height:14mm }
    .paper.wide .space { height:26mm }
    .paper .inline-ans { font-size:12px; color:#8a5a00; margin-top:4px }
    .paper .ansblock { font-size:14px }
    .paper .mine { color:#9a6b1f }
    .paper .measure { overflow-wrap:anywhere }
  `;
  const style = document.createElement('style');
  // Match the measured advance of 12px PingFang in the original Chromium worksheet.
  const calibrated = css + (window.webkit?.messageHandlers?.worksheet
    ? '.paper .inline-ans{letter-spacing:.25px}' : '');
  style.textContent = calibrated;
  document.head.append(style);

  function origin(m, mixed = false) {
    const subject = m.subject || '未分类';
    const number = m.questionNo && (/^第.+题$/.test(m.questionNo) ? m.questionNo : '第' + m.questionNo + '题');
    const showSource = mixed || m.libraries?.includes('作业台') || m.source === '《学霸》' || (!m.pageNo && !number);
    const book = m.book || (showSource ? m.source : '');
    return [mixed && subject !== book && subject, book, m.pageNo && 'p' + m.pageNo, number]
      .filter(Boolean).join(' · ') || subject;
  }

  function unitSummary(units) {
    const all = units.join('、');
    if (units.length <= 12 && all.length <= 88) return all;
    const sample = units.slice(0, 3).join('、');
    return (units.length > 3 && sample.length <= 70 ? sample + ' 等 ' : '共 ') + units.length + ' 个单元';
  }

  function node(tag, cls, text) {
    const el = document.createElement(tag);
    el.className = cls;
    if (text) String(text).split('\n').forEach((line, i) => {
      if (i) el.append(document.createElement('br'));
      el.append(line);
    });
    return el;
  }

  function addFigures(block, m, kind) {
    const question = kind === 'question';
    const figures = question ? m.figures : m.solutionFigures;
    const scale = question ? m.figureScale || 1 : 1;
    (figures || []).forEach((src, index) => {
      const img = new Image();
      img.draggable = false;
      img.alt = question ? '题图' : '解答图';
      img.dataset.figureKey = JSON.stringify([m.id, kind, index]);
      img.style.maxWidth = Math.round(scale * 100) + '%';
      img.src = src;
      block.append(img);
    });
  }

  function limitFigure(img, edit) {
    // clientWidth ignores the viewer's zoom and matches the rounded measurement column.
    const column = img.parentElement?.clientWidth || (img.closest('.paper.one') ? 688 : 329);
    const ratio = img.naturalWidth / img.naturalHeight;
    const border = 2; // One pixel on each side of the image's content box.
    const maxWidth = ((95 * 96 / 25.4 - border) * ratio + border) * 100 / column;
    const requested = Number.isFinite(edit.width) ? edit.width : img.offsetWidth * 100 / column;
    const width = Math.min(100, maxWidth, Math.max(8, requested));
    const left = Math.min(100 - width, Math.max(0, Number.isFinite(edit.left) ? edit.left : 0));
    const top = Math.min(64, Math.max(0, Number.isFinite(edit.top) ? edit.top : 0));
    return {width, left, top};
  }

  function applyFigure(img, edit) {
    const bounded = limitFigure(img, edit);
    // Use real layout dimensions so spacing, pagination and all exports agree.
    img.style.maxWidth = '100%';
    img.style.maxHeight = 'none';
    img.style.width = bounded.width + '%';
    img.style.marginLeft = bounded.left + '%';
    img.style.marginTop = 'calc(4px + ' + bounded.top + 'mm)';
    return bounded;
  }

  function answerText(m, placeholder) {
    return m.answer || (m.solutionFigures?.length ? '见解答图' : placeholder);
  }

  function promptText(text, preserveSpaces) {
    const div = node('div', 'text', preserveSpaces ? text?.replace(/\r\n?/g, '\n') : text);
    if (preserveSpaces) div.style.whiteSpace = 'pre-wrap';
    return div;
  }

  function question(m, i, o, heights, mixed) {
    const block = node('section', 'q');
    block.dataset.index = i;
    const preserveSpaces = ['英语', '语文'].includes(m.subject);
    block.append(node('div', 'meta', (i + 1) + '．' + origin(m, mixed)), promptText(m.question, preserveSpaces));
    if (o.image === '保持图片') addFigures(block, m, 'question');
    const space = node('div', 'space');
    if (heights.has(m.id)) space.style.height = heights.get(m.id) + 'mm';
    block.append(space);
    if (o.showA && o.answerPos === 'after') {
      const solution = node('div', 'inline-ans', '答案：' + answerText(m, '（待补）'));
      addFigures(solution, m, 'solution');
      block.append(solution);
    }
    return block;
  }

  function answer(m, i, mixed) {
    const block = node('div', 'ansblock');
    block.dataset.index = i;
    block.append(node('b', '', (i + 1) + '．' + (mixed ? '（' + (m.subject || '未分类') + '）' : '')), ' ');
    block.append(...node('span', '', answerText(m, '（还没补答案）')).childNodes);
    if (m.reasons.length) block.append('　', node('span', 'mine', '错因：' + m.reasons.join('、')));
    addFigures(block, m, 'solution');
    return block;
  }

  // Only split text that cannot fit in a fresh column. Keep the editable question,
  // its figures, answer space and inline solution together on the last fragment.
  function takePassage(block, source, room) {
    const [meta, text] = block.children;
    if (text.offsetHeight < room / 2 || meta.offsetHeight > room / 2) return null;
    const fragment = value => promptText(value, text.style.whiteSpace === 'pre-wrap');
    const part = node('section', 'passage');
    part.dataset.index = block.dataset.index;
    part.append(meta.cloneNode(true), node('div', 'text'));
    block.before(part);
    // Leave several lines with the prompt instead of stranding just the last word.
    const limit = Math.min(room, meta.offsetHeight + text.offsetHeight * .75);
    let lo = 0, hi = source.length - 1;
    while (lo < hi) {
      const end = Math.ceil((lo + hi) / 2);
      part.lastElementChild.replaceWith(fragment(source.slice(0, end)));
      if (part.offsetHeight <= limit) lo = end;
      else hi = end - 1;
    }
    // Prefer paragraph boundaries, then word or sentence breaks. Never split a grapheme.
    if (!lo) { part.remove(); return null; }
    const paragraph = source.lastIndexOf('\n', lo - 1) + 1;
    const boundary = source.slice(0, lo).match(/[\s。！？；，][^\s。！？；，]{0,24}$/);
    const cut = paragraph > lo * .7 ? paragraph : boundary ? boundary.index + 1 : lo;
    const end = new Intl.Segmenter().segment(source).containing(cut).index;
    if (!end) { part.remove(); return null; }
    part.lastElementChild.replaceWith(fragment(source.slice(0, end)));
    const rest = source.slice(end);
    text.replaceWith(fragment(rest));
    if (!meta.textContent.endsWith('（续）')) meta.append('（续）');
    return {part, rest};
  }

  async function layout(items, o, heights, summary, figureEdits = new Map()) {
    const count = o.cols === '双栏' ? 2 : 1;
    const gap = o.gap === '无间距' ? 8 : o.gap === '大间距' ? 34 : 16;
    const cls = ['paper', count === 2 ? 'two' : 'one', gap === 8 ? 'tight' : gap === 34 ? 'wide' : '',
      o.size === '大号' ? 'big' : ''].join(' ');
    const panel = node('div', cls);
    panel.style.cssText = 'position:absolute;left:-10000px;top:0;visibility:hidden;pointer-events:none';
    const measure = node('div', 'measure');
    // A4 at 96 CSS pixels per inch. Match the original integer rounding in both columns.
    measure.style.width = (count === 2 ? 329 : 688) + 'px';
    const head = node('div', 'hdr');
    head.style.width = '688px';
    const units = [...new Set(items.map(m => m.topic).filter(Boolean))];
    const mixed = new Set(items.map(m => m.subject || '未分类')).size > 1;
    const title = mixed ? '综合练习' : items.some(m => m.isMistake === false)
      ? (items[0].subject || '综合') + '练习' : '错题练习';
    head.append(node('h1', '', title), node('p', 'sub', summary + ' · 共 ' + items.length + ' 题'));
    if (units.length) head.append(node('p', 'units', '单元：' + unitSummary(units)));
    const qs = o.showQ ? items.map((m, i) => question(m, i, o, heights, mixed)) : [];
    const ans = o.showA && (!o.showQ || o.answerPos === 'end') ? items.map((m, i) => answer(m, i, mixed)) : [];
    if (ans.length) {
      const title = node('div', 'ansblock');
      title.append(node('h2', '', '答案'));
      ans.unshift(title);
    }
    measure.append(head, ...qs, ...ans);
    panel.append(measure);
    document.body.append(panel);
    try {
      const images = [...measure.querySelectorAll('img')];
      await Promise.all(images.map(img => img.decode()));
      await document.fonts.ready;
      for (const img of images) {
        const edit = figureEdits.get(img.dataset.figureKey);
        if (edit) applyFigure(img, edit);
      }
      const available = 1123 - 45 - 60 - 24;
      const headerHeight = head.offsetHeight + gap;
      const sizes = new Map([...qs, ...ans].map(el => [el, el.offsetHeight + gap]));
      head.style.width = '';
      const sheets = [];
      // Flow down the left column, then the right. Answers start a new sheet.
      for (const group of [qs, ans]) {
        let cols = [], used = 0, capacity = 0;
        function nextColumn() {
          if (!cols.length || cols.length === count) {
            cols = [];
            sheets.push(cols);
          }
          cols.push([]);
          capacity = available - (sheets.length === 1 ? headerHeight : 0);
          used = 0;
        }
        for (const block of group) {
          let height = sizes.get(block);
          if (!cols.length || used + height > capacity) nextColumn();
          if (group === qs && height > capacity) {
            let source = items[block.dataset.index].question;
            while (height > capacity) {
              const split = takePassage(block, source, capacity - gap);
              if (!split) break;
              cols.at(-1).push(split.part);
              source = split.rest;
              nextColumn();
              height = block.offsetHeight + gap;
            }
          }
          cols.at(-1).push(block);
          used += height;
        }
      }
      const pages = sheets.map((cols, i) => {
        const page = node('div', 'page');
        if (i === 0) page.append(head);
        const body = node('div', 'pbody');
        for (let j = 0; j < count; j++) {
          const column = node('div', 'col');
          column.append(...(cols[j] || []));
          body.append(column);
        }
        page.append(body, node('div', 'pfoot', '第 ' + (i + 1) + ' 页 / 共 ' + sheets.length + ' 页'));
        return page;
      });
      panel.replaceChildren(...pages);
      let error = '';
      for (const [i, page] of pages.entries()) {
        const limit = page.querySelector('.pfoot').getBoundingClientRect().top;
        const invalid = [...page.querySelectorAll('.hdr, .passage, .q, .ansblock')].find(block =>
          block.getBoundingClientRect().bottom > limit || block.scrollWidth > block.clientWidth + 1);
        if (invalid) {
          invalid.classList.add('overflow');
          const number = invalid.dataset.index;
          const target = number == null ? '' : '第 ' + (Number(number) + 1) + ' 题';
          const detail = invalid.classList.contains('ansblock') ? '答案' : '内容';
          const hint = [count === 2 && '改用单栏', o.size === '大号' && '使用标准字号',
            invalid.querySelector('.inline-ans') && '将答案放到卷末', invalid.querySelector('img') && '缩小配图',
            invalid.querySelector('.space') && '缩短留白', '返回选题调整范围'].filter(Boolean).join('、');
          error = '第 ' + (i + 1) + ' 页' + target + detail + '超出纸张，请尝试' + hint + '。';
          break;
        }
      }
      return { pages, cls, error };
    } finally {
      panel.remove();
    }
  }

  function serialize(pages, name, forBrowser) {
    const title = node('title', '', name);
    const copy = pages.cloneNode(true);
    copy.removeAttribute('style');
    copy.querySelectorAll('.figure-handle').forEach(el => el.remove());
    const editable = copy.querySelectorAll('[data-index], [data-figure-key], [draggable], [tabindex], [title], .editing');
    for (const el of [copy, ...editable]) {
      for (const attr of ['data-index','data-figure-key','draggable','tabindex','title','aria-label','aria-selected','aria-pressed','role']) {
        el.removeAttribute(attr);
      }
      if (el.matches('.dragging,.over,.editing')) el.classList.remove('dragging', 'over', 'editing');
    }
    const printCSS = forBrowser ? `
      @page { size:A4; margin:0 }
      @media screen { body { background:#dde2de } #pages { margin:0 auto } .page { margin:16px 0 } }
      @media print { .paper .page { height:296mm; break-after:page } .paper .page:last-child { break-after:auto } }
    ` : '';
    return `<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
      <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:">
      ${title.outerHTML}<style>body{margin:0}${forBrowser ? css : calibrated}${printCSS}</style></head>
      <body>${copy.outerHTML}</body></html>`;
  }
  return {layout, serialize, origin, applyFigure, limitFigure};
})();
