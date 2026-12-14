"use strict";

/**
 * 小芽「学习资料库与纸书伴读计划」原型数据（Phase 3）
 * 严格遵循零原生 Emoji 红线；包含全部 4 类资料（book / pdf / image_set / media）
 * 以及 paper_guided 与 chapter(v1) 共存样本。
 */
const LearningResourcesData = (() => {
  const SUBJECT_FOLDERS = [
    {
      subject: "语文",
      folders: ["语文 / 精读伴读", "语文 / 课内拓展", "语文 / 电子课本", "语文 / 梳理图集"],
    },
    {
      subject: "数学",
      folders: ["数学 / 单元讲义"],
    },
    {
      subject: "英语",
      folders: ["英语 / 晨读听读"],
    },
    {
      subject: "通识",
      folders: ["通识 / 博物百科"],
    },
  ];

  // 《柳林风声（第1册）》纸书模拟原文摘录（用于电脑翻看原书 PDF 与按题回看原页）
  // 纸书第 6 页对应本版 PDF 第 12 页；每题均显式记录 sourcePages，不将偏移写死在通用逻辑中。
  const WILLOWS_PAGE_CONTENT = {
    6: {
      pdfPage: 12,
      chapter: "第一章 · 河堤春晓",
      heading: "春天的召唤",
      paragraphs: [
        "鼹鼠整个上午都在家里忙着春季大扫除。刷子蘸着白灰浆，沾得他浑身都是斑点，鼻子尖也白了一块。",
        "春天就在头顶上的空气里，在泥土的缝隙里，用轻柔却不容拒绝的声音呼唤着他。他再也忍不住，一把扔下刷子，沿着陡峭的小通道，一口气往地面上钻去。",
      ],
      highlight: "他一把扔下刷子，沿着陡峭的小通道，一口气往地面上钻去。",
    },
    7: {
      pdfPage: 13,
      chapter: "第一章 · 河堤春晓",
      heading: "嫩芽与河岸的眼睛",
      paragraphs: [
        "阳光暖融融地照在草地上，树枝上的嫩芽争先恐后地探出头来。鼹鼠连要去哪儿都还没想好，却觉得心里格外惬意。",
        "他走到一条从未见过的大河边，好奇地打量着对岸树根下的黑洞。忽然，黑洞深处亮起两颗一闪一闪的小星星，接着露出一对小巧的耳朵和湿润的绒毛——那是河鼠正打量着他呢。",
      ],
      highlight: "树枝上的嫩芽争先恐后地探出头来……忽然，黑洞深处亮起两颗一闪一闪的小星星。",
    },
    8: {
      pdfPage: 14,
      chapter: "第一章 · 河堤春晓",
      heading: "第一次登上小船",
      paragraphs: [
        "河鼠撑着一只蓝白相间的小船划过来，爽快地邀请鼹鼠上船坐坐。鼹鼠小心翼翼地踩上船头，脚下微微晃动，却觉得新奇极了。",
        "“世界上没有什么事，比单单在小船上晃悠更值得干的了。”河鼠笑着说，顺手拎起一只装得鼓鼓囊囊的野餐篮。",
      ],
      highlight: "世界上没有什么事，比单单在小船上晃悠更值得干的了。",
    },
    9: {
      pdfPage: 15,
      chapter: "第一章 · 河堤春晓",
      heading: "午后小船上的美梦",
      paragraphs: [
        "河水轻轻拍打船舷，阳光透过柳条洒在船垫上。鼹鼠靠在软垫子上，眯起眼睛，在微风里做起了白日美梦。",
        "河鼠看在眼里，什么也没说，只是安安静静地继续划桨，好让这位第一次坐船的新朋友不受打扰地享受这一会儿。",
      ],
      highlight: "河鼠看在眼里，只是安安静静地继续划桨，没有打扰他。",
    },
    10: {
      pdfPage: 16,
      chapter: "第一章 · 河堤春晓",
      heading: "野树林与宽广世界",
      paragraphs: [
        "鼹鼠指着远方黑压压的林子问那是什么地方。河鼠压低声音说，那是野树林，河岸的居民平时轻易不去那里。",
        "他们又聊起林子外头更远的世界，河鼠摆摆手，表示自己一辈子都离不开这条生机勃勃的小河。",
      ],
      highlight: "那是野树林，河岸的居民平时轻易不去那里。",
    },
    11: {
      pdfPage: 17,
      chapter: "第一章 · 河堤春晓",
      heading: "水獭与害羞的狗獾",
      paragraphs: [
        "正当他们摆开崭新的野餐布时，水面冒起一串水泡，水獭探出湿漉漉的脑袋打招呼，聊了两句又倏地滑进水里。",
        "不远处的草丛中，狗獾慢慢走了出来，可他一看见河岸边有好几位朋友，便咕哝了一句，转身退回了树丛里。河鼠笑着解释，老狗獾一向不大爱交际。",
      ],
      highlight: "狗獾一看见河岸边有朋友，便咕哝了一句，转身退回了树丛里。",
    },
    12: {
      pdfPage: 18,
      chapter: "第一章 · 河堤春晓",
      heading: "转折前的悬念",
      paragraphs: [
        "整个下午都像涂了蜂蜜一样甜美，回程的河风凉爽而温柔。原本这一天会成为鼹鼠记忆里最完美的一天——如果不是因为后来发生的一件事。",
        "鼹鼠盯着河鼠轻巧起落的船桨，心里忽然冒出一个念头：划船看起来这么容易，我一定也能行！没等河鼠答应，他猛地扑过去抢过了船桨。",
      ],
      highlight: "原本这一天会成为最完美的一天——如果不是因为后来发生的一件事。",
    },
    13: {
      pdfPage: 19,
      chapter: "第一章 · 河堤春晓",
      heading: "落水后的体贴",
      paragraphs: [
        "只听扑通一声，小船猛地一歪，两个伙伴一起栽进了清凉的河水里。河鼠费了好大力气才把湿漉漉的鼹鼠拖上岸，又潜回水底捞起野餐篮。",
        "鼹鼠羞愧得鼻子发酸，眼看就要掉下眼泪。河鼠却温和地笑着说要教他游泳和划船，说完悄悄把头转开望向河面，好让朋友能自在地擦干眼泪。",
      ],
      highlight: "河鼠温和地答应教他游泳和划船，说完悄悄把头转开望向河面。",
    },
    14: {
      pdfPage: 20,
      chapter: "第一章 · 河堤春晓",
      heading: "和小河交上朋友",
      paragraphs: [
        "那天傍晚，他们在河鼠温暖的客厅里烤干了毛，聊着河岸上的趣事。从那以后，鼹鼠跟着河鼠学会了游泳，也学会了稳稳地划桨。",
        "他常常坐在芦苇丛边，静静听风吹过水面发出的沙沙声——他真正跟这条小河交上了朋友。",
      ],
      highlight: "他学会了游泳划船，也喜欢安静地听河边的声音，真正跟小河交上了朋友。",
    },
    15: {
      pdfPage: 21,
      chapter: "第二章 · 大路朝天",
      heading: "鸭子谣与河鼠的心思",
      paragraphs: [
        "一个晴朗的早晨，鼹鼠兴冲冲地来请河鼠带他去拜访蟾蜍，可河鼠正埋头琢磨自己刚谱好的小曲儿，一时无暇顾及。",
        "河面上几只鸭子正把脑袋扎进水里觅食，尾巴朝天翘着。河鼠忍不住潜到水下挠他们痒痒，鸭子们只好纷纷抬起头，恳求他自己去别处玩。",
      ],
      highlight: "河鼠正琢磨刚谱好的小曲儿，一时无暇顾及；鸭子们恳求他别再来水下捣乱。",
    },
    16: {
      pdfPage: 22,
      chapter: "第二章 · 大路朝天",
      heading: "吟唱《鸭子谣》",
      paragraphs: [
        "河鼠笑嘻嘻地爬上岸，把自己刚才看见的画面编成了一首俏皮的《鸭子谣》：“脑袋朝下钻进水，尾巴朝天翘得高。”",
        "鸭子们在水里摇摇头，觉得自己正正经经忙着找吃的，实在不想被人编进打趣的歌里。",
      ],
      highlight: "脑袋朝下钻进水，尾巴朝天翘得高。",
    },
    17: {
      pdfPage: 23,
      chapter: "第二章 · 大路朝天",
      heading: "鼹鼠举手赞成鸭子",
      paragraphs: [
        "鼹鼠起初觉得这首小曲儿押韵不太讲究，听完鸭子们说只想安静做自己的事，立刻举起爪子说：“鸭子们说得对！”",
        "河鼠愣了一下，不太乐意地撇撇嘴，不过很快又爽快地解开小船缆绳，答应带鼹鼠顺河去看望蟾蜍。",
      ],
      highlight: "鼹鼠赞成鸭子只想安静做自己喜欢的事，河鼠却不太乐意听这句赞成。",
    },
    18: {
      pdfPage: 24,
      chapter: "第二章 · 大路朝天",
      heading: "去往蟾蜍宅的路上",
      paragraphs: [
        "小船绕过一道弯，河鼠一边划桨一边聊起蟾蜍：“他是个热心肠的好伙伴，待人实在又慷慨，就是偶尔爱吹点牛，也总容易迷上新花样。”",
        "远处树梢后渐渐露出一栋红砖砌成的大房子，宽阔的草坪一直铺到水边。",
      ],
      highlight: "他待人热情体贴，就是有时爱吹牛，总容易迷上新花样。",
    },
    19: {
      pdfPage: 25,
      chapter: "第二章 · 大路朝天",
      heading: "引以为傲的蟾蜍宅",
      paragraphs: [
        "鼹鼠忍不住夸赞蟾蜍宅真是整条河岸最令人愉快的住处。蟾蜍听完眼睛一亮，立刻得意地补充道：“何止河岸，放在哪儿都是最漂亮的！”",
        "河鼠在旁边有点尴尬地轻轻咳嗽了一声，蟾蜍却全然不在意，热情地拉着两位客人往马车房走去。",
      ],
      highlight: "“何止河岸，我的房子放在哪儿都是最漂亮的！”",
    },
    20: {
      pdfPage: 26,
      chapter: "第二章 · 大路朝天",
      heading: "崭新的金丝雀黄大篷车",
      paragraphs: [
        "蟾蜍把以前热衷的划船称作“小孩儿游戏”，拍着马厩旁一辆漆成亮黄色的大篷车，兴致勃勃地宣布旅行才是他唯一值得投入终身的新事业。",
        "“今天在这里，明天就能去另一处看新风景，前方大路畅通无阻！”于是，鼹鼠紧跟着凑上前细看车厢，河鼠却双爪插兜留在原地，心里满是狐疑。",
      ],
      highlight: "“今天在这里，明天去另一处看新风景！”于是，鼹鼠紧跟着去看车，河鼠留在原地。",
    },
    21: {
      pdfPage: 27,
      chapter: "第二章 · 大路朝天",
      heading: "一应俱全的车厢与午饭",
      paragraphs: [
        "大篷车里折叠床、小炉灶、挂钩和罐头一应俱全，鼹鼠看得眼睛发亮。可河鼠心里铁了心要留在熟悉的河岸边，坚决表示不愿去凑这个热闹。",
        "吃午饭时，蟾蜍继续绘声绘色地描绘沿途风景，鼹鼠在一旁听得入了迷，连勺子都忘了放下。",
      ],
      highlight: "大篷车里一应俱全，河鼠起初铁了心要回河边。",
    },
    22: {
      pdfPage: 28,
      chapter: "第二章 · 大路朝天",
      heading: "河鼠不忍心扫兴",
      paragraphs: [
        "蟾蜍眉飞色舞地讲着自己的旅行座右铭，鼹鼠悄悄拽了拽河鼠的袖子。河鼠看看两位兴致勃勃的朋友，终究不忍心让大家失望，叹了口气点头答应同行。",
        "当天下午，老灰马套上车辕，亮黄色的大篷车叮叮当当地驶上了乡间大路。",
      ],
      highlight: "河鼠看看两位兴致勃勃的朋友，终究不忍心让大家失望，点头答应同行。",
    },
    23: {
      pdfPage: 29,
      chapter: "第二章 · 大路朝天",
      heading: "黄昏宿营与夜谈",
      paragraphs: [
        "夕阳西下时，他们在荒原边卸下马具，支起炉灶煮了一锅热腾腾的炖菜。晚风吹过草坡，连一向恋家的河鼠也觉得露天晚餐别有一番滋味。",
        "夜深后，蟾蜍很快就钻进铺位睡得香甜，河鼠和鼹鼠坐在车辕上轻声聊着白天的见闻。",
      ],
      highlight: "夜里他们坐在车辕上轻声聊天，河鼠心里仍牵挂着这位爱冲动的朋友。",
    },
    24: {
      pdfPage: 30,
      chapter: "第二章 · 大路朝天",
      heading: "清早赖床的旅行家",
      paragraphs: [
        "前一天把旅行夸得天花乱坠的蟾蜍，第二天清早却把被子蒙过头顶赖在床上怎么也叫不醒。",
        "河鼠和鼹鼠只好先忙着去村口买鸡蛋、喂马、生火做早饭。河鼠虽仍想念老河，却担心留下蟾蜍一人不妥当，还是选择继续同行。",
      ],
      highlight: "蟾蜍赖在床上不起，两个朋友只好先忙起了喂马和做早饭的活儿。",
    },
    25: {
      pdfPage: 31,
      chapter: "第二章 · 大路朝天",
      heading: "远处传来的轰鸣声",
      paragraphs: [
        "午后他们驶上一条宽阔的公路，正悠闲地往前走着，身后远处忽然扬起一团浓密的灰尘，一个黑点正以惊人的速度逼近。",
        "空气里传来一阵尖锐而古怪的鸣笛声，老灰马竖起耳朵，不安地甩起了脑袋。",
      ],
      highlight: "远处扬起浓密的灰尘，一个黑点伴着鸣笛声飞快逼近。",
    },
    26: {
      pdfPage: 32,
      chapter: "第二章 · 大路朝天",
      heading: "汽车呼啸而过",
      paragraphs: [
        "一辆华丽的红色汽车卷着尘烟呼啸而过，转眼就缩成一个小黑点，只剩下远处蜜蜂般轻微的嗡嗡声。",
        "老灰马受惊之下完全失去控制，拉着亮黄色大篷车一头栽进了路旁的深沟里，车厢侧翻过来，锅碗瓢盆滚落一地。",
      ],
      highlight: "汽车远去成了蜜蜂般的嗡嗡声，受惊的老灰马把大篷车拖进了深沟。",
    },
    27: {
      pdfPage: 33,
      chapter: "第二章 · 大路朝天",
      heading: "着迷的蟾蜍",
      paragraphs: [
        "河鼠气得在路边直跺脚，鼹鼠忙着安抚颤抖的老灰马并收拾散落的罐头。",
        "只有蟾蜍一屁股坐在路中央，脸上挂着痴迷的笑容，嘴里不停念叨着那辆汽车的声音和速度，甚至反过来真诚地感谢河鼠愿意陪他出来旅行。",
      ],
      highlight: "同伴忙着收拾残局，蟾蜍却痴迷地感谢河鼠带他见到了汽车。",
    },
    28: {
      pdfPage: 34,
      chapter: "第二章 · 大路朝天",
      heading: "四分五裂的车轮",
      paragraphs: [
        "河鼠爬进深沟仔细检查大篷车：车轴已经折断，两只车轮几乎四分五裂，就算大家合力把车翻回来，也绝不可能再继续赶路了。",
        "他们只好牵着老灰马，顶着暮色朝最近的小镇步行而去。",
      ],
      highlight: "车轴折断、车轮四分五裂，就算把车翻回来也不能再继续使用。",
    },
    29: {
      pdfPage: 35,
      chapter: "第二章 · 大路朝天",
      heading: "步行去往小镇",
      paragraphs: [
        "一路上河鼠和鼹鼠累得气喘吁吁，蟾蜍却像踩着弹簧一样走在最前头，满脑子已经全是红色汽车的模样，早已把深沟里的大篷车抛到了九霄云外。",
        "到了小镇，河鼠赶紧安排好老灰马的去处，又买好了回河岸的晚班火车票。",
      ],
      highlight: "蟾蜍满脑子都是红色汽车，早已把心爱的大篷车抛到脑后。",
    },
    30: {
      pdfPage: 36,
      chapter: "第二章 · 大路朝天",
      heading: "新的痴迷开始了",
      paragraphs: [
        "第二天一早，河鼠和鼹鼠听说蟾蜍天还没亮就坐头班车进城去了——不出所料，他去订购一辆又大又亮的汽车。",
        "河鼠无奈地摇摇头：只要一有了新迷恋，这位老朋友就会把前不久发誓坚守一辈子的最爱彻底忘光。",
      ],
      highlight: "一有新迷恋，就把前不久的最爱抛到脑后。",
    },
  };

  function parseTimeToSeconds(str) {
    const parts = String(str || "00:00").split(":").map(Number);
    if (parts.length === 2 && !Number.isNaN(parts[0]) && !Number.isNaN(parts[1])) {
      return parts[0] * 60 + parts[1];
    }
    return 0;
  }

  function buildSourcePages(a, b) {
    const list = [];
    for (let p = a; p <= b; p += 1) {
      const info = WILLOWS_PAGE_CONTENT[p];
      list.push({ printed: p, pdf: info ? info.pdfPage : p + 6 });
    }
    return list;
  }

  function buildExcerpt(a, b) {
    const first = WILLOWS_PAGE_CONTENT[a];
    if (!first) return "纸书第 " + a + " 页相关原文摘录。";
    const pdfSpan =
      a === b
        ? "PDF 第 " + first.pdfPage + " 页"
        : "PDF 第 " + first.pdfPage + "–" + (WILLOWS_PAGE_CONTENT[b]?.pdfPage ?? first.pdfPage) + " 页";
    return "纸书第 " + (a === b ? a : a + "–" + b) + " 页（" + pdfSpan + "）：" + first.highlight;
  }

  // 完整承接 sample.js 的 29 题与 18 词
  const WILLOWS_QUESTIONS = [
    {
      a: 7, b: 7,
      prompt: "想给这两页画一幅春景图，哪一笔最合适？",
      options: ["嫩芽争着从枝头钻出来", "枯叶被风吹得满地打转", "积雪把树根盖得严严实实"],
      key: 0,
      reason: "书里用“争先恐后”写叶芽，仿佛春天一来，连小芽也等不及了。",
      until: null, on: true, source: "按讲解编写", id: "q0",
    },
    {
      a: 7, b: 7,
      prompt: "鼹鼠明明连去哪儿都没想好，怎么还挺开心？",
      options: ["他已经打扫完了整间屋子", "他今天不用出门，能好好休息了", "他可以自由自在地在春天里散步了"],
      key: 2,
      reason: "他放下了手里的活儿，走出家门。享受春天，本身就让他觉得惬意。",
      until: null, on: true, source: "按讲解编写", id: "q1",
    },
    {
      a: 7, b: 7,
      prompt: "黑洞里两颗一闪一闪的“星星”，后来变成了什么？",
      options: ["落在水里的两点阳光", "河鼠打量鼹鼠的眼睛", "洞口挂着的两盏小灯"],
      key: 1,
      reason: "黑洞里先有亮点，再露出耳朵和绒毛。顺着这些线索，就能找到新朋友。",
      until: null, on: true, source: "按讲解编写", id: "q2",
    },
    {
      a: 9, b: 9,
      prompt: "鼹鼠靠在垫子上做起美梦，河鼠是怎么陪他的？",
      options: ["继续划船，让他安静地享受这一会儿", "给他讲野树林里有趣的事情", "请他坐起身，一起试着划船"],
      key: 0,
      reason: "朋友正享受第一次坐船的乐趣。河鼠看在眼里，没有打扰他。",
      until: null, on: true, source: "按讲解编写", id: "q3",
    },
    {
      a: 11, b: 11,
      prompt: "老师在狗獾旁边批了“内向”。哪件事最能帮你看出来？",
      options: ["他一见有朋友在就转身离开", "他在河里一边划船一边摇晃", "他把大家请到自己的船上做客"],
      key: 0,
      reason: "先看狗獾出现时的动作，再读河鼠对他的评价。两处都说明他不大爱交际。",
      until: null, on: true, source: "按讲解编写", id: "q4",
    },
    {
      a: 12, b: 12,
      prompt: "第 12 页有句话让老师想画一张哭脸。读到这里，你会怎样猜？",
      options: ["今天的好事才刚开始", "大家的故事到这里结束了", "这一天接下来恐怕有点不顺"],
      key: 2,
      reason: "“如果不是因为后来发生的一件事”留下一个悬念。记住你的猜想，读下去时再验证。",
      until: 12, on: true, source: "按讲解编写", id: "q5",
    },
    {
      a: 12, b: 13,
      prompt: "回头看第 12 页，什么动作让这一天险些变糟？",
      options: ["河鼠停了船，让鼹鼠收拾篮子", "鼹鼠没等河鼠答应，就抢过了船桨", "水獭忽然离开，水面上只剩下泡泡"],
      key: 1,
      reason: "鼹鼠看河鼠划得轻巧，觉得自己也会了。书页一翻，船就翻了。",
      until: null, on: true, source: "按讲解编写", id: "q6",
    },
    {
      a: 13, b: 13,
      prompt: "鼹鼠快掉眼泪的时候，河鼠为什么悄悄把头转开？",
      options: ["他在看水獭游去了哪里", "他在生气，不愿意再理鼹鼠", "他想让朋友能悄悄擦泪，少一点难为情"],
      key: 2,
      reason: "河鼠答应教鼹鼠游泳、划船，还给朋友留了擦泪的机会。这个小动作让我们看见了他的体贴。",
      until: null, on: true, source: "按讲解编写", group: "照顾朋友", id: "q7",
    },
    {
      a: 15, b: 15,
      prompt: "鼹鼠请河鼠帮忙，他的心思却在哪儿？",
      options: ["刚刚谱好的小曲儿上", "正在岸边休息的小船上", "准备送给朋友的礼物上"],
      key: 0,
      reason: "找到“无暇顾及”前面的那句话。河鼠一心想着自己刚谱好的曲子。",
      until: null, on: true, source: "按讲解编写", id: "q8",
    },
    {
      a: 15, b: 15,
      prompt: "鸭子们为什么恳求河鼠自己去玩？",
      options: ["他们想请河鼠去帮鼹鼠", "河鼠一捣乱，他们就得从水里把头抬起来", "河鼠坐在岸上哼曲子，吵得他们睡不着"],
      key: 1,
      reason: "鸭子正把头埋在水里，河鼠却来挠痒痒。他觉得有趣，鸭子们却被打扰了。",
      until: null, on: true, source: "按讲解编写", group: "鸭子的反应", id: "q9",
    },
    {
      a: 19, b: 19,
      prompt: "客人夸蟾蜍宅令人愉快，蟾蜍马上又加了一句。哪句话最像他说的？",
      options: ["“我的房子，放在哪儿都是最漂亮的！”", "“别光夸我的，也说说河鼠的家吧。”", "“我家还有很多地方要好好收拾呢。”"],
      key: 0,
      reason: "蟾蜍先把房子夸成整个河区最漂亮的，紧接着又把范围扩大了。你能从语气里听出他的得意。",
      until: null, on: true, source: "按讲解编写", id: "q10",
    },
    {
      a: 20, b: 20,
      prompt: "蟾蜍说起马车时，哪件事最能让他兴奋？",
      options: ["每天在同一个码头练习划船", "今天在这里，明天就能去另一处看新风景", "邀请所有朋友留在家里欣赏草坪"],
      key: 1,
      reason: "他一口气数了好多地方，越说越兴奋。让他着迷的是一路上不断变化的风景。",
      until: null, on: true, source: "按讲解编写", id: "q11",
    },
    {
      a: 21, b: 22,
      prompt: "河鼠起初那么想留在河边，午饭时怎么又点头了？",
      options: ["他发现老河不值得留恋", "他担心两位兴致勃勃的朋友会失望", "他早就想过一回赶车的日子"],
      key: 1,
      reason: "把第 21 页的“铁了心”和第 22 页的“不忍心”连起来读。河鼠舍不得老河，也舍不得朋友扫兴。",
      until: null, on: true, source: "纸书选题", id: "q12",
    },
    {
      a: 6, b: 7,
      prompt: "鼹鼠为什么扔下刷子，一口气跑到地面上？",
      options: ["他听到河鼠在屋外催他，怕赶不上约好的船", "他发现刷墙的白灰浆用完了，要去河边找材料", "他被春天的气息吸引，想出去自由地走走"],
      key: 2,
      reason: "他在屋里就闻到青草的香味，听到小鸟唱歌。等他出来时，连去哪儿都还没想好。",
      until: null, on: true, source: "书本包", id: "q13",
    },
    {
      a: 8, b: 12,
      prompt: "从第一次坐船到抢过船桨，鼹鼠对划船的态度发生了什么变化？",
      options: ["从抢着要划船，到宁愿在垫子上睡一整天", "从没坐过船，到觉得自己也能像河鼠那样划", "从一直不敢碰桨，到学会游泳以后才去划船"],
      key: 1,
      reason: "他看河鼠划得轻松，就以为自己也行。坐过一次船和学会划船之间还差着练习。",
      until: null, on: true, source: "书本包", id: "q14",
    },
    {
      a: 13, b: 13,
      prompt: "鼹鼠翻了船又快哭了。河鼠哪两个举动最能让他既安心又不难为情？",
      options: ["提出教他游泳划船，又转过头让他悄悄擦泪", "替他收好船桨，叮嘱他以后只能坐在岸边看", "把翻船的经过讲给伙伴听，再建议他回地下住"],
      key: 0,
      reason: "教他本领能解决困难，转过头又照顾了他的心情。河鼠留意到了朋友没说出口的需要。",
      until: null, on: true, source: "书本包", group: "照顾朋友", id: "q15",
    },
    {
      a: 13, b: 14,
      prompt: "结尾说鼹鼠“跟小河交上了朋友”，哪件事最能说明这句话？",
      options: ["他认识了住在林子里的动物，记住了他们的名字", "他学会游泳划船，还喜欢安静地听河边的声音", "他知道了野餐篮里有什么，还能说出饮料的名字"],
      key: 1,
      reason: "以前小河对他很陌生，后来他既能在水里玩，也爱听岸边的风声。“朋友”写出了这种亲近。",
      until: null, on: true, source: "书本包", id: "q16",
    },
    {
      a: 15, b: 15,
      prompt: "鸭子朋友为什么恳求河鼠走开？",
      options: ["河鼠要带他们去拜访蟾蜍，他们却不想离开自己的家", "河鼠坐在岸边一直唱歌，吵醒了还在睡觉的小鸭子", "河鼠在水下逗他们，搅得他们没法好好忙自己的事"],
      key: 2,
      reason: "鸭子把头埋在水里时，河鼠就潜过去挠痒痒。河鼠觉得好玩，鸭子们却受不了了。",
      until: null, on: true, source: "书本包", group: "鸭子的反应", id: "q17",
    },
    {
      a: 15, b: 16,
      prompt: "如果给《鸭子谣》配一张插画，画哪一种姿势最合适？",
      options: ["脑袋扎进水里，尾巴高高露在水面上", "尾巴藏进水里，脑袋伸出来望着河岸", "脖子伸得老长，两只翅膀张开飞过芦苇"],
      key: 0,
      reason: "河鼠先看见了鸭子的动作，后来把这个动作反复写进歌词。",
      until: null, on: true, source: "书本包", id: "q18",
    },
    {
      a: 17, b: 17,
      prompt: "鼹鼠刚刚还批评这支歌，为什么后来又举手赞成？",
      options: ["他听完第二遍才发现这支歌特别适合跳舞", "他赞成鸭子不想被人编进歌里的意见", "他原本不喜欢鸭子，后来想跟他们一起唱歌"],
      key: 1,
      reason: "注意“说得对”接在谁的意见后面。鼹鼠赞同的是鸭子想安静做自己喜欢的事，河鼠却不乐意听这句赞成。",
      until: null, on: true, source: "书本包", id: "q19",
    },
    {
      a: 17, b: 18,
      prompt: "还没见到蟾蜍，鼹鼠从河鼠的介绍里听到了一个怎样的朋友？",
      options: ["喜欢独来独往，特别怕客人来访", "很有耐心，做什么事都能坚持到底", "待人热情体贴，有时也爱吹牛"],
      key: 2,
      reason: "河鼠喜欢这位朋友，也看得到他的毛病。两种特点放在一起，蟾蜍就像一个真实的老朋友。",
      until: null, on: true, source: "书本包", id: "q20",
    },
    {
      a: 19, b: 20,
      prompt: "蟾蜍一边贬低以前的爱好，一边怎样介绍新爱好？",
      options: ["认定它最有价值，愿意投入今后全部时间", "只想玩上两三天，然后继续原先的爱好", "嘴上说没什么，悄悄请大家替他拿主意"],
      key: 0,
      reason: "“唯一”“终身”和前面那句“小孩儿游戏”正好相反。他喜欢上新事物时总把话说得特别满。",
      until: null, on: true, source: "书本包", id: "q21",
    },
    {
      a: 20, b: 20,
      prompt: "如果给这段故事排一出戏，哪一组动作最符合两位朋友当时的反应？",
      options: ["两人一起围住大篷车，轮流试着赶马", "鼹鼠紧跟着去看车，河鼠留在原地", "河鼠跑上车挑选床铺，鼹鼠退到门后"],
      key: 1,
      reason: "不用听他们表态，只看一个往前走、一个站着不动，就知道两人兴趣不同。",
      until: null, on: true, source: "书本包", id: "q22",
    },
    {
      a: 22, b: 24,
      prompt: "河鼠很想回河边，却先后两次为朋友留下来。两次各是为什么？",
      options: ["答应出发是怕大家扫兴，继续同行是担心蟾蜍", "答应出发是嫌家里闷，继续同行是想找别的路", "答应出发是想看风景，继续同行是想学会赶车"],
      key: 0,
      reason: "午饭时他看到两位朋友兴致很高。夜里即使有机会回家，他仍牵挂留下蟾蜍是否妥当。",
      until: null, on: true, source: "书本包", id: "q23",
    },
    {
      a: 24, b: 24,
      prompt: "蟾蜍把旅行说得那么美妙，第二天清早却发生了什么？",
      options: ["他提议马上回河边，朋友们却想多住几天", "他第一个起床，替两位朋友准备了早饭", "他赖在床上，两个朋友先忙起了活儿"],
      key: 2,
      reason: "讲起旅行时他最兴奋，真要动手干活时他却起不来。说和做的差别让这一段很好笑。",
      until: null, on: true, source: "书本包", id: "q24",
    },
    {
      a: 25, b: 26,
      prompt: "明明写的是汽车，怎么一会儿又成了“蜜蜂”？",
      options: ["马车上的朋友先看见黑点，后来才认出真蜜蜂", "汽车越跑越远，看起来小，声音也轻了", "路边飞来一群蜜蜂，围着汽车发出很大的声响"],
      key: 1,
      reason: "把前一页的黑点和后一页的嗡嗡声接起来读，汽车在远处的样子和声音就都有了。",
      until: null, on: true, source: "书本包", id: "q25",
    },
    {
      a: 26, b: 28,
      prompt: "这次旅行为什么没法再坐原来的车继续？",
      options: ["马不肯离开马厩，大家只好把车留在镇上", "大家把马车卖掉了，准备一起改乘早班火车", "马受惊把车拖进深沟，车轴和车轮都坏了"],
      key: 2,
      reason: "第 26 页交代出事的经过，第 28 页写检查结果。即使把车翻回来，也不能继续使用。",
      until: null, on: true, source: "书本包", id: "q26",
    },
    {
      a: 27, b: 29,
      prompt: "同伴忙着收拾残局，蟾蜍为什么反倒感谢河鼠？",
      options: ["正因为河鼠同意旅行，他才见到了令他着迷的汽车", "河鼠答应替他照看老灰马，让他安心留在小镇上", "他以为河鼠已经修好了车，可以继续住在大篷车里"],
      key: 0,
      reason: "朋友们看到的是损失，蟾蜍记住的却是汽车带来的兴奋。他觉得这次出行太值了。",
      until: null, on: true, source: "书本包", id: "q27",
    },
    {
      a: 28, b: 30,
      prompt: "哪句话最适合作为读完这一段后给蟾蜍写的评语？",
      options: ["遇到困难会先听完伙伴的建议，再慎重决定", "一有新迷恋，就把前不久的最爱抛到脑后", "说过要做一辈子的事，再难也一定坚持到底"],
      key: 1,
      reason: "大篷车刚被他说成终身事业，转眼就彻底放弃。他第二天一早的行动更说明了这一点。",
      until: null, on: true, source: "书本包", id: "q28",
    },
  ].map((q) => ({
    ...q,
    sourcePages: buildSourcePages(q.a, q.b),
    excerpt: buildExcerpt(q.a, q.b),
  }));

  const WILLOWS_WORDS = [
    { a: 7, b: 7, text: "争先恐后", py: "zhēng xiān kǒng hòu", desc: "生怕落后，都想赶到前头。", on: true, source: "老师提示", id: "w0" },
    { a: 7, b: 7, text: "惬意", py: "qiè yì", desc: "舒服又满意。散步时的鼹鼠就是这个心情。", on: true, source: "老师提示", id: "w1" },
    { a: 7, b: 7, text: "小心翼翼", py: "xiǎo xīn yì yì", desc: "非常小心，不敢大意。", on: true, source: "老师提示", id: "w2" },
    { a: 11, b: 11, text: "崭新", py: "zhǎn xīn", desc: "全新的。看看它在书里形容的是哪一样东西。", on: true, source: "老师提示", id: "w3" },
    { a: 11, b: 11, text: "水獭", py: "shuǐ tǎ", desc: "留心“獭”的读音。找找水獭在水面上突然消失的那一行。", on: true, source: "老师提示", id: "w4" },
    { a: 13, b: 13, text: "宽宏大量", py: "kuān hóng dà liàng", desc: "能原谅别人的过错，不斤斤计较。", on: true, source: "纸书选词", id: "w5" },
    { a: 13, b: 13, text: "体贴", py: "tǐ tiē", desc: "留意别人的感受，替对方着想。", on: true, source: "纸书选词", id: "w6" },
    { a: 15, b: 15, text: "无暇顾及", py: "wú xiá gù jí", desc: "忙着一件事，没有空管别的。", on: true, source: "老师提示", id: "w7" },
    { a: 15, b: 15, text: "嬉戏", py: "xī xì", desc: "开心地玩耍。", on: true, source: "纸书选词", id: "w8" },
    { a: 19, b: 19, text: "尴尬", py: "gān gà", desc: "不知道说什么、做什么才好。", on: true, source: "纸书选词", id: "w9" },
    { a: 20, b: 20, text: "畅通无阻", py: "chàng tōng wú zǔ", desc: "一路通畅，没有东西挡着。", on: true, source: "纸书选词", id: "w10" },
    { a: 21, b: 21, text: "一应俱全", py: "yī yīng jù quán", desc: "应该有的样样都有。", on: true, source: "纸书选词", id: "w11" },
    { a: 22, b: 22, text: "眉飞色舞", py: "méi fēi sè wǔ", desc: "形容说话时非常高兴、兴奋的样子。", on: true, source: "纸书选词", id: "w12" },
    { a: 22, b: 22, text: "座右铭", py: "zuò yòu míng", desc: "经常用来提醒自己的一句话。", on: true, source: "纸书选词", id: "w13" },
    { a: 20, b: 20, text: "狐疑", py: "hú yí", desc: "心里有疑问，拿不准。", on: true, source: "纸书选词", id: "w14" },
    { a: 20, b: 20, text: "马厩", py: "mǎ jiù", desc: "养马的地方。", on: true, source: "老师提示", id: "w15" },
    { a: 26, b: 26, text: "失去控制", py: "shī qù kòng zhì", desc: "无法再让事物照自己的意思行动。", on: true, source: "纸书选词", id: "w16" },
    { a: 28, b: 28, text: "四分五裂", py: "sì fēn wǔ liè", desc: "分成好几块，散开了。", on: true, source: "纸书选词", id: "w17" },
  ];

  const WILLOWS_LESSONS = [
    {
      id: "lesson-1",
      num: 1,
      name: "鼹鼠和河鼠的相遇",
      media: "061《柳林风声》伴读第01讲.mp4",
      duration: "16:27",
      durationSeconds: 987,
      parts: [
        { id: "p1-1", a: 2, b: 2, type: "导读", time: "00:26", timeOffsetSeconds: 26, hint: "圈出作者信息，留意自然景物描写。（导读不增加正文覆盖）" },
        { id: "p1-2", a: 6, b: 7, type: "带读", time: "01:26", timeOffsetSeconds: 86, hint: "给春景做旁批，圈出“争先恐后”，给“惬意”注音。" },
        { id: "p1-3", a: 7, b: 10, type: "自读", time: "07:20", timeOffsetSeconds: 440, hint: "自己补读河鼠出场和两位朋友初识的经过。" },
        { id: "p1-4", a: 11, b: 12, type: "带读", time: "07:30", timeOffsetSeconds: 450, hint: "看狗獾的反应，在转折处画一个哭脸，猜猜会发生什么。" },
        { id: "p1-5", a: 12, b: 14, type: "自读", time: "12:10", timeOffsetSeconds: 730, hint: "谁差点搞砸了一天？找一个让你认识河鼠的动作。" },
        { id: "p1-6", a: 15, b: 16, type: "带读", time: "13:15", timeOffsetSeconds: 795, hint: "从“无暇顾及”看河鼠的心思，留心他喜欢做什么。" },
        { id: "p1-7", a: 16, b: 20, type: "预读", time: "15:36", timeOffsetSeconds: 936, hint: "认识蟾蜍，找一处招人喜欢的地方和一处让人担心的地方。" },
      ],
    },
    {
      id: "lesson-2",
      num: 2,
      name: "跟着大篷车出发",
      media: "062《柳林风声》伴读第02讲.mp4",
      duration: "16:18",
      durationSeconds: 978,
      parts: [
        { id: "p2-1", a: 20, b: 23, type: "带读", time: "00:42", timeOffsetSeconds: 42, hint: "接第 20 页“于是”那一段，留意三个朋友对旅行的不同反应。" },
        { id: "p2-2", a: 24, b: 28, type: "自读", time: "15:44", timeOffsetSeconds: 944, hint: "旅行为什么提前结束？这件事带来了哪些后果？" },
      ],
    },
  ];

  function createInitialState() {
    const willowsBook = {
      id: "book-willows-1",
      externalKey: "wind-in-the-willows-vol1-2023",
      resourceType: "book",
      readingMode: "paper_guided",
      subject: "语文",
      folder: "语文 / 精读伴读",
      title: "柳林风声（第1册）",
      author: "肯尼斯·格雷厄姆",
      gradeTerm: "三年级上",
      editionLabel: "天地出版社 2023年5月版 · ISBN 978-7-5455-7671-9",
      summary: "全册正文第 6–30 页，含《河堤春晓》《大路朝天》两章与 2 讲精读伴读。",
      bodyPageStart: 6,
      bodyPageEnd: 30,
      pdfRevision: 1,
      allowFullPreview: true,
      nq: 2,
      nw: 2,
      mark: true,
      lessons: structuredClone(WILLOWS_LESSONS),
      qs: structuredClone(WILLOWS_QUESTIONS),
      words: structuredClone(WILLOWS_WORDS),
      pdfPages: WILLOWS_PAGE_CONTENT,
      logs: [],
    };

    // 预置两条初始实读记录：
    // 1) 昨日完成第 6–7 页带读（已交卷）
    // 2) 今日早些时候读了第 11 页（故意留出 8–10 页未覆盖缺口，且停在第 12 页半页书签 + 1 条待补答回顾）
    // 这样页面一打开即可同时体验：半页书签续读、待补答冻结快照、以及第 11–12 页触发防剧透预测题 q5！
    const log1 = ReadingRules.createRecord(
      willowsBook,
      willowsBook.lessons[0],
      [6, 7],
      "带读",
      {
        id: "log-seed-1",
        createdAt: "昨天 19:20",
        usedVideo: true,
        durationSeconds: 540,
        pdfRevision: 1,
      }
    );
    log1.reviewStatus = "completed";
    log1.answers = Object.fromEntries(log1.snapshot.q.map((q) => [q.id, q.key]));
    log1.correctCount = log1.snapshot.q.length;
    log1.addedWordIds = ["w0"];
    log1.reviewedAt = "昨天 19:26";
    willowsBook.logs.push(log1);

    const log2 = ReadingRules.createRecord(
      willowsBook,
      willowsBook.lessons[0],
      [11],
      "带读",
      {
        id: "log-seed-2",
        createdAt: "今天 08:15",
        usedVideo: true,
        durationSeconds: 310,
        bookmarkPage: 12,
        bookmarkNote: "读到「如果不是因为后来发生的一件事」那一段",
        pdfRevision: 1,
      }
    );
    willowsBook.logs.push(log2);

    const chapterBook = {
      id: "book-xiaoguwen-3a",
      resourceType: "book",
      readingMode: "chapter",
      subject: "语文",
      folder: "语文 / 课内拓展",
      title: "小古文精读 · 三年级上",
      author: "小芽教研整理",
      gradeTerm: "三年级上",
      editionLabel: "v1 章节排期模式（与纸书伴读零破坏共存）",
      summary: "沿用现有 v1 章节排期与按章作答契约，适合短篇文言诵读。",
      allowFullPreview: true,
      chapters: [
        {
          id: "ch-1",
          no: 1,
          title: "第 1 课 · 司马光",
          status: "completed",
          scoreText: "3/3 题满分",
          duration: "04:15",
          excerpt: "群儿戏于庭，一儿登瓮，足跌没水中。众皆弃去，光持石击瓮破之，水迸，儿得活。",
        },
        {
          id: "ch-2",
          no: 2,
          title: "第 2 课 · 守株待兔",
          status: "pending",
          scoreText: "待完成（v1 章节排期）",
          duration: "04:50",
          excerpt: "宋人有耕者。田中有株。兔走触株，折颈而死。因释其耒而守株，冀复得兔。",
        },
        {
          id: "ch-3",
          no: 3,
          title: "第 3 课 · 精卫填海",
          status: "locked",
          scoreText: "已收录 · 自由浏览",
          duration: "05:10",
          excerpt: "炎帝之少女，名曰女娃。女娃游于东海，溺而不返，故为精卫，常衔西山之木石，以堙于东海。",
        },
      ],
    };

    const chineseTextbookPdf = {
      id: "pdf-chinese-3a",
      resourceType: "pdf",
      readingMode: null,
      subject: "语文",
      folder: "语文 / 电子课本",
      title: "义务教育教科书 · 语文（三年级上册）",
      author: "人民教育出版社",
      gradeTerm: "三年级上",
      editionLabel: "高清扫描版 · 8 页示例节选",
      summary: "支持电脑端翻页、目录跳转与护眼缩放，家长可随时按资料关闭电脑翻阅。",
      allowFullPreview: true,
      pages: [
        {
          pageNo: 1,
          label: "封面",
          unit: "义务教育教科书",
          heading: "语文 · 三年级上册",
          body: [
            "教育部审定 · 人民教育出版社课程教材研究所编著。",
            "本册围绕「学校生活」「金秋时节」「童话世界」「预测策略」等八个单元展开，配合课内朗读与字词积累。",
          ],
          note: "使用提示：日常预习与查字词可在电脑翻阅，精读长文仍以纸质课本为主。",
        },
        {
          pageNo: 2,
          label: "目录",
          unit: "全册目录（节选）",
          heading: "第一、二、三单元导览",
          body: [
            "第一单元：1 大青树下的小学 · 2 花的学校 · 3* 不懂就要问 · 语文园地一",
            "第二单元：4 古诗三首（山行 / 赠刘景文 / 夜书所见） · 5 铺满金色巴掌的水泥道",
            "第三单元：8 卖火柴的小女孩 · 9* 那一定会很好 · 快乐读书吧",
          ],
          note: "语文要素：阅读时，关注有新鲜感的词语和句子。",
        },
        {
          pageNo: 3,
          label: "第 1 课",
          unit: "第一单元 · 精读课文",
          heading: "1 大青树下的小学",
          body: [
            "早晨，从山坡上，从坪坝里，从一条条开着绒球花和太阳花的小路上，走来了许多小学生，有汉族的，有傣族的，有景颇族的，还有阿昌族和德昂族的。",
            "大家穿戴不同，来到学校，都成了好朋友。那鲜艳的服装，把学校打扮得绚丽多彩。",
          ],
          note: "重点词语：坪坝、绒球花、穿戴、鲜艳、绚丽多彩。",
        },
        {
          pageNo: 4,
          label: "第 2 课",
          unit: "第一单元 · 散文诗",
          heading: "2 花的学校（节选）",
          body: [
            "当雷云在天上轰响，六月的阵雨落下的时候，湿润的东风走过荒野，在竹林中吹着口笛。",
            "于是，一群一群的花从无人知道的地方突然跑出来，在绿草上跳舞、狂欢。",
          ],
          note: "朗读引导：把花朵想象成放学后奔跑的孩子，读出轻快与欣喜。",
        },
        {
          pageNo: 5,
          label: "第 4 课",
          unit: "第二单元 · 古诗三首",
          heading: "山行 · [唐] 杜牧",
          body: [
            "远上寒山石径斜，白云生处有人家。",
            "停车坐爱枫林晚，霜叶红于二月花。",
          ],
          note: "字义提示：坐，因为；生处，产生、生出的地方。",
        },
        {
          pageNo: 6,
          label: "园地一",
          unit: "第一单元 · 语文园地",
          heading: "词句段运用与日积月累",
          body: [
            "含有身体部位的四字词语：摇头晃脑、披头散发、张牙舞爪、提心吊胆、面红耳赤、口干舌燥。",
            "《所见》[清] 袁枚：牧童骑黄牛，歌声振林樾。意欲捕鸣蝉，忽然闭口立。",
          ],
          note: "建议将容易写错的成语加入默写词本定期听写。",
        },
        {
          pageNo: 7,
          label: "第 8 课",
          unit: "第三单元 · 童话",
          heading: "8 卖火柴的小女孩（节选）",
          body: [
            "天冷极了，下着雪，又快黑了。这是一年的最后一天——大年夜。",
            "在这又冷又黑的晚上，一个乖巧的小女孩，赤着脚在街上走着。",
          ],
          note: "阅读方法：体会童话丰富的想象，感受人物命运与愿望。",
        },
        {
          pageNo: 8,
          label: "识字表",
          unit: "附录 · 课后字词",
          heading: "高频易错字自查表",
          body: [
            "绒（róng）球 · 摔（shuāi）跤 · 荒（huāng）野 · 赠（zèng）送 · 寒（hán）径",
            "书写提醒：「绒」右边是「戎」，不要多写一撇；「寒」下方是两点，不是三横。",
          ],
          note: "配合纸面书写练习，每天练 5 个字保持字形端正。",
        },
      ],
    };

    const mathHandoutPdf = {
      id: "pdf-math-handout-3a",
      resourceType: "pdf",
      readingMode: null,
      subject: "数学",
      folder: "数学 / 单元讲义",
      title: "三年级上册数学 · 思维进阶讲义",
      author: "小芽数学教研",
      gradeTerm: "三年级上",
      editionLabel: "第 1–4 单元核心例题 · 4 页",
      summary: "时分秒、万以内加减法巧算、倍的认识图示法与长方形周长变式精讲。",
      allowFullPreview: true,
      pages: [
        {
          pageNo: 1,
          label: "第 1 讲",
          unit: "第一单元 · 时、分、秒",
          heading: "经过时间的分段计算法",
          body: [
            "例题：图书角上午 8:45 开放，到 10:10 结束阅读，一共开放了多长时间？",
            "思路：先补到整点（8:45 到 9:00 为 15 分），再算整小时（9:00 到 10:00 为 1 小时），最后加 10 分，合计 1 小时 25 分。",
          ],
          note: "避坑提醒：时间进率是 60，列竖式借位时 1 小时换作 60 分，不是 100 分。",
        },
        {
          pageNo: 2,
          label: "第 2 讲",
          unit: "第二单元 · 万以内加减法",
          heading: "凑整法与基准数巧算",
          body: [
            "例题：计算 398 + 247 - 199。",
            "思路：把 398 看作 400 - 2，把 199 看作 200 - 1；先算 400 - 200 + 247 = 447，再调整 -2 + 1 = -1，结果为 446。",
          ],
          note: "口诀：多加要减去，多减要加回。",
        },
        {
          pageNo: 3,
          label: "第 3 讲",
          unit: "第五单元 · 倍的认识",
          heading: "画线段图解和倍问题",
          body: [
            "例题：书架上绘本是科普书的 3 倍，两种书一共 24 本，科普书有多少本？",
            "思路：把科普书画成 1 份，绘本画成 3 份，总数对应 1 + 3 = 4 份；每份 24 ÷ 4 = 6 本，故科普书 6 本。",
          ],
          note: "先找「1 份量」，再画对齐的线段图，数量关系一目了然。",
        },
        {
          pageNo: 4,
          label: "第 4 讲",
          unit: "第七单元 · 长方形与正方形",
          heading: "平移法巧求楼梯形周长",
          body: [
            "核心结论：规则凹凸楼梯图形通过水平边与竖直边向外平移，周长等于外接大长方形的周长。",
            "变式提醒：若出现向内凹陷的「U 形槽」，需额外加上两条无法平移抵消的竖边。",
          ],
          note: "动手拿直尺在草稿纸上标出平移箭头，切忌凭感觉漏边。",
        },
      ],
    };

    const poemMindmapImages = {
      id: "img-poem-mindmaps",
      resourceType: "image_set",
      readingMode: null,
      subject: "语文",
      folder: "语文 / 梳理图集",
      title: "三年级必背古诗思维导图",
      author: "小芽语文视觉整理",
      gradeTerm: "三年级上",
      editionLabel: "4 张高清矢量图谱",
      summary: "按意象、季节线索与情感脉络拆解三年级必背古诗，支持缩略条切换与缩放浏览。",
      allowFullPreview: true,
      items: [
        {
          id: "img-1",
          title: "《山行》意象与色彩脉络图",
          subtitle: "唐 · 杜牧 · 深秋行旅",
          caption: "从远景「寒山石径」推进到高处「白云人家」，再落脚近景「霜叶红于二月花」，由远及近层层升温。",
          nodes: {
            center: "山行",
            centerSub: "杜牧 · 秋游惊艳",
            branches: [
              { title: "远景 · 路径", detail: "寒山 / 石径斜（山高路曲）" },
              { title: "高处 · 人烟", detail: "白云生处 / 有人家（静谧生机）" },
              { title: "近景 · 停驻", detail: "停车 / 坐爱枫林晚（流连忘返）" },
              { title: "点睛 · 对比", detail: "霜叶红于二月花（胜过春花）" },
            ],
          },
        },
        {
          id: "img-2",
          title: "《赠刘景文》秋景与友情结构图",
          subtitle: "宋 · 苏轼 · 勉励挚友",
          caption: "前半写荷尽菊残的晚秋萧瑟，后半笔锋一转，用「橙黄橘绿」寄托对友人珍重风骨与丰收时节的鼓励。",
          nodes: {
            center: "赠刘景文",
            centerSub: "苏轼 · 挚友寄语",
            branches: [
              { title: "凋零之景", detail: "荷尽已无擎雨盖" },
              { title: "傲霜之姿", detail: "菊残犹有傲霜枝" },
              { title: "丰收亮色", detail: "正是橙黄橘绿时" },
              { title: "诗人寄语", detail: "勉励友人乐观坚守" },
            ],
          },
        },
        {
          id: "img-3",
          title: "《夜书所见》思乡线索图",
          subtitle: "宋 · 叶绍翁 · 秋夜客愁",
          caption: "萧萧秋风与寒声先勾起思乡，再由远处篱笆下的点灯挑促织画面，唤起童年温暖回忆。",
          nodes: {
            center: "夜书所见",
            centerSub: "叶绍翁 · 秋夜思乡",
            branches: [
              { title: "听觉起兴", detail: "萧萧梧叶送寒声" },
              { title: "客旅情思", detail: "江上秋风动客情" },
              { title: "视觉所见", detail: "夜深篱落一灯明" },
              { title: "童趣联想", detail: "知有儿童挑促织" },
            ],
          },
        },
        {
          id: "img-4",
          title: "《望天门山》动态视角示意图",
          subtitle: "唐 · 李白 · 行船远望",
          caption: "以江上孤帆为移动观察点，看青山如门豁然劈开、碧水东流回旋，气势开阔明朗。",
          nodes: {
            center: "望天门山",
            centerSub: "李白 · 壮阔江景",
            branches: [
              { title: "山势劈开", detail: "天门中断楚江开" },
              { title: "江水回旋", detail: "碧水东流至此回" },
              { title: "两岸迎面", detail: "两岸青山相对出" },
              { title: "孤帆向日", detail: "孤帆一片日边来" },
            ],
          },
        },
      ],
    };

    const morningAudioMedia = {
      id: "media-morning-audio",
      resourceType: "media",
      readingMode: null,
      subject: "英语",
      folder: "英语 / 晨读听读",
      title: "晨读古诗与英文绘本音频合集",
      author: "小芽双语播音室",
      gradeTerm: "三年级上",
      editionLabel: "4 段纯享音频 · 支持倍速与跟读文稿",
      summary: "每日 5 分钟磨耳朵，含双语自然主题短文与晨读古诗示范朗诵。",
      allowFullPreview: true,
      tracks: [
        {
          id: "tr-1",
          title: "01 · Spring Along the Riverbank（河岸春日英文导听）",
          speaker: "Emma 老师 · 慢速标准英音",
          durationSeconds: 185,
          duration: "03:05",
          lines: [
            "00:00  Spring was moving in the air above and in the earth below.",
            "00:38  Mole threw down his brush and ran straight up to the warm meadow.",
            "01:22  By the shining river, two bright eyes winked from a dark little hole.",
            "02:10  Good morning, Mole! Would you like to come over for a boat ride?",
          ],
        },
        {
          id: "tr-2",
          title: "02 · Words of the Meadow（春日自然核心词汇跟读）",
          speaker: "Emma 老师 · 词句跟读",
          durationSeconds: 142,
          duration: "02:22",
          lines: [
            "00:00  meadow — 草地，牧场。The warm meadow smells like fresh grass.",
            "00:40  riverbank — 河岸。Water Rat lives along the quiet riverbank.",
            "01:18  oar — 船桨。Hold the oar gently and row with the current.",
            "01:50  picnic basket — 野餐篮。The basket is packed with cold lemonade.",
          ],
        },
        {
          id: "tr-3",
          title: "03 · 秋日古诗三首示范朗诵（《山行》《赠刘景文》《夜书所见》）",
          speaker: "林老师 · 语文晨读示范",
          durationSeconds: 210,
          duration: "03:30",
          lines: [
            "00:00  《山行》唐 · 杜牧：远上寒山石径斜，白云生处有人家。",
            "00:55  停车坐爱枫林晚，霜叶红于二月花。",
            "01:35  《赠刘景文》宋 · 苏轼：荷尽已无擎雨盖，菊残犹有傲霜枝。",
            "02:30  一年好景君须记，最是橙黄橘绿时。",
          ],
        },
        {
          id: "tr-4",
          title: "04 · The Open Road Caravan（大路朝天英文精听片段）",
          speaker: "Emma 老师 · 故事演播",
          durationSeconds: 196,
          duration: "03:16",
          lines: [
            "00:00  Look at the canary-yellow caravan shining beside the stable.",
            "00:52  Here today, up and off to somewhere new tomorrow, cried Toad.",
            "01:44  Mole stepped forward with curiosity, while Rat stayed quietly behind.",
            "02:35  True friends care about each other even when plans go sideways.",
          ],
        },
      ],
    };

    const riverbankNatureCards = {
      id: "img-riverbank-nature",
      resourceType: "image_set",
      readingMode: null,
      subject: "通识",
      folder: "通识 / 博物百科",
      title: "自然博物馆 · 河岸动物科普卡",
      author: "小芽自然博物小组",
      gradeTerm: "通识拓展",
      editionLabel: "3 张图文对照卡 · 配套《柳林风声》",
      summary: "帮孩子把童话里的鼹鼠、河鼠、水獭与狗獾对应到真实自然界的栖息地与习性。",
      allowFullPreview: true,
      items: [
        {
          id: "nat-1",
          title: "鼹鼠的地下通道结构",
          subtitle: "地下建筑师 · 哺乳纲",
          caption: "鼹鼠前爪宽大如铁铲，能在松软草地下挖出多层通道与储粮室，春天常在土壤表层活动。",
          nodes: {
            center: "欧洲鼹鼠",
            centerSub: "草地地下栖息",
            branches: [
              { title: "前爪特征", detail: "宽阔外翻，天生擅长挖掘" },
              { title: "洞穴分区", detail: "主巢室、觅食浅道与排水道" },
              { title: "感官特点", detail: "视力较弱，嗅觉触觉极其灵敏" },
              { title: "书本关联", detail: "第 6 页从地道一口气钻回地面" },
            ],
          },
        },
        {
          id: "nat-2",
          title: "水䶄（河鼠）与水獭的区别",
          subtitle: "湿地邻居 · 习性对照",
          caption: "原著里的“河鼠”其实是欧洲水䶄，偏爱河岸草茎；而水獭体型更大，是矫健的捕鱼高手。",
          nodes: {
            center: "河岸双邻",
            centerSub: "水䶄 vs 水獭",
            branches: [
              { title: "体型对比", detail: "水䶄小巧圆润 / 水獭修长敏捷" },
              { title: "食性差异", detail: "水䶄吃水草嫩芽 / 水獭善捕鱼虾" },
              { title: "巢穴位置", detail: "均喜欢树根与河堤隐蔽洞口" },
              { title: "书本关联", detail: "第 11 页水獭冒泡打招呼又溜走" },
            ],
          },
        },
        {
          id: "nat-3",
          title: "欧亚狗獾与森林夜行习性",
          subtitle: "内向的林间绅士",
          caption: "狗獾通常在幽深林地营建世代相传的大洞穴，白天休息、黄昏后外出，确实天生低调不喜喧闹。",
          nodes: {
            center: "欧亚狗獾",
            centerSub: "野树林居民",
            branches: [
              { title: "外貌标志", detail: "黑白相间的脸部条纹" },
              { title: "社交性格", detail: "警觉内敛，避开人群与嘈杂" },
              { title: "活动节律", detail: "晨昏与夜间觅食，冬季减少外出" },
              { title: "书本关联", detail: "第 11 页见到朋友便转身回林中" },
            ],
          },
        },
      ],
    };

    const schedules = [
      {
        id: "sched-today-1",
        scheduledDay: "今天",
        bookId: "book-willows-1",
        lessonId: "lesson-1",
        targetPartIds: ["p1-4"],
        targetPages: [11, 12],
        targetPageRange: "11–12 页",
        mode: "带读",
        title: "第 1 讲 · 带读 11–12 页（狗獾与转折悬念）",
        estimatedMinutes: 15,
        status: "pending",
        completedLogId: null,
        taskSource: "作业塔 · 今日排期",
      },
      {
        id: "sched-today-2",
        scheduledDay: "今天",
        bookId: "book-willows-1",
        lessonId: "lesson-1",
        targetPartIds: ["p1-5"],
        targetPages: [12, 13, 14],
        targetPageRange: "12–14 页",
        mode: "自读",
        title: "第 1 讲 · 自读 12–14 页（翻船风波与河鼠的体贴）",
        estimatedMinutes: 15,
        status: "pending",
        completedLogId: null,
        taskSource: "作业塔 · 今日排期",
      },
    ];

    return {
      // 演示控制状态
      demo: {
        allowFullPreview: true,
        simulatePdfRevisionMismatch: false,
      },
      // 顶部主标签: "library" | "today"
      activeTab: "library",
      // Finder 侧栏筛选: { kind: "smart"|"all"|"type"|"subject"|"folder", value: string }
      sidebarFilter: { kind: "all", value: "all" },
      searchQuery: "",
      viewMode: "grid", // "grid" | "list"
      selectedResourceId: null, // null 表示在 Finder 列表视图，有值表示查看资料详情

      // 各类查看器内部状态
      pdfViewer: {
        pageIndex: 0,
        zoom: 100,
      },
      imageViewer: {
        itemIndex: 0,
        zoom: 100,
      },
      mediaPlayer: {
        trackIndex: 0,
        playing: false,
        currentSeconds: 24,
        speed: 1.0,
      },

      // 纸书伴读舞台状态（null 表示在今日伴读总览）
      stage: null,
      /*
        stage 结构：
        {
          bookId: "book-willows-1",
          lessonId: "lesson-1",
          scheduleId: "sched-today-1" | null,
          phase: "reading" | "confirm" | "review",
          mode: "带读" | "自读" | "预读" | "自由阅读",
          activePartId: "p1-4",
          playing: false,
          playerSeconds: 450,
          playbackSpeed: 1.0,
          usedVideo: false,
          elapsedSeconds: 42,
          showPdfDrawer: false,
          pdfDrawerPage: 12,
          // Step 1 选页草稿
          selectedPages: [11, 12],
          bookmarkPageInput: "",
          bookmarkNoteInput: "",
          // Step 2 当前回顾记录
          activeLogId: null,
          isMakeupMode: false,
          draftAnswers: {},
          markScheduleDone: true,
          openSourceQuestionId: null,
          validationMessage: "",
        }
      */

      // 全局默写词本（与回顾页「加入默写词本」双向联动）
      dictationWordIds: ["w0"],
      showDictationDrawer: false,
      showDemoPopover: false,

      // 今日幂等激励状态（每日仅发 1 次）
      dailyReward: {
        issued: false,
        txId: null,
        issuedAt: null,
        scheduleTitle: null,
        orchardEnergy: 4,
        orchardStars: 1,
        whaleCardCode: "001",
        whaleCardName: "书鲸卡 001 · 春日河岸",
      },

      // 所有学习资料
      resources: [
        willowsBook,
        chapterBook,
        chineseTextbookPdf,
        mathHandoutPdf,
        poemMindmapImages,
        morningAudioMedia,
        riverbankNatureCards,
      ],
      schedules,
      toast: null,
    };
  }

  return {
    SUBJECT_FOLDERS,
    WILLOWS_PAGE_CONTENT,
    parseTimeToSeconds,
    createInitialState,
  };
})();

if (typeof module !== "undefined") {
  module.exports = LearningResourcesData;
}
