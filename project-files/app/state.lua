-- 状态与存档：金币、今日进度、收藏、碎片、获得顺序、图鉴里程碑。
-- 所有读写都走这里；抽卡与桌宠成长各自 require 本模块，不反向依赖。
local Cards = require("app.cards")
local Cfg = require("app.config")

local M = {}

-- 新装存款金币：0。以前为了开发调试给过 1000 的种子，上线前已归 0；
-- 金币只来自于专注结算与各项正常奖励，不凭空补。
local DEV_START_COINS = 0

-- 标本碎片：重复卡自动折算成碎片；碎片可换指定卡、换金币；3 张同卡融合升级。
M.SHARD = { R = 2, SR = 5, SSR = 15, NBR = 40 }
M.SHARD_COST = { R = 30, SR = 60, SSR = 120, NBR = 300 }
M.NEXT_RANK = { R = "SR", SR = "SSR", SSR = "NBR" }

local function new_today(dk)
  -- 今日只记专注数；金币是全局唯一余额，不随跨天重置。
  return { date = dk, focus = 0 }
end

-- 存档只留最近这些天的记录。
-- 为什么要裁剪：ctx.state 编成 JSON 有 16 KB 上限，而打卡记录和领奖记录是
-- 「一天一条」无限长的表——用满一年约 11 KB、两年就超过 20 KB，装不下会写入失败，
-- 表现就是用到后来频繁闪退、丢存档。这里只保留最近 180 天：
-- 连续打卡只看最近 7 天、成就页只看最近四周，180 天远远够用。
local KEEP_DAYS = 180

local function prune_days(map, today)
  if type(map) ~= "table" then return end
  local floor = (today or 0) - KEEP_DAYS
  if floor <= 0 then return end
  for k in pairs(map) do
    local n = tonumber(k)
    if n and n < floor then map[k] = nil end
  end
end

-- 裁剪所有「按日期累积」的表：打卡点亮、已领的 7 天奖励。
-- 在 init 里调用，每次读存档都会顺手收一次，旧存档也会自动变瘦。
function M.prune(ctx)
  local s = ctx.state
  local today = M.date_key(ctx)
  prune_days(s.focus_days, today)
  prune_days(s.checkin_claimed, today)
  return s
end

local function defaults()
  return { focus = 25, short = 5, long = 15, every = 4, goal = 6 }
end

function M.now_sec(ctx)
  return ctx.clock:now().epoch_sec
end

-- 当天日期键（本地日期），用于重置今日计数。
function M.date_key(ctx)
  local n = ctx.clock:now()
  if not n or not n.valid then return nil end
  return n.local_sec // 86400
end

