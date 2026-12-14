-- 成组的常量都收在这张表里：尺寸、字号、颜色、稀有度、卡包、经典模式预设。
local M = {}

M.INK, M.PAPER = 15, 0

-- 尺寸表：界面里的长度只从这里取，其余按字体行高算。
M.S = {
  xs = 4, sm = 8, md = 16, lg = 24, xl = 40,
  margin = 16,
  radius = 8, radius_lg = 16,
  line = 2, line_bold = 3,
  hit = 44, bar = 16, control = 44,
  tile = 96,
}

-- 稀有度：从低到高，rank 用于比较「这个卡包最高能出什么」。
M.RARITIES = { "R", "SR", "SSR", "NBR" }
M.RANK = { R = 1, SR = 2, SSR = 3, NBR = 4 }

-- 四种卡包：series 决定从哪个系列取卡，weights 是各等级的出现权重。
-- prices = { 单抽, 十连 }，单位是金币；cover = 竖版封面素材 key。
-- sr_pity / ssr_pity：每个包自己的 SR / SSR 保底次数（抽到对应等级就清零）。
M.PACKS = {
  {
    id = "p1", key = "p1", series = "main", style = "plain", cover = "pack_p1",
    prices = { 1, 9 },
    weights = { { "R", 60 }, { "SR", 25 }, { "SSR", 12 }, { "NBR", 3 } },
    sr_pity = 10, ssr_pity = 50,
  },
  {
    id = "p2", key = "p2", series = "main", style = "deep", cover = "pack_p2",
    prices = { 2, 18 },
    weights = { { "R", 50 }, { "SR", 30 }, { "SSR", 15 }, { "NBR", 5 } },
    sr_pity = 10, ssr_pity = 50,
  },
  {
    id = "p3", key = "p3", series = "main", style = "relic", cover = "pack_p3",
    prices = { 3, 27 },
    weights = { { "R", 40 }, { "SR", 35 }, { "SSR", 18 }, { "NBR", 7 } },
    sr_pity = 10, ssr_pity = 30,
  },
  {
    id = "p4", key = "p4", series = "xmas", style = "xmas", cover = "pack_p4",
    prices = { 3, 27 },
    weights = { { "R", 50 }, { "SR", 30 }, { "SSR", 15 }, { "NBR", 5 } },
    sr_pity = 10, ssr_pity = 50,
  },
}

-- 包级保底：取不到时用默认值（常驻 10 / 50）。
function M.pack_sr_pity(pack) return pack and pack.sr_pity or 10 end
function M.pack_ssr_pity(pack) return pack and pack.ssr_pity or 50 end

-- 兜底权重：卡包或旧存档没带权重时用它（最高 SSR）。
M.FREE_WEIGHTS = { { "R", 60 }, { "SR", 28 }, { "SSR", 12 } }

-- 旧圣诞包「再抽 9 次必出最高等级」保底：新档已不用，兼容旧计数保留常量。
M.PITY = 9

-- 常驻包双保底（包级覆盖时用包里的 sr_pity / ssr_pity）。
M.SR_PITY = 10
M.SSR_PITY = 50

-- 罐子皮肤：价格写死，key 同时作为存档字段值。玻璃罐默认免费拥有。
-- tomato：番茄钟视图（免费、新用户默认）——主页不画外罐，只显示番茄钟素材，
-- 指针由代码画、跟着倒计时转，桌宠在这一视图里不显示。
M.SKINS = {
  { id = "tomato", price = 0 },
  { id = "glass", price = 0 },
  { id = "clay", price = 30 },
  { id = "night", price = 50 },
  { id = "snow", price = 80 },
}
M.SKIN_BY_ID = {}
for _, sk in ipairs(M.SKINS) do M.SKIN_BY_ID[sk.id] = sk end
-- 新用户第一次打开就是番茄钟
M.DEFAULT_SKIN = "tomato"

-- 专注金币：每满 25 分钟 1 枚（25 分钟 1 枚、50 分钟 2 枚）。
M.COIN_MINUTES = 25

-- 桌宠成长：三阶（幼体 / 成体 / 完全体），每喂 PET_FEED_PER_STAGE 次升一阶。
M.PET_FEED_PER_STAGE = 10
M.PET_LEVELS = 3

-- 碎片：重复卡折算数量 / 指定卡兑换消耗；5 片 = 1 金币；3 张同卡融合升一级。
M.SHARD_GAIN = { R = 2, SR = 5, SSR = 15, NBR = 40 }
M.SHARD_COST = { R = 30, SR = 60, SSR = 120, NBR = 300 }
M.SHARD_PER_COIN = 5
M.FUSE_NEED = 3
M.NEXT_RANK = { R = "SR", SR = "SSR", SSR = "NBR" }

-- 图鉴里程碑奖励：比例、文案词条、金币。
M.BONUS_TAGS = {
  { 0.25, "bonus.25", 10 },
  { 0.5, "bonus.50", 25 },
  { 0.75, "bonus.75", 40 },
  { 1, "bonus.100", 80 },
}

-- 连续打卡：7 天一排，满 7 天当周可领一次（3 金币）。
M.CHECKIN_DAYS = 7
M.CHECKIN_COINS = 3

