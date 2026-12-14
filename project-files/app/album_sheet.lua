-- 图鉴详情弹窗：卡图 + 名字 + 等级 + 简介 + 形态/习性 + 三按钮（返回 / 设为心愿 / 设为桌宠）。
-- 从 album.lua 拆出，独立持有弹窗状态，避免专辑页文件过大。
local Game = require("app.game")
local Kit = require("app.kit")
local Cfg = require("app.config")

local M = {}
local card = nil          -- 当前弹窗的卡片
local focus = 1           -- 弹窗焦点：1 返回 / 2 心愿 / 3 桌宠
local key_mode = false    -- 键盘模式（方向键导航）
local toast = nil         -- 弹窗自己的提示
local do_set_wish         -- 前向声明
local do_set_pet          -- 前向声明

local function font(ctx, px) return Kit.font(ctx, px) end
local function t(ctx, key, p) return ctx.i18n:t(key, p) end

-- 按 UTF-8 字符切分。标点视为前一个词的结尾，中文词不会被拆到两行。
local PUNCT = "，。！？；：、"
local function is_punct(ch)
  return PUNCT:find(ch, 1, true) ~= nil
end

local function split_chars(s)
  local cs = {}
  local i, n = 1, #s
  while i <= n do
    local b = s:byte(i)
    local len = 1
    if b >= 0xF0 then len = 4
    elseif b >= 0xE0 then len = 3
    elseif b >= 0xC0 then len = 2 end
    if i + len - 1 > n then len = n - i + 1 end
    cs[#cs + 1] = s:sub(i, i + len - 1)
    i = i + len
  end
  return cs
end

-- 按“词”换行：优先在标点后断行，词保持完整；宽度用 font:measure 量，保证不超出 max_w。
-- 单个词超宽（无标点的长词）时按字符硬切。max_lines 超出时并入末行。
local function wrap_text(s, f, max_w, max_lines)
  if s == nil or s == "" then return { "" } end
  local chars = split_chars(s)
  local words = {}
  local cur = {}
  for _, ch in ipairs(chars) do
    cur[#cur + 1] = ch
    if is_punct(ch) then
      words[#words + 1] = table.concat(cur)
      cur = {}
    end
  end
  if #cur > 0 then words[#words + 1] = table.concat(cur) end
  if #words == 0 then return { "" } end

  local out = {}
  local line, line_w = {}, 0
  local function flush()
    if #line > 0 then out[#out + 1] = table.concat(line) end
    line, line_w = {}, 0
  end
  for _, w in ipairs(words) do
    local ww = f:measure(w)
    if ww > max_w then
      flush()
      local piece, pw = {}, 0
      for _, ch in ipairs(split_chars(w)) do
        local cw = f:measure(ch)
        if pw + cw > max_w and #piece > 0 then
          out[#out + 1] = table.concat(piece)
          piece, pw = {}, 0
        end
        piece[#piece + 1] = ch
        pw = pw + cw
      end
      if #piece > 0 then out[#out + 1] = table.concat(piece) end
    else
      if line_w + ww > max_w and #line > 0 then flush() end
      line[#line + 1] = w
      line_w = line_w + ww
    end
  end
  flush()

  if max_lines and #out > max_lines then
    local keep = {}
    for k = 1, max_lines - 1 do keep[k] = out[k] end
    keep[max_lines] = table.concat(out, "", max_lines)
    return keep
  end
  return out
end

-- 弹窗底部三按钮的矩形（绘制与命中用同一算法）
-- 三个按钮等宽，整排严格水平居中：按「3 个按钮宽 + 2 处间距」算整排总宽，
-- 起始 x = 内容区左边 + (内容宽 - 总宽) / 2，左右边距相等。
local function buttons(s)
  local pad = 16
  local gap = 10
  local bh = 52
  local btn_y = s.y + s.h - pad - bh
  local content_w = s.w - pad * 2
  local bw = (content_w - gap * 2) // 3
  local total = bw * 3 + gap * 2
  local x0 = s.x + pad + (content_w - total) // 2
  return {
    { x = x0, y = btn_y, w = bw, h = bh },
    { x = x0 + bw + gap, y = btn_y, w = bw, h = bh },
    { x = x0 + (bw + gap) * 2, y = btn_y, w = bw, h = bh },
  }
end

function M.open(ctx, c)
  if not c then return end
  card = c
  focus = 1
  key_mode = not ctx.input.pointer
  toast = nil
end

function M.is_open()
  return card ~= nil
end

function M.close()
  card = nil
end

function M.card()
  return card
end

-- 有提示时，先清提示（按键/点击都先消提示）
function M.clear_toast(ctx)
  if not toast then return false end
  toast = nil
  ctx:invalidate()
  return true
end

function M.on_key(ctx, ev)
  if not card then return false end
  if ev.phase ~= "down" then return true end
  key_mode = true
  if toast then
    toast = nil
    ctx:invalidate()
    return true
  end
  if ev.key == "left" or ev.key == "up" then
    focus = focus - 1
    if focus < 1 then focus = 3 end
    ctx:invalidate()
  elseif ev.key == "right" or ev.key == "down" then
    focus = focus % 3 + 1
    ctx:invalidate()
  elseif ev.key == "ok" then
    if focus == 1 then
      card = nil
    elseif focus == 2 then
      do_set_wish(ctx)
    else
      do_set_pet(ctx)
    end
    ctx:invalidate()
  end
  return true
end

do_set_wish = function(ctx)
  if not card then return end
  if Game.owned(ctx, card.id) then
    toast = t(ctx, "wish.need_unowned")
  elseif Game.set_wish(ctx, card.id) then
    toast = t(ctx, "detail.wish_done")
  end
  ctx:invalidate()
end

do_set_pet = function(ctx)
  if not card then return end
  if not Game.owned(ctx, card.id) then return end
  if Game.set_pet(ctx, card.id) then
    ctx:save_state()
    card = nil
    toast = t(ctx, "detail.pet_done")
  end
  ctx:invalidate()
end

-- 点击命中：L 是图鉴页的 layout（用其中的 sheet 矩形）。返回 true 表示已处理。
function M.tap(ctx, ev, L)
  if not card then return false end
  if toast then
    toast = nil
    ctx:invalidate()
    return true
  end
  local s = L.sheet
  local bs = buttons(s)
  if Kit.hit(bs[1], ev.x, ev.y) then
    focus = 1
    card = nil
    ctx:invalidate()
    return true
  end
  if Kit.hit(bs[2], ev.x, ev.y) then
    focus = 2
    do_set_wish(ctx)
    return true
  end
  if Kit.hit(bs[3], ev.x, ev.y) then
    focus = 3
    do_set_pet(ctx)
    return true
  end
  if not Kit.hit(s, ev.x, ev.y) then
    card = nil
    ctx:invalidate()
    return true
  end
  return true
end

function M.draw(ctx, g, L)
  if not card then return end
  local s = L.sheet
  local W = ctx.screen.width

  -- 遮罩
  if ctx.capabilities and ctx.capabilities.pattern then
    g:pattern(0, 0, W, ctx.screen.height, { kind = "dot", density = 35 })
  else
    g:rect(0, 0, W, ctx.screen.height, { line_width = 6 })
  end

  g:rect(s.x, s.y, s.w, s.h, { fill = true, color = Cfg.PAPER, radius = Cfg.S.radius })
  g:rect(s.x, s.y, s.w, s.h, { radius = Cfg.S.radius, line_width = Cfg.S.line_bold })

  local owned = Game.owned(ctx, card.id)
  local pad = 16
  local head_h = 52

  local nf = Kit.fit(ctx, card.name, 26, s.w - pad * 2 - 80)
  Kit.text(g, s.x + pad, s.y + head_h // 2, card.name, { font = nf })
  if owned then
    Kit.rarity_badge(g, s.x + s.w - pad - 58, s.y + head_h // 2 - 14, card.rarity, font(ctx, 16))
  end
  Kit.rule(g, s.x + pad, s.y + head_h, s.w - pad * 2)

  local bs = buttons(s)
  local btn_top = bs[1].y

  -- ① 卡图放顶部并放大：方形卡框居中，尺寸按可用高度定，不留左右大片空白
  local top = s.y + head_h + 12
  local avail = math.max(80, btn_top - 20 - top)
  local img_size = math.min(s.w - pad * 2, math.floor(avail * 0.54))
  local img_r = {
    x = s.x + (s.w - img_size) // 2, y = top,
    w = img_size, h = img_size,
  }
  Kit.card_frame(g, img_r, card.rarity, false)
  -- 卡框内加细内衬：标本柜式双层
  if img_r.w > 60 then
    g:rect(img_r.x + 5, img_r.y + 5, img_r.w - 10, img_r.h - 10,
      { radius = Cfg.S.radius - 3, line_width = 1 })
  end
  local img = Kit.image(ctx, card.id)
  if owned and img then
    local p2 = 10
    local sc = math.min((img_r.w - p2 * 2) / img.width, (img_r.h - p2 * 2) / img.height)
    local dw, dh = math.floor(img.width * sc), math.floor(img.height * sc)
    g:image(img, img_r.x + (img_r.w - dw) // 2, img_r.y + (img_r.h - dh) // 2,
      { w = dw, h = dh })
  elseif not owned then
    -- 未得卡：卡框里画黑底剪影 + 白问号（与图鉴格一致，不留空框）
    local p2 = 10
    g:rect(img_r.x + p2, img_r.y + p2, img_r.w - p2 * 2, img_r.h - p2 * 2,
      { fill = true, color = Cfg.INK, radius = Cfg.S.radius - 2 })
    Kit.text(g, img_r.x + img_r.w // 2, img_r.y + img_r.h // 2, "?",
      { font = font(ctx, 64), align = "center", color = Cfg.PAPER })
    Kit.rarity_badge(g, img_r.x + p2 + 6, img_r.y + p2 + 6, card.rarity, font(ctx, 14), true)
  end

  -- ② 简介 + 形态 / 习性：紧接卡图下方，按实际行数排，不留大块空白
  local txt_x = s.x + pad
  local txt_w = s.w - pad * 2
  local fy = img_r.y + img_r.h + 14
  local desc = owned and (card.desc or "") or t(ctx, "wish.hint")
  local df = font(ctx, 17)

  -- 简介：按词断行（标点处断，词不拆开），量宽换行
  local desc_cap = math.max(2, math.floor((btn_top - 12 - fy - 90) / df.line_height))
  local desc_lines = wrap_text(desc, df, txt_w, desc_cap)
  for _, ln in ipairs(desc_lines) do
    g:text(txt_x, fy, ln, { font = df })
    fy = fy + df.line_height + 3
  end

  if owned then
    local sf = font(ctx, 14)
    fy = fy + 8
    for _, pair in ipairs({
      { "detail.form", card.form or "" },
      { "detail.habit", card.habit or "" },
    }) do
      local txt = t(ctx, pair[1], { v = pair[2] })
      local lines = wrap_text(txt, sf, txt_w, 2)
      for _, ln in ipairs(lines) do
        g:text(txt_x, fy, ln, { font = sf })
        fy = fy + sf.line_height + 1
      end
      fy = fy + 4
    end
  end

  -- ③ 底部三钮：箭头返回 / 设为许愿卡 / 设为桌宠
  local is_pet = Game.pet(ctx) == card.id
  local is_wish = Game.wish(ctx) == card.id
  local pet_label = is_pet and t(ctx, "detail.pet.on") or t(ctx, "detail.pet.set")
  local wish_label = t(ctx, "detail.wish.set")
  -- 返回一律是描边框加左箭头，不写文字
  Kit.back_arrow(g, bs[1], { focused = key_mode and focus == 1 })
  Kit.button(g, bs[2], wish_label, {
    font = Kit.fit(ctx, wish_label, 19, bs[2].w - 8),
    filled = is_wish,
    enabled = (not owned) or is_wish,
    focused = key_mode and focus == 2,
  })
  Kit.button(g, bs[3], pet_label, {
    font = Kit.fit(ctx, pet_label, 19, bs[3].w - 8),
    filled = owned and not is_pet,
    enabled = owned,
    focused = key_mode and focus == 3,
  })
end

-- 弹窗自己的提示条（设为桌宠/心愿的结果）。
function M.draw_toast(ctx, g, L)
  if not toast then return end
  local W = ctx.screen.width
  local f = font(ctx, 19)
  local w = math.min(376, W - 104)
  local h = 56
  local x = (W - w) // 2
  local y = L.grid_bottom - 64
  g:rect(x, y, w, h, { fill = true, radius = Cfg.S.radius })
  Kit.text(g, x + w // 2, y + h // 2, toast, { font = f, align = "center", color = Cfg.PAPER })
end

return M