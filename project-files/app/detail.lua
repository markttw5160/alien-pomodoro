-- 卡片详情：大图 + 名字 + 等级 + 简介 + 形态 / 习性（全部取自总表原文）。
-- 图不超过屏幕三分之二高；简介完整显示不截断（按行数自适应降字号）。
local Game = require("app.game")
local Kit = require("app.kit")
local Cfg = require("app.config")

local M = {}
local router
local card = nil
local focus = 1          -- 1 心愿 / 2 桌宠 / 3 返回
local key_mode = false
local notice = nil

local function font(ctx, px) return Kit.font(ctx, px) end
local function t(ctx, key, p) return ctx.i18n:t(key, p) end

-- 把一个字符串按 UTF-8 字符拆开（不依赖 utf8 库）
local function chars(s)
  local out = {}
  local i, n = 1, #s
  while i <= n do
    local b = s:byte(i)
    local len = 1
    if b >= 0xF0 then len = 4
    elseif b >= 0xE0 then len = 3
    elseif b >= 0xC0 then len = 2 end
    if i + len - 1 > n then len = n - i + 1 end
    out[#out + 1] = s:sub(i, i + len - 1)
    i = i + len
  end
  return out
end

-- 按字数硬切行（中文没有空格，靠 text_box 断行会被视作一个词）。
local function wrap(s, per)
  local cs = chars(s or "")
  local out = {}
  local line = {}
  for _, ch in ipairs(cs) do
    line[#line + 1] = ch
    if #line >= per then
      out[#out + 1] = table.concat(line)
      line = {}
    end
  end
  if #line > 0 then out[#out + 1] = table.concat(line) end
  if #out == 0 then out[1] = "" end
  return out
end

local function layout(ctx)
  local L = Kit.frame(ctx)
  local gap = Cfg.S.md
  local bw = (L.w - gap * 2) // 3

  -- 卡图区：不超过屏幕高度的 1/3 的 2 倍（即整屏 2/3），这里按可用区再收一档
  local img_max = math.floor(ctx.screen.height * 2 / 3)
  local img_h = math.min(img_max, math.floor(L.w * 0.72))
  L.card = { x = L.left, y = L.top + 30, w = L.w, h = img_h }

  L.name_y = L.card.y + L.card.h + 26
  L.desc_y = L.name_y + 34
  L.form_y = L.desc_y + 30

  L.btns = {
    { id = "wish", x = L.left, y = L.bottom - 54, w = bw, h = 52 },
    { id = "pet", x = L.left + bw + gap, y = L.bottom - 54, w = bw, h = 52 },
    { id = "back", x = L.left + (bw + gap) * 2, y = L.bottom - 54, w = bw, h = 52 },
  }
  return L
end

function M.enter(ctx, r, param)
  router = r
  card = param and param.card or nil
  focus = 1
  key_mode = not ctx.input.pointer
  notice = nil
end

local function set_pet(ctx)
  if not card then return end
  if Game.set_pet(ctx, card.id) then
    notice = t(ctx, "detail.pet_done")
  end
  ctx:save_state()
  ctx:invalidate()
end

local function set_wish(ctx)
  if not card then return end
  if Game.owned(ctx, card.id) then
    notice = t(ctx, "wish.need_unowned")
  elseif Game.set_wish(ctx, card.id) then
    notice = t(ctx, "detail.wish_done")
  end
  ctx:invalidate()
end

local function activate(ctx)
  if focus == 1 then set_wish(ctx)
  elseif focus == 2 then set_pet(ctx)
  else router.go(ctx, "album") end
end

function M.on_key(ctx, ev)
  if ev.key == "back" then
    if ev.phase ~= "up" then return true end
    router.go(ctx, "album")
    return true
  end
  if ev.phase ~= "down" then return true end
  key_mode = true
  if ev.key == "down" or ev.key == "right" then
    focus = focus % 3 + 1
    ctx:invalidate()
  elseif ev.key == "up" or ev.key == "left" then
    focus = (focus - 2) % 3 + 1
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
  for i, b in ipairs(L.btns) do
    if Kit.hit(b, ev.x, ev.y) then
      focus = i
      if b.id == "wish" then set_wish(ctx)
      elseif b.id == "pet" then set_pet(ctx)
      else router.go(ctx, "album") end
      return true
    end
  end
  return true
end

function M.draw(ctx, g)
  g:clear()
  -- 详情页有大图 + 多段文字（形态/习性/简介），首次绘制先延长预算
  if ctx.budget then ctx.budget:extend() end
  Game.refresh_today(ctx)
  local L = layout(ctx)
  if not card then
    Kit.text(g, L.cx, L.top + 100, t(ctx, "detail.empty"), { font = font(ctx, 24), align = "center" })
    return
  end
  local rank = Cfg.RANK[card.rarity] or 1

  -- 卡图（按等级外框）
  Kit.card_frame(g, L.card, card.rarity, false)
  local img = Kit.image(ctx, card.id)
  if img then
    local pad = rank >= 3 and 12 or 8
    local s = math.min((L.card.w - pad * 2) / img.width, (L.card.h - pad * 2) / img.height, 1)
    local dw, dh = math.floor(img.width * s), math.floor(img.height * s)
    g:image(img, L.card.x + (L.card.w - dw) // 2, L.card.y + (L.card.h - dh) // 2,
      { w = dw, h = dh })
  else
    Kit.text(g, L.card.x + L.card.w // 2, L.card.y + L.card.h // 2,
      t(ctx, "album.filter.empty"), { font = font(ctx, 18), align = "center" })
  end

  -- 名字 + 等级徽章 + 刻度 + 双线
  Kit.text(g, L.left, L.name_y, card.name,
    { font = Kit.fit(ctx, card.name, 30, L.w - 130) })
  Kit.rarity_badge(g, L.right - 58, L.name_y - 15, card.rarity, font(ctx, 17))
  Kit.rank_dots(g, L.right - 78, L.name_y, rank)
  Kit.rule(g, L.left, L.name_y + 16, L.w)

  -- 简介：完整显示，放不下就逐级降字号（不截断）
  local desc = card.desc or ""
  local area_w = L.w
  local area_bottom = L.btns[1].y - 12
  local lines
  local df
  for _, sz in ipairs({ 20, 19, 18, 17, 16, 15, 14 }) do
    df = font(ctx, sz)
    -- 按字号估算每行字数，再用真实字宽校准
    local per = math.max(8, math.floor(area_w / (df.px or sz)))
    lines = wrap(desc, per)
    local need = #lines * (df.line_height + Cfg.S.xs)
    if need <= (area_bottom - L.desc_y) then break end
  end

  local y = L.desc_y
  for _, ln in ipairs(lines or {}) do
    if y + (df.line_height or 20) > area_bottom then break end
    g:text(L.left, y, ln, { font = df })
    y = y + df.line_height + Cfg.S.xs
  end

  -- 形态 / 习性：两行小字，取自总表原文
  y = math.max(y + 6, L.form_y)
  local sf = font(ctx, 14)
  local form_txt = t(ctx, "detail.form", { v = card.form or "" })
  local habit_txt = t(ctx, "detail.habit", { v = card.habit or "" })
  for _, txt in ipairs({ form_txt, habit_txt }) do
    for _, ln in ipairs(wrap(txt, math.max(10, math.floor(area_w / (sf.px or 14))))) do
      if y + sf.line_height <= area_bottom then
        g:text(L.left, y, ln, { font = sf })
        y = y + sf.line_height + 1
      end
    end
    y = y + 2
  end

  -- 按钮
  local owned = Game.owned(ctx, card.id)
  local is_wish = Game.wish(ctx) == card.id
  local is_pet = Game.pet(ctx) == card.id
  local wl = is_wish and t(ctx, "detail.wish.on") or t(ctx, "detail.wish.set")
  local pl = is_pet and t(ctx, "detail.pet.on") or t(ctx, "detail.pet.set")
  Kit.button(g, L.btns[1], wl, {
    font = Kit.fit(ctx, wl, 17, L.btns[1].w - 8),
    filled = is_wish, enabled = (not owned) or is_wish,
    focused = key_mode and focus == 1,
  })
  Kit.button(g, L.btns[2], pl, {
    font = Kit.fit(ctx, pl, 17, L.btns[2].w - 8),
    filled = not is_pet, focused = key_mode and focus == 2,
  })
  -- 返回图鉴：箭头按钮（不写文字）
  Kit.back_arrow(g, L.btns[3], { focused = key_mode and focus == 3 })

  if notice then
    Kit.text(g, L.cx, L.btns[1].y - 20, notice, { font = font(ctx, 14), align = "center" })
  end
end

return M
