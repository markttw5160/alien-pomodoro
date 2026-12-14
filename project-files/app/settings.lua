-- 设置：两个页签。
-- 「计时」：专注/短休息/长休息/长休息间隔/每日目标/金币倍率 + 经典模式预设 + 保存
-- 「偏好」：主页动画、水印开关、数据统计、开发者模式入口
-- 加减行：点左侧「-」方块减，点右侧「+」方块加；点行其余部分左半减右半加。
local Game = require("app.game")
local Kit = require("app.kit")
local Cfg = require("app.config")
local Retention = require("app.retention")
local Pet = require("app.petgrow")

local M = {}
local router
local tab = 1            -- 1 计时 / 2 偏好
local focus = 1
local key_mode = false
local toast = nil        -- 皮肤购买/切换等的一行提示

local function font(ctx, px, sample) return Kit.font(ctx, px, sample) end
local function t(ctx, key, p) return ctx.i18n:t(key, p) end

local TIMER_ROWS = {
  { id = "focus", range = "focus" },
  { id = "short", range = "short" },
  { id = "long", range = "long" },
  { id = "every", range = "every" },
  { id = "goal", range = "goal" },
  { id = "rate", range = "rate" },
}
-- 计时页的焦点数：六行设置 + 保存按钮（计时模式预设区已删，不再占焦点位）
local function timer_focus_count()
  return #TIMER_ROWS + 1
end

