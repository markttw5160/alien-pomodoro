-- 主页装饰绘制：今日进度的「小蛋」和底部页签图标。全部用代码画，不依赖素材。
local Kit = require("app.kit")
local Cfg = require("app.config")

local M = {}
local INK, PAPER = Cfg.INK, Cfg.PAPER

local function px(v) return Kit.px(v) end

local function dot(g, cx, cy, r, color)
  g:circle(px(cx), px(cy), math.max(1, r), { fill = true, color = color or INK })
end

-- 沿椭圆取样：角度 0 在正右，顺时针为正（y 向下）
local function arc_pts(pts, cx, cy, rx, ry, a0, a1, seg)
  seg = seg or 20
  for k = 0, seg do
    local a = a0 + (a1 - a0) * k / seg
    pts[#pts + 1] = px(cx + rx * math.cos(a))
    pts[#pts + 1] = px(cy + ry * math.sin(a))
  end
end

-- 一只蛋：未孵化 = 完整椭圆壳；已孵化 = 破开的下半蛋壳 + 探出的小脑袋（两只黑眼）。
-- cx, cy 为蛋中心，s 为缩放。
function M.egg(g, cx, cy, s, hatched)
  s = s or 1
  local rx = math.max(6, math.floor(12 * s))
  local ry = math.max(8, math.floor(16 * s))
  cx, cy = px(cx), px(cy)

  if not hatched then
    local pts = {}
    arc_pts(pts, cx, cy, rx, ry, 0, 2 * math.pi)
    g:polygon(pts, { line_width = 2, color = INK })
    return
  end

  -- 蛋壳：先从右侧绕下半圈到左侧，再用锯齿边从左回到右，形成破口
  local pts = {}
  arc_pts(pts, cx, cy, rx, ry, 0, math.pi, 12)
  local top_y = cy - ry * 0.10
  local jag = { { -1.00, 0.00 }, { -0.72, -0.34 }, { -0.40, 0.10 },
                { -0.06, -0.30 }, { 0.30, 0.12 }, { 0.66, -0.30 }, { 1.00, 0.00 } }
  for i = #jag, 1, -1 do
    pts[#pts + 1] = px(cx + rx * jag[i][1])
    pts[#pts + 1] = px(top_y + ry * jag[i][2] * 0.7)
  end
  g:polygon(pts, { line_width = 2, color = INK })

  -- 探出的小脑袋：圆头 + 两只眼 + 两道触须，缩到十几像素也认得出是「活的」
  local hr = math.max(3, math.floor(rx * 0.44))
  local hy = cy - ry * 0.52
  g:circle(px(cx), px(hy), hr, { fill = true, color = PAPER })
  g:circle(px(cx), px(hy), hr, { line_width = 2, color = INK })
  local er = math.max(1, math.floor(hr * 0.26))
  dot(g, cx - hr * 0.38, hy - hr * 0.08, er, INK)
  dot(g, cx + hr * 0.38, hy - hr * 0.08, er, INK)
end

-- 底部页签图标：主页小房子 / 卡包 / 书本 / 齿轮
function M.tab_icon(g, id, cx, cy, size)
  local h = math.max(4, size // 2)
  cx, cy = px(cx), px(cy)
  if id == "home" then
    -- 房子：屋顶三角（实心）+ 屋身方框 + 小门
    g:polygon({ cx, cy - h, cx + h, cy - h // 3, cx - h, cy - h // 3 }, { fill = true, color = INK })
    g:rect(cx - h + 1, cy - h // 3, h * 2 - 2, h + h // 3, { line_width = 2, color = INK })
    g:rect(cx - h // 3, cy + h // 3, math.max(2, h // 2), math.max(2, h // 2), { fill = true, color = INK })
  elseif id == "store" then
    -- 卡包：竖长口袋 + 口部斜切口 + 中间一颗小星
    g:rect(cx - h + 1, cy - h, h * 2 - 2, h * 2, { radius = 3, line_width = 2, color = INK })
    g:line(cx - h + 2, cy - h // 3, cx + h - 2, cy - h // 3, { line_width = 1, color = INK })
    local r = math.max(1, h // 3)
    g:polygon({ cx, cy - r, cx + r, cy, cx, cy + r, cx - r, cy }, { fill = true, color = INK })
  elseif id == "album" then
    -- 书本：外框 + 书脊竖线 + 两道内页线
    g:rect(cx - h, cy - h, h * 2, h * 2, { line_width = 2, color = INK })
    g:line(cx - h + math.max(3, h // 2), cy - h + 1, cx - h + math.max(3, h // 2), cy + h - 1,
      { line_width = 2, color = INK })
    g:line(cx - h + math.max(5, h // 2 + 3), cy - h // 2, cx + h - 3, cy - h // 2, { line_width = 1, color = INK })
    g:line(cx - h + math.max(5, h // 2 + 3), cy + h // 4, cx + h - 3, cy + h // 4, { line_width = 1, color = INK })
  elseif id == "settings" then
    -- 齿轮：外圈 + 圆心 + 四个短齿（贴在圈上，不像星号）
    g:circle(cx, cy, h, { line_width = 2, color = INK })
    dot(g, cx, cy, math.max(1, h // 3), INK)
    for k = 0, 3 do
      local a = k * math.pi / 2
      local dx, dy = math.cos(a), math.sin(a)
      local x0, y0 = cx + dx * (h - 2), cy + dy * (h - 2)
      local x1, y1 = cx + dx * (h + 3), cy + dy * (h + 3)
      g:line(px(x0), px(y0), px(x1), px(y1), { line_width = 3, color = INK })
    end
  end
end

return M
