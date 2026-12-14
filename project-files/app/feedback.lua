-- 反馈：设置页底部的小按钮进这里。
-- 一屏只有两件事：二维码（feedback_qr 素材原图等比缩放）和一句「意见被采纳有小奖励」。
-- 左上角是箭头返回（回设置页），返回键同一条路径。
local Cfg = require("app.config")
local Kit = require("app.kit")

local M = {}
local router
local key_mode = false

local function font(ctx, px, sample) return Kit.font(ctx, px, sample) end
local function t(ctx, key, p) return ctx.i18n:t(key, p) end

local function layout(ctx)
  local L = Kit.frame(ctx)
  L.title_y = L.top + 26
  -- 左上角箭头返回：44x44 点按区
  L.back = { x = L.left, y = L.top + 2, w = 48, h = 44 }
  L.title_x = L.left + 60

  -- 二维码：宽度取内容区与屏高的一小段，居中；高分辨率上也不过半屏
  local side = math.min(L.w - 48, math.floor(ctx.screen.height * 0.34))
  if side < 90 then side = 90 end
  L.qr = { x = L.cx - side // 2, y = L.title_y + 56, w = side, h = side }
  L.tip_y = L.qr.y + side + 44
  L.sub_y = L.tip_y + 36
  return L
end

function M.enter(ctx, r)
  router = r
  key_mode = not ctx.input.pointer
end

function M.on_key(ctx, ev)
  if ev.key == "back" then
    if ev.phase ~= "up" then return true end
    router.go(ctx, "settings")
    return true
  end
  if ev.phase ~= "down" then return true end
  key_mode = true
  if ev.key == "ok" then
    router.go(ctx, "settings")
    return true
  end
  return true
end

function M.input(ctx, ev)
  if ev.type == "key" then return M.on_key(ctx, ev) end
  -- 与全应用一致：按下就执行，抬手的 up 阶段在这里被吃掉
  if ev.phase ~= "down" then return true end
  key_mode = false
  local L = layout(ctx)
  if Kit.hit(L.back, ev.x, ev.y) then
    router.go(ctx, "settings")
    return true
  end
  return true
end

function M.draw(ctx, g)
  g:clear()
  local L = layout(ctx)

  -- 页头：箭头返回 + 标题 + 双线分隔
  Kit.back_arrow(g, L.back, { focused = key_mode })
  Kit.text(g, L.title_x, L.title_y, t(ctx, "feedback.title"), { font = font(ctx, 30) })
  Kit.rule(g, L.left, L.title_y + 24, L.w)

  -- 二维码：素材原图等比缩小，居中；取不到时画同尺寸占位框，不留空白洞
  local img = Kit.image(ctx, "feedback_qr")
  if img and img.width > 0 and img.height > 0 then
    local sc = math.min(L.qr.w / img.width, L.qr.h / img.height)
    local dw = math.max(1, math.floor(img.width * sc))
    local dh = math.max(1, math.floor(img.height * sc))
    g:image(img, L.qr.x + (L.qr.w - dw) // 2, L.qr.y + (L.qr.h - dh) // 2, { w = dw, h = dh })
  else
    g:rect(L.qr.x, L.qr.y, L.qr.w, L.qr.h, { radius = Cfg.S.radius, line_width = Cfg.S.line })
  end

  -- 两行说明：怎么联系我们 + 采纳后有小奖励
  local tip = t(ctx, "feedback.hint")
  Kit.text(g, L.cx, L.tip_y, tip, { font = Kit.fit(ctx, tip, 20, L.w), align = "center" })
  local sub = t(ctx, "feedback.reward")
  Kit.text(g, L.cx, L.sub_y, sub,
    { font = Kit.fit(ctx, sub, 17, L.w), align = "center" })

  Kit.key_hints(ctx, g)
end

return M
