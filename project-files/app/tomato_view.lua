-- 番茄钟视图：第五种「罐子」，默认就是它。
--
-- 这一种不画玻璃罐，直接把番茄钟素材（tomato_clock）铺满罐子区域的宽度，
-- 素材里原有的指针用一块纸色圆盖掉，指针改由代码画在表盘上：
--   分针 = 当前这一节的进度（走完一节正好转一圈，新一节从 0 重新开始）。
-- 素材本身的番茄、表盘、刻度、木刻风一点不改。
-- 番茄钟下方正中放一个倒计时框，样式与罐上白标签完全一致（复用 Jar.label_at）。
local Jar = require("app.jar_view")
local Kit = require("app.kit")
local Cfg = require("app.config")

local M = {}

-- 素材里表盘的几何比例（相对图片宽高的 0~1 坐标）。
-- 数值按素材实际画面量取：表盘心略偏下（番茄顶部有柄和叶），
-- r 是刻度圈半径，只到刻度内侧而不是番茄外皮，避免盖掉刻度。
local DIAL = {
  cx = 0.503,
  cy = 0.536,
  r  = 0.263,   -- 刻度圆半径
}

-- 取图：拿不到就当没有（调用方会退回普通罐子）
local function image(ctx, key)
  local ok, img = pcall(function() return ctx.package:image(key) end)
  if not ok or not img then return nil end
  local w, h = img.width, img.height
  if not (type(w) == "number" and type(h) == "number" and w > 0 and h > 0) then return nil end
  return img
end

-- 把指针抹掉：在表盘中心盖一块纸色圆盘，半径只到刻度内侧，
-- 所以刻度和番茄本身都不会被盖住。
-- 半径必须取整：设备不接受浮点半径的圆，传浮点会直接不画（指针就会留在画面上）。
local function erase_hands(g, dial)
  local r = math.max(2, math.floor(dial.r * 0.80))
  g:circle(Kit.px(dial.cx), Kit.px(dial.cy), r, { fill = true, color = Cfg.PAPER })
end

