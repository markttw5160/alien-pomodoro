-- 成就中心：连续打卡 / 每周任务 / 图鉴里程碑 / 同组收集。
-- 从图鉴页标题右侧的「成就」按钮进入，全屏弹层。
-- 键盘只依赖这台设备有的键（up/down/back/ok）：上下选行，到边界自动切页签；
-- OK 领取，Back 关闭。触摸可点页签、点行、点右上角关闭。
-- 徽章用文字 + 代码画的小星标，不用新图。
local M = {}

local Cfg = require("app.config")
local Kit = require("app.kit")
local Game = require("app.game")
local Cards = require("app.cards")
local Retention = require("app.retention")

local S = Cfg.S

local open = false
local tab = 1       -- 1 打卡 / 2 周任务 / 3 里程碑 / 4 主题组
local sel = 1
local key_mode = false
local toast = nil
local rows              -- 前向声明：open_panel 要先用它找当前可领项

-- 领取确认：non-nil 时为待领取的行，只有点「确认」才真领。
local pending_claim = nil
-- 真正执行领取的函数（前向声明：do_claim 要用）
local claim_row

-- 一次重绘内的缓存：M.draw 开头置成空表，画完清成 nil。
-- 只在绘制期间生效，输入、领奖、开关面板时一律现算，不会拿到旧数。
local cache = nil

local function font(ctx, px, sample) return Kit.font(ctx, px, sample) end
local function t(ctx, key, p) return ctx.i18n:t(key, p) end

-- 里程碑与周任务：重绘里被多处用到，一次重绘只算一次，画完自动失效。
local function milestones(ctx)
  if cache then
    cache.mile = cache.mile or Retention.milestones(ctx)
    return cache.mile
  end
  return Retention.milestones(ctx)
end

local function week_tasks(ctx)
  if cache then
    cache.week = cache.week or Retention.week_tasks(ctx)
    return cache.week
  end
  return Retention.week_tasks(ctx)
end

local TABS = { "ach.tab.checkin", "ach.tab.task", "ach.tab.mile", "ach.tab.group" }

function M.enter(ctx)
  key_mode = not ctx.input.pointer
end

function M.open_panel(ctx)
  open = true
  tab, sel = 1, 1
  -- 焦点跟随「当前可领」的那一行：打开就落在可领取项上（打卡满 7 天就落在打卡那行），
  -- 不按固定位置定。没有可领项时回到页签 1 第一行。
  local list = rows(ctx)
  local seen = {}
  for _, r in ipairs(list) do
    seen[r.group] = (seen[r.group] or 0) + 1
    if r.done and not r.claimed then
      tab, sel = r.group, seen[r.group]
      break
    end
  end
  toast = nil
  pending_claim = nil
  ctx:invalidate()
end

function M.close(ctx)
  open = false
  pending_claim = nil
  ctx:invalidate()
end

function M.is_open() return open end

