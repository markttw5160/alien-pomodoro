-- 桌宠的成长阶段与习性表现：全部用 g 的图元画，不用新图。
-- 所有习性标记只画在「罐子左右两侧的留白」里，绝不进罐身内部，
-- 所以碰不到倒计时标签和液面，主页仍以计时和罐子为主。
local M = {}

local Cfg = require("app.config")
local Kit = require("app.kit")

local function px(v) return Kit.px(v) end

-- 阶段名（1 幼体 / 2 成体 / 3 完全体）
function M.stage_key(stage)
  if stage >= 3 then return "pet.stage.adult3" end
  if stage == 2 then return "pet.stage.adult2" end
  return "pet.stage.adult1"
end

-- 一颗小石子（r01 罐腹翁往罐底存）
local function pebble(g, x, y, r, color)
  g:circle(px(x), px(y), r, { line_width = 2, color = color })
  g:line(px(x - r * 0.55), px(y - r * 0.15), px(x + r * 0.55), px(y + r * 0.1),
    { line_width = 1, color = color })
end

-- 一个小铃铛（r44 钟摆生 7 点敲钟）
local function bell(g, x, y, s, color)
  local pts = {
    px(x - s * 0.30), px(y - s * 0.06),
    px(x + s * 0.30), px(y - s * 0.06),
    px(x + s * 0.46), px(y + s * 0.34),
    px(x - s * 0.46), px(y + s * 0.34),
  }
  g:polygon(pts, { fill = true, color = color })
  g:circle(px(x), px(y + s * 0.10), math.max(1, math.floor(s * 0.30)),
    { fill = true, color = color })
  g:line(px(x), px(y - s * 0.30), px(x), px(y - s * 0.04), { line_width = 2, color = color })
  g:circle(px(x), px(y + s * 0.50), math.max(1, math.floor(s * 0.14)),
    { fill = true, color = color })
end

-- 完全体徽章：标签右上角一颗星（代码画）
function M.badge_star(g, cx, cy, R, color)
  local pts = {}
  for k = 0, 9 do
    local a = -math.pi / 2 + k * math.pi / 5
    local rad = (k % 2 == 0) and R or math.max(1, R // 2.4)
    pts[#pts + 1] = px(cx + math.cos(a) * rad)
    pts[#pts + 1] = px(cy + math.sin(a) * rad)
  end
  g:polygon(pts, { fill = true, color = color })
end

-- 习性：五只宠各一种表现，标记画在罐子左右留白，另返回一行小字给口号行。
-- env = { g, L, pet_id, stage, color, progress, focusing, hour, idle_days }
function M.habit(ctx, env)
  local g, L = env.g, env.L
  local jar = L.jar
  local color = env.color or Cfg.INK
  -- 罐子左右两侧的留白带（屏宽减去罐宽后对半分）
  local left_x = (L.left + jar.x) // 2 + 4
  local right_x = (jar.x + jar.w + L.right) // 2
  local top_y = jar.y + 26
  local bottom_y = jar.y + jar.h - 26
  local text = nil

  if env.pet_id == "r01" then
    -- 罐腹翁：每天往罐底存一颗小石子。右侧竖排一列，从罐底往上堆。
    local n = math.min(5, math.max(1, env.idle_days == 0 and 5 or 2))
    local gap = 22
    local r = 5
    for i = 1, n do
      pebble(g, right_x, bottom_y - (i - 1) * gap, r, color)
    end
    text = ctx.i18n:t("habit.r01", { n = n })
  elseif env.pet_id == "sr10" then
    -- 尾拖客：尾巴就是进度条。右侧一道竖进度条，点亮节数 = 专注进度。
    local seg = 10
    local on = math.floor((env.progress or 0) * seg + 0.5)
    local bw, bh = 14, 12
    local total = seg * bh + (seg - 1) * 3
    local y0 = bottom_y - total + bh
    for i = 1, seg do
      local y = y0 - (i - 1) * (bh + 3)
      if i <= on then
        g:rect(right_x - bw // 2, y, bw, bh, { fill = true, color = color, radius = 2 })
      else
        g:rect(right_x - bw // 2, y, bw, bh, { radius = 2, line_width = 1, color = color })
      end
    end
    text = ctx.i18n:t("habit.sr10", { n = on, t = seg })
  elseif env.pet_id == "ssr01" then
    -- 长腿矮：每天摔七次。右侧竖排 7 个标记，摔满第七次躺下睡。
    local falls = env.idle_days == 0 and 7 or 3
    local gap = 24
    local r = 5
    local y0 = top_y + 10
    for i = 1, 7 do
      local y = y0 + (i - 1) * gap
      if i <= falls then
        g:line(px(right_x - r), px(y - r), px(right_x + r), px(y + r), { line_width = 2, color = color })
        g:line(px(right_x - r), px(y + r), px(right_x + r), px(y - r), { line_width = 2, color = color })
      else
        g:circle(px(right_x), px(y), r, { line_width = 1, color = color })
      end
    end
    if falls >= 7 then
      -- 摔满七次：最下面画一个横躺的小身体
      local y = y0 + 7 * gap + 4
      g:rect(right_x - 10, y, 20, 8, { fill = true, color = color, radius = 3 })
      g:circle(px(right_x + 13), y + 4, 4, { fill = true, color = color })
      text = ctx.i18n:t("habit.ssr01.sleep")
    else
      text = ctx.i18n:t("habit.ssr01", { n = falls })
    end
  elseif env.pet_id == "r44" then
    -- 钟摆生：每天 7 点敲一下。七点整左侧亮出小铃铛，其余时间只留一个小空心圈。
    local at7 = env.hour == 7
    local by = top_y + 10
    if at7 then
      bell(g, left_x, by, 16, color)
      text = ctx.i18n:t("habit.r44.ring")
    else
      g:circle(px(left_x), px(by), 8, { line_width = 1, color = color })
      text = ctx.i18n:t("habit.r44")
    end
  elseif env.pet_id == "sr02" then
    -- 伞耳狸：专注时撑开耳朵，闲时收起。画在左侧留白，不进罐内。
    local open = env.focusing == true
    local bx = left_x
    local by = top_y + 24
    if open then
      g:polygon({ px(bx - 5), px(by + 12), px(bx - 18), px(by - 14), px(bx + 8), px(by - 2) },
        { line_width = 2, color = color })
      g:polygon({ px(bx + 5), px(by + 12), px(bx + 18), px(by - 14), px(bx - 8), px(by - 2) },
        { line_width = 2, color = color })
      text = ctx.i18n:t("habit.sr02.open")
    else
      g:polygon({ px(bx - 4), px(by + 6), px(bx - 12), px(by - 8), px(bx + 2), px(by - 2) },
        { fill = true, color = color })
      g:polygon({ px(bx + 4), px(by + 6), px(bx + 12), px(by - 8), px(bx - 2), px(by - 2) },
        { fill = true, color = color })
      text = ctx.i18n:t("habit.sr02.closed")
    end
  end

  return text
end

return M