-- 每周三任务：每周一刷新，轮换。kind 决定看着哪个计数。
-- reward 为金币数；任务进度由 game.lua 现算，不存快照。
M.WEEK_TASKS = {
  { kind = "focus", need = 10, coins = 5, key = "task.focus10" },
  { kind = "pull", need = 5, coins = 4, key = "task.pull5" },
  { kind = "newcard", need = 3, coins = 5, key = "task.new3" },
}

-- 图鉴里程碑：按总数与按等级。coins 为金币，pack 为免费卡包序号（1 普通/2 进阶/3 秘藏）。
M.MILE_COUNT = {
  { need = 30, coins = 5, key = "mile.c30" },
  { need = 60, coins = 10, key = "mile.c60" },
  { need = 100, coins = 15, key = "mile.c100" },
  { need = 130, coins = 20, key = "mile.c130" },
  { need = 170, coins = 30, key = "mile.c170" },
}
-- 等级完成（只数主表）：R 60 张 5 金币 + 徽章；SR 40 张 10 金币；SSR 20 张免费进阶包；NBR 10 张免费秘藏包
M.MILE_RARITY = {
  { rarity = "R", need = 60, coins = 5, badge = true, key = "mile.r60" },
  { rarity = "SR", need = 40, coins = 10, key = "mile.sr40" },
  { rarity = "SSR", need = 20, pack = 2, key = "mile.ssr20" },
  { rarity = "NBR", need = 10, pack = 3, key = "mile.nbr10" },
}

-- 四个主题组：集齐一组奖金币 + 组徐章。ids 里全部拥有才算集齐。
M.GROUPS = {
  {
    id = "clock", coins = 8, key = "group.clock",
    ids = { "r02", "r44", "ssr20", "nbr05" },
  },
  {
    id = "lamp", coins = 10, key = "group.lamp",
    ids = { "sr01", "r37", "r40", "r43", "xsr01" },
  },
  {
    id = "desk", coins = 12, key = "group.desk",
    ids = { "r35", "r45", "r57", "r36", "r56", "r58" },
  },
  {
    id = "kitchen", coins = 10, key = "group.kitchen",
    ids = { "r03", "r05", "r06", "r23", "r52" },
  },
}
M.GROUP_BY_ID = {}
for _, g in ipairs(M.GROUPS) do M.GROUP_BY_ID[g.id] = g end

-- 图鉴章节：主线四章（按等级）+ 圣诞单独一章。章节名用代码画，不用新图。
M.CHAPTERS = {
  { id = "desk", rarity = "R", series = "main", key = "chap.desk" },
  { id = "organ", rarity = "SR", series = "main", key = "chap.organ" },
  { id = "logic", rarity = "SSR", series = "main", key = "chap.logic" },
  { id = "concept", rarity = "NBR", series = "main", key = "chap.concept" },
  { id = "xmas", rarity = nil, series = "xmas", key = "chap.xmas" },
}

-- 标本柜：每一排是一组已拥有的生物 + 一句固定的组合介绍（不自动拼句）。
-- ids 里全部拥有时这一排才出现。
M.CABINET = {
  {
    id = "clock", key = "cab.clock",
    ids = { "r02", "r44", "ssr20", "nbr05" },
  },
  {
    id = "lamp", key = "cab.lamp",
    ids = { "sr01", "r37", "r40", "r43", "xsr01" },
  },
  {
    id = "desk", key = "cab.desk",
    ids = { "r35", "r45", "r57", "r36", "r56", "r58" },
  },
  {
    id = "kitchen", key = "cab.kitchen",
    ids = { "r03", "r05", "r06", "r23", "r52" },
  },
}

-- 生物日记句库：图鉴口吻的固定句子，按当前桌宠取句。
-- M.DIARY_PET[卡 id] = 这只宠专属的句子表；没有专属句的宠用 M.DIARY 通句。
-- 同一张表内按日期轮换（(日序号 + 偏移) % 表长 + 1），不自动拼句。
M.DIARY = {
  "在罐子里转了三十六圈，最后决定还是原地站着。",
  "今天认出了三个人，其中一个是我自己。",
  "蹲着看了一整天的液面，它没动，我也没动。",
  "今天试了一百次开门，第一百零一次终于把门把手拧歪了。",
  "把一整天的心事说给罐壁听，罐壁回了我一声咚。",
  "今天没迟到，因为忘了现在是几点。",
  "数到七就困了，醒来接着从头数。",
  "学会了新的姿势，可惜只有我自己看得见。",
  "觉得液面今天特别高，其实是我自己往下沉了。",
  "被气泡吓了三次，第三次勇敢地没躲开。",
  "试着记住一件小事，记到一半忘了是什么。",
  "跟影子商量了一下，它愿意当我的一半。",
  "今天走得很慢，慢到可以数清每一粒灰。",
  "整理了所有的眉毛，然后忘了放在哪。",
  "决定明天早起，这个决定做了一整天。",
  "什么都没做，但坐得很端正。",
  "把今天的心情数了一遍，一共三种。",
  "试着整理自己，越整理越像原来那样。",
}

