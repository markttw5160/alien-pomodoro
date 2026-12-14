-- 抽卡结果：单抽看大图；十连看大图 + 5×2 缩略宫格。每张可翻看，底部可再抽/回商店/进图鉴。
local Game = require("app.game")
local Kit = require("app.kit")
local Cfg = require("app.config")

local M = {}
local router
local results = {}
local index = 1
local key_mode = false
local bonus = nil       -- 本次触发图鉴奖励的提示
local pack_sel = 1      -- 再抽时保留选中的卡包
local notice = nil      -- 余额不够等提示

-- 十连逐张翻开：静态帧，每张停 500ms；稀有度最高的那张排在最后揭晓。
local revealed = 0      -- 已翻开的张数
local reveal_timer = nil
local REVEAL_MS = 500

local function font(ctx, px) return Kit.font(ctx, px) end
local function t(ctx, key, p) return ctx.i18n:t(key, p) end

-- 十连缩略宫格：2 行 × 5 列。
local GRID_COLS, GRID_ROWS = 5, 2

local function layout(ctx)
  local L = Kit.frame(ctx)
  local gap = Cfg.S.sm
  -- 页头留两行：第一行是进度与等级统计，第二行是「正在翻开 x/n」和本次碎片。
  -- 高度按两行文字 + 分隔线 + 与卡框的间距留足，分隔线才有地方放、不会压字。
  L.head_h = 96
  L.coin = { x = L.right - 108, y = L.top + 2, w = 104, h = 42 }

  local half = (L.w - Cfg.S.md) // 2
  local y2 = L.bottom - 50
  local y1 = y2 - gap - 50
  L.btns = {
    -- 左边一个方框箭头（回商店），右边是进图鉴
    { id = "album", x = L.left + 50 + gap, y = y1, w = L.w - 50 - gap, h = 50 },
    { id = "store", x = L.left, y = y1, w = 50, h = 50 },
    -- 底部一行切两半：左再抽一次，右十连抽
    { id = "retry", x = L.left, y = y2, w = half, h = 50 },
    { id = "retry10", x = L.left + half + Cfg.S.md, y = y2, w = half, h = 50 },
  }

  local top = L.top + L.head_h
  local multi = #results > 1

  -- 十连：宫格放在按钮上方，先占走它，再算大图
  L.grid = nil
  local grid_bottom = y1 - 12
  if multi then
    local cell_w = (L.w - gap * (GRID_COLS - 1)) // GRID_COLS
    local cell_h = 62
    local grid_h = cell_h * GRID_ROWS + gap
    L.grid = {
      x = L.left, y = grid_bottom - grid_h, w = L.w, h = grid_h,
      cell_w = cell_w, cell_h = cell_h, gap = gap,
    }
    grid_bottom = L.grid.y - 12
  end

  -- 文字区：名字一行 + 简介两行
  local name_h = 34
  local desc_h = 56
  local text_h = name_h + 4 + desc_h
  local text_top = grid_bottom - text_h
  if text_top < top + 150 then text_top = top + 150 end

  L.card = { x = L.left, y = top, w = L.w, h = text_top - top - 8 }
  if L.card.h < 140 then L.card.h = 140 end
  L.name_y = L.card.y + L.card.h + 8 + name_h // 2
  L.desc_y = L.name_y + name_h // 2 + 2
  L.desc_h = desc_h
  return L
end

