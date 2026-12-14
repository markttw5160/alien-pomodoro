-- 碎片兑换：碎片换指定卡 / 5 片换 1 金币 / 3 张同卡融合升一级。
-- 两个页签：碎片换卡、卡片融合。自适应 480x800（Pro 等比到 720x1280）。
local Game = require("app.game")
local Cards = require("app.cards")
local Kit = require("app.kit")
local Cfg = require("app.config")

local M = {}
local router
local tab = 1              -- 1 换卡 / 2 融合
local filter = "all"       -- 换卡页筛选
local sel = 1
local page = 1
local key_mode = false
local toast = nil

local function font(ctx, px) return Kit.font(ctx, px) end
local function t(ctx, key, p) return ctx.i18n:t(key, p) end

local FILTERS = { "all", "R", "SR", "SSR", "NBR", "xmas" }
local FILTER_LABELS = { all = "album.filter.all", R = "album.filter.R", SR = "album.filter.SR", SSR = "album.filter.SSR", NBR = "album.filter.NBR", xmas = "album.filter.xmas" }

-- 未拥有卡（换卡页候选），按稀有度从低到高排。
local function unowned_list(ctx)
  local out = {}
  for _, c in ipairs(Cards.list) do
    if not Game.owned(ctx, c.id) then
      if filter == "all"
        or (filter == "xmas" and c.series == "xmas")
        or (filter ~= "xmas" and c.rarity == filter) then
        out[#out + 1] = c
      end
    end
  end
  table.sort(out, function(a, b)
    local ra, rb = Cfg.RANK[a.rarity] or 0, Cfg.RANK[b.rarity] or 0
    if ra ~= rb then return ra < rb end
    return a.id < b.id
  end)
  return out
end

local function current_list(ctx)
  if tab == 1 then return unowned_list(ctx) end
  return Game.fusible(ctx) or {}
end

local function layout(ctx)
  local L = Kit.frame(ctx)
  -- 顶部留白已统一在 Kit.frame 里加好，这里不再额外下移，直接用 L.top。
  L.head = L.top
  L.back = { x = L.left, y = L.head, w = 60, h = 36 }
  L.title_x = L.left + 68
  L.shard = { x = L.right - 132, y = L.head, w = 128, h = 40 }

  -- 两个页签
  L.tab_y = L.head + 48
  L.tab_h = 34
  local half = (L.w - Cfg.S.md) // 2
  L.tabs = {
    { x = L.left, y = L.tab_y, w = half, h = L.tab_h },
    { x = L.left + half + Cfg.S.md, y = L.tab_y, w = half, h = L.tab_h },
  }

  -- 筛选栏（换卡页）
  L.filter_y = L.tab_y + L.tab_h + 10
  L.filter_h = 28
  local gap2 = 6
  local fw = (L.w - gap2 * (6 - 1)) // 6
  L.filters = {}
  local x = L.left
  for i = 1, 6 do
    L.filters[i] = { x = x, y = L.filter_y, w = fw, h = L.filter_h }
    x = x + fw + gap2
  end

  -- 行列表
  L.rows_top = L.filter_y + L.filter_h + 8
  L.row_h = 60
  L.row_gap = 8
  -- 分页行原来贴着「换成金币」按钮（只差 8 px，实际叠在一起）。
  -- 把分页行往上提 28 px，并在行列表底边也跟着收，给两行留出 20 px 空隙：
  --   分页行 L.bottom-108 起、高 36 → 到 L.bottom-72
  --   「换成金币」钮 L.bottom-52 起 → 两者中间空 20 px，完全不碰。
  -- 行列表可用高度随之少一点，但每页行数不变（仍为 7 行），不影响翻页逻辑。
  L.rows_bottom = L.bottom - 116
  L.pager_y = L.bottom - 108
  L.coin_btn = { x = L.left, y = L.bottom - 52, w = L.w, h = 46 }
  return L
end

function M.enter(ctx, r, param)
  router = r
  tab = 1
  filter = "all"
  sel = 1
  page = 1
  key_mode = not ctx.input.pointer
  toast = nil
end

-- 碎片小菱形（代码画，不用素材）。
function M.shard_icon(g, cx, cy, d, color)
  local h = d // 2
  g:polygon({ cx, cy - h, cx + h, cy, cx, cy + h, cx - h, cy },
    { fill = true, color = color or Cfg.INK })
end

local function rows_per_page(L)
  return math.max(4, math.floor((L.rows_bottom - L.rows_top) / (L.row_h + L.row_gap)))
end

local function page_of(i, pp) return math.floor((i - 1) // pp) + 1 end

local function do_exchange(ctx, card)
  local res, err = Game.exchange_card(ctx, card.id)
  if not res then
    if err == "shards" then toast = t(ctx, "shard.no_shards")
    elseif err == "owned" then toast = t(ctx, "shard.owned_card") end
    return
  end
  toast = t(ctx, "shard.done", { name = card.name })
  ctx:invalidate()
end

local function do_fuse(ctx, card)
  local res, err = Game.fuse(ctx, card.id)
  if not res then
    if err == "few" then toast = t(ctx, "shard.fuse_few")
    elseif err == "top" then toast = t(ctx, "shard.fuse_top") end
    return
  end
  toast = t(ctx, "shard.fuse_done", { name = res.name })
  ctx:invalidate()
end

local function do_coins(ctx)
  local n = Game.exchange_coins(ctx)
  if n > 0 then toast = t(ctx, "shard.coins_done", { n = n }) end
  ctx:invalidate()
end

local function activate(ctx)
  local list = current_list(ctx)
  if #list == 0 then return end
  if sel > #list then sel = #list end
  local c = list[sel]
  if tab == 1 then do_exchange(ctx, c) else do_fuse(ctx, c) end
end

function M.on_key(ctx, ev)
  if ev.key == "back" then
    if ev.phase ~= "up" then return true end
    router.go(ctx, "store")
    return true
  end
  if ev.phase ~= "down" then return true end
  key_mode = true
  if ev.key == "left" or ev.key == "right" then
    if ev.key == "left" and tab == 2 then
      tab, sel, page = 1, 1, 1
    elseif ev.key == "right" and tab == 1 then
      tab, sel, page = 2, 1, 1
    end
    ctx:invalidate()
    return true
  end
  local list = current_list(ctx)
  local pp = rows_per_page(layout(ctx))
  local pages = math.max(1, math.ceil(#list / pp))
  if ev.key == "down" then
    sel = math.min(#list, sel + 1)
    ctx:invalidate()
  elseif ev.key == "up" then
    sel = math.max(1, sel - 1)
    ctx:invalidate()
  elseif ev.key == "ok" then
    activate(ctx)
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
  if Kit.hit(L.back, ev.x, ev.y) then
    router.go(ctx, "store")
    return true
  end
  for i, tb in ipairs(L.tabs) do
    if Kit.hit(tb, ev.x, ev.y) then
      tab, sel, page = i, 1, 1
      ctx:invalidate()
      return true
    end
  end
  if tab == 1 then
    for i, b in ipairs(L.filters) do
      if Kit.hit(b, ev.x, ev.y) then
        local f = FILTERS[i]
        if f ~= filter then filter, sel, page = f, 1, 1 end
        ctx:invalidate()
        return true
      end
    end
    if Kit.hit(L.coin_btn, ev.x, ev.y) then
      do_coins(ctx)
      return true
    end
  end
  -- 行列表
  local list = current_list(ctx)
  local pp = rows_per_page(L)
  local pages = math.max(1, math.ceil(#list / pp))
  local pg = math.min(page_of(sel, pp), pages)
  local rows = math.min(pp, math.max(1, #list - (pg - 1) * pp))
  for i = 1, rows do
    local r = { x = L.left, y = L.rows_top + (i - 1) * (L.row_h + L.row_gap), w = L.w, h = L.row_h }
    local idx = (pg - 1) * pp + i
    if idx <= #list and Kit.hit(r, ev.x, ev.y) then
      sel = idx
      activate(ctx)
      return true
    end
  end
  -- 翻页
  local aw = 46
  local prev = { x = L.left, y = L.pager_y, w = aw, h = 36 }
  local next = { x = L.right - aw, y = L.pager_y, w = aw, h = 36 }
  if pages > 1 then
    if Kit.hit(prev, ev.x, ev.y) then
      local np = pg > 1 and (pg - 1) or pages
      sel = (np - 1) * pp + 1
      ctx:invalidate()
      return true
    end
    if Kit.hit(next, ev.x, ev.y) then
      local np = pg < pages and (pg + 1) or 1
      sel = (np - 1) * pp + 1
      if sel > #list then sel = #list end
      ctx:invalidate()
      return true
    end
  end
  return true
end

-- 单行：左稀有度徽章 + 中名字/持有数 + 右操作胶囊。
local function draw_row(ctx, g, L, i, r, c)
  local selected = key_mode and sel == i
  local lw = selected and Cfg.S.line_bold or Cfg.S.line
  g:rect(r.x, r.y, r.w, r.h, { radius = Cfg.S.radius, line_width = lw })
  local badge = font(ctx, 13)
  Kit.rarity_badge(g, r.x + 10, r.y + (r.h - badge.line_height - Cfg.S.xs) // 2, c.rarity, badge)

  local owned = Game.owned(ctx, c.id)
  local label
  if tab == 1 then
    label = owned and (c.name .. " · 已拥有") or c.name
  else
    label = c.name .. " · " .. t(ctx, "shard.fuse_need", { n = Game.copies(ctx, c.id) })
  end
  Kit.text(g, r.x + 84, r.y + r.h // 2, label,
    { font = Kit.fit(ctx, label, 17, r.w - 84 - 118), align = "left" })

  -- 右侧按钮
  local bw = 104
  local bx = r.x + r.w - bw - 10
  local b = { x = bx, y = r.y + (r.h - 40) // 2, w = bw, h = 40 }
  local label2, enabled
  if tab == 1 then
    local cost = Cfg.SHARD_COST[c.rarity] or 30
    label2 = t(ctx, "shard.cost", { n = cost })
    enabled = not owned and (Game.shards(ctx) >= cost)
  else
    -- 融合页签的行按钮：写「融合」，不是「兑换」（兑换只属于碎片换卡页签）
    label2 = t(ctx, "shard.fuse_title")
    enabled = (Game.copies(ctx, c.id) or 0) >= Cfg.FUSE_NEED
  end
  Kit.button(g, b, label2, {
    font = Kit.fit(ctx, label2, 14, bw - 10),
    filled = enabled,
  })
end

function M.draw(ctx, g)
  g:clear()
  Game.refresh_today(ctx)
  local L = layout(ctx)
  local shards = Game.shards(ctx)

  -- 顶栏：箭头返回 + 标题
  Kit.back_arrow(g, L.back)
  Kit.text(g, L.title_x, L.head + 20, t(ctx, "shard.title"), { font = font(ctx, 26) })
  Kit.rule(g, L.left, L.head + 44, L.w)
  -- 右上：碎片菱形 + 数量
  g:rect(L.shard.x, L.shard.y, L.shard.w, L.shard.h, { radius = Cfg.S.radius, line_width = Cfg.S.line })
  M.shard_icon(g, L.shard.x + 16, L.shard.y + L.shard.h // 2, 14)
  Kit.text(g, L.shard.x + L.shard.w - 10, L.shard.y + L.shard.h // 2,
    tostring(shards), { font = font(ctx, 20, "0123456789"), align = "right", tabular = true })

  -- 页签
  local tab_labels = { t(ctx, "shard.tab_exchange"), t(ctx, "shard.tab_fuse") }
  for i, tb in ipairs(L.tabs) do
    Kit.pill(g, tb, tab_labels[i], tab == i, {
      font = font(ctx, 15),
      radius = Cfg.S.radius,
    })
  end

  if tab == 1 then
    -- 筛选栏（统一胶囊）
    for i, b in ipairs(L.filters) do
      local fid = FILTERS[i]
      local active = filter == fid
      local label = t(ctx, FILTER_LABELS[fid])
      Kit.pill(g, b, label, active, {
        font = Kit.fit(ctx, label, 12, b.w - 4),
        radius = Cfg.S.radius,
      })
    end
  end

  -- 行列表
  local list = current_list(ctx)
  local pp = rows_per_page(L)
  local pages = math.max(1, math.ceil(#list / pp))
  local pg = math.min(page_of(sel, pp), pages)
  if sel > #list then sel = #list end
  if #list == 0 then
    local msg = tab == 1 and t(ctx, "album.filter.empty") or t(ctx, "shard.fuse_none")
    Kit.text(g, L.cx, L.rows_top + 90, msg, { font = font(ctx, 18), align = "center" })
  else
    for i = 1, pp do
      local idx = (pg - 1) * pp + i
      if idx <= #list then
        local r = { x = L.left, y = L.rows_top + (i - 1) * (L.row_h + L.row_gap), w = L.w, h = L.row_h }
        draw_row(ctx, g, L, idx, r, list[idx])
      end
    end
  end

  -- 翻页
  if pages > 1 then
    local aw = 46
    local cy = L.pager_y + 18
    g:rect(L.left, L.pager_y, aw, 36, { radius = Cfg.S.radius, line_width = Cfg.S.line })
    g:rect(L.right - aw, L.pager_y, aw, 36, { radius = Cfg.S.radius, line_width = Cfg.S.line })
    g:polygon({ L.left + 16, cy, L.left + 30, cy - 8, L.left + 30, cy + 8 }, { fill = true })
    g:polygon({ L.right - 30, cy, L.right - 16, cy - 8, L.right - 16, cy + 8 }, { fill = true })
    Kit.text(g, L.cx, cy, string.format("%d/%d", pg, pages),
      { font = font(ctx, 15, "0123456789/"), align = "center", tabular = true })
  end

  -- 换卡页底部：碎片换金币
  if tab == 1 then
    local n = Game.exchange_coins_preview(ctx)
    local label = t(ctx, "shard.to_coins") .. "  +" .. n
    Kit.button(g, L.coin_btn, label, {
      font = Kit.fit(ctx, label, 20, L.coin_btn.w - 16),
      filled = n > 0,
    })
  end

  -- 操作结果提示：描边小条（不反白）。上一版是黑底实心块，和下面的「换成金币」按钮
  -- 长得一模一样，容易让人以为还要再点一下。改成纸色底 + 描边，一眼看出是提示。
  if toast then
    local f = Kit.fit(ctx, toast, 18, math.min(360, L.w - 120))
    local tw = f:measure(toast) + 44
    local w = math.min(tw, L.w - 40)
    local h = 50
    local x = (L.w - w) // 2
    local y = L.pager_y - 62
    g:rect(x, y, w, h, { fill = true, color = Cfg.PAPER, radius = Cfg.S.radius })
    g:rect(x, y, w, h, { radius = Cfg.S.radius, line_width = Cfg.S.line })
    -- 左侧小菱形：跟碎片图标同一个形状，表示这是碎片操作的回执
    M.shard_icon(g, x + 20, y + h // 2, 10)
    Kit.text(g, x + 34 + (w - 44) // 2, y + h // 2, toast,
      { font = f, align = "center" })
  end
end

return M