M.DIARY_PET = {
  -- 衔灯蚰 sr01：灯、影子、黑暗
  sr01 = {
    "今天灯亮了四次，有一次是被自己的影子吓亮的。",
    "灯灭的时候装作标本，灯亮的时候才敢伸懒腰。",
    "灯有点潮，亮起来的时候打了个喷嚏。",
    "把灯凑近罐壁照了照，发现罐壁另一边也有一盏。",
    "今晚灯亮得特别久，是想让你多看一眼。",
    "灯芯剪短了一点，胆子也跟着短了一点。",
    "数了数今天亮过几次，数到第四次数岔了。",
    "熄灯前把光留在罐子里，剩下的明天再用。",
  },
  -- 罐腹翁 r01：肚子里的陶罐与石子
  r01 = {
    "试着把石头吐出来，吐到一半舍不得，又吞回去了。",
    "数了数罐底的石子，比昨天多一颗，心情很好。",
    "把石子排成一街，又从街上走了一遍。",
    "今天很安静，安静到听见自己肚子里的水声。",
    "肚子又沉了一点，走路时响了整整一早上。",
    "把今天捡的石头擦了擦，擦完又放了回去。",
  },
  -- 拾钟兽 r02：背上的钟
  r02 = {
    "背上的钟又慢了两分，它说这样才追得上昨天。",
    "今天敲了八下钟，第八下敲给自己听。",
    "把钟卸下来擦了擦，再背上去时轻了一点。",
    "捡回来一口旧钟，不响，也就留着。",
    "钟声吵醒了隔壁的碗，道了一早上的歉。",
    "又慢了两分，我决定不修了，慢着挺好。",
  },
  -- 钟摆客 ssr20：摆与时间
  ssr20 = {
    "今天摆了四万次，没有一次摆得正。",
    "钟摆晃了一整天，时间被我晃忘了。",
    "有人说我报时慢了半拍，我不打算改。",
    "停摆了七分钟，那七分钟过得最清楚。",
    "想了想，把摆锤往左边推了一点，明天再说。",
  },
  -- 尾拖客 sr10：拖在身后的尾巴
  sr10 = {
    "尾巴今天拖到第三圈时打了个结，解开用了一下午。",
    "把尾巴绕自己一圈，薄薄地抱住自己。",
    "今天尾巴很轻，可能是因为心情很轻。",
    "数了数尾巴上的节，好像又多了两节。",
    "尾巴被液面浮起来了一点，姿势很好看。",
  },
  -- 伞耳狸 sr02：撑开与收起耳朵
  sr02 = {
    "专注的时候把耳朵撑开了，听到很多细小的声音。",
    "今天风大，耳朵收了整整三次。",
    "试着把两只耳朵同时转向前后，失败了。",
    "闲下来就把耳朵收起来，安安静静。",
    "听到了罐子外面有人在说话，好像是在夸我。",
  },
  -- 长腿矮 ssr01：摔跤与标记
  ssr01 = {
    "今天摔了三次，第一次最疼，第三次就习惯了。",
    "把摔过的次数记在罐壁上，快写满了。",
    "今天一次都没摔，所以一直很无聊。",
    "腿长了确实好看，走路确实难。",
    "又想摔一下，但忍住了。",
  },
  -- 钟摆生 r44：准时的七点
  r44 = {
    "七点准时敲了一下，敲醒自己也敲醒邻居。",
    "今天差点没敲在七点，紧张了一整天。",
    "敲的时候用力过猛，铃铛歪了一点。",
    "等着七点来，等得比前一天长。",
    "七点五分才想起来，只好补敲一下。",
  },
}

-- 日期限定卡：只在对应时间可抽出。
-- kind：weekday 用 now.weekday（1..7）；odd 用 day 的单双；hour 用 now.hour；md 用 month+day。
-- tip 是商店里展示的小字提示（i18n key）。
M.LIMITED_CARDS = {
  { id = "nbr03", kind = "weekday", value = 1, tip = "limit.nbr03" },
  { id = "nbr01", kind = "odd", tip = "limit.nbr01" },
  { id = "nbr05", kind = "hour", value = 3, tip = "limit.nbr05" },
  { id = "xnbr01", kind = "md", month = 12, day = 24, tip = "limit.xnbr01" },
}

M.LIMITED_BY_ID = {}
for _, lc in ipairs(M.LIMITED_CARDS) do M.LIMITED_BY_ID[lc.id] = lc end

-- 计时设置的取值范围
M.RANGE = {
  focus = { min = 5, max = 90, step = 5 },
  short = { min = 1, max = 30, step = 1 },
  long = { min = 5, max = 60, step = 5 },
  every = { min = 2, max = 8, step = 1 },
  goal = { min = 1, max = 12, step = 1 },
  rate = { min = 1, max = 3, step = 1 },
}

-- 一次会话里会用到这些字号，on_load 里先打开，免得第一帧现读字体超时。
M.FONT_SIZES = { 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 22, 24, 26, 28, 30, 34, 40, 48, 56, 64 }

M.HINT_BAR = 60

return M
