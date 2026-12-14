-- 留存奖励：连续打卡、每周三任务、图鉴里程碑、同组收集。
-- 设计原则：全部要用户手动领取（claim），领取前存档里只记「达标」，不偷偷发钱，
-- 这样界面上一定看得到「可领取」。断了只重数，不扣任何东西。
local M = {}

local Cfg = require("app.config")
local Game = require("app.game")
local Cards = require("app.cards")

-- 一周从周一开始：把日序换算成「本周周一」的日序。
-- 1970-01-01 是周四，所以 +3 后对 7 取余就是距周一的天数。
local function week_start(dk)
  return dk - ((dk + 3) % 7)
end

-- 今天日序；时间没对过时返回 nil（此时一切奖励都按「没达标」处理，不写入错误快照）
local function today_key(ctx)
  return Game.date_key(ctx)
end

-- ---------- 连续打卡 ----------

-- 今天是否已完成过专注（点亮今天）
function M.done_today(ctx)
  local s = Game.init(ctx)
  local today = today_key(ctx)
  if not today then return false end
  return (s.last_focus_key or -1) == today
end

-- 最近一段连续点亮的天数（0 = 已断）。
-- 今天练过从今天数；今天没练但昨天练过，连续仍成立（今天还有机会补上）。
function M.streak_days(ctx)
  local s = Game.init(ctx)
  local today = today_key(ctx)
  if not today then return 0 end
  local days = s.focus_days or {}
  local last = s.last_focus_key
  if not last then return 0 end
  local anchor
  if last == today then anchor = today
  elseif last == today - 1 then anchor = today - 1
  else return 0 end
  local n = 0
  while days[anchor - n] do n = n + 1 end
  return n
end

-- 当前这一排 7 格的起点：把连续段切成 7 天一块，取「现在脚下那块」的起点。
-- 连续 14 天时第二块从第 8 天开始，因此能领第二次。
function M.streak_start(ctx)
  local s = Game.init(ctx)
  local today = today_key(ctx)
  if not today then return nil end
  local days = s.focus_days or {}
  local last = s.last_focus_key
  if not last then return today end
  local anchor
  if last == today then anchor = today
  elseif last == today - 1 then anchor = today - 1
  else return today end
  -- 连续段起点
  local run_start = anchor
  while days[run_start - 1] do run_start = run_start - 1 end
  local run_len = 0
  while days[run_start + run_len] do run_len = run_len + 1 end
  -- 按 7 天分块，取包含 anchor 的那一块
  local block = (anchor - run_start) // Cfg.CHECKIN_DAYS
  return run_start + block * Cfg.CHECKIN_DAYS
end

-- 当前这一排 7 格的点亮情况（true/false 数组）
function M.streak_window(ctx)
  local s = Game.init(ctx)
  local days = s.focus_days or {}
  local start = M.streak_start(ctx)
  local lit = {}
  for k = 0, Cfg.CHECKIN_DAYS - 1 do
    lit[k + 1] = (start ~= nil) and (days[start + k] == true)
  end
  return lit, start
end

-- 这一排是否已满 7 天且还没领过
function M.streak_ready(ctx)
  local lit, start = M.streak_window(ctx)
  if not start then return false end
  for i = 1, Cfg.CHECKIN_DAYS do
    if not lit[i] then return false end
  end
  local s = Game.init(ctx)
  return not ((s.checkin_claimed or {})[tostring(start)] == true)
end

-- 领取满 7 天奖励：3 金币。返回金币数。
function M.claim_streak(ctx)
  if not M.streak_ready(ctx) then return nil, "not_ready" end
  local s = Game.init(ctx)
  local _, start = M.streak_window(ctx)
  s.checkin_claimed[tostring(start)] = true
  s.coins = (s.coins or 0) + Cfg.CHECKIN_COINS
  ctx:save_state()
  return Cfg.CHECKIN_COINS
end

-- ---------- 每周三任务 ----------

-- 本周的计数（过周自动视为 0，不写盘）
function M.week_stat(ctx)
  local s = Game.init(ctx)
  local today = today_key(ctx)
  if not today then return { start = nil, focus = 0, pull = 0, newcard = 0 } end
  local wk = week_start(today)
  if type(s.week) ~= "table" or s.week.start ~= wk then
    return { start = wk, focus = 0, pull = 0, newcard = 0 }
  end
  return s.week
end

-- 本周任务列表：每项带 progress / need / done / claimed
function M.week_tasks(ctx)
  local stat = M.week_stat(ctx)
  local s = Game.init(ctx)
  local today = today_key(ctx)
  local wk = today and week_start(today) or nil
  local claimed = {}
  if wk and type(s.task_claimed) == "table" and s.task_claimed.start == wk then
    claimed = s.task_claimed.ids or {}
  end
  local out = {}
  for i, tk in ipairs(Cfg.WEEK_TASKS) do
    local prog = stat[tk.kind] or 0
    if prog > tk.need then prog = tk.need end
    out[i] = {
      index = i, task = tk,
      progress = prog, need = tk.need,
      done = prog >= tk.need,
      claimed = claimed[i] == true,
    }
  end
  return out
end