-- 画指针：分针 = 本节进度，走完一节转满一圈；新一节 progress 回 0，指针回起点。
-- 只在有进度时画（空闲态没有「这一节」，指针停在 12 点，表示待开始）。
local function draw_hand(g, dial, progress)
  local p = progress or 0
  if p < 0 then p = 0 end
  if p > 1 then p = 1 end
  -- 12 点方向起、顺时针一圈：角度从 -90° 起转 p 圈
  local a = -math.pi / 2 + p * 2 * math.pi
  local len = math.floor(dial.r * 0.86)
  local tx = dial.cx + math.cos(a) * len
  local ty = dial.cy + math.sin(a) * len
  -- 墨水屏上细线会发虚，指针要比刻度粗，一眼能看清指向
  local lw = math.max(4, math.floor(dial.r * 0.11))
  -- 指针尾：反向一小段，像真表针
  local back = math.floor(dial.r * 0.14)
  local bx = dial.cx - math.cos(a) * back
  local by = dial.cy - math.sin(a) * back
  g:line(Kit.px(bx), Kit.px(by), Kit.px(tx), Kit.px(ty), { line_width = lw, color = Cfg.INK })
  -- 中心轴：实心小圆 + 一圈白，压住指针根
  local hub = math.max(3, math.floor(dial.r * 0.07))
  g:circle(Kit.px(dial.cx), Kit.px(dial.cy), hub, { fill = true, color = Cfg.INK })
  g:circle(Kit.px(dial.cx), Kit.px(dial.cy), math.max(1, hub // 2), { fill = true, color = Cfg.PAPER })
end

-- 番茄钟视图的版面：素材占满罐区可用空间（等比，不拉伸），下面是倒计时框。
-- 返回 { img, label }
function M.rects(ctx, L)
  local area = L.jar
  local img = image(ctx, "tomato_clock")
  local iw, ih = area.w, area.h
  -- 先给倒计时框留出位置：框高跟着图片高走，所以这里先估一个下限。
  local min_label = math.max(70, math.floor(area.h * 0.19))
  local gap = math.max(6, math.floor(area.h * 0.02))
  local box_h = math.max(60, area.h - min_label - gap)
  local side = math.min(area.w, box_h)
  if img and img.width > 0 and img.height > 0 then
    -- 等比：宽高取同一个比例，两轴同比例——绝不拉伸变形
    local sc = math.min(area.w / img.width, box_h / img.height)
    iw = math.max(1, math.floor(img.width * sc))
    ih = math.max(1, math.floor(img.height * sc))
  else
    iw, ih = side, side
  end
  local rect = {
    x = area.x + (area.w - iw) // 2,
    y = area.y,
    w = iw, h = ih,
  }
  -- 倒计时框：番茄钟下面正中，宽度略窄于图片，与罐上标签同样式
  local lw = math.min(math.floor(iw * 0.82), L.w - 2 * Cfg.S.md)
  local lh = math.max(70, math.floor(ih * 0.24))
  local lr = {
    x = rect.x + (iw - lw) // 2,
    y = rect.y + ih + gap,
    w = lw, h = lh,
  }
  -- 不越出罐区底部（罐区高度已经按一屏算过）
  local bottom = area.y + area.h
  if lr.y + lr.h > bottom then
    lr.h = math.max(60, bottom - lr.y)
  end
  return { img = rect, label = lr }
end

-- 画整屏番茄钟：素材 + 抹掉原指针 + 代码画的分针 + 倒计时框
function M.draw(ctx, g, L, o)
  local r = M.rects(ctx, L)
  local img = image(ctx, "tomato_clock")
  if not img then return false end
  g:image(img, Kit.px(r.img.x), Kit.px(r.img.y), { w = r.img.w, h = r.img.h })

  local dial = {
    cx = r.img.x + r.img.w * DIAL.cx,
    cy = r.img.y + r.img.h * DIAL.cy,
    r  = r.img.w * DIAL.r,
  }
  erase_hands(g, dial)
  draw_hand(g, dial, o.progress)

  Jar.label_at(ctx, g, r.label, o.sec, o.phase_text, o.stage)
  return true
end

-- 素材加载状态：区分「还没解码完」与「彻底加载失败」。
-- 为什么必须区分：
--   · 素材在包里、只是这一帧还没解好 → 要等它，先显示「正在加载中」，
--     解好后直接上真番茄钟（不能拿代码兜底顶一下，那会闪一个假表盘）；
--   · 反复重试仍取不到（素材丢失、包损坏）→ 这才算彻底失败，用代码兜底；
--   · 两种情况都绝不能退回玻璃罐——那会画出「罐里泡着一只番茄钟」。
local LOAD_GRACE_TRIES = 8     -- 宽限次数：8 × 250 ms ≈ 2 秒
local RETRY_MS = 250

local tries = 0
local retry_armed = false

-- 返回 "ready" / "loading" / "failed"
function M.load_state(ctx)
  if image(ctx, "tomato_clock") then
    tries = 0
    return "ready"
  end
  tries = tries + 1
  if tries <= LOAD_GRACE_TRIES then return "loading" end
  return "failed"
end

-- 排一次稍后重画：解码完成后这一帧就会换成真番茄钟。
-- 用模块级标记防重，否则每帧都会再排一个定时器，越堆越多。
function M.arm_retry(ctx)
  if retry_armed then return end
  retry_armed = true
  ctx:after(RETRY_MS, function(c)
    retry_armed = false
    c:invalidate()
  end)
end

-- 「正在加载中」：在番茄钟区域正中画一行提示，用界面同一套字体与居中方式。
-- 只画字、不取图，所以这一帧不会再去触发素材加载。
function M.loading(ctx, g, L)
  local a = L.jar
  local text = ctx.i18n:t("app.loading")
  local f = Kit.fit(ctx, text, 24, a.w - Cfg.S.md * 2)
  Kit.text(g, a.x + a.w // 2, a.y + a.h // 2, text,
    { font = f, align = "center", valign = "middle" })
end

-- 兜底：素材加载彻底失败时用代码画一只干的番茄钟——无外罐、无液体、无桌宠。
-- 为什么需要它：番茄钟分支以前取不到图就退回 Jar.scene，那会画出
-- “玻璃罐里泡着一只番茄钟”（占位图），首次使用看到的就是那个画面。
-- 这里只画：番茄轮廓 + 表盘刻度 + 代码指针 + 下方的倒计时框。
function M.fallback(ctx, g, L, o)
  o = o or {}
  local r = M.rects(ctx, L)
  local a = r.img
  local cx = Kit.px(a.x + a.w / 2)
  local cy = Kit.px(a.y + a.h / 2)
  local R = math.max(20, math.floor(math.min(a.w, a.h) / 2))
  -- 番茄轮廓：实心圆 + 一圈黑边（纸色底，纯黑白）
  g:circle(cx, cy, R, { fill = true, color = Cfg.PAPER })
  g:circle(cx, cy, R, { line_width = math.max(3, R // 22), color = Cfg.INK })
  -- 顶部小叶子：三片短斜线
  local lw2 = math.max(3, R // 18)
  for k = -1, 1 do
    g:line(cx + k * math.max(4, R // 6), cy - R,
      cx + k * math.max(8, R // 3), cy - R - math.max(8, R // 6),
      { line_width = lw2, color = Cfg.INK })
  end
  -- 表盘刻度：12 条短划
  local r2 = math.floor(R * 0.68)
  local tick = math.max(3, math.floor(R * 0.07))
  for k = 0, 11 do
    local ang = -math.pi / 2 + k * math.pi / 6
    local c, s = math.cos(ang), math.sin(ang)
    g:line(Kit.px(cx + c * r2), Kit.px(cy + s * r2),
      Kit.px(cx + c * (r2 - tick * 2)), Kit.px(cy + s * (r2 - tick * 2)),
      { line_width = math.max(2, tick // 2), color = Cfg.INK })
  end
  -- 指针（复用与正式版同一套画法，跟着倒计时转）
  draw_hand(g, { cx = cx, cy = cy, r = r2 }, o.progress)
  if r.label then
    Jar.label_at(ctx, g, r.label, o.sec, o.phase_text, o.stage)
  end
  return true
end

return M