function M.enter(ctx, r, param)
  router = r
  param = param or {}
  results = param.results or {}
  index = 1
  revealed = 0
  if reveal_timer then reveal_timer:cancel() reveal_timer = nil end
  -- 排序：最稀有那张移到末尾，最后才翻
  if #results > 1 then
    local best, best_rank = nil, -1
    for i, it in ipairs(results) do
      local r = Cfg.RANK[it.card.rarity] or 0
      if r > best_rank then best, best_rank = i, r end
    end
    if best and best < #results then
      local top_item = table.remove(results, best)
      results[#results + 1] = top_item
    end
  end
  key_mode = not ctx.input.pointer
  bonus = nil
  notice = nil
  pack_sel = (param.pack_index and param.pack_index) or (param.pack and (function()
    for i, p in ipairs(Cfg.PACKS) do if p.id == param.pack.id then return i end end
    return 1
  end)()) or 1
  if param.pack then
    local b = Game.check_album_bonus(ctx, param.pack.series)
    if b then bonus = t(ctx, "bonus.got", { label = t(ctx, b.label) }) end
  end
  -- 逐张翻开：单抽直接全部显形
  if #results > 1 then
    revealed = 1
    local function next_card()
      reveal_timer = nil
      revealed = revealed + 1
      if revealed >= #results then
        revealed = #results
        index = #results      -- 焦点落在最后那张（最稀有的）
      end
      ctx:invalidate()
      if revealed < #results then
        reveal_timer = ctx:after(REVEAL_MS, next_card)
      end
    end
    reveal_timer = ctx:after(REVEAL_MS, next_card)
  else
    revealed = #results
  end
end

-- 结果页可能在逐张开牌（不靠每秒 tick，用的是 ctx:after）；
-- 这里只需声明不需要每秒重绘，开牌进度由定时器自己 invalidate。
function M.needs_second(ctx)
  return false
end

-- 离开本页时停掉开牌定时器
function M.leave(ctx)
  if reveal_timer then
    reveal_timer:cancel()
    reveal_timer = nil
  end
end

-- 一次全部翻开（按键或点按下）
local reveal_all

local function step(ctx, d)
  if #results <= 1 then return end
  index = index + d
  if index < 1 then index = #results elseif index > #results then index = 1 end
  ctx:invalidate()
end

local function current()
  if #results == 0 then return nil end
  if index < 1 then index = 1 end
  if index > #results then index = #results end
  return results[index]
end

-- 再抽：n=1 单抽，n=10 十连，都强制花金币（不用免费次数），保留当前卡包。
local function store_again(ctx, n)
  local store_mod = require("app.store")
  if not Cfg.PACKS[pack_sel] then
    router.go(ctx, "store")
    return true
  end
  return store_mod.pull(ctx, pack_sel, n or 1, true)
end

-- 价格：1 = 单抽，2 = 十连。
local function price_of(idx)
  local pack = Cfg.PACKS[pack_sel]
  if not pack then return nil end
  return pack.prices[idx]
end

-- 宫格里第 i 格的矩形。
local function cell_rect(L, i)
  local col = (i - 1) % GRID_COLS
  local row = (i - 1) // GRID_COLS
  local gx = L.grid
  return {
    x = gx.x + col * (gx.cell_w + gx.gap),
    y = gx.y + row * (gx.cell_h + gx.gap),
    w = gx.cell_w, h = gx.cell_h,
  }
end

-- 一次全部翻开（按键或点按下）：跳过剩余逐张揭开
reveal_all = function(ctx)
  if reveal_timer then reveal_timer:cancel() reveal_timer = nil end
  revealed = #results
  ctx:invalidate()
end

function M.on_key(ctx, ev)
  if ev.key == "back" then
    if ev.phase ~= "up" then return true end
    router.go(ctx, "store")
    return true
  end
  if ev.phase ~= "down" then return true end
  key_mode = true
  -- 逐张翻开中：任何键先一次性全部翻开（不抢后续动作）
  if revealed < #results then
    reveal_all(ctx)
    return true
  end
  local L = layout(ctx)
  -- 十连按宫格方向移动，单抽就是上一张/下一张
  if #results > 1 and L.grid then
    local d = 0
    if ev.key == "left" then d = -1
    elseif ev.key == "right" then d = 1
    elseif ev.key == "up" then d = -GRID_COLS
    elseif ev.key == "down" then d = GRID_COLS end
    if d ~= 0 then
      local pos = index + d
      if pos < 1 then pos = 1 elseif pos > #results then pos = #results end
      index = pos
      ctx:invalidate()
      return true
    end
  elseif ev.key == "up" or ev.key == "left" then
    step(ctx, -1)
    return true
  elseif ev.key == "down" or ev.key == "right" then
    step(ctx, 1)
    return true
  end
  if ev.key == "ok" and #results > 0 then
    local item = current()
    if item then router.go(ctx, "detail", { card = item.card }) end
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
  -- 逐张翻开中：点一下先把剩下的全翻开
  if revealed < #results then
    reveal_all(ctx)
    return true
  end
  if #results == 0 then
    router.go(ctx, "store")
    return true
  end
  for _, b in ipairs(L.btns) do
    if Kit.hit(b, ev.x, ev.y) then
      if b.id == "album" then router.go(ctx, "album")
      elseif b.id == "store" then router.go(ctx, "store", { sel = pack_sel })
      elseif b.id == "retry10" then
        local ok, why = store_again(ctx, 10)
        if not ok and why == "coins" then notice = t(ctx, "store.no_coins") end
        ctx:invalidate()
      else
        local ok, why = store_again(ctx, 1)
        if not ok and why == "coins" then notice = t(ctx, "store.no_coins") end
        ctx:invalidate()
      end
      return true
    end
  end
  -- 宫格：点某格切换当前卡
  if L.grid then
    for i = 1, #results do
      if Kit.hit(cell_rect(L, i), ev.x, ev.y) then
        index = i
        ctx:invalidate()
        return true
      end
    end
  end
  -- 点大图左右半边翻页
  if Kit.hit(L.card, ev.x, ev.y) then
    if ev.x < L.card.x + L.card.w // 2 then step(ctx, -1) else step(ctx, 1) end
  end
  return true
end

-- 缩略宫格：已翻开的显示卡图，未翻开的画背面纹；当前那张加粗外框。
-- 十连一共十一张图，超过宿主解码缓存的容量，但宿主会自动卸载最久未绘制的图像、
-- 下次绘制时重新解码，不会报错；所以照常把卡图都画出来，画面与已验收的样子一致，
-- 耗时由 draw 开头的 ctx.budget:extend() 消化。
local function draw_grid(ctx, g, L)
  local n = #results
  for i = 1, n do
    local item = results[i]
    local r = cell_rect(L, i)
    local selected = i == index
    if i > revealed then
      -- 未翻开：黑底 + 白色菱形卡背
      g:rect(r.x, r.y, r.w, r.h, { fill = true, radius = Cfg.S.radius })
      local cx, cy = r.x + r.w // 2, r.y + r.h // 2
      local d = math.min(r.w, r.h) // 5
      g:polygon({ cx, cy - d, cx + d, cy, cx, cy + d, cx - d, cy },
        { line_width = 2, color = Cfg.PAPER })
      if selected then
        g:rect(r.x - 2, r.y - 2, r.w + 4, r.h + 4,
          { radius = Cfg.S.radius + 2, line_width = Cfg.S.line_bold })
      end
    else
      Kit.card_frame(g, r, item.card.rarity, selected)
      local img = Kit.image(ctx, item.card.id)
      if img then
        local pad = 4
        local avail_w = r.w - pad * 2
        local avail_h = r.h - pad * 2 - 6
        local s = math.min(avail_w / img.width, avail_h / img.height, 1)
        local dw, dh = math.floor(img.width * s), math.floor(img.height * s)
        g:image(img, r.x + (r.w - dw) // 2, r.y + pad + (avail_h - dh) // 2,
          { w = dw, h = dh })
      end
      Kit.rank_dots(g, r.x + r.w // 2, r.y + r.h - 6, Cfg.RANK[item.card.rarity] or 1)
      -- 新卡角标：右上角代码画的 NEW
      if item.is_new then
        local lbl = t(ctx, "result.new_short")
        local nf = Kit.fit(ctx, lbl, 11, r.w - 6)
        local tw = nf:measure(lbl)
        local bw2, bh2 = tw + 6, nf.line_height + 2
        g:rect(r.x + r.w - bw2 - 1, r.y + 1, bw2, bh2, { fill = true, radius = 2 })
        Kit.text(g, r.x + r.w - bw2 // 2 - 1, r.y + 1 + bh2 // 2, lbl,
          { font = nf, align = "center", color = Cfg.PAPER })
      end
    end
  end
end

function M.draw(ctx, g)
  g:clear()
  -- 十连结果页一帧要画大图 + 宫格 + 多行文字，是全局最重的一帧：
  -- 先延长预算，避免首次绘制字体、解码图片时撞上 1500 ms 上限（超时即闪退）。
  if ctx.budget then ctx.budget:extend() end
  Game.refresh_today(ctx)
  local L = layout(ctx)

  if #results == 0 then
    Kit.text(g, L.cx, L.top + 120, t(ctx, "result.empty"), { font = font(ctx, 24), align = "center" })
    Kit.back_arrow(g, { x = L.cx - 25, y = L.bottom - 54, w = 50, h = 50 })
    return
  end
  local item = current()
  local card = item.card
  local rank = Cfg.RANK[card.rarity] or 1

  -- 顶部进度 + 本次重复卡得到的碎片总数
  local head = t(ctx, "result.progress", { i = index, n = #results })
  if #results > 1 then
    local cnt = { R = 0, SR = 0, SSR = 0, NBR = 0 }
    for _, it in ipairs(results) do
      local rr = it.card.rarity
      cnt[rr] = (cnt[rr] or 0) + 1
    end
    local parts = {}
    for _, rr in ipairs(Cfg.RARITIES) do
      if cnt[rr] and cnt[rr] > 0 then parts[#parts + 1] = rr .. cnt[rr] end
    end
    head = head .. " · " .. table.concat(parts, " ")
  end
  Kit.text(g, L.left, L.top + 14, head, { font = font(ctx, 17), tabular = true })

  -- 本次得到的碎片：放页头左侧第二行，避开金币框与十连小图
  local shard_sum = 0
  for _, it in ipairs(results) do
    shard_sum = shard_sum + (it.shards or 0)
  end
  Kit.coin_box(g, L.coin, Kit.money(Game.infinite_coins(ctx) and math.huge or Game.coins(ctx)), font(ctx, 20, "0123456789"))
  -- 页头第二行：左边翻开进度，右边本次碎片；两边各占一半，不互相压住，也不落到十连小图上
  local row2_y = L.top + 14 + font(ctx, 17).line_height + 4 + 14
  local half_w = (L.w - 130) // 2
  -- 分隔线放在页头两行文字的下方：按第二行文字的真实底边再留一段空白，
  -- 让线整条落在「正在翻开 x/n」下面，不穿过字；同时不越过卡片上边。
  local rule_y = row2_y + font(ctx, 13).line_height // 2 + 12
  if rule_y > L.card.y - 12 then rule_y = L.card.y - 12 end
  Kit.rule(g, L.left, rule_y, L.w)
  if #results > 1 and revealed < #results then
    local pl = t(ctx, "result.revealing", { i = revealed, n = #results })
    Kit.text(g, L.left, row2_y, pl,
      { font = Kit.fit(ctx, pl, 13, half_w - 8), align = "left" })
  end
  if shard_sum > 0 then
    local label = t(ctx, "result.shards", { n = shard_sum })
    local sf = Kit.fit(ctx, label, 13, half_w - 8)
    Kit.text(g, L.left + L.w - 130, row2_y, label,
      { font = sf, align = "right" })
  end

  -- 大卡图：逐张翻开期间显示当前已翻到的那张
  local frame_index = math.min(index, revealed)
  local shown = results[frame_index] or item
  local show_card = shown.card
  local rank2 = Cfg.RANK[show_card.rarity] or 1
  Kit.card_frame(g, L.card, show_card.rarity, false)
  local img = Kit.image(ctx, show_card.id)
  if img then
    local pad = rank2 >= 3 and 12 or 8
    local s = math.min((L.card.w - pad * 2) / img.width, (L.card.h - pad * 2) / img.height, 1)
    local dw, dh = math.floor(img.width * s), math.floor(img.height * s)
    g:image(img, L.card.x + (L.card.w - dw) // 2, L.card.y + (L.card.h - dh) // 2,
      { w = dw, h = dh })
  end
  if shown.is_new then
    Kit.tag(g, L.card.x + L.card.w - 46, L.card.y + 6, t(ctx, "result.new"), font(ctx, 13))
  end
  -- 许愿命中：这张是心愿卡（boosted 由抽卡时记录）
  if shown.boosted then
    Kit.tag(g, L.card.x + 6, L.card.y + 6, t(ctx, "wish.hit"), font(ctx, 13))
  end

  -- 名字 + 等级徽章 + 刻度
  Kit.text(g, L.left, L.name_y, show_card.name,
    { font = Kit.fit(ctx, show_card.name, 28, L.w - 130) })
  Kit.rarity_badge(g, L.right - 58, L.name_y - 15, show_card.rarity, font(ctx, 16))
  Kit.rank_dots(g, L.right - 58 - 18, L.name_y, rank2)

  -- 简介（十连时只给两行，避免压到宫格）
  local desc = notice or show_card.desc
  g:text_box(L.left, L.desc_y, L.w, L.desc_h, desc, {
    font = font(ctx, 18), wrap = "char", line_gap = Cfg.S.xs, overflow = "ellipsis",
  })

  -- 图鉴奖励提示：放在宫格与按钮之间
  if bonus then
    Kit.text(g, L.cx, L.btns[1].y - 14, bonus, { font = font(ctx, 14), align = "center" })
  end

  if L.grid then draw_grid(ctx, g, L) end

  -- 按钮
  local multi = #results > 1
  Kit.button(g, L.btns[1], t(ctx, "home.album"), { font = font(ctx, 20), enabled = true })
  -- 回商店：描边框加左箭头，不写文字
  Kit.back_arrow(g, L.btns[2])
  -- 底部左右切半：再抽一次 / 十连抽，各带价格
  local p1, p10 = price_of(1), price_of(2)
  local l1 = p1 and t(ctx, "result.again_price", { n = p1 }) or t(ctx, "result.again")
  local l10 = p10 and t(ctx, "result.ten_price", { n = p10 }) or t(ctx, "store.ten_short")
  Kit.button(g, L.btns[3], l1, {
    font = Kit.fit(ctx, l1, 20, L.btns[3].w - 14),
    filled = multi, focused = key_mode,
  })
  Kit.button(g, L.btns[4], l10, {
    font = Kit.fit(ctx, l10, 20, L.btns[4].w - 14),
  })
end

return M