-- 领取某个周任务
function M.claim_task(ctx, index)
  local it = M.week_tasks(ctx)[index]
  if not it or not it.done or it.claimed then return nil, "not_ready" end
  local s = Game.init(ctx)
  local today = today_key(ctx)
  if not today then return nil, "not_ready" end
  local wk = week_start(today)
  if type(s.task_claimed) ~= "table" or s.task_claimed.start ~= wk then
    s.task_claimed = { start = wk, ids = {} }
  end
  s.task_claimed.ids[index] = true
  s.coins = (s.coins or 0) + it.task.coins
  ctx:save_state()
  return it.task.coins
end

-- ---------- 图鉴里程碑 ----------

-- 某等级在主表里的收集数（只数 main，与「R 60 / SR 40 / SSR 20 / NBR 10」一致）
function M.rarity_progress(ctx, rarity)
  local got, total = 0, 0
  for _, c in ipairs(Cards.list) do
    if c.rarity == rarity and c.series == "main" then
      total = total + 1
      if Game.owned(ctx, c.id) then got = got + 1 end
    end
  end
  return got, total
end

-- 里程碑列表（按数量 + 按等级）
function M.milestones(ctx)
  local s = Game.init(ctx)
  -- 旧存档或异常存档里这些表可能是 nil / 非表：一律当空表算，不抛错。
  local claimed = type(s.mile_claimed) == "table" and s.mile_claimed or {}
  local out = {}
  local owned = Game.owned_count(ctx)
  for _, m in ipairs(Cfg.MILE_COUNT) do
    out[#out + 1] = {
      key = "c" .. m.need, label = m.key,
      need = m.need, coins = m.coins, pack = nil,
      progress = math.min(owned, m.need),
      reachable = owned >= m.need,
      claimed = claimed["c" .. m.need] == true,
    }
  end
  for _, m in ipairs(Cfg.MILE_RARITY) do
    local got = M.rarity_progress(ctx, m.rarity)
    out[#out + 1] = {
      key = "r" .. m.rarity, label = m.key,
      need = m.need, coins = m.coins, pack = m.pack, badge = m.badge,
      progress = math.min(got, m.need),
      reachable = got >= m.need,
      claimed = claimed["r" .. m.rarity] == true,
    }
  end
  return out
end

-- 领取某项里程碑：金币或免费卡包
function M.claim_milestone(ctx, key)
  for _, m in ipairs(M.milestones(ctx)) do
    if m.key == key then
      if not m.reachable or m.claimed then return nil, "not_ready" end
      local s = Game.init(ctx)
      if type(s.mile_claimed) ~= "table" then s.mile_claimed = {} end
      s.mile_claimed[key] = true
      if m.pack then
        Game.grant_pack(ctx, m.pack)
        ctx:save_state()
        return 0, m
      end
      s.coins = (s.coins or 0) + (m.coins or 0)
      ctx:save_state()
      return m.coins or 0, m
    end
  end
  return nil, "not_found"
end

-- ---------- 同组收集 ----------

function M.group_progress(ctx, gid)
  local grp = Cfg.GROUP_BY_ID[gid]
  if not grp then return 0, 0 end
  local got = 0
  for _, id in ipairs(grp.ids) do
    if Game.owned(ctx, id) then got = got + 1 end
  end
  return got, #grp.ids
end

function M.groups(ctx)
  local s = Game.init(ctx)
  local claimed = type(s.group_claimed) == "table" and s.group_claimed or {}
  local out = {}
  for _, grp in ipairs(Cfg.GROUPS) do
    local got, total = M.group_progress(ctx, grp.id)
    out[#out + 1] = {
      id = grp.id, label = grp.key, coins = grp.coins,
      got = got, need = total,
      reachable = got >= total,
      claimed = claimed[grp.id] == true,
    }
  end
  return out
end

function M.claim_group(ctx, gid)
  for _, g in ipairs(M.groups(ctx)) do
    if g.id == gid then
      if not g.reachable or g.claimed then return nil, "not_ready" end
      local s = Game.init(ctx)
      if type(s.group_claimed) ~= "table" then s.group_claimed = {} end
      s.group_claimed[gid] = true
      s.coins = (s.coins or 0) + (g.coins or 0)
      ctx:save_state()
      return g.coins
    end
  end
  return nil, "not_found"
end

-- 是否已拥有某组徽章（图鉴里显示）
function M.has_group_badge(ctx, gid)
  local s = Game.init(ctx)
  return (s.group_claimed or {})[gid] == true
end

-- 等级徽章（R 收藏家）
function M.has_rarity_badge(ctx, rarity)
  local s = Game.init(ctx)
  return (s.mile_claimed or {})["r" .. rarity] == true
end

-- 现在可以领的项数（成就角标）
function M.ready_count(ctx)
  local n = 0
  for _, m in ipairs(M.milestones(ctx)) do
    if m.reachable and not m.claimed then n = n + 1 end
  end
  for _, g in ipairs(M.groups(ctx)) do
    if g.reachable and not g.claimed then n = n + 1 end
  end
  for _, it in ipairs(M.week_tasks(ctx)) do
    if it.done and not it.claimed then n = n + 1 end
  end
  if M.streak_ready(ctx) then n = n + 1 end
  return n
end

return M