-- 小星标（已达成）/ 空心圈（未达成），代码画。
local function mark(ctx, g, cx, cy, R, filled)
  local pts = {}
  for k = 0, 9 do
    local a = -math.pi / 2 + k * math.pi / 5
    local rad = (k % 2 == 0) and R or math.max(1, R * 0.42)
    pts[#pts + 1] = cx + math.cos(a) * rad
    pts[#pts + 1] = cy + math.sin(a) * rad
  end
  if filled then
    g:polygon(pts, { fill = true })
  else
    g:polygon(pts, { line_width = 1 })
  end
end

-- ---------- 行数据（每次现算，领完立刻变） ----------

-- 真正的计算：不带缓存，随时调用都拿到当前状态。
local function build_rows(ctx)
  local out = {}

  -- 1 连续打卡
  local ready = Retention.streak_ready(ctx)
  local days = Retention.streak_days(ctx)
  out[#out + 1] = {
    group = 1,
    label = t(ctx, "ach.checkin"),
    progress = math.min(days, Cfg.CHECKIN_DAYS), need = Cfg.CHECKIN_DAYS,
    done = ready, claimed = (days >= Cfg.CHECKIN_DAYS) and not ready,
    reward = t(ctx, "ach.coins", { n = Cfg.CHECKIN_COINS }),
    claim = function()
      local coins = Retention.claim_streak(ctx)
      return coins and t(ctx, "ach.coins_ok", { n = coins }) or nil
    end,
  }

  -- 2 每周任务
  for _, it in ipairs(week_tasks(ctx)) do
    local idx = it.index
    out[#out + 1] = {
      group = 2,
      label = t(ctx, it.task.key),
      progress = it.progress, need = it.need,
      done = it.done, claimed = it.claimed,
      reward = t(ctx, "ach.coins", { n = it.task.coins }),
      claim = function()
        local coins = Retention.claim_task(ctx, idx)
        return coins and t(ctx, "ach.coins_ok", { n = coins }) or nil
      end,
    }
  end

  -- 3 图鉴里程碑
  for _, m in ipairs(milestones(ctx)) do
    local key = m.key
    out[#out + 1] = {
      group = 3,
      label = t(ctx, m.label),
      progress = m.progress, need = m.need,
      done = m.reachable, claimed = m.claimed,
      reward = m.pack and t(ctx, "ach.pack", { n = m.pack }) or t(ctx, "ach.coins", { n = m.coins }),
      claim = function()
        local coins, mm = Retention.claim_milestone(ctx, key)
        if mm and mm.pack then
          return t(ctx, "ach.pack_ok", { n = mm.pack })
        end
        return coins and t(ctx, "ach.coins_ok", { n = coins }) or nil
      end,
    }
  end

  -- 4 主题组
  for _, g in ipairs(Retention.groups(ctx)) do
    local gid = g.id
    out[#out + 1] = {
      group = 4,
      label = t(ctx, g.label),
      progress = g.got, need = g.need,
      done = g.reachable, claimed = g.claimed,
      reward = t(ctx, "ach.coins", { n = g.coins }),
      claim = function()
        local coins = Retention.claim_group(ctx, gid)
        return coins and t(ctx, "ach.coins_ok", { n = coins }) or nil
      end,
    }
  end

  return out
end

-- 行数据：一次重绘里只算一遍（draw 里多处要用）；输入与领奖时 cache 为空，照旧现算。
rows = function(ctx)
  if cache and cache.rows then return cache.rows end
  local out = build_rows(ctx)
  if cache then cache.rows = out end
  return out
end

-- 当前页签的行
local function tab_rows(ctx)
  if cache then
    cache.tabs = cache.tabs or {}
    local hit = cache.tabs[tab]
    if hit then return hit end
    local out = {}
    for _, r in ipairs(rows(ctx)) do
      if r.group == tab then out[#out + 1] = r end
    end
    cache.tabs[tab] = out
    return out
  end
  local out = {}
  for _, r in ipairs(rows(ctx)) do
    if r.group == tab then out[#out + 1] = r end
  end
  return out
end

-- 点了一行：可领的先弹确认框，不直接领；不可领的照旧提示。
local function request_claim(ctx, row)
  if not row.done or row.claimed then
    toast = t(ctx, "ach.not_ready")
    pending_claim = nil
    ctx:invalidate()
    return
  end
  pending_claim = row
  toast = nil
  ctx:invalidate()
end

-- 确认后才真正领取（金额、资格判断全走 row.claim，逻辑未改）。
local function do_claim(ctx)
  local row = pending_claim
  pending_claim = nil
  if not row then return end
  claim_row(ctx, row)
end

-- 领取确认框的尺寸与按钮（与设置页买罐子确认框同一套算法）。
local function confirm_rects(ctx)
  local w, h = 380, 190
  local x = (ctx.screen.width - w) // 2
  local y = (ctx.screen.height - h) // 2
  local bh = 52
  local gap = 12
  local bw = (w - 32 - gap) // 2
  return { x = x, y = y, w = w, h = h },
    { x = x + 16, y = y + h - 16 - bh, w = bw, h = bh },
    { x = x + 16 + bw + gap, y = y + h - 16 - bh, w = w - 32 - bw - gap, h = bh }
end

-- 真正执行领取：金额、资格判断逻辑与原来完全一致，未做任何改动。
claim_row = function(ctx, row)
  if not row.done or row.claimed then
    toast = t(ctx, "ach.not_ready")
    ctx:invalidate()
    return
  end
  local msg = row.claim()
  if msg then
    toast = msg
    ctx:save_state()
  end
  ctx:invalidate()
end

-- 键盘到行边界时环绕切页签
local function change_tab(d)
  tab = tab + d
  if tab < 1 then tab = #TABS end
  if tab > #TABS then tab = 1 end
  sel = 1
end

-- ---------- 输入 ----------

function M.on_key(ctx, ev)
  if ev.key == "back" then
    if ev.phase ~= "up" then return true end
    -- 确认框开着时，返回键只关框，什么都不领
    if pending_claim then
      pending_claim = nil
      ctx:invalidate()
      return true
    end
    M.close(ctx)
    return true
  end
  if ev.phase ~= "down" then return true end
  key_mode = true
  -- 确认框开着时，按键只在框内生效（OK 才领）
  if pending_claim then
    if ev.key == "ok" then do_claim(ctx) end
    return true
  end
  if toast then toast = nil end

  if ev.key == "down" then
    local n = #tab_rows(ctx)
    if sel < n then
      sel = sel + 1
    else
      change_tab(1)
    end
    ctx:invalidate()
    return true
  end
  if ev.key == "up" then
    if sel > 1 then
      sel = sel - 1
    else
      change_tab(-1)
    end
    ctx:invalidate()
    return true
  end
  if ev.key == "ok" then
    local row = tab_rows(ctx)[sel]
    if row then request_claim(ctx, row) end
    return true
  end
  return true
end

function M.input(ctx, ev)
  if ev.type == "key" then return M.on_key(ctx, ev) end
  -- 触摸与主页一致：按下就执行（墨水屏一帧约 0.7s，等抬手会显得没反应）。
  -- 只在 down 阶段执行一次，随后抬手的 up 阶段在这里被吃掉，不会重复触发。
  if ev.phase ~= "down" then return true end
  key_mode = false
  local L = M.layout(ctx)
  -- 确认框开着时，触摸只认框里的两个按钮
  if pending_claim then
    local _, b_ok, b_cancel = confirm_rects(ctx)
    if Kit.hit(b_ok, ev.x, ev.y) then
      do_claim(ctx)
      return true
    end
    if Kit.hit(b_cancel, ev.x, ev.y) then
      pending_claim = nil
      ctx:invalidate()
      return true
    end
    return true
  end
  if toast then
    toast = nil
    ctx:invalidate()
    return true
  end
  if Kit.hit(L.close, ev.x, ev.y) then
    M.close(ctx)
    return true
  end
  for i, r in ipairs(L.tabs) do
    if Kit.hit(r, ev.x, ev.y) then
      tab = i
      sel = 1
      pending_claim = nil
      ctx:invalidate()
      return true
    end
  end
  local list = tab_rows(ctx)
  for i, row in ipairs(list) do
    local rr = L.rows[i]
    if rr and Kit.hit(rr, ev.x, ev.y) then
      sel = i
      request_claim(ctx, row)
      return true
    end
  end
  return true
end

-- ---------- 布局与绘制 ----------

function M.layout(ctx)
  local W, H = ctx.screen.width, ctx.screen.height
  local pad = 20
  local tabs = {}
  local tab_y = 66
  local tab_h = 34
  local tab_gap = 6
  local tw = (W - pad * 2 - tab_gap * 3) // 4
  for i = 1, 4 do
    tabs[i] = { x = pad + (i - 1) * (tw + tab_gap), y = tab_y, w = tw, h = tab_h }
  end
  local rows_top = tab_y + tab_h + 12
  local row_h = 42
  local gap = 6
  local rows = {}
  for i = 1, 14 do
    rows[i] = { x = pad, y = rows_top + (i - 1) * (row_h + gap), w = W - pad * 2, h = row_h }
  end
  return {
    W = W, H = H,
    close = { x = W - 48, y = 20, w = 34, h = 34 },
    tabs = tabs, rows = rows,
    rows_top = rows_top, rows_bottom = H - 52,
  }
end

-- ---------- 页签下方的补充区块：把页签下方的空白填满 ----------

-- 纵向排布：按自然高度依次摆放；余量先让块长高到上限，再摊进间距，
-- 最后等比放大。这样 480×800 与 720×1280 上都不会出现大片空白。
local function flow(y0, y1, blocks)
  local n = #blocks
  local avail = y1 - y0
  local gap = 10
  local function total()
    local s = 0
    for _, b in ipairs(blocks) do s = s + b.h end
    return s
  end
  local sum = total()
  if avail < sum + gap * (n + 1) then
    gap = math.max(2, (avail - sum) / (n + 1))
    if avail < sum + gap * (n + 1) then
      local k = (avail - gap * (n + 1)) / sum
      if k > 0.1 then
        for _, b in ipairs(blocks) do b.h = b.h * k end
      end
    end
    sum = total()
  end
  local slack = avail - sum - gap * (n + 1)
  local cap_sum = 0
  for _, b in ipairs(blocks) do cap_sum = cap_sum + math.max(0, (b.max_h or b.h) - b.h) end
  if slack > 0 and cap_sum > 0 then
    local give = math.min(slack, cap_sum)
    for _, b in ipairs(blocks) do
      local cap = math.max(0, (b.max_h or b.h) - b.h)
      if cap > 0 then b.h = b.h + give * cap / cap_sum end
    end
    sum = total()
    slack = avail - sum - gap * (n + 1)
  end
  if slack > 0 then
    gap = gap + math.min(slack / (n + 1), 20)
    slack = avail - sum - gap * (n + 1)
  end
  if slack > 0 and sum > 0 then
    local k = (avail - gap * (n + 1)) / sum
    -- 高分辨率下可用高度大，全部等比放大会拉得过于夸张；
    -- 斜率超过 1 的部分折半，既填满又不出格。
    if k > 1.5 then k = 1 + (k - 1) * 0.5 end
    for _, b in ipairs(blocks) do b.h = b.h * k end
  end
  local y = y0 + gap
  for _, b in ipairs(blocks) do
    b.y = math.floor(y + 0.5)
    b.h = math.max(12, math.floor(b.h + 0.5))
    y = b.y + b.h + gap
  end
  return blocks
end

local function box(g, r)
  g:rect(r.x, r.y, r.w, r.h, { radius = S.radius, line_width = S.line })
end

-- 并排小数据卡：上面大数字、下面说明，整块在 r 里垂直居中。
local function stat_cards(ctx, g, r, items)
  local n = #items
  local gap = 8
  local cw = (r.w - gap * (n - 1)) // n
  -- 高度下限：20 号数字行 + 12 号说明行 + 上下内边距，低于这个值会被压字或被裁切。
  -- 上限仍按原逻辑取 86（可用高度不够时往下缩，但不低过下限）。
  local MIN_H = 56
  local ch = math.max(MIN_H, math.min(r.h, 86))
  local y = r.y + (r.h - ch) // 2
  for i, it in ipairs(items) do
    local x = r.x + (i - 1) * (cw + gap)
    g:rect(x, y, cw, ch, { radius = S.radius, line_width = S.line })
    local vf = font(ctx, 20, "0123456789/")
    Kit.text(g, x + cw // 2, y + ch // 2 - 11, it.value, { font = vf, align = "center" })
    local lf = Kit.fit(ctx, it.label, 12, cw - 10)
    Kit.text(g, x + cw // 2, y + ch - 16, it.label, { font = lf, align = "center" })
  end
end

-- 带标签与分数的进度条：左边文字，右边分数，中间条。
local function bar_row(ctx, g, r, label, ratio, frac)
  local lf = Kit.fit(ctx, label, 13, r.w * 0.62)
  Kit.text(g, r.x, r.y + r.h // 2, label, { font = lf })
  local x0 = r.x + lf:measure(label) + 10
  local ff = font(ctx, 12, "0123456789/")
  Kit.progress(g, { x = x0, y = r.y, w = r.x + r.w - x0, h = r.h }, ratio, frac, ff)
end

-- 一句话说明，居中放在块里。
local function note(ctx, g, W, r, text)
  local f = Kit.fit(ctx, text, 14, W - 56)
  Kit.text(g, W // 2, r.y + r.h // 2, text, { font = f, align = "center" })
end

-- 打卡页签：7 天格子 + 规则 + 最近四周 + 累计数据
local function draw_checkin_extra(ctx, g, L, y0)
  local pad = 20
  local W, w = L.W, L.W - 40
  local lit, start = Retention.streak_window(ctx)
  local today = Game.date_key(ctx)
  local blocks = flow(y0, L.rows_bottom, {
    { h = 64, max_h = 74 },    -- 7 天格子
    { h = 18 },                -- 规则一行
    { h = 196, max_h = 250 },  -- 最近四周
    { h = 84, max_h = 108 },   -- 累计数据
  })

  -- ① 一排 7 天格子：已打卡填黑、当天加粗描边
  local r1 = blocks[1]
  local n, dgap = Cfg.CHECKIN_DAYS, 8
  local cw = (w - dgap * (n - 1)) // n
  local ch = math.min(r1.h, cw)
  local gy = r1.y + (r1.h - ch) // 2
  for i = 1, n do
    local x = pad + (i - 1) * (cw + dgap)
    local is_today = (start ~= nil) and (today ~= nil) and (start + i - 1 == today)
    if lit[i] then
      g:rect(x, gy, cw, ch, { fill = true, radius = S.radius })
    else
      g:rect(x, gy, cw, ch,
        { radius = S.radius, line_width = is_today and S.line_bold or S.line })
    end
    local nf = font(ctx, 16, "0123456789")
    Kit.text(g, x + cw // 2, gy + ch // 2, tostring(i),
      { font = nf, align = "center", color = lit[i] and Cfg.PAPER or Cfg.INK })
    if is_today then
      g:rect(x + cw // 2 - 8, gy + ch - 12, 16, 4, { fill = true, color = lit[i] and Cfg.PAPER or Cfg.INK })
    end
  end

  -- ② 规则：满 7 天领 3 金币或 1 个普通卡包
  note(ctx, g, W, blocks[2], t(ctx, "ach.checkin_rule"))

  -- ③ 最近四周的打卡格子（4 周 × 7 天）
  local r3 = blocks[3]
  box(g, { x = pad, y = r3.y, w = w, h = r3.h })
  Kit.section(g, pad + 12, r3.y + 16, t(ctx, "ach.checkin_recent"), font(ctx, 12))
  local days = Game.init(ctx).focus_days or {}
  local wk = today and (today - ((today + 3) % 7)) or nil
  local gx, gw = pad + 12, w - 24
  local cgap = 6
  local col_h = (r3.h - 34) // 4
  local dcw = math.min((gw - cgap * (n - 1)) // n, col_h)
  local dch = math.min(col_h - 4, dcw)
  local row_w = dcw * n + cgap * (n - 1)
  gx = pad + (w - row_w) // 2
  local dtop = r3.y + 28
  local dgy = dtop + math.max(0, ((r3.h - 28) - col_h * 4) // 2)
  for row = 1, 4 do
    local base = wk and (wk - (4 - row) * 7) or nil
    for col = 1, n do
      local x = gx + (col - 1) * (dcw + cgap)
      local y = dgy + (row - 1) * col_h
      local dk = base and (base + col - 1) or nil
      local on = dk ~= nil and days[dk] == true
      local is_today = dk ~= nil and today == dk
      if on then
        g:rect(x, y, dcw, dch, { fill = true, radius = 3 })
      else
        g:rect(x, y, dcw, dch, { radius = 3, line_width = is_today and S.line_bold or 1 })
      end
    end
  end

  -- ④ 累计数据
  local lit_days = 0
  for _ in pairs(days) do lit_days = lit_days + 1 end
  stat_cards(ctx, g, { x = pad, y = blocks[4].y, w = w, h = blocks[4].h }, {
    { value = tostring(Retention.streak_days(ctx)), label = t(ctx, "ach.stat_streak") },
    { value = tostring(lit_days), label = t(ctx, "ach.stat_days") },
    { value = tostring(Game.total_focus(ctx)), label = t(ctx, "ach.stat_focus") },
  })
end

-- 周任务页签：本周进度条 + 领取统计 + 规则
local function draw_week_extra(ctx, g, L, y0)
  local pad = 20
  local W, w = L.W, L.W - 40
  local blocks = flow(y0, L.rows_bottom, {
    { h = 138, max_h = 196 },
    { h = 84, max_h = 108 },
    { h = 18 },
  })

  -- ① 本周三项进度（比行内文字更直观）
  local r1 = blocks[1]
  box(g, { x = pad, y = r1.y, w = w, h = r1.h })
  Kit.section(g, pad + 12, r1.y + 16, t(ctx, "ach.week_progress"), font(ctx, 12))
  local stat = Retention.week_stat(ctx)
  local cnt = #Cfg.WEEK_TASKS
  local top = r1.y + 30
  local row_h = math.max(20, (r1.h - 38) // math.max(1, cnt))
  for i, tk in ipairs(Cfg.WEEK_TASKS) do
    local prog = stat[tk.kind] or 0
    if prog > tk.need then prog = tk.need end
    bar_row(ctx, g, { x = pad + 12, y = top + (i - 1) * row_h, w = w - 24, h = row_h },
      t(ctx, tk.key), tk.need > 0 and (prog / tk.need) or 0,
      string.format("%d/%d", prog, tk.need))
  end

  -- ② 本周领取情况
  local tasks = week_tasks(ctx)
  local ready, done_n, todo = 0, 0, 0
  for _, it in ipairs(tasks) do
    if it.claimed then done_n = done_n + 1
    elseif it.done then ready = ready + 1
    else todo = todo + 1 end
  end
  stat_cards(ctx, g, { x = pad, y = blocks[2].y, w = w, h = blocks[2].h }, {
    { value = tostring(ready), label = t(ctx, "ach.week_ready") },
    { value = tostring(done_n), label = t(ctx, "ach.week_done") },
    { value = tostring(todo), label = t(ctx, "ach.week_todo") },
  })

  -- ③ 规则
  note(ctx, g, W, blocks[3], t(ctx, "ach.week_rule"))
end

-- 里程碑页签：总收集进度 + 四个等级进度
local function draw_mile_extra(ctx, g, L, y0)
  local pad = 20
  local W, w = L.W, L.W - 40
  local blocks = flow(y0, L.rows_bottom, {
    { h = 68, max_h = 88 },
    { h = 84, max_h = 116 },
  })
  local owned = Game.owned_count(ctx)
  local total = #Cards.list
  if total < 1 then total = 1 end

  -- ① 总收集进度 + 已领取数
  local r1 = blocks[1]
  box(g, { x = pad, y = r1.y, w = w, h = r1.h })
  Kit.section(g, pad + 12, r1.y + 16, t(ctx, "ach.mile_overall"), font(ctx, 12))
  local claimed = 0
  local mine = milestones(ctx)
  for _, m in ipairs(mine) do
    if m.claimed then claimed = claimed + 1 end
  end
  local cf = font(ctx, 12, "0123456789/")
  local frac = string.format("%d/%d", owned, total)
  local x0 = pad + 12
  local barw = w - 24 - cf:measure(frac) - 90
  Kit.progress(g, { x = x0, y = r1.y + 20, w = math.max(40, barw), h = math.max(18, r1.h - 30) },
    owned / total, frac, cf)
  local sf = font(ctx, 12, "0123456789/")
  Kit.text(g, pad + w - 12, r1.y + 16 + (r1.h - 30) // 2 + 4,
    t(ctx, "ach.mile_claim", { n = claimed, m = #mine }),
    { font = sf, align = "right" })

  -- ② 四个等级的完成进度（完成即填黑）
  local r2 = blocks[2]
  Kit.section(g, pad, r2.y + 14, t(ctx, "ach.mile_badges"), font(ctx, 12))
  local items = Cfg.MILE_RARITY
  local gap = 8
  local cw = (w - gap * (#items - 1)) // #items
  local top = r2.y + 26
  -- 高度下限：15 号等级字 + 12 号分数字上下两行，外加内边距；
  -- 屏幕被压矮时 r2.h - 26 可能是 0 甚至负数，必须卡住下限，
  -- 否则徽章格高度为负、里面的字全被裁掉。上限 66 不变。
  local MIN_CH = 48
  local ch = math.max(MIN_CH, math.min(r2.h - 26, 66))
  for i, m in ipairs(items) do
    local got = Retention.rarity_progress(ctx, m.rarity)
    local done = got >= m.need
    local x = pad + (i - 1) * (cw + gap)
    if done then
      g:rect(x, top, cw, ch, { fill = true, radius = S.radius })
    else
      g:rect(x, top, cw, ch, { radius = S.radius, line_width = S.line })
    end
    local color = done and Cfg.PAPER or Cfg.INK
    local rf = font(ctx, 15)
    Kit.text(g, x + cw // 2, top + ch // 2 - 10, m.rarity,
      { font = rf, align = "center", color = color })
    local nf = font(ctx, 12, "0123456789/")
    Kit.text(g, x + cw // 2, top + ch - 15, string.format("%d/%d", got, m.need),
      { font = nf, align = "center", color = color })
  end
end

-- 主题组页签：每组的成员点阵（拥有=实心），一眼看出缺哪只
local function draw_group_extra(ctx, g, L, y0)
  local pad = 20
  local W, w = L.W, L.W - 40
  local blocks = flow(y0, L.rows_bottom, {
    { h = 196, max_h = 320 },
    { h = 18 },
  })
  local r1 = blocks[1]
  box(g, { x = pad, y = r1.y, w = w, h = r1.h })
  Kit.section(g, pad + 12, r1.y + 16, t(ctx, "ach.group_members"), font(ctx, 12))
  local gs = Cfg.GROUPS
  local n = math.max(1, #gs)
  local row_h = math.max(26, (r1.h - 30) // n)
  local dot = math.min(14, math.max(8, row_h - 18))
  for i, grp in ipairs(gs) do
    local cy = r1.y + 28 + (i - 1) * row_h + row_h // 2
    local lf = Kit.fit(ctx, t(ctx, grp.key), 13, 92)
    Kit.text(g, pad + 12, cy, t(ctx, grp.key), { font = lf })
    local got = 0
    local x = pad + 112
    for _, id in ipairs(grp.ids) do
      if Game.owned(ctx, id) then
        g:rect(x, cy - dot // 2, dot, dot, { fill = true, radius = 2 })
        got = got + 1
      else
        g:rect(x, cy - dot // 2, dot, dot, { radius = 2, line_width = 1 })
      end
      x = x + dot + 6
    end
    local cnt = string.format("%d/%d", got, #grp.ids)
    Kit.text(g, pad + w - 12, cy, cnt,
      { font = font(ctx, 13, "0123456789/"), align = "right" })
  end
  note(ctx, g, W, blocks[2], t(ctx, "ach.group_rule"))
end

local draw_all   -- 前向声明：M.draw 里的缓存包裹要调它

function M.draw(ctx, g)
  if not open then return end
  -- 一次重绘共用一个缓存：行、页签行、里程碑、周任务各只算一遍，
  -- 画完（无论成败）立刻清掉，领奖后的下一帧拿到的仍是最新数据。
  cache = {}
  local ok, err = pcall(draw_all, ctx, g)
  cache = nil
  if not ok then error(err, 0) end
end

local function draw_all_impl(ctx, g)
  local L = M.layout(ctx)
  local W, H = L.W, L.H

  -- 遮罩
  if ctx.capabilities and ctx.capabilities.pattern then
    g:pattern(0, 0, W, H, { kind = "dot", density = 22 })
  else
    g:rect(0, 0, W, H, { line_width = 6 })
  end
  g:rect(8, 8, W - 16, H - 16, { fill = true, color = Cfg.PAPER, radius = Cfg.S.radius })
  g:rect(8, 8, W - 16, H - 16, { radius = Cfg.S.radius, line_width = Cfg.S.line_bold })

  -- 标题 + 双线
  Kit.text(g, 20, 34, t(ctx, "ach.title"), { font = font(ctx, 23) })
  Kit.rule(g, 20, 52, W - 40)
  local c = L.close
  g:rect(c.x, c.y, c.w, c.h, { radius = 4, line_width = 1 })
  g:line(Kit.px(c.x + 9), Kit.px(c.y + 9), Kit.px(c.x + c.w - 9), Kit.px(c.y + c.h - 9), { line_width = 2 })
  g:line(Kit.px(c.x + c.w - 9), Kit.px(c.y + 9), Kit.px(c.x + 9), Kit.px(c.y + c.h - 9), { line_width = 2 })

  -- 页签（统一胶囊）
  for i = 1, 4 do
    local r = L.tabs[i]
    local label = t(ctx, TABS[i])
    local f = Kit.fit(ctx, label, 13, r.w - 6)
    Kit.pill(g, r, label, tab == i, { font = f, radius = Cfg.S.radius })
  end

  -- 行
  local list = tab_rows(ctx)
  for i, row in ipairs(list) do
    local r = L.rows[i]
    if not r or r.y + r.h > L.rows_bottom then break end
    local focused = key_mode and i == sel
    local lw = (row.done and not row.claimed) and Cfg.S.line_bold or Cfg.S.line
    g:rect(r.x, r.y, r.w, r.h, { radius = Cfg.S.radius, line_width = lw })
    if focused then
      g:rect(r.x - 3, r.y - 3, r.w + 6, r.h + 6,
        { radius = Cfg.S.radius + 2, line_width = Cfg.S.line_bold })
    end

    local cy = r.y + r.h // 2
    mark(ctx, g, r.x + 19, cy, 8, row.done)
    local lx = r.x + 34
    Kit.text(g, lx, cy, row.label, { font = Kit.fit(ctx, row.label, 14, r.w - 34 - 150) })

    -- 进度
    local prog = string.format("%d/%d", row.progress, row.need)
    Kit.text(g, r.x + r.w - 112, cy, prog, {
      font = font(ctx, 13, "0123456789/"), align = "right", tabular = true,
    })

    -- 右侧状态
    local rw = r.x + r.w - 10
    if row.claimed then
      Kit.text(g, rw, cy, t(ctx, "ach.claimed"), { font = font(ctx, 13), align = "right" })
    elseif row.done then
      local lbl = row.reward
      local f = Kit.fit(ctx, lbl, 13, 100)
      local tw = f:measure(lbl) + 16
      local bx = rw - tw
      g:rect(bx, r.y + 6, tw, r.h - 12, { fill = true, radius = (r.h - 12) // 2 })
      g:text(bx + tw // 2, cy, lbl,
        { font = f, align = "center", valign = "middle", color = Cfg.PAPER })
    end
  end

  -- 页签下方的补充区块：四个页签都不留大片空白
  local row_end = L.rows_top - 6
  for i = 1, #list do
    local r = L.rows[i]
    if r and r.y + r.h <= L.rows_bottom then row_end = r.y + r.h end
  end
  if tab == 1 then draw_checkin_extra(ctx, g, L, row_end + 10)
  elseif tab == 2 then draw_week_extra(ctx, g, L, row_end + 10)
  elseif tab == 3 then draw_mile_extra(ctx, g, L, row_end + 10)
  else draw_group_extra(ctx, g, L, row_end + 10) end

  Kit.text(g, W // 2, H - 26, t(ctx, key_mode and "ach.hint.keys" or "ach.hint.touch"),
    { font = font(ctx, 12), align = "center" })

  -- 领取确认框：写清领哪行奖励，确认才领、取消不领
  if pending_claim then
    local box, b_ok, b_cancel = confirm_rects(ctx)
    g:rect(box.x, box.y, box.w, box.h, { fill = true, color = Cfg.PAPER, radius = Cfg.S.radius })
    g:rect(box.x, box.y, box.w, box.h, { radius = Cfg.S.radius, line_width = Cfg.S.line_bold })
    local title = t(ctx, "ach.confirm.title")
    Kit.text(g, box.x + box.w // 2, box.y + 40, title,
      { font = Kit.fit(ctx, title, 20, box.w - 32), align = "center" })
    local body = t(ctx, "ach.confirm.body", {
      label = pending_claim.label, reward = pending_claim.reward,
    })
    Kit.text(g, box.x + box.w // 2, box.y + 82, body,
      { font = Kit.fit(ctx, body, 17, box.w - 36), align = "center" })
    Kit.button(g, b_ok, t(ctx, "skin.confirm.ok"), { font = font(ctx, 19), filled = true })
    Kit.button(g, b_cancel, t(ctx, "ach.confirm.cancel"), { font = font(ctx, 19), focused = false })
  end

  if toast then
    local f = font(ctx, 14)
    local tw = f:measure(toast) + 32
    local bx = (W - tw) // 2
    local by = H // 2 - 20
    g:rect(bx, by, tw, 40, { fill = true, radius = 8 })
    g:text(bx + tw // 2, by + 20, toast,
      { font = f, align = "center", valign = "middle", color = Cfg.PAPER })
  end
end

-- 把实现接到前向声明的名字上，供 M.draw 的缓存包裹调用。
draw_all = draw_all_impl

return M