local function layout(ctx)
  local L = Kit.frame(ctx)
  local gap = Cfg.S.sm
  L.title_y = L.top + 20

  -- 页签：计时 / 偏好。标题下不再画横线，靠这段留白把标题和页签分开。
  L.tab_y = L.top + 56
  L.tab_h = 34
  local half = (L.w - gap) // 2
  L.tabs = {
    { id = 1, x = L.left, y = L.tab_y, w = half, h = L.tab_h },
    { id = 2, x = L.left + half + gap, y = L.tab_y, w = L.w - half - gap, h = L.tab_h },
  }

  L.save = { x = L.left, y = L.bottom - 52, w = L.w, h = 50 }

  if tab == 1 then
    local n = #TIMER_ROWS
    -- 计时页只有六行设置 + 保存按钮（计时模式预设区已删）
    L.body_top = L.tab_y + L.tab_h + 14
    local body_bottom = L.save.y - gap - 8
    local avail = body_bottom - L.body_top
    local row_h = 50
    local need = row_h * n
    local extra_gap = 0
    if avail > need then
      extra_gap = math.min(14, (avail - need) // (n - 1))
    else
      row_h = math.max(32, (avail - gap * (n - 1)) // n)
    end
    local step = row_h + (extra_gap > 0 and extra_gap or gap)
    -- 剩余一点空间平均放在上下
    local used = row_h + step * (n - 1)
    local start_y = L.body_top + math.max(0, (avail - used) // 2)
    L.rows = {}
    for i = 1, n do
      L.rows[i] = { x = L.left, y = start_y + (i - 1) * step, w = L.w, h = row_h }
    end
  else
    -- 偏好页：开关行 + 罐子皮肤 + 统计块 + 开发者入口
    local top = L.tab_y + L.tab_h + 14
    local row_h = 42
    L.pref_rows = {
      { id = "anim", y = top },
    }
    -- 罐子皮肤：标题 + 一排四格（玻璃/陶罐/夜罐/雪罐）
    local sy = L.pref_rows[#L.pref_rows].y + row_h + 12
    L.skin_title_y = sy
    -- 格子高度改成按内容算：小图 + 名字行 + 第二行（价格/使用中）+ 上下留白。
    -- 原来写死 84、且文字用「距底边 32/13 像素」定位，字体行高一变
    -- （不同机型、不同系统字体）第二行就会被格底切掉。
    L.skin_prev = 30
    local lh_name = font(ctx, 13).line_height   -- 名字行
    local lh_bot = font(ctx, 11).line_height    -- 第二行
    L.skin_lh_name, L.skin_lh_bot = lh_name, lh_bot
    L.skin_h = math.max(84, 4 + L.skin_prev + 5 + lh_name + 2 + lh_bot + 7)
    -- 横排格子：间距数是「格数-1」，格数与间距同时参与，总宽严格在内宽内。
    -- 原来是 md*2 固定预算（只适配四格），加到五格时会把最后一格挤出屏幕。
    local n = #Cfg.SKINS
    local sw = (L.w - Cfg.S.md * (n - 1)) // n
    L.skins = {}
    for i, sk in ipairs(Cfg.SKINS) do
      L.skins[i] = { id = sk.id, x = L.left + (i - 1) * (sw + Cfg.S.md), y = sy + 24, w = sw, h = L.skin_h }
    end
    L.toast_y = L.skins[#L.skins].y + L.skin_h + 8

    -- 本周任务：三行，每行右侧是进度或「领取」
    local wy = L.skins[#L.skins].y + L.skin_h + 30
    L.week_title_y = wy
    L.week_h = 34
    L.week_rows = {}
    for i = 1, #Cfg.WEEK_TASKS do
      L.week_rows[i] = { x = L.left, y = wy + 20 + (i - 1) * (L.week_h + 6), w = L.w, h = L.week_h }
    end
    L.stats_top = L.week_rows[#L.week_rows].y + L.week_h + 12
    -- 底部一行：左边「反馈」小按钮，右边开发者入口（一行小字链接，不显眼）
    -- 反馈内容（二维码、说明）已移到单独的反馈页，这里只留入口。
    local foot_y = L.save.y - gap - 34
    L.feedback_btn = { x = L.left, y = foot_y, w = 92, h = 30 }
    L.dev_btn = { x = L.right - 76, y = foot_y + 5, w = 76, h = 20 }
    L.stats_bottom = foot_y - 10
  end
  return L
end

function M.enter(ctx, r)
  router = r
  Game.init(ctx)
  focus = 1
  -- 皮肤选中框落在当前皮肤上：当前就是番茄钟就落在番茄钟上，不默认落到第一个。
  -- 偏好页的焦点顺序：1 开关，之后才是皮肤格子，所以皮肤序号 + 1。
  tab = 2
  local skin = Pet.skin(ctx)
  for i, sk in ipairs(Cfg.SKINS) do
    if sk.id == skin then
      focus = 1 + i
      break
    end
  end
  key_mode = not ctx.input.pointer
end

local function save(ctx)
  ctx:save_state()
  router.go(ctx, "home")
end

-- 加减号方块的实际位置（与绘制保持一致）
local function stepper_boxes(r)
  local bsz = r.h - 12
  local bx = r.x + r.w
  local minus = { x = bx - 6 - bsz * 2 - 6, y = r.y + 6, w = bsz, h = bsz }
  local plus = { x = bx - 6 - bsz, y = r.y + 6, w = bsz, h = bsz }
  return minus, plus
end

local function bump(ctx, row, dir)
  local s = ctx.state.settings
  local rg = Cfg.RANGE[row.range]
  if not rg then return end
  local v = s[row.id] or rg.min
  v = v + dir * rg.step
  if v < rg.min then v = rg.min end
  if v > rg.max then v = rg.max end
  s[row.id] = v
  ctx:save_state()
  ctx:invalidate()
end

local function toggle_pref(ctx, id)
  local s = ctx.state.settings
  if id == "anim" then
    s.anim = (s.anim == false) and true or false
  end
  ctx:save_state()
  ctx:invalidate()
end

-- 买罐子确认框：pending_skin = 待确认的皮肤 id
local pending_skin = nil

-- 点皮肤格：未买先弹确认框（不扣钱）；已买直接切换并立即存档。
local function choose_skin(ctx, id)
  if not Cfg.SKIN_BY_ID[id] then return end
  if Pet.skin_owned(ctx, id) then
    -- 双保险：先走模块接口；万一它因任何原因没写进去，直接写存档字段，
    -- 保证点一下就能真切皮肤（不能只动选中框）。
    local ok = Pet.set_skin(ctx, id)
    if not ok then
      local s = ctx.state
      s.skin = id
    end
    -- 用户亲手选的皮肤：记一笔，以后迁移不再把它当成“旧版默认值”改掉
    ctx.state.skin_chosen = true
    toast = t(ctx, "skin.switched")
    ctx:save_state()
    ctx:invalidate()
    return
  end
  pending_skin = id
  ctx:invalidate()
end

-- 确认框的两个按钮（绘制与命中用同一算法）
local function confirm_rects(ctx)
  local w, h = 380, 200
  local x = (ctx.screen.width - w) // 2
  local y = (ctx.screen.height - h) // 2
  local bh = 52
  local gap = 12
  local bw = (w - 32 - gap) // 2
  return { x = x, y = y, w = w, h = h },
    { x = x + 16, y = y + h - 16 - bh, w = bw, h = bh },
    { x = x + 16 + bw + gap, y = y + h - 16 - bh, w = w - 32 - bw - gap, h = bh }
end

local function confirm_buy(ctx)
  local id = pending_skin
  pending_skin = nil
  if not id then return end
  -- 先标记“亲手选过”：buy_skin 内部会立即 save_state，标记晚写会丢掉
  ctx.state.skin_chosen = true
  local ok, err = Pet.buy_skin(ctx, id)
  if ok then
    toast = t(ctx, "skin.bought")
  elseif err == "coins" then
    ctx.state.skin_chosen = false   -- 没买成，不算选过
    toast = t(ctx, "skin.no_coins")
  end
  ctx:invalidate()
end

-- 领取周任务奖励：完成后点一下才发，发完明确提示。
local function claim_task(ctx, index)
  local coins, err = Retention.claim_task(ctx, index)
  if coins then
    toast = t(ctx, "task.claimed", { n = coins })
  elseif err == "not_ready" then
    toast = t(ctx, "task.not_ready")
  end
  ctx:invalidate()
end

-- 偏好页可聚焦项数量：1 开关 + 4 皮肤 + 3 周任务 + 开发者入口 + 保存
local function pref_count() return 1 + #Cfg.SKINS + #Cfg.WEEK_TASKS + 1 + 1 end

function M.on_key(ctx, ev)
  if ev.key == "back" then
    if ev.phase ~= "up" then return true end
    -- 确认框开着时，返回键只关确认框，不离开设置页、不扣钱
    if pending_skin then
      pending_skin = nil
      ctx:invalidate()
      return true
    end
    save(ctx)
    return true
  end
  if ev.phase ~= "down" then return true end
  key_mode = true

  -- 买罐子确认框开着时，按键只在确认框里走（OK 才真扣钱）
  if pending_skin then
    if ev.key == "ok" then confirm_buy(ctx) end
    return true
  end

  if ev.key == "left" or ev.key == "right" then
    -- 左右：切页签（焦点在页签上时）或调值
    if tab == 1 and focus <= #TIMER_ROWS then
      local row = TIMER_ROWS[focus]
      bump(ctx, row, ev.key == "left" and -1 or 1)
      return true
    elseif tab == 2 and focus == 1 then
      toggle_pref(ctx, "anim")
      return true
    end
    -- 页签切换：toast 只在偏好页有位置，切页时一并清掉，避免切回来又冒出旧提示
    tab = ev.key == "left" and 1 or 2
    focus = 1
    toast = nil
    ctx:invalidate()
    return true
  end

  if ev.key == "up" or ev.key == "down" then
    local n
    if tab == 1 then
      n = timer_focus_count()
    else
      n = pref_count()
    end
    local d = ev.key == "down" and 1 or (n - 1)
    focus = (focus - 1 + d) % n + 1
    ctx:invalidate()
    return true
  end
  if ev.key == "ok" then
    if tab == 1 then
      if focus <= #TIMER_ROWS then
        bump(ctx, TIMER_ROWS[focus], 1)
      else
        save(ctx)
      end
    else
      if focus == 1 then toggle_pref(ctx, "anim")
      elseif focus <= 1 + #Cfg.SKINS then
        choose_skin(ctx, Cfg.SKINS[focus - 1].id)
      elseif focus <= 1 + #Cfg.SKINS + #Cfg.WEEK_TASKS then
        claim_task(ctx, focus - 1 - #Cfg.SKINS)
      elseif focus == 2 + #Cfg.SKINS + #Cfg.WEEK_TASKS then router.go(ctx, "dev")
      else save(ctx) end
    end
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
  local L = layout(ctx)

  -- 买罐子确认框开着时，先处理确认框里的两个按钮
  if pending_skin then
    local _, b_ok, b_cancel = confirm_rects(ctx)
    if Kit.hit(b_ok, ev.x, ev.y) then
      confirm_buy(ctx)
      return true
    end
    if Kit.hit(b_cancel, ev.x, ev.y) then
      pending_skin = nil
      ctx:invalidate()
      return true
    end
    return true
  end

  -- 页签
  for _, tb in ipairs(L.tabs) do
    if Kit.hit(tb, ev.x, ev.y) then
      if tab ~= tb.id then
        tab = tb.id
        focus = 1
        toast = nil
        ctx:invalidate()
      end
      return true
    end
  end

  if Kit.hit(L.save, ev.x, ev.y) then save(ctx) return true end

  if tab == 1 then
    for i, r in ipairs(L.rows) do
      local row = TIMER_ROWS[i]
      local minus, plus = stepper_boxes(r)
      if Kit.hit(minus, ev.x, ev.y) then
        focus = i
        bump(ctx, row, -1)
        return true
      end
      if Kit.hit(plus, ev.x, ev.y) then
        focus = i
        bump(ctx, row, 1)
        return true
      end
      if Kit.hit(r, ev.x, ev.y) then
        focus = i
        if ev.x > r.x + r.w // 2 then bump(ctx, row, 1) else bump(ctx, row, -1) end
        return true
      end
    end
  else
    for i, pr in ipairs(L.pref_rows) do
      if Kit.hit({ x = L.left, y = pr.y, w = L.w, h = 44 }, ev.x, ev.y) then
        focus = i
        toggle_pref(ctx, pr.id)
        return true
      end
    end
    -- 皮肤格：未买点=弹确认框，已买点=直接切换
    for i, sk in ipairs(L.skins) do
      if Kit.hit(sk, ev.x, ev.y) then
        focus = 1 + i
        choose_skin(ctx, sk.id)
        return true
      end
    end
    -- 本周任务：点行 = 领取（只在已完成且未领时生效）
    for i, r in ipairs(L.week_rows) do
      if Kit.hit(r, ev.x, ev.y) then
        focus = 1 + #Cfg.SKINS + i
        claim_task(ctx, i)
        return true
      end
    end
    if Kit.hit(L.dev_btn, ev.x, ev.y) then
      focus = 2 + #Cfg.SKINS + #Cfg.WEEK_TASKS
      router.go(ctx, "dev")
      return true
    end
    -- 反馈：进单独的反馈页
    if Kit.hit(L.feedback_btn, ev.x, ev.y) then
      router.go(ctx, "feedback")
      return true
    end
  end
  return true
end

local function draw_row(ctx, g, r, label, value_text, focused)
  g:rect(r.x, r.y, r.w, r.h, { radius = Cfg.S.radius, line_width = Cfg.S.line })
  if focused then
    g:rect(r.x - 4, r.y - 4, r.w + 8, r.h + 8,
      { radius = Cfg.S.radius + 3, line_width = Cfg.S.line_bold })
  end
  local lf = Kit.fit(ctx, label, 19, r.w * 3 // 5)
  Kit.text(g, r.x + 12, r.y + r.h // 2, label, { font = lf })
  if value_text then
    local vf = font(ctx, 24, "0123456789")
    Kit.text(g, r.x + r.w * 3 // 5, r.y + r.h // 2, value_text,
      { font = vf, align = "center", tabular = true })
  end
end

local function draw_stepper(ctx, g, r)
  local minus, plus = stepper_boxes(r)
  g:rect(minus.x, minus.y, minus.w, minus.h, { radius = Cfg.S.xs, line_width = 1 })
  g:rect(plus.x, plus.y, plus.w, plus.h, { radius = Cfg.S.xs, line_width = 1 })
  Kit.text(g, minus.x + minus.w // 2, minus.y + minus.h // 2, "-",
    { font = font(ctx, 22), align = "center" })
  Kit.text(g, plus.x + plus.w // 2, plus.y + plus.h // 2, "+",
    { font = font(ctx, 22), align = "center" })
end

-- 开关行：右侧一个方块，开=黑色实心带勾，关=空心
local function draw_switch_row(ctx, g, r, label, on, focused)
  g:rect(r.x, r.y, r.w, r.h, { radius = Cfg.S.radius, line_width = Cfg.S.line })
  if focused then
    g:rect(r.x - 4, r.y - 4, r.w + 8, r.h + 8,
      { radius = Cfg.S.radius + 3, line_width = Cfg.S.line_bold })
  end
  local lf = Kit.fit(ctx, label, 19, r.w - 90)
  Kit.text(g, r.x + 12, r.y + r.h // 2, label, { font = lf })
  local sz = 26
  local bx = r.x + r.w - 12 - sz
  local by = r.y + (r.h - sz) // 2
  if on then
    g:rect(bx, by, sz, sz, { fill = true, radius = 5 })
    -- 白色勾
    g:line(bx + 6, by + 13, bx + 11, by + 19, { line_width = 3, color = Cfg.PAPER })
    g:line(bx + 11, by + 19, bx + 20, by + 7, { line_width = 3, color = Cfg.PAPER })
  else
    g:rect(bx, by, sz, sz, { radius = 5, line_width = Cfg.S.line })
  end
end

local function draw_stats(ctx, g, L)
  local total = Game.total_focus(ctx)
  local streak = Game.streak(ctx)
  local today = Game.today_focus(ctx)
  local label = t(ctx, "settings.stats")
  Kit.section(g, L.left, L.stats_top, label, font(ctx, 15))
  local top = L.stats_top + 20
  -- 高度就用「标题下到开发者入口上方」的可用空间，不再强行拉高到 60：
  -- 皮肤格子按字体行高变大后，强行拉高会把统计块压到下方开发者入口上。
  local h = L.stats_bottom - top
  if h < 0 then h = 0 end
  if h < 30 then h = 30 end
  g:rect(L.left, top, L.w, h, { radius = Cfg.S.radius, line_width = Cfg.S.line })
  local cols = {
    { t(ctx, "settings.stat_today"), today },
    { t(ctx, "settings.stat_total"), total },
    { t(ctx, "settings.stat_streak"), streak },
  }
  local cw = L.w // 3
  -- 数值与标签按实际行高上下排，空间小时也不会互相压住
  local vf = font(ctx, 30, "0123456789")
  local lf = Kit.fit(ctx, cols[1][1], 13, cw - 8)
  local vh, lh = vf.line_height, lf.line_height
  local block_h = vh + 2 + lh
  local v_cy = top + (h - block_h) // 2 + vh // 2
  local l_cy = v_cy + vh // 2 + 2 + lh // 2
  for i, c in ipairs(cols) do
    local cx = L.left + (i - 1) * cw + cw // 2
    Kit.text(g, cx, v_cy, tostring(c[2]),
      { font = vf, align = "center", tabular = true })
    Kit.text(g, cx, l_cy, c[1],
      { font = Kit.fit(ctx, c[1], 13, cw - 8), align = "center" })
    if i > 1 then
      g:rect(L.left + (i - 1) * cw, top + 10, 1, math.max(1, h - 20), { fill = true })
    end
  end
end

-- 本周任务：三行，左边任务名 + 进度，右边完成状态 / 「领取」。
local function draw_week(ctx, g, L)
  local list = Retention.week_tasks(ctx)
  Kit.section(g, L.left, L.week_title_y, t(ctx, "task.title"), font(ctx, 15))
  for i, it in ipairs(list) do
    local r = L.week_rows[i]
    if r then
      local focused = key_mode and focus == 1 + #Cfg.SKINS + i
      local lw = it.done and (not it.claimed) and Cfg.S.line_bold or Cfg.S.line
      g:rect(r.x, r.y, r.w, r.h, { radius = Cfg.S.radius, line_width = lw })
      if focused then
        g:rect(r.x - 3, r.y - 3, r.w + 6, r.h + 6,
          { radius = Cfg.S.radius + 2, line_width = Cfg.S.line_bold })
      end
      -- 左侧：任务名
      local name = t(ctx, it.task.key)
      Kit.text(g, r.x + 10, r.y + r.h // 2, name,
        { font = Kit.fit(ctx, name, 14, r.w - 130) })
      -- 右侧：进度或「领取」
      local right_x = r.x + r.w - 10
      if it.claimed then
        Kit.text(g, right_x, r.y + r.h // 2, t(ctx, "task.claimed_short"),
          { font = font(ctx, 13), align = "right" })
      elseif it.done then
        -- 可领取：黑底白字小胶囊
        local lbl = t(ctx, "task.claim", { n = it.task.coins })
        local f = Kit.fit(ctx, lbl, 13, 96)
        local tw = f:measure(lbl) + 16
        local bx = right_x - tw
        g:rect(bx, r.y + 5, tw, r.h - 10, { fill = true, radius = (r.h - 10) // 2 })
        g:text(bx + tw // 2, r.y + r.h // 2, lbl, {
          font = f, align = "center", valign = "middle", color = Cfg.PAPER,
        })
      else
        local lbl = string.format("%d/%d", it.progress, it.need)
        Kit.text(g, right_x, r.y + r.h // 2, lbl,
          { font = font(ctx, 14, "0123456789/"), align = "right", tabular = true })
      end
    end
  end
end

-- 皮肤小图：用代码画一个缩小的罐形预览，一眼能分出四种皮肤。
local function draw_skin_preview(g, x, y, sz, id, owned)
  local pad = 3
  local bx, by, bw, bh = x + pad, y + pad, sz - pad * 2, sz - pad * 2
  if id == "tomato" then
    -- 番茄钟：小圆表盘 + 顶上小叶 + 一根指针
    local cx, cy = bx + bw // 2, by + bh // 2 + 2
    local r = math.min(bw, bh) // 2 - 3
    if r < 6 then r = 6 end
    g:circle(cx, cy, r, { line_width = 2 })
    -- 顶上小叶
    g:line(cx, cy - r - 3, cx, cy - r, { line_width = 2 })
    g:line(cx - 4, cy - r - 1, cx + 4, cy - r - 1, { line_width = 2 })
    -- 指针：指向 1 点方向，一眼看出是钟
    g:line(cx, cy, cx + r // 2, cy - r // 3, { line_width = 2 })
    g:circle(cx, cy, 1, { fill = true })
  elseif id == "night" then
    -- 夜罐：黑底白轮廓
    g:rect(bx, by, bw, bh, { fill = true, radius = 6 })
    g:rect(bx + 4, by + 4, bw - 8, bh - 8, { radius = 5, line_width = 2, color = Cfg.PAPER })
  elseif id == "clay" then
    -- 陶罐：圆胖陶形 + 两道旋纹
    g:rect(bx, by, bw, bh, { fill = true, color = Cfg.PAPER, radius = 4 })
    g:rect(bx + 2, by + 2, bw - 4, bh - 4, { radius = 8, line_width = 3 })
    g:line(bx + 5, by + bh // 2 - 5, bx + bw - 5, by + bh // 2 - 5, { line_width = 1 })
    g:line(bx + 5, by + bh // 2 + 5, bx + bw - 5, by + bh // 2 + 5, { line_width = 1 })
  elseif id == "snow" then
    -- 雪罐：罐身 + 两朵雪花
    g:rect(bx, by, bw, bh, { fill = true, color = Cfg.PAPER, radius = 6 })
    g:rect(bx, by, bw, bh, { radius = 6, line_width = 2 })
    for _, d in ipairs({ { 0.35, 0.35 }, { 0.65, 0.62 } }) do
      local cx = Kit.px(bx + bw * d[1])
      local cy = Kit.px(by + bh * d[2])
      for k = 0, 2 do
        local a = k * math.pi / 3
        local dx, dy = math.cos(a) * 5, math.sin(a) * 5
        g:line(Kit.px(cx - dx), Kit.px(cy - dy), Kit.px(cx + dx), Kit.px(cy + dy), { line_width = 1 })
      end
    end
  else
    -- 玻璃罐：空罐轮廓
    g:rect(bx, by, bw, bh, { fill = true, color = Cfg.PAPER, radius = 6 })
    g:rect(bx, by, bw, bh, { radius = 6, line_width = 2 })
  end
end

-- 皮肤区：标题 + 四个格子（名称 / 价格或已启用）+ 金币余额
local function draw_skins(ctx, g, L)
  Kit.text(g, L.left, L.skin_title_y, t(ctx, "settings.skins"), { font = font(ctx, 15) })
  -- 右侧小字：当前余额
  local bal = t(ctx, "settings.skin_balance", { n = Kit.money(Game.coins(ctx)) })
  Kit.text(g, L.right, L.skin_title_y, bal,
    { font = font(ctx, 13, "0123456789"), align = "right", tabular = true })

  local cur = Pet.skin(ctx)
  for i, sk in ipairs(L.skins) do
    local r = sk
    local def = Cfg.SKIN_BY_ID[sk.id]
    local owned = Pet.skin_owned(ctx, sk.id)
    local is_cur = cur == sk.id
    -- 焦点序号：命中与按键都是「1 + 格序号」（1 是动画开关），
    -- 这里必须用同一个算法，否则选中框会偏一格、落到隔壁皮肤上。
    local focused = key_mode and focus == 1 + i

    g:rect(r.x, r.y, r.w, r.h, { radius = Cfg.S.radius, line_width = is_cur and Cfg.S.line_bold or Cfg.S.line })
    if is_cur then
      -- 当前皮肤：用右上角小黑方块标记，不靠文字
      g:rect(r.x + r.w - 14, r.y + 4, 10, 10, { fill = true, radius = 2 })
    end
    if focused then
      g:rect(r.x - 3, r.y - 3, r.w + 6, r.h + 6,
        { radius = Cfg.S.radius + 2, line_width = Cfg.S.line_bold })
    end

    local psz = L.skin_prev or 30
    draw_skin_preview(g, r.x + (r.w - psz) // 2, r.y + 4, psz, sk.id, owned)

    -- 两行文字紧接小图下方，按实际行高往下排，不靠格底反推，所以永远不会被切。
    local lh_name = L.skin_lh_name or font(ctx, 13).line_height
    local lh_bot = L.skin_lh_bot or font(ctx, 11).line_height
    local name_cy = r.y + 4 + psz + 5 + lh_name // 2
    local bot_cy = name_cy + lh_name // 2 + 1 + lh_bot // 2

    local name = t(ctx, "skin." .. sk.id)
    Kit.text(g, r.x + r.w // 2, name_cy, name,
      { font = Kit.fit(ctx, name, 13, r.w - 8), align = "center" })
    local bottom
    if is_cur then
      bottom = t(ctx, "skin.using")
    elseif owned then
      bottom = t(ctx, "skin.tap_use")
    else
      bottom = t(ctx, "skin.price", { n = def.price })
    end
    Kit.text(g, r.x + r.w // 2, bot_cy, bottom,
      { font = Kit.fit(ctx, bottom, 11, r.w - 8), align = "center" })
  end
end

-- 反馈内容（二维码与说明）已移到 app/feedback.lua 单独一页，设置页只保留入口。

-- 反馈入口：底部一个小按钮（内容在单独的反馈页）。
local function draw_feedback_btn(ctx, g, L)
  local r = L.feedback_btn
  if not r then return end
  g:rect(r.x, r.y, r.w, r.h, { radius = Cfg.S.radius, line_width = Cfg.S.line })
  local lbl = t(ctx, "settings.feedback")
  Kit.text(g, r.x + r.w // 2, r.y + r.h // 2, lbl,
    { font = Kit.fit(ctx, lbl, 14, r.w - 12), align = "center" })
end

function M.draw(ctx, g)
  g:clear()
  Game.refresh_today(ctx)
  local s = ctx.state.settings
  local L = layout(ctx)

  Kit.text(g, L.left, L.title_y, t(ctx, "settings.title"), { font = font(ctx, 26) })
  -- 标题下不再画分隔横线：原来那条线正好压在「计时 / 偏好」页签上，既重叠也不好看。
  -- 改用留白隔开标题与页签（页签位置本身已比标题低一段，够分明）。

  -- 页签（统一胶囊）
  for _, tb in ipairs(L.tabs) do
    local active = tab == tb.id
    local label = t(ctx, tb.id == 1 and "settings.tab_timer" or "settings.tab_pref")
    Kit.pill(g, tb, label, active, {
      font = font(ctx, 18),
      radius = Cfg.S.radius,
    })
  end

  if tab == 1 then
    for i, row in ipairs(TIMER_ROWS) do
      local rg = Cfg.RANGE[row.range]
      local v = s[row.id]
      if v == nil then v = rg.min end
      local label = t(ctx, "settings." .. row.id)
      draw_row(ctx, g, L.rows[i], label, tostring(v), key_mode and focus == i)
      draw_stepper(ctx, g, L.rows[i])
    end
  else
    -- 顶部动画开关（水印已固定显示，不再有开关）
    for i, pr in ipairs(L.pref_rows) do
      local r = { x = L.left, y = pr.y, w = L.w, h = 42 }
      draw_switch_row(ctx, g, r, t(ctx, "settings.anim"), s.anim ~= false, key_mode and focus == i)
    end

    draw_skins(ctx, g, L)

    draw_week(ctx, g, L)

    draw_stats(ctx, g, L)

    draw_feedback_btn(ctx, g, L)

    -- 开发者模式入口：角落一行小字链接，不显眼，不加提示
    local dev_label = t(ctx, "settings.dev")
    local df = Kit.fit(ctx, dev_label, 12, L.dev_btn.w)
    Kit.text(g, L.dev_btn.x + L.dev_btn.w // 2, L.dev_btn.y + L.dev_btn.h // 2,
      dev_label, { font = df, align = "center" })
    g:rect(L.dev_btn.x + L.dev_btn.w // 2 - df:measure(dev_label) // 2,
      L.dev_btn.y + L.dev_btn.h - 4, df:measure(dev_label), 1, { fill = true })
  end

  -- 保存
  Kit.button(g, L.save, t(ctx, "settings.save"),
    { font = font(ctx, 22), filled = true, focused = key_mode and focus == (tab == 1 and timer_focus_count() or pref_count()) })
  -- 皮肤提示（买下/切换/金币不足）：皮肤格下方小字一行。
  -- 这一行只在偏好页有位置（L.toast_y 由偏好页布局给出）；切到计时页时
  -- 既没有 toast 也没有 toast_y，直接跳过，不能拿着 nil 去画。
  if toast and L.toast_y then
    local tf = Kit.fit(ctx, toast, 13, L.w)
    Kit.text(g, L.left, L.toast_y, toast, { font = tf })
  end

  -- 买罐子确认框：显示罐子名字与价格，确认才扣金币、取消不扣
  if pending_skin then
    local box, b_ok, b_cancel = confirm_rects(ctx)
    g:rect(box.x, box.y, box.w, box.h, { fill = true, color = Cfg.PAPER, radius = Cfg.S.radius })
    g:rect(box.x, box.y, box.w, box.h, { radius = Cfg.S.radius, line_width = Cfg.S.line_bold })
    local sk = Cfg.SKIN_BY_ID[pending_skin]
    local title = t(ctx, "skin.confirm.title")
    local nf = font(ctx, 20)
    Kit.text(g, box.x + box.w // 2, box.y + 44, title, { font = nf, align = "center" })
    local body = t(ctx, "skin.confirm.body", {
      name = t(ctx, "skin." .. pending_skin),
      n = sk.price,
    })
    local bf = font(ctx, 17)
    Kit.text(g, box.x + box.w // 2, box.y + 84, body, { font = bf, align = "center" })
    Kit.button(g, b_ok, t(ctx, "skin.confirm.ok"), {
      font = font(ctx, 19), filled = true,
    })
    Kit.button(g, b_cancel, t(ctx, "skin.confirm.cancel"), {
      font = font(ctx, 19), focused = false,
    })
  end

  Kit.key_hints(ctx, g)
end

return M