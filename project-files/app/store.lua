-- 卡包商店：四张横排大卡片（左卡图 / 右名字·价格·概率·保底·限定提示 / 底部两个大按钮），
-- 底部一行是碎片兑换入口与返回。
local Game = require("app.game")
local Kit = require("app.kit")
local Cfg = require("app.config")
local Cards = require("app.cards")

local M = {}
local router
local sel = 1          -- 当前选中的卡包（1..4）
local focus = 1        -- 键盘焦点：1..4 卡片，5 碎片兑换，6 返回
local key_mode = false
local notice = nil

local function font(ctx, px, sample) return Kit.font(ctx, px, sample) end
local function t(ctx, key, p) return ctx.i18n:t(key, p) end

-- 卡桶抽卡概率：把权重换算成百分比。
local function pack_odds(pack)
  local total = 0
  for _, w in ipairs(pack.weights) do total = total + w[2] end
  if total <= 0 then return {} end
  local out = {}
  for _, w in ipairs(pack.weights) do
    out[#out + 1] = { r = w[1], pct = math.floor((w[2] / total) * 100 + 0.5) }
  end
  return out
end

-- 限定卡提示（短版）：只列第一条 + 「等 N 种」，保证一行放得下、不与相邻行重叠
local function limited_tip(ctx, pack)
  local tips = {}
  for _, lc in ipairs(Cfg.LIMITED_CARDS) do
    local c = Cards.by_id[lc.id]
    if c and c.series == pack.series then
      tips[#tips + 1] = t(ctx, lc.tip)
    end
  end
  if #tips == 0 then return nil end
  if #tips == 1 then return tips[1] end
  return tips[1] .. t(ctx, "limit.more", { n = #tips })
end

-- 保底进度：每个包两条（SR / SSR），按包内配置的次数算。返回 { {text=, ratio=}, ... }
local function pity_lines(ctx, pack)
  local out = {}
  local sr_p = Cfg.pack_sr_pity(pack)
  local sr_n = Game.pity_sr(ctx, pack.key)
  local sr_lbl = sr_n + 1 >= sr_p and t(ctx, "pity.sr_ready")
    or t(ctx, "pity.sr", { n = math.max(1, sr_p - sr_n) })
  out[1] = { text = sr_lbl, ratio = math.min(1, sr_n / sr_p) }
  local ssr_p = Cfg.pack_ssr_pity(pack)
  local ssr_n = Game.pity_ssr(ctx, pack.key)
  local ssr_lbl = ssr_n + 1 >= ssr_p and t(ctx, "pity.ssr_ready")
    or t(ctx, "pity.ssr", { n = math.max(1, ssr_p - ssr_n) })
  out[2] = { text = ssr_lbl, ratio = math.min(1, ssr_n / ssr_p) }
  return out
end

-- 进入页面前先把字体与四张封面一次性准备好：第一帧就能画出来，不用反复刷新。
-- 真机上每开一个新字号、每解一张图都要读一次文件，放在 draw 里会拖过首帧时限。
local warmed = false

local function warm(ctx)
  if warmed then return end
  warmed = true
  if ctx.budget then pcall(function() ctx.budget:extend() end) end
  local u = ctx.screen.height / 800
  local function sc(v) return math.max(1, math.floor(v * u + 0.5)) end
  for _, px in ipairs({ 28, 24, 22, 20, 17, 16, 15, 13, 12 }) do Kit.font(ctx, sc(px)) end
  for _, p in ipairs(Cfg.PACKS) do Kit.image(ctx, p.cover) end
end

-- 布局：顶栏（返回 / 标题 / 金币三段分开）→ 四张卡片 → 空隙（提示）→ 碎片兑换大条。
-- 所有尺寸与字号按屏高等比缩放，真机 720×1280 上是 480×800 预览的 1.6 倍，看得清。
local function layout(ctx)
  local L = Kit.frame(ctx)
  local H = ctx.screen.height
  local u = H / 800
  local function sc(v) return math.max(1, math.floor(v * u + 0.5)) end
  L.u, L.sc = u, sc

  -- 字号：全部按屏高等比，存进 L 供绘制直接用
  local function f(px, sample) return Kit.font(ctx, sc(px), sample) end
  L.f_title = f(28)
  L.f_back = f(17)
  L.f_coin = f(22, "0123456789")
  L.f_name = f(24)
  L.f_max = f(13)
  L.f_badge = f(14)
  L.f_pct = f(16, "0123456789%")
  L.f_pity = f(13)
  L.f_tip = f(12)
  L.f_btn = f(17)
  L.f_shard = f(20)
  L.f_notice = f(15)
  L.pad = sc(8)

  -- ① 顶栏：返回（左）→ 标题（中）→ 金币（右），三段互不重叠
  local bar_h = sc(48)
  L.back = { x = L.left, y = L.top, w = sc(68), h = bar_h }
  L.coin = { x = L.right - sc(118), y = L.top, w = sc(118), h = bar_h }
  L.title_x = L.back.x + L.back.w + sc(12)
  L.title_y = L.top + bar_h // 2
  L.title_maxw = math.max(sc(40), L.coin.x - sc(12) - L.title_x)
  -- 分隔线放到顶栏下方，不与卡片顶边相压
  L.rule_y = L.top + bar_h + sc(6)

  -- ② 底部：碎片兑换整宽大按钮（顶栏已有返回，底部不再重复放返回键）
  local foot_h = sc(54)
  local foot_y = L.bottom - foot_h
  L.shard = { x = L.left, y = foot_y, w = L.w, h = foot_h }

  -- ③ 四张卡片竖排；底部与碎片条之间留出一条明确空隙（点按区域绝不重叠）
  local grid_top = L.rule_y + sc(12)
  local gap_notice = sc(26)
  local vgap = sc(10)
  local n = #Cfg.PACKS
  local function card_h_for(gap_bottom, vg)
    return (L.bottom - foot_h - gap_bottom - grid_top - vg * (n - 1)) // n
  end
  local card_h = card_h_for(gap_notice, vgap)
  -- 屏特别矮时先把间隔压紧，保证碎片条与卡片不粘连
  if card_h < sc(128) then
    gap_notice = sc(16)
    vgap = sc(6)
    card_h = card_h_for(gap_notice, vgap)
  end
  if card_h < sc(96) then card_h = sc(96) end

  L.cards = {}
  for i = 1, n do
    local r = {
      x = L.left, y = grid_top + (i - 1) * (card_h + vgap), w = L.w, h = card_h,
    }
    local pad = L.pad
    -- 左侧竖版卡图，占满卡片内高
    local img_h = r.h - pad * 2
    local img_w = math.floor(img_h / 3)
    r.img = { x = r.x + pad, y = r.y + pad, w = img_w, h = img_h }
    r.tx = r.x + pad + img_w + sc(12)
    r.tw = r.x + r.w - pad - r.tx
    -- 底部两个大按钮：左单抽、右十连（价格就在按钮文字里）
    local bh = sc(32)
    local by = r.y + r.h - pad - bh
    local bw = (r.tw - sc(10)) // 2
    r.one = { x = r.tx, y = by, w = bw, h = bh }
    r.ten = { x = r.tx + bw + sc(10), y = by, w = r.tw - bw - sc(10), h = bh }
    -- 文字区下界：多出来的行一律不画，永不压到按钮或相邻卡片
    r.text_bottom = by - sc(4)
    L.cards[i] = r
  end
  -- 卡片与碎片条中间那条空隙：用来显示当前选中包的限定说明，不与任何可点区域重叠
  local last = L.cards[n]
  L.gap_y = last.y + last.h + (L.shard.y - (last.y + last.h)) // 2
  return L
end

function M.enter(ctx, r, param)
  router = r
  param = param or {}
  sel = (type(param.sel) == "number" and param.sel) or sel or 1
  if sel < 1 or sel > #Cfg.PACKS then sel = 1 end
  focus = sel
  -- 只有按键设备（没有触摸）才在进页时显示焦点高亮；触摸设备不显示任何选中态，
  -- 因为卡包封面不可点选。
  key_mode = not ctx.input.pointer
  notice = nil
  -- 进页面之前就把字体与四张封面准备好，第一帧直接画得出来
  warm(ctx)
end

-- 抽卡：n 张。优先消耗该档的免费卡包（若有），否则扣金币。
function M.pull(ctx, pack_index, n, force_paid)
  local pack = Cfg.PACKS[pack_index]
  if not pack then return false, "pack" end
  local price = pack.prices[n == 10 and 2 or 1]
  local s = Game.init(ctx)
  local endless = Game.dev(ctx)
  local use_free = (not force_paid) and n == 1 and (Game.free_packs(ctx, pack_index) > 0)
  if not use_free and not endless and s.coins < price then
    notice = t(ctx, "store.no_coins")
    ctx:invalidate()
    return false, "coins"
  end
  if use_free then
    Game.use_pack(ctx, pack_index)
  elseif not endless then
    s.coins = s.coins - price
  end
  local pool = { series = pack.series, weights = pack.weights }
  local results = {}
  if n > 1 then
    results = Game.pull_batch(ctx, pool, n, pack.key)
  else
    for _ = 1, n do
      local card, is_new, boosted, shards = Game.pull(ctx, pool, nil, pack.key)
      if card then results[#results + 1] = { card = card, is_new = is_new, shards = shards, boosted = boosted } end
    end
  end
  ctx:save_state()
  if #results == 0 then
    notice = t(ctx, "result.empty")
    ctx:invalidate()
    return false, "empty"
  end
  notice = nil
  router.go(ctx, "result", { results = results, pack = pack, pack_index = pack_index })
  return true
end

local SHARD_FOCUS = 5
local TOTAL_FOCUS = 5

function M.on_key(ctx, ev)
  if ev.key == "back" then
    if ev.phase ~= "up" then return true end
    router.go(ctx, "home")
    return true
  end
  if ev.phase ~= "down" then return true end
  key_mode = true
  notice = nil
  if ev.key == "up" or ev.key == "down" then
    if focus <= #Cfg.PACKS then
      local d = ev.key == "down" and 1 or -1
      focus = focus + d
      if focus < 1 then focus = SHARD_FOCUS elseif focus > #Cfg.PACKS then focus = #Cfg.PACKS end
      if focus <= #Cfg.PACKS then sel = focus end
    else
      -- 已在碎片条上：上键回到最后一张卡
      focus = #Cfg.PACKS
      sel = focus
    end
    ctx:invalidate()
  elseif ev.key == "left" or ev.key == "right" then
    -- 左/右键：在卡片与碎片条之间跳
    if focus <= #Cfg.PACKS then
      focus = SHARD_FOCUS
    else
      focus = sel
    end
    ctx:invalidate()
  elseif ev.key == "ok" then
    if focus <= #Cfg.PACKS then
      sel = focus
      M.pull(ctx, sel, 1)
    else
      router.go(ctx, "shard")
    end
  end
  return true
end

function M.input(ctx, ev)
  if ev.type == "key" then return M.on_key(ctx, ev) end
  -- 触摸与主页一致：按下就执行（墨水屏一帧约 0.7s，等抬手会显得没反应）。
  -- 只在 down 阶段执行一次，随后抬手的 up 阶段在这里被吃掉，不会重复触发。
  if ev.phase ~= "down" then return true end
  key_mode = false
  notice = nil
  local L = layout(ctx)

  if Kit.hit(L.back, ev.x, ev.y) then
    router.go(ctx, "home")
    return true
  end
  if Kit.hit(L.shard, ev.x, ev.y) then
    router.go(ctx, "shard")
    return true
  end

  -- 每张卡片上两个大按钮：左单抽、右十连。
  -- 卡片封面本身不可点选：点封面不再改变选中状态，也不会触发任何响应。
  for i, r in ipairs(L.cards) do
    if Kit.hit(r.one, ev.x, ev.y) then
      sel, focus = i, i
      M.pull(ctx, i, 1)
      return true
    end
    if Kit.hit(r.ten, ev.x, ev.y) then
      sel, focus = i, i
      M.pull(ctx, i, 10)
      return true
    end
  end
  return true
end

-- 一张卡片：左卡图，右侧自上而下——名字 / 概率 / 保底 / 限定提示 / 两个大按钮。
-- 行位置用光标逐行下推，超出文字区下界的行不画，永远不会压到按钮或卡边。
local function draw_card(ctx, g, L, i, pack, selected, focused)
  local r = L.cards[i]
  local pad = L.pad
  local sc = L.sc

  -- 外框：双层标本框，选中或聚焦加粗；选中时左侧加一条粗书脊
  Kit.specimen_box(g, r, {
    line_width = (selected or focused) and Cfg.S.line_bold or Cfg.S.line,
    focused = focused,
  })
  if selected then
    g:rect(r.x + 6, r.y + 8, 3, r.h - 16, { fill = true })
  end

  -- ① 卡图（竖向，占满卡片可用高度）
  local img = Kit.image(ctx, pack.cover)
  if img then
    local s2 = math.min(r.img.w / img.width, r.img.h / img.height)
    local dw, dh = math.floor(img.width * s2), math.floor(img.height * s2)
    g:image(img, r.img.x + (r.img.w - dw) // 2, r.img.y + (r.img.h - dh) // 2,
      { w = dw, h = dh, gray = true })
  end

  local limit = r.text_bottom
  local y = r.y + pad
  -- 名字（选中反白）；圣诞包右上角显示等级上限
  local name = t(ctx, "pack." .. pack.id .. ".name")
  local nf = Kit.fit(ctx, name, L.f_name.px or sc(22), r.tw - sc(86))
  local y_name = y + nf.line_height // 2 + 2
  if selected then
    local bw = nf:measure(name) + 12
    g:rect(r.tx - 6, y_name - nf.line_height // 2 - 2, bw, nf.line_height + 4,
      { fill = true, radius = Cfg.S.xs })
    Kit.text(g, r.tx, y_name, name, { font = nf, color = Cfg.PAPER })
  else
    Kit.text(g, r.tx, y_name, name, { font = nf })
  end
  if pack.series == "xmas" then
    local mx = t(ctx, "pack." .. pack.id .. ".max")
    Kit.text(g, r.tx + r.tw, y_name, mx,
      { font = Kit.fit(ctx, mx, L.f_max.px or sc(13), sc(86)), align = "right" })
  end
  y = y + math.max(nf.line_height, L.f_max.line_height) + sc(6)

  -- ② 概率：四档一行排开（等级徽章 + 百分比），右侧留边距，不贴卡边
  local odds = pack_odds(pack)
  local bf = L.f_badge
  local badge_h = bf.line_height + Cfg.S.xs
  if y + badge_h <= limit then
    local odds_w = r.tw - sc(14)
    local cell = odds_w // math.max(1, #odds)
    local cell_y = y + badge_h // 2
    for k, o in ipairs(odds) do
      local bx = r.tx + (k - 1) * cell
      Kit.rarity_badge(g, bx, cell_y - badge_h // 2, o.r, bf)
      local pct = o.pct .. "%"
      local pf = Kit.fit(ctx, pct, L.f_pct.px or sc(16), cell - sc(42))
      Kit.text(g, bx + cell - sc(6), cell_y, pct,
        { font = pf, align = "right", tabular = true })
    end
    y = y + badge_h + sc(6)
  end

  -- ③ 保底：左右两块（SR / SSR），各带一条细进度条
  local pl = pity_lines(ctx, pack)
  local half_w = (r.tw - sc(12)) // 2
  local pity_h = L.f_pity.line_height + sc(6)
  if y + pity_h <= limit then
    for k, it in ipairs(pl) do
      local bx = r.tx + (k - 1) * (half_w + sc(12))
      Kit.text(g, bx, y + L.f_pity.line_height // 2,
        it.text, { font = Kit.fit(ctx, it.text, L.f_pity.px or sc(13), half_w) })
      local bar_y = y + L.f_pity.line_height + sc(2)
      g:rect(bx, bar_y, half_w, sc(5), { radius = 2, line_width = 1 })
      local fw = math.floor(half_w * math.max(0, math.min(1, it.ratio or 0)))
      if fw > 2 then g:rect(bx, bar_y, fw, sc(5), { fill = true, radius = 2 }) end
    end
    y = y + pity_h + sc(4)
  end

  -- ④ 限定提示：卡片内竖向空间不够时不画（换到卡片与碎片条之间的空隙行统一显示）
  -- ⑤ 两个大按钮：单抽 / 十连（价格就在按钮上）
  local one_lbl = t(ctx, "store.one", { n = pack.prices[1] })
  local ten_lbl = t(ctx, "store.ten", { n = pack.prices[2] })
  Kit.button(g, r.one, one_lbl, {
    font = Kit.fit(ctx, one_lbl, L.f_btn.px or sc(17), r.one.w - sc(12)), filled = true,
    focused = key_mode and focus == i and true or false,
  })
  Kit.button(g, r.ten, ten_lbl, {
    font = Kit.fit(ctx, ten_lbl, L.f_btn.px or sc(17), r.ten.w - sc(12)),
  })
end

-- 本页没有每秒变化的内容（倒计时在主页），不需要每秒重绘：
-- 计时进行中也不请求刷新，避免整屏反复刷新看起来像闪屏。
function M.needs_second(ctx)
  return false
end

function M.draw(ctx, g)
  -- 首帧字多：真机每个字形第一次上屏约 12 ms，先申请延时避免超时留白
  if ctx.budget then pcall(function() ctx.budget:extend() end) end
  -- 同步阶段到本地记录，避免下拉时重复走一遍结算流程
  g:clear()
  Game.refresh_today(ctx)
  local L = layout(ctx)
  local sc = L.sc

  -- ① 顶栏三段：箭头返回 / 标题 / 金币，彼此留出空隙，互不重叠
  Kit.back_arrow(g, L.back)
  local title = t(ctx, "store.title")
  Kit.text(g, L.title_x, L.title_y, title,
    { font = Kit.fit(ctx, title, L.f_title.px or sc(28), L.title_maxw) })
  Kit.coin_box(g, L.coin, Kit.money(Game.infinite_coins(ctx) and math.huge or Game.coins(ctx)),
    L.f_coin)
  -- 分隔线在顶栏下方，卡片从线下一段距离开始，不会压线
  Kit.rule(g, L.left, L.rule_y, L.w)

  -- ② 四张卡片：封面不可点选，也不存在「选中卡包」这个状态。
  -- 只有按键设备用方向键导航时才有一个焦点框（focused），触摸完全无响应。
  for i, p in ipairs(Cfg.PACKS) do
    draw_card(ctx, g, L, i, p, false, key_mode and focus == i)
  end
  -- ③ 碎片兑换：整宽大条，与卡片之间隔着提示行，点按区域互不重叠
  local n = Game.shards(ctx)
  local shard_label = t(ctx, "store.shard_entry_long", { n = n })
  Kit.button(g, L.shard, shard_label, {
    font = Kit.fit(ctx, shard_label, L.f_shard.px or sc(20), L.shard.w - sc(24)),
    focused = key_mode and focus == SHARD_FOCUS,
  })

  if notice then
    Kit.text(g, L.cx, L.gap_y, notice,
      { font = Kit.fit(ctx, notice, L.f_notice.px or sc(15), L.w), align = "center" })
  else
    -- 限定提示放在卡片与碎片条之间的空隙行。封面已不可点选，没有「选中包」这个交互，
    -- 所以把四个包的限定提示去重后一起列出（前三个同名系列提示相同，只算一次）。
    local tips, seen = {}, {}
    for _, p in ipairs(Cfg.PACKS) do
      local tp = limited_tip(ctx, p)
      if tp and not seen[tp] then
        seen[tp] = true
        tips[#tips + 1] = tp
      end
    end
    if #tips > 0 then
      local line = "◆ " .. table.concat(tips, "　　")
      Kit.text(g, L.cx, L.gap_y, line,
        { font = Kit.fit(ctx, line, L.f_tip.px or sc(12), L.w - sc(20)), align = "center" })
    end
  end
end

return M