-- 把旧存档里对不上卡表的 key 换成卡表里的正编号（保留张数），
-- 换不上的不动、不删（用户数据不丢），只让计数和逐张比对都看不到它。
-- 只动 collection 的 key，不动金币、碎片、成就、桌宠。
function M.repair_collection(s)
  if type(s.collection) ~= "table" then return end
  -- ① 旧档可能把收藏存成列表（{ "r01", "r02", ... }）而不是「编号 → 张数」。
  -- 这种表用键名计数能数出 9，但按卡编号逐张查全是 nil，所以正文 0、九格全空。
  -- 遇到就转成正常的映射表，张数按 1 算，不丢卡。
  local moved = nil
  for k, v in pairs(s.collection) do
    if type(k) == "number" and type(v) == "string" then
      local id = Cards.by_id[v] and v or nil
      if not id then
        local norm = v:lower():gsub("%.[%a]+$", "")
        if Cards.by_id[norm] then id = norm end
      end
      if id then
        moved = moved or {}
        moved[#moved + 1] = { from = k, to = id }
      end
    end
  end
  if moved then
    for _, it in ipairs(moved) do
      s.collection[it.from] = nil
      s.collection[it.to] = (tonumber(s.collection[it.to]) or 0) + 1
    end
  end

  -- ② 键名对不上卡表的（早期版本可能用文件名或大写编号当键），能对上的换成正编号（保留张数）。
  -- 换不上的不改不删（用户数据不丢），只让计数和逐张比对都看不到它。
  local fixed = nil
  for k, v in pairs(s.collection) do
    if type(k) == "string" and not Cards.by_id[k] then
      local norm = k:lower():gsub("%.[%a]+$", "")   -- 去掉 .png / .xic 后缀
      if Cards.by_id[norm] then
        fixed = fixed or {}
        fixed[#fixed + 1] = { from = k, to = norm, n = v }
      end
    end
  end
  if not fixed then return end
  for _, it in ipairs(fixed) do
    local have = s.collection[it.to]
    if not have then
      s.collection[it.to] = it.n
    elseif type(have) == "number" and type(it.n) == "number" then
      s.collection[it.to] = have + it.n
    end
    s.collection[it.from] = nil
    -- 获得顺序也要跟着认新编号，否则即使计数对了，排序也会把它当没拥有
    if type(s.order) == "table" then
      for i, oid in ipairs(s.order) do
        if oid == it.from then s.order[i] = it.to end
      end
    end
    if s.wish == it.from then s.wish = it.to end
    if s.pet == it.from then s.pet = it.to end
  end
end

-- 恢复出厂：皮肤回到新装默认（番茄钟），并清掉“亲手选过”的标记。
-- 与全新安装走同一条默认路径，保证恢复出厂后看到的就是新用户看到的画面。
function M.reset_skin(s)
  s.skin = Cfg.DEFAULT_SKIN
  s.skin_chosen = false
  return s
end

function M.init(ctx)
  local s = ctx.state
  -- 补齐缺失/旧档字段：新装或旧档都从这里起步。
  -- 金币只有一个来源：s.coins。仅新档（从未有过值）给一次种子，之后不再凭空补。
  if type(s.coins) ~= "number" then
    s.coins = DEV_START_COINS + 0.0
  end
  s.coins = s.coins + 0.0
  if s.coins < 0 then s.coins = 0 end
  if type(s.tickets) ~= "number" then s.tickets = 0 end
  if type(s.settings) ~= "table" then s.settings = defaults() end
  local sm = s.settings
  if type(sm.focus) ~= "number" then sm.focus = 25 end
  if type(sm.short) ~= "number" then sm.short = 5 end
  if type(sm.long) ~= "number" then sm.long = 15 end
  if type(sm.every) ~= "number" then sm.every = 4 end
  if type(sm.goal) ~= "number" then sm.goal = 6 end
  if type(s.collection) ~= "table" then s.collection = {} end
  -- 修旧存档里的无效卡 id：早期版本可能用文件名或大写编号当 key（如 "R01.png"），
  -- 卡表里查不到。这些 key 会让「已集」比正文大（顶栏 9、正文 0、九格全空）。
  -- 能对上的就换成卡表里的正编号（保留张数），对不上的不改不删，只是计数时跳过。
  M.repair_collection(s)
  -- 获得顺序：旧档按图鉴顺序补一份，保证排序稳定
  if type(s.order) ~= "table" then s.order = {} end
  if #s.order == 0 and #Cards.list > 0 then
    for _, c in ipairs(Cards.list) do
      if s.collection[c.id] then s.order[#s.order + 1] = c.id end
    end
  end
  if type(s.today) ~= "table" then s.today = new_today(M.date_key(ctx)) end
  if type(s.today.focus) ~= "number" then s.today.focus = 0 end
  -- 今日金币永远镜像全局余额，两边显示不会再对不上。
  s.today.coins = s.coins
  if type(s.pity) ~= "table" then s.pity = {} end
  if type(s.shards) ~= "number" then s.shards = 0 end
  if type(s.pity_sr) ~= "table" then s.pity_sr = {} end
  if type(s.pity_ssr) ~= "table" then s.pity_ssr = {} end
  if type(s.pet_exp) ~= "number" then s.pet_exp = 0 end
  -- 每只宠各自记喂食次数（key = 卡 id）；换宠不抹掉旧宠的成长
  if type(s.pet_grow) ~= "table" then s.pet_grow = {} end
  if type(s.pet_since_key) ~= "number" then s.pet_since_key = M.date_key(ctx) end
  if type(s.last_focus_key) ~= "number" then s.last_focus_key = M.date_key(ctx) end
  if type(s.skins) ~= "table" then s.skins = {} end
  if type(s.skin) ~= "string" or not Cfg.SKIN_BY_ID[s.skin] then s.skin = Cfg.DEFAULT_SKIN end
  -- 用户是否亲手选过皮肤：只有设置里主动点选才置 true（老存档没这个字段，默认 false）。
  if s.skin_chosen ~= true then s.skin_chosen = false end
  -- 迁移：旧版本默认就是玻璃罐，老存档里存着 skin="glass"，但那只是当时的默认值，
  -- 不是用户选的结果——真机上就表现为“全新使用却是玻璃罐，番茄钟占位图泡在液体里”。
  -- 所以：skin 是 glass 且从没亲手选过皮肤 → 改回默认的番茄钟；
  -- 用户自己点过的玻璃罐（skin_chosen=true）一律不动。
  if s.skin == "glass" and s.skin_chosen == false then s.skin = Cfg.DEFAULT_SKIN end
  if type(s.streak) ~= "number" then s.streak = 0 end
  if type(s.focus_days) ~= "table" then s.focus_days = {} end
  if type(s.checkin_claimed) ~= "table" then s.checkin_claimed = {} end
  if type(s.task_claimed) ~= "table" then s.task_claimed = {} end
  if type(s.mile_claimed) ~= "table" then s.mile_claimed = {} end
  if type(s.group_claimed) ~= "table" then s.group_claimed = {} end
  if type(s.free_packs) ~= "table" then s.free_packs = {} end
  if type(s.total_focus) ~= "number" then s.total_focus = 0 end
  if type(s.wish) ~= "string" then s.wish = nil end
  -- 卡表里已经没有的 id（诸如已下线/改名的卡）不能继续当桌宠或许愿卡：
  -- 桌宠退成“无桌宠”（主页罐里放番茄钟占位图），许愿卡清空，绝不留一个空白的宠物名。
  if type(s.pet) == "string" and not Cards.by_id[s.pet] then s.pet = nil end
  if type(s.wish) == "string" and not Cards.by_id[s.wish] then s.wish = nil end
  if type(s.bonus_claimed) ~= "table" then s.bonus_claimed = {} end
  if s.dev ~= true then s.dev = false end
  if s.dev_unlocked_all ~= true then s.dev_unlocked_all = false end
  if type(s.dev_coins) ~= "number" then s.dev_coins = 0 end
  if s.mode ~= "focus" and s.mode ~= "break" then s.mode = "focus" end
  -- 每次装回存档都顺手剪一次：只留最近 400 天的打卡与领奖记录，
  -- 否则存档会随天数无限长大，最终超出 16 KB 上限而写不进去（闪退）。
  M.prune(ctx)
  return s
end


-- 跨天就重置今日计数。任何读今日数字的地方先调它。
function M.refresh_today(ctx)
  local s = M.init(ctx)
  local dk = M.date_key(ctx)
  if dk and s.today.date ~= dk then
    s.today = new_today(dk)
    s.streak = 0
  end
  return s
end

function M.coins(ctx)
  M.refresh_today(ctx)
  if ctx.state.dev then return math.huge end
  return ctx.state.coins
end

-- 金币是否无限（开发模式）
function M.infinite_coins(ctx)
  return ctx.state.dev == true
end

function M.today_coins(ctx)
  -- 今日金币不再单独记账：与全局余额同一个值（只读镜像，避免两边显示不一致）。
  M.refresh_today(ctx)
  return M.init(ctx).coins
end

function M.today_focus(ctx)
  M.refresh_today(ctx)
  return ctx.state.today.focus
end

function M.tickets(ctx)
  return ctx.state.tickets or 0
end

function M.streak(ctx)
  return ctx.state.streak or 0
end

function M.total_focus(ctx)
  return ctx.state.total_focus or 0
end

function M.pity(ctx, pack_key)
  local s = M.init(ctx)
  local p = s.pity
  if type(p) ~= "table" then p = {} end
  return p[pack_key or "default"] or 0
end

function M.set_pity(ctx, pack_key, n)
  local s = M.init(ctx)
  if type(s.pity) ~= "table" then s.pity = {} end
  s.pity[pack_key or "default"] = n
end

-- 常驻包的双保底计数（SR / SSR 各一个，按卡包分开存）。
function M.pity_sr(ctx, pack_key)
  local s = M.init(ctx)
  if type(s.pity_sr) ~= "table" then s.pity_sr = {} end
  return s.pity_sr[pack_key or "default"] or 0
end

function M.set_pity_sr(ctx, pack_key, n)
  local s = M.init(ctx)
  if type(s.pity_sr) ~= "table" then s.pity_sr = {} end
  s.pity_sr[pack_key or "default"] = n
end

function M.pity_ssr(ctx, pack_key)
  local s = M.init(ctx)
  if type(s.pity_ssr) ~= "table" then s.pity_ssr = {} end
  return s.pity_ssr[pack_key or "default"] or 0
end

function M.set_pity_ssr(ctx, pack_key, n)
  local s = M.init(ctx)
  if type(s.pity_ssr) ~= "table" then s.pity_ssr = {} end
  s.pity_ssr[pack_key or "default"] = n
end

function M.shards(ctx)
  return M.init(ctx).shards or 0
end

function M.copies(ctx, id)
  return M.init(ctx).collection[id] or 0
end

function M.wish(ctx)
  return ctx.state.wish or nil
end

-- 每日目标进度，返回 done, goal, ratio。
function M.goal(ctx)
  M.refresh_today(ctx)
  local done = ctx.state.today.focus or 0
  -- 设置表缺失或 goal 异常时回退到 6，不能拿 nil 做比较（会让整个主页报错）
  local goal = (ctx.state.settings or {}).goal or 6
  if type(goal) ~= "number" or goal < 1 then goal = 6 end
  return done, goal, math.min(1, done / goal)
end

function M.owned(ctx, id)
  return (ctx.state.collection or {})[id] and true or false
end

function M.owned_count(ctx)
  -- 只数卡表里真实存在的卡：旧存档里可能残留已下线的卡 id（例如改名前的编号），
  -- 直接数 collection 的键会把它们算进去，导致顶栏「已集」比正文大（如 9 而正文 0）。
  -- 这里不动存档数据，只是计数时跳过卡表里没有的键，两处数字永远一致。
  local n = 0
  for id in pairs(ctx.state.collection or {}) do
    if Cards.by_id[id] then n = n + 1 end
  end
  return n
end

-- 碎片唯一的累加入口：只写 s.shards，绝不碰金币。返回累计后的碎片总数。
function M.add_shards(ctx, n)
  local s = M.init(ctx)
  n = math.floor((n or 0) + 0.5)
  if n > 0 then s.shards = (s.shards or 0) + n end
  return s.shards or 0
end

-- 收卡：首抽入图鉴（记顺序）；重复卡自动折算成碎片。
-- 抽到许愿卡时自动取消许愿。返回 is_new, 碎片数。
function M.add_card(ctx, card)
  local s = M.init(ctx)
  local had = s.collection[card.id]
  s.collection[card.id] = (had or 0) + 1
  local gain = 0
  if had then
    gain = M.SHARD[card.rarity] or 0
    if gain > 0 then M.add_shards(ctx, gain) end
  else
    s.order[#s.order + 1] = card.id
  end
  if s.wish == card.id then s.wish = nil end
  return had == nil, gain
end

-- 今日标本：从已拥有的卡里按日期固定挑一张（同一大不变，过了零点就换）。
-- 先优先当前桌宠；没有桌宠时从收藏里按日期轮换。
function M.daily_specimen(ctx)
  local s = M.init(ctx)
  local owned = {}
  for id in pairs(s.collection or {}) do
    if Cards.by_id[id] then owned[#owned + 1] = id end
  end
  if #owned == 0 then return nil end
  table.sort(owned)
  local dk = M.date_key(ctx) or 0
  local pick = owned[(dk % #owned) + 1]
  return Cards.by_id[pick]
end

-- 获得顺序表：id → 序号（1 起）。
function M.order_map(ctx)
  local s = M.init(ctx)
  local map = {}
  for i, id in ipairs(s.order or {}) do map[id] = i end
  return map
end

-- 标本许愿：只能许愿未拥有的卡（一次一张，抽到自动取消）。
function M.set_wish(ctx, id)
  if M.owned(ctx, id) then return false end
  ctx.state.wish = id
  ctx:save_state()
  return true
end

-- 某系列已集数量与总数。
function M.series_progress(ctx, series)
  local total = 0
  local got = 0
  for _, c in ipairs(Cards.by_series(series)) do
    total = total + 1
    if M.owned(ctx, c.id) then got = got + 1 end
  end
  return got, total
end

-- 检查图鉴收集奖励：每个系列到达里程碑，一次性发奖励（全部只发金币）。
-- 奖励：25% → 10 金币；50% → 25 金币；75% → 40 金币；100% → 80 金币。
local function grant_bonus(ctx, key, coins)
  local s = M.init(ctx)
  s.coins = s.coins + (coins or 0)
  s.bonus_claimed[key] = true
  ctx:save_state()
end

-- 抽卡后调用：返回刚触发的奖励描述，没有则 nil。
function M.check_album_bonus(ctx, series)
  local got, total = M.series_progress(ctx, series)
  if total <= 0 then return nil end
  local s = M.init(ctx)
  local tags = Cfg.BONUS_TAGS
  local out = nil
  for _, t in ipairs(tags) do
    local key = series .. ":" .. t[1]
    if got / total >= t[1] and not s.bonus_claimed[key] then
      grant_bonus(ctx, key, t[3])
      out = { key = key, label = t[2], coins = t[3] }
    end
  end
  return out
end

-- 拿系列里下一个还没拿的里程碑（用于图鉴进度提示）。
function M.next_bonus(ctx, series)
  local got, total = M.series_progress(ctx, series)
  local s = M.init(ctx)
  for _, t in ipairs(Cfg.BONUS_TAGS) do
    local key = series .. ":" .. t[1]
    if not s.bonus_claimed[key] then
      return math.ceil(total * t[1]), { label = t[2], coins = t[3] }
    end
  end
  return nil, nil
end

M.defaults = defaults

return M
