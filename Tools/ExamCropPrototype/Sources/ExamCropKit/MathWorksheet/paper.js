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

  function origin(m) {
    return [m.book || (m.source === '《学霸》' ? m.source : ''), m.pageNo && 'p' + m.pageNo,
      m.questionNo && '第' + m.questionNo + '题'].filter(Boolean).join(' · ') || m.source || '数学';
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

  function question(m, i, o, heights) {
    const block = node('section', 'q');
    block.dataset.index = i;
    block.append(node('div', 'meta', (i + 1) + '．' + origin(m)), node('div', 'text', m.question));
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

  function answer(m, i) {
    const block = node('div', 'ansblock');
    block.dataset.index = i;
    block.append(node('b', '', (i + 1) + '．'), ' ');
    block.append(...node('span', '', answerText(m, '（还没补答案）')).childNodes);
    if (m.reasons.length) block.append('　', node('span', 'mine', '错因：' + m.reasons.join('、')));
    addFigures(block, m, 'solution');
    return block;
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
    head.append(node('h1', '', '错题练习'), node('p', 'sub', summary + ' · 共 ' + items.length + ' 题'));
    if (units.length) head.append(node('p', 'units', '单元：' + units.join('、')));
    const qs = o.showQ ? items.map((m, i) => question(m, i, o, heights)) : [];
    const ans = o.showA && (!o.showQ || o.answerPos === 'end') ? items.map(answer) : [];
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
      // Consume whole blocks down the left column, then the right. Answers start a new sheet.
      for (const group of [qs, ans]) {
        let cols = [], used = 0, capacity = 0;
        for (const block of group) {
          const height = sizes.get(block);
          if (!cols.length || used + height > capacity) {
            if (!cols.length || cols.length === count) {
              cols = [];
              sheets.push(cols);
            }
            cols.push([]);
            capacity = available - (sheets.length === 1 ? headerHeight : 0);
            used = 0;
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
        const invalid = [...page.querySelectorAll('.hdr, .q, .ansblock')].find(block =>
          block.getBoundingClientRect().bottom > limit || block.scrollWidth > block.clientWidth + 1);
        if (invalid) {
          invalid.classList.add('overflow');
          const number = invalid.dataset.index;
          const target = number == null ? '' : '第 ' + (Number(number) + 1) + ' 题';
          const detail = invalid.classList.contains('ansblock') ? '答案' : '内容';
          error = '第 ' + (i + 1) + ' 页' + target + detail + '超出纸张，请缩短留白或调整栏数和字号。';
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
