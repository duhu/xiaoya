"use strict";

/**
 * 小芽「学习资料与纸书伴读计划」前端规则引擎（v2）
 *
 * 与后端 paper_reading.py 及原 reading/rules.js 保持严格同源语义，
 * 并补齐 v2 实施方案中的 3 项新增规则：
 * 1. 预测题防剧透：max(selectedPages) === predictUntilPage && historicalMaxCoveredPage <= predictUntilPage
 * 2. 半页停读书签自动消除：该页被后续（或本次）整页实读覆盖后自动失效
 * 3. 覆盖页、新增覆盖、重读页次与交卷判分的无副作用计算
 */
const ReadingRules = (() => {
  const range = (a, b) => (a === b ? String(a) : a + "–" + b);

  const span = (a, b) => {
    if (b < a) return [];
    return Array.from({ length: b - a + 1 }, (_, i) => a + i);
  };

  const sorted = (arr) => [...new Set(arr)].sort((a, b) => a - b);

  function ranges(arr) {
    const seg = [];
    for (const n of sorted(arr)) {
      if (seg.length && seg[seg.length - 1][1] === n - 1) {
        seg[seg.length - 1][1] = n;
      } else {
        seg.push([n, n]);
      }
    }
    return seg.map((t) => range(t[0], t[1])).join("、");
  }

  const pg = (arr) => (arr && arr.length ? ranges(arr) + " 页" : "还没有选页");

  function coveredPages(logs) {
    return new Set((logs || []).flatMap((record) => record.pages || []));
  }

  function totalPageReads(logs) {
    return (logs || []).reduce((sum, record) => sum + ((record.pages || []).length), 0);
  }

  function totalRepeatCount(logs) {
    const covered = coveredPages(logs);
    return Math.max(0, totalPageReads(logs) - covered.size);
  }

  function historicalMaxPage(logs) {
    const covered = coveredPages(logs);
    if (!covered.size) return 0;
    return Math.max(...covered);
  }

  function selectionStats(selectedPages, logs) {
    const historical = coveredPages(logs);
    const actual = sorted(selectedPages);
    const newPages = actual.filter((n) => !historical.has(n));
    const repeatPages = actual.filter((n) => historical.has(n));
    return {
      actual,
      selectedCount: actual.length,
      newPages,
      newCoverageCount: newPages.length,
      repeatPages,
      repeatCount: repeatPages.length,
      historicalCoveredCount: historical.size,
      historicalMax: historical.size ? Math.max(...historical) : 0,
    };
  }

  /**
   * 计算该书当前有效的半页停读书签（无需独立建表）。
   * 取最近一条设置 bookmarkPage 的记录；若该页已被同期或后续任意整页实读覆盖，
   * 或后续记录显式清除了书签，则自动返回 null。
   */
  function getActiveBookmark(logs) {
    const list = logs || [];
    const coveredSince = new Set();
    for (let i = list.length - 1; i >= 0; i -= 1) {
      const record = list[i];
      for (const p of record.pages || []) {
        coveredSince.add(p);
      }
      if (record.bookmarkCleared) {
        return null;
      }
      if (Number.isInteger(record.bookmarkPage)) {
        if (coveredSince.has(record.bookmarkPage)) {
          return null;
        }
        return {
          page: record.bookmarkPage,
          note: record.bookmarkNote || "",
          logId: record.id || null,
          createdAt: record.createdAt || "",
        };
      }
    }
    return null;
  }

  // 同一组只取优先级最高的一项，先分散到不同的起页，再补同页的项。
  function choose(items, limit, eligible) {
    if (!limit || limit <= 0) return [];
    const weight = new Map([
      ["家长编辑", 65],
      ["parent_edit", 65],
      ["老师提示", 42],
      ["teacher_hint", 42],
      ["按讲解编写", 30],
      ["lesson_note", 30],
    ]);
    const priority = (item) =>
      (item.until ? 100 : 0) + (weight.get(item.source) ?? 0) + item.b;
    const candidates = (items || [])
      .filter(eligible)
      .sort((x, y) => priority(y) - priority(x));

    const groups = new Set();
    const first = [];
    const more = [];
    const seenPages = new Set();

    for (const item of candidates) {
      if (item.group && groups.has(item.group)) continue;
      if (item.group) groups.add(item.group);
      (seenPages.has(item.a) ? more : first).push(item);
      seenPages.add(item.a);
    }
    return first.concat(more).slice(0, limit);
  }

  /**
   * 动态抽题与抽词（含 v2 预测题防剧透规则）
   * - 以本次勾选的整页为准，历史已读、视频进度或起止端点均不能填补跳页。
   * - 预测题（item.until != null）仅当：
   *   1) max(selectedPages) === item.until
   *   2) historicalMaxCoveredPage <= item.until（未读过后文，防剧透）
   */
  function pickContent(book, lesson, pagesInput, mode, options = {}) {
    const pages = pagesInput instanceof Set ? pagesInput : new Set(pagesInput || []);
    if (!pages.size) {
      return { q: [], w: [], hint: "", meta: { spoilerBlockedIds: [] } };
    }

    const historicalSet =
      options.historicalCovered instanceof Set
        ? options.historicalCovered
        : coveredPages(options.logs !== undefined ? options.logs : book.logs || []);
    const histMax = historicalSet.size ? Math.max(...historicalSet) : 0;
    const end = Math.max(...pages);

    const includes = ({ a, b }) => span(a, b).every((n) => pages.has(n));
    const spoilerBlockedIds = [];

    const eligible = (item) => {
      if (!item.on) return false;
      if (!includes(item)) return false;
      if (item.until != null) {
        if (end !== item.until) return false;
        if (histMax > item.until) {
          spoilerBlockedIds.push(item.id);
          return false;
        }
      }
      return true;
    };

    const q = choose(book.qs, book.nq, eligible);
    if (q.length === 2 && q[0].a > q[1].a) {
      q.reverse();
    }
    const w = choose(book.words, book.nw, eligible);

    let hint = "";
    if (book.mark && pages.size) {
      const parts = lesson && Array.isArray(lesson.parts) ? lesson.parts : [];
      const matchedPart = parts
        .filter((p) => p.type === mode && includes(p))
        .slice(-1)[0];
      hint = matchedPart
        ? matchedPart.hint
        : "找找你刚才在纸书上画记号的地方，挑一句读给家人听。";
    }

    return {
      q,
      w,
      hint,
      meta: {
        endPage: end,
        historicalMaxAtCreation: histMax,
        spoilerBlockedIds,
      },
    };
  }

  /**
   * 步骤 1 确认实读：生成不可变快照记录（含覆盖、重读、半页书签与 PDF 版本号）
   */
  function createRecord(book, lesson, pagesInput, mode, options = {}) {
    const logs = options.logs !== undefined ? options.logs : book.logs || [];
    const historical = coveredPages(logs);
    const actual = sorted(Array.isArray(pagesInput) ? pagesInput : [...pagesInput]);
    const pageSet = new Set(actual);
    const snapshot = structuredClone(
      pickContent(book, lesson, pageSet, mode, { historicalCovered: historical })
    );

    const rawBookmarkPage =
      Number.isInteger(options.bookmarkPage) && !pageSet.has(options.bookmarkPage)
        ? options.bookmarkPage
        : null;

    const repeat = actual.filter((n) => historical.has(n)).length;
    const newCount = actual.length - repeat;

    return {
      id: options.id || "log-" + Date.now() + "-" + Math.floor(Math.random() * 1000),
      bookId: book.id,
      lessonId: lesson ? lesson.id : null,
      scheduleId: options.scheduleId || null,
      title: mode === "自由阅读" || !lesson ? "自由阅读" : "第 " + lesson.num + " 讲 · " + lesson.name,
      mode,
      pages: actual,
      newCount,
      repeat,
      usedVideo: Boolean(options.usedVideo),
      durationSeconds: Number(options.durationSeconds) || 0,
      bookmarkPage: rawBookmarkPage,
      bookmarkNote: rawBookmarkPage ? String(options.bookmarkNote || "").trim() : "",
      bookmarkCleared: Boolean(options.bookmarkCleared),
      pdfRevision: Number(options.pdfRevision ?? book.pdfRevision ?? 1),
      snapshot,
      reviewStatus: "pending_review",
      answers: {},
      correctCount: null,
      totalQuestions: snapshot.q.length,
      addedWordIds: [],
      completedSchedule: false,
      rewardResult: null,
      createdAt: options.createdAt || "刚刚",
      reviewedAt: null,
    };
  }

  /**
   * 步骤 2 严格判分（依据冻结快照，不依赖后续题库改动）
   */
  function evaluateReview(record, answersMap) {
    const qs = (record && record.snapshot && record.snapshot.q) || [];
    const normalized = {};
    let correctCount = 0;
    const details = [];

    for (const q of qs) {
      const selected = answersMap && answersMap[q.id];
      const hasAnswer =
        Number.isInteger(selected) && selected >= 0 && selected < (q.options || []).length;
      const isCorrect = hasAnswer && selected === q.key;
      if (hasAnswer) {
        normalized[q.id] = selected;
      }
      if (isCorrect) {
        correctCount += 1;
      }
      details.push({
        questionId: q.id,
        selectedIndex: hasAnswer ? selected : null,
        correctIndex: q.key,
        hasAnswer,
        isCorrect,
      });
    }

    const allAnswered = details.every((d) => d.hasAnswer);
    return {
      totalQuestions: qs.length,
      correctCount,
      allAnswered,
      normalizedAnswers: normalized,
      details,
    };
  }

  return {
    range,
    span,
    sorted,
    ranges,
    pg,
    coveredPages,
    totalPageReads,
    totalRepeatCount,
    historicalMaxPage,
    selectionStats,
    getActiveBookmark,
    choose,
    pickContent,
    createRecord,
    evaluateReview,
  };
})();

if (typeof module !== "undefined") {
  module.exports = ReadingRules;
}
