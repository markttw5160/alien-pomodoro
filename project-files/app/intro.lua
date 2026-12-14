-- 首次使用说明：新装第一次打开时显示一页，讲清这个应用是什么、番茄钟怎么用。
-- 只显示一次（看过就记进存档），之后不再打扰；设置里也能重新打开。
-- 纯代码排版，不读图、不做动画，首帧就很轻。
local Kit = require("app.kit")
local Cfg = require("app.config")
local Pet = require("app.petgrow")

local M = {}
local router

local function font(ctx, px) return Kit.font(ctx, px) end
local function t(ctx, key, p) return ctx.i18n:t(key, p) end

-- 正文条目：每项是一对「小标头 / 说明」。文案全在 lang 里，代码不写死语言。
local ITEMS = {
  { "intro.item1.title", "intro.item1.body" },
  { "intro.item2.title", "intro.item2.body" },
  { "intro.item3.title", "intro.item3.body" },
  { "intro.item4.title", "intro.item4.body" },
}

local function layout(ctx)
  local L = Kit.frame(ctx)
  local w = L.w
  local btn_h = 54
  L.ok = { x = L.left, y = L.bottom - btn_h - 4, w = w, h = btn_h }
  L.list_top = L.top + 20
  L.list_bottom = L.ok.y - 18
  return L
end

-- 逐条按字断行；行首不会出现句读标点（。）——标点超宽时跟着上一行走（悬出一点），
-- 这样第 4 条末尾的句号永远不会单独掉到下一行。
local NO_LINE_START = "。，、；：！？）》」』”’,.;:!?)]}"
local function is_close_punct(c)
  return NO_LINE_START:find(c, 1, true) ~= nil
end

local function wrap(ctx, text, max_w, f)
  local lines, cur = {}, ""
  for _, ch in utf8.codes(text) do
    local c = utf8.char(ch)
    local trial = cur .. c
    if f:measure(trial) > max_w and cur ~= "" then
      if is_close_punct(c) then
        lines[#lines + 1] = trial   -- 标点挂在行尾，不另起一行
        cur = ""
      else
        lines[#lines + 1] = cur
        cur = c
      end
    else
      cur = trial
    end
  end
  if cur ~= "" then lines[#lines + 1] = cur end
  return lines
end

-- 正文候选字号：从大到小试，取“整页还能完整放下”的最大一档（不截断任何一条）。
local BODY_SIZES = { 24, 23, 22, 21, 20, 19, 18 }
local ITEM_GAP = 18      -- 条块之间的间距（含一条细分隔线）

-- 排一遍整页：返回用到的字体、每条折好的行、以及整块从哪个 y 开始。
-- 起始 y 由“上下留白相等”算出，内容在页面内垂直居中。
local function plan(ctx, L)
  local title = t(ctx, "intro.title")
  local tf = Kit.fit(ctx, title, 36, L.w)
  local sub = t(ctx, "intro.sub")
  local sf = Kit.fit(ctx, sub, 19, L.w)
  local top = L.top + 8
  local avail = (L.ok.y - 18) - top
  local pick
  for _, px in ipairs(BODY_SIZES) do
    local bt = font(ctx, px)
    local ht = font(ctx, px + 4)
    local blocks, items_h = {}, 0
    for i, it in ipairs(ITEMS) do
      local lines = wrap(ctx, t(ctx, it[2]), L.w, bt)
      local h = ht.line_height + 4 + #lines * bt.line_height
      blocks[i] = { lines = lines, h = h }
      items_h = items_h + h
    end
    items_h = items_h + ITEM_GAP * (#ITEMS - 1)
    local head_h = tf.line_height + 10 + sf.line_height + 25
    local total = head_h + items_h
    pick = { bt = bt, ht = ht, blocks = blocks, total = total }
    if total <= avail then break end
  end
  local off = (avail - pick.total) // 2
  if off < 0 then off = 0 end
  pick.tf, pick.sf = tf, sf
  pick.y = top + off
  return pick
end

function M.enter(ctx, r)
  router = r
end

function M.input(ctx, ev)
  if ev.type == "key" then
    if ev.key == "back" and ev.phase == "up" then
      M.close(ctx)
      return true
    end
    if ev.key == "ok" and ev.phase == "down" then
      M.close(ctx)
      return true
    end
    return true
  end
  if ev.phase ~= "down" then return true end
  local L = layout(ctx)
  if Kit.hit(L.ok, ev.x, ev.y) then
    M.close(ctx)
    return true
  end
  return true
end

function M.close(ctx)
  local s = ctx.state
  s.intro_seen = true
  ctx:save_state()
  router.go(ctx, "home")
end

function M.draw(ctx, g)
  -- 这一页字多，首帧字体栅格化容易超时：先申请延时
  ctx.budget:extend()
  local L = layout(ctx)
  g:clear()

  -- 一次算好整页：字号取能放下的最大一档，整块上下留白相等（垂直居中）
  local P = plan(ctx, L)
  local tf, sf, bt, ht = P.tf, P.sf, P.bt, P.ht
  local y = P.y

  Kit.text(g, L.cx, y + tf.line_height // 2, t(ctx, "intro.title"),
    { font = tf, align = "center" })
  y = y + tf.line_height + 10
  Kit.text(g, L.cx, y + sf.line_height // 2, t(ctx, "intro.sub"),
    { font = sf, align = "center" })
  y = y + sf.line_height + 10
  Kit.rule(g, L.left, y, L.w)
  y = y + 14

  -- 条目：小标头一行 + 说明若干行；行数是折行后的真实行数，一条都不截断
  for i, it in ipairs(ITEMS) do
    local b = P.blocks[i]
    Kit.section(g, L.left, y + ht.line_height // 2, t(ctx, it[1]), ht)
    local body_y = y + ht.line_height + 4
    for k, ln in ipairs(b.lines) do
      Kit.text(g, L.left, body_y + (k - 1) * bt.line_height + bt.line_height // 2,
        ln, { font = bt })
    end
    y = y + b.h
    if i < #ITEMS then
      g:rect(L.left, y + ITEM_GAP // 2, L.w, 1, { fill = true })
      y = y + ITEM_GAP
    end
  end

  Kit.button(g, L.ok, t(ctx, "intro.ok"), { font = font(ctx, 22), filled = true })
end

return M