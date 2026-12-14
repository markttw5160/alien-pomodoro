-- 绘图小工具：任意字号、统一页头、面板、按钮、进度条、金币图案、按键提示。
local Cfg = require("app.config")

local M = {}
local INK, PAPER = Cfg.INK, Cfg.PAPER
local S = Cfg.S

-- 坐标一律取整：设备画布不保证接受浮点坐标。
local function px(v) return math.floor(v + 0.5) end
M.px = px

-- 取图：拿不到或尺寸异常都当没有，绝不让算缩放出无穷大。
-- 缓存用弱引用：宿主自己的解码缓存有上限（约 512 KB），
-- 如果这里再强引用每一个取过的素材，浏览图鉴一圈就会把所有卡图的像素留着不放，
-- 最终把运存撑爆。弱引用让宿主照常回收，下次绘制时重新取同一个对象。
local IMG_CACHE = setmetatable({}, { __mode = "v" })

-- 解码缓存紧张时不再往脚本侧额外持有一份。
-- 卡图是 480×480 的 4 阶图，单张解码后约 115 KB；宿主上限只有 512 KB，
-- 也就是同时只能留四五张。结果页十连要画十张缩略图 + 一张大图，
-- 如果在脚本里也强引用，就容易把运存顶满（真机表现是闪退）。
local function cache_pressure(ctx)
  if not ctx.package.cache_stats then return false end
  local ok, st = pcall(function() return ctx.package:cache_stats() end)
  if not ok or type(st) ~= "table" then return false end
  local limit = tonumber(st.limit) or 0
  local bytes = tonumber(st.bytes) or 0
  -- 用到八成以上就认为是紧张，此时只交给宿主自己管，脚本不另存
  return limit > 0 and bytes >= limit * 0.8
end

function M.image(ctx, key)
  local hit = IMG_CACHE[key]
  if hit then return hit end
  local ok, img = pcall(function() return ctx.package:image(key) end)
  if not ok or not img then return nil end
  local w, h = img.width, img.height
  if not (type(w) == "number" and type(h) == "number" and w == w and h == h and w > 0 and h > 0) then
    return nil
  end
  -- 缓存宽松时才记下来；紧张时直接用，不再加一份强引用
  if not cache_pressure(ctx) then IMG_CACHE[key] = img end
  return img
end

-- 调试用：当前解码缓存占用（宿主不提供时返回 nil）。
function M.image_stats(ctx)
  local ok, st = pcall(function() return ctx.package:cache_stats() end)
  if ok then return st end
  return nil
end

-- 任意字号（8–96）：用用户选的字体；没有可用 TTF 时退回系统字体。
-- 真机上每开一个新字号都要读一次字体文件，而首页/导航每帧要取好几个字号。
-- 按 ctx + 字号 + 样本字符缓存字体对象，同一帧内重复取只算一次，按钮反馈不再被字体加载拖慢。
local FONT_CACHE = setmetatable({}, { __mode = "k" })

function M.font(ctx, px, sample)
  local per = FONT_CACHE[ctx]
  if not per then
    per = {}
    FONT_CACHE[ctx] = per
  end
  local key = sample and (px .. "|" .. sample) or px
  local hit = per[key]
  if hit then return hit end
  local f = ctx.fonts.size and ctx.fonts:size(px, sample)
  if not (f and f.px) then
    f = px >= 28 and ctx.fonts.large or ctx.fonts.medium
  end
  per[key] = f
  return f
end

-- on_load 里先打开要用的字号：真机上每开一个新字号都要读一次字体文件。
function M.preload(ctx)
  for _, px in ipairs(Cfg.FONT_SIZES) do M.font(ctx, px) end
end

-- 一行放不下就沿阶梯降字号。
local STEPS = { 30, 26, 24, 22, 20, 18, 16, 14, 12 }

function M.fit(ctx, text, px, max_w)
  local f = M.font(ctx, px)
  if not f.px then return f end
  if f:measure(text) <= max_w then return f end
  for _, size in ipairs(STEPS) do
    if size < px then
      f = M.font(ctx, size)
      if f:measure(text) <= max_w then return f end
    end
  end
  return f
end

-- 竖排中线：把文字画在给定中线位置。
function M.text(g, x, y, text, opts)
  opts = opts or {}
  opts.valign = "middle"
  g:text(x, y, text, opts)
end

-- 正文下界：没有触摸的机型底部要留按键提示栏；
-- 触摸机型底部留 8px 边距 + 品牌水印带（水印画在右下角，不压内容）。
function M.bottom(ctx)
  local bottom = ctx.screen.height - ctx.screen.occlusion.bottom
  if ctx.input.pointer then
    return math.min(bottom - S.sm, ctx.screen.height - 28)
  end
  return math.min(bottom, ctx.screen.height - Cfg.HINT_BAR)
end

function M.hit(r, x, y)
  return x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h
end

-- 时钟文字：全应用只留这一处换算与格式化，主页顶栏与锁屏都调它。
-- 为什么不用 now.hour / now.minute 直接拼：
--   now 是“本次回调开始时的快照”，而且时、分是快照里早就算好的字段；
--   锁屏是另一个会话（定时唤醒后只画一帧），它拿到的那份快照可能对应
--   宿主预期的唤醒时刻，而不是真正上屏的那一秒，于是显示会比真实时间快几分钟。
--   local_sec 是系统算本地日期、本地整分唤醒用的同一个值（state.date_key
--   和入口的整分对齐都靠它），由它换算出的时、分与系统本地时间一致。
-- 因此只要 local_sec 可用就以它为准；它缺失时才退回 hour/minute。
function M.clock_label(now)
  if not (now and now.valid) then return nil end
  local h, m = now.hour, now.minute
  -- local_sec 是本地时刻秒数，系统算本地日期（state.date_key）和整分唤醒
  -- （index 的 arm_clock）都用它，所以由它换算的时刻与系统本地时间一致。
  if type(now.local_sec) == "number" then
    local tod = now.local_sec % 86400
    if tod < 0 then tod = tod + 86400 end
    h, m = tod // 3600, (tod % 3600) // 60
  end
  if type(h) ~= "number" or type(m) ~= "number" then return nil end
  local hh = now.hour12 and ((h + 11) % 12 + 1) or h
  return string.format("%d:%02d", hh, m)
end

-- 页面边距与内容区，所有页面共用。
-- top：原来只加 S.sm（8 px），标题和返回键看上去贴着屏幕上沿。
-- 所有页面都靠这一处取顶边，这里统一加到 20 px，各页顶部就一起有了呼吸感；
-- 底边不变（底部已有水印带和导航占位），左右仍是 S.margin。
function M.frame(ctx)
  local o = ctx.screen.occlusion
  local left = o.left + S.margin
  local right = ctx.screen.width - o.right - S.margin
  return {
    left = left, right = right,
    top = o.top + 20, bottom = M.bottom(ctx),
    w = right - left,
    cx = (left + right) // 2,
  }
end

-- 统一页头：左边标题，右边可选小字。返回页头下方 y。
function M.header(ctx, g, L, title, sub)
  local tf = M.font(ctx, 30)
  local y = L.top + tf.line_height // 2 + 2
  M.text(g, L.left, y, title, { font = tf })
  if sub and sub ~= "" then
    local sf = M.font(ctx, 16)
    M.text(g, L.right, L.top + 14 + sf.line_height // 2, sub, { font = sf, align = "right" })
  end
  -- 页头下方：双线分隔，像图鉴的印刷标尺
  local line_y = L.top + tf.line_height + 10
  M.rule(g, L.left, line_y, L.w)
  return line_y + S.md + 2
end

-- 统一的圆角面板（卡片外框）。
function M.panel(g, r, opts)
  opts = opts or {}
  if opts.filled then
    g:rect(r.x, r.y, r.w, r.h, { fill = true, radius = opts.radius or S.radius })
  else
    g:rect(r.x, r.y, r.w, r.h, {
      radius = opts.radius or S.radius,
      line_width = opts.line_width or S.line,
    })
  end
end

-- ---------- 标本馆视觉语言：以下四个原语全应用共用，保证风格统一 ----------

-- 双线分隔：2px 粗线 + 1px 细线，页头与小节之间用它，比单线更像印刷图鉴。
function M.rule(g, x, y, w)
  g:rect(x, y, w, 2, { fill = true })
  if w > 8 then g:rect(x + 4, y + 4, w - 8, 1, { fill = true }) end
end

-- 标本卡片框：外框 + 内衬细框（双层），作为卡片/标本格/柜格的统一外框。
-- opts.focused 时外套一圈加粗；opts.inner = false 时只画单框。
function M.specimen_box(g, r, opts)
  opts = opts or {}
  local lw = opts.line_width or S.line
  g:rect(r.x, r.y, r.w, r.h, { radius = S.radius, line_width = lw })
  if opts.inner ~= false and r.w > 44 and r.h > 44 then
    g:rect(r.x + 4, r.y + 4, r.w - 8, r.h - 8,
      { radius = math.max(2, S.radius - 3), line_width = 1 })
  end
  if opts.focused then
    g:rect(r.x - 4, r.y - 4, r.w + 8, r.h + 8,
      { radius = S.radius + 3, line_width = S.line_bold })
  end
end

-- 小节标头：一段粗短横线 + 小标题，用作「今日」「皮肤」「战绩」这类分组标题。
function M.section(g, x, y, text, f)
  g:rect(x, y - 2, 13, 4, { fill = true })
  M.text(g, x + 19, y, text, { font = f })
  return x + 19 + f:measure(text)
end

-- 胶囊（页签 / 筛选）：选中反白、未选描边，全应用同一种形状。
function M.pill(g, r, label, active, opts)
  opts = opts or {}
  local radius = opts.radius or (r.h // 2)
  if active then
    g:rect(r.x, r.y, r.w, r.h, { fill = true, radius = radius })
    M.text(g, r.x + r.w // 2, r.y + r.h // 2, label,
      { font = opts.font, align = "center", color = PAPER })
  else
    g:rect(r.x, r.y, r.w, r.h, { radius = radius, line_width = opts.line_width or S.line })
    M.text(g, r.x + r.w // 2, r.y + r.h // 2, label,
      { font = opts.font, align = "center" })
  end
end

-- 统一尺寸常量：页面主要按钮高度与间距，各页都从这里取。
M.BTN_H = 52
M.BTN_H_SM = 40
M.GAP = 10

-- 金币图案：全应用统一一种样式（外圈 + 内环 + 中心菱形），尺寸只从 COIN_D 取。
M.COIN_D = 26

function M.coin(g, cx, cy, d, color)
  local c = color or INK
  d = d or M.COIN_D
  local R = d // 2
  g:circle(cx, cy, R, { line_width = math.max(2, R // 4), color = c })
  g:circle(cx, cy, R - math.max(3, R // 5), { line_width = 1, color = c })
  local a = R * 3 // 5
  local b = R * 2 // 5
  g:polygon({ cx, cy - a, cx + b, cy, cx, cy + a, cx - b, cy }, { fill = true, color = c })
end

-- 金币面板：左边一枚金币图案，右边数字。不画下方的说明小字。
function M.coin_box(g, r, value, font)
  g:rect(r.x, r.y, r.w, r.h, { radius = S.radius, line_width = S.line })
  local d = math.min(M.COIN_D, r.h - 12)
  M.coin(g, r.x + 8 + d // 2, r.y + r.h // 2, d)
  local tx = r.x + 8 + d + 8
  M.text(g, tx + (r.w - (tx - r.x) - 8) // 2, r.y + r.h // 2, tostring(value),
    { font = font, align = "center", tabular = true })
  return d
end

-- 金币金额显示：四舍五入到整数，负数不出；无限（开发模式）显示 ∞
function M.money(v)
  if v == math.huge then return "∞" end
  local n = math.floor((v or 0) + 0.5)
  if n < 0 then n = 0 end
  return tostring(n)
end

-- 进度条：轨道 + 已走过部分 + 右侧分数。
function M.progress(g, r, ratio, label, font)
  local h = S.sm
  local bar_y = r.y + (r.h - h) // 2
  local bar_w = r.w - (label and (font:measure(label) + S.md) or 0)
  g:rect(r.x, bar_y, bar_w, h, { radius = h // 2, line_width = 1 })
  local fw = math.floor(bar_w * math.max(0, math.min(1, ratio)))
  if fw > 2 then g:rect(r.x, bar_y, fw, h, { fill = true, radius = h // 2 }) end
  if label then
    M.text(g, r.x + r.w, r.y + r.h // 2, label, { font = font, align = "right" })
  end
end

-- 统一的返回按钮：描边圆角方框 + 一支左向箭头。
-- 全应用所有「回上一页」都用它，页面里不再写「返回」两个字。
function M.back_arrow(g, r, opts)
  opts = opts or {}
  g:rect(r.x, r.y, r.w, r.h, { radius = S.radius, line_width = S.line })
  if opts.focused then
    g:rect(r.x - 4, r.y - 4, r.w + 8, r.h + 8,
      { radius = S.radius + 3, line_width = S.line_bold })
  end
  local cx, cy = r.x + r.w // 2, r.y + r.h // 2
  local arm = math.max(6, math.min(r.w, r.h) // 4)
  local wing = math.max(4, arm * 3 // 4)
  g:line(px(cx - arm), px(cy), px(cx + arm), px(cy), { line_width = S.line })
  g:line(px(cx - arm), px(cy), px(cx - arm + wing), px(cy - wing), { line_width = S.line })
  g:line(px(cx - arm), px(cy), px(cx - arm + wing), px(cy + wing), { line_width = S.line })
end

-- 自绘按钮。filled 黑底白字；focused 外套一圈；enabled=false 只画浅框。
function M.button(g, r, label, opts)
  opts = opts or {}
  local filled = opts.filled
  local enabled = opts.enabled ~= false
  if filled and enabled then
    g:rect(r.x, r.y, r.w, r.h, { fill = true, radius = S.radius })
  else
    g:rect(r.x, r.y, r.w, r.h, {
      radius = S.radius,
      line_width = opts.focused and S.line_bold or S.line,
    })
  end
  if opts.focused then
    g:rect(r.x - 4, r.y - 4, r.w + 8, r.h + 8,
      { radius = S.radius + 3, line_width = S.line_bold })
  end
  local color = (filled and enabled) and PAPER or INK
  if opts.font then
    M.text(g, r.x + r.w // 2, r.y + r.h // 2, label,
      { font = opts.font, color = color, align = "center" })
  end
end

-- 稀有度外框：等级越高框越重，SSR/NBR 加一道内框。
function M.card_frame(g, r, rarity, focused)
  local rank = Cfg.RANK[rarity] or 1
  local lw = rank >= 3 and S.line_bold or S.line
  g:rect(r.x, r.y, r.w, r.h, { radius = S.radius, line_width = lw })
  if rank >= 3 then
    g:rect(r.x + 5, r.y + 5, r.w - 10, r.h - 10, { radius = S.radius - 2, line_width = 1 })
  end
  if focused then
    g:rect(r.x - 4, r.y - 4, r.w + 8, r.h + 8, { radius = S.radius + 3, line_width = 1 })
  end
end

-- 卡片等级刻度：用 1–4 枚小菱形表示，小格子里也看得清。
function M.rank_dots(g, cx, cy, rank, color)
  local d = 5
  local step = 9
  local x0 = cx - ((rank - 1) * step) // 2
  for i = 1, rank do
    local x = x0 + (i - 1) * step
    g:polygon({ x, cy - d // 2, x + d // 2, cy, x, cy + d // 2, x - d // 2, cy },
      { fill = true, color = color or INK })
  end
end

-- 稀有度徽章：NBR/SSR 反白，SR/R 描边。
-- dark=true 时（画在深色/黑底上）R/SR 也改成黑底白字，保证读得清。
function M.rarity_badge(g, x, y, rarity, font, dark)
  local w = font:measure(rarity) + S.md
  local h = font.line_height + S.xs
  local filled = rarity == "NBR" or rarity == "SSR" or dark
  if filled then
    g:rect(x, y, w, h, { fill = true, radius = S.xs })
  else
    g:rect(x, y, w, h, { radius = S.xs, line_width = S.line })
  end
  M.text(g, x + w // 2, y + h // 2, rarity, {
    font = font, align = "center", color = filled and PAPER or INK,
  })
  return w, h
end

-- 一条横向小标签（用于「新」「连击」等提示），反白。
function M.tag(g, x, y, text, font)
  local w = font:measure(text) + S.md
  local h = font.line_height + S.xs
  g:rect(x, y, w, h, { fill = true, radius = S.xs })
  M.text(g, x + w // 2, y + h // 2, text, { font = font, align = "center", color = PAPER })
  return w, h
end

-- 品牌水印：右下角，固定显示、不可关闭。全 App 统一用代码画的小字，不用素材。
function M.watermark(ctx, g)
  local h = ctx.screen.height
  local y = ctx.input.pointer and (h - 14) or (h - Cfg.HINT_BAR - 8)
  local f = M.font(ctx, 12)
  M.text(g, ctx.screen.width - S.margin, y, ctx.i18n:t("settings.watermark"),
    { font = f, align = "right" })
end

-- 按键提示栏：两个贴底页签 + 左右侧键，只画这台设备有的键。
local function key_tab(g, x, screen_h, f, a, b)
  local y, w, h = screen_h - 42, 184, 42
  g:rect(x, y, w, h, { radius = 8, line_width = 2 })
  g:rect(x, screen_h - 8, w, 8, { fill = true, color = PAPER })
  g:rect(x, screen_h - 10, 2, 10, { fill = true })
  g:rect(x + w - 2, screen_h - 10, 2, 10, { fill = true })
  g:rect(x + 91, y + 12, 1, 18, { fill = true })
  g:text(x + 46, y + 21, a, { font = f, align = "center", valign = "middle" })
  g:text(x + 138, y + 21, b, { font = f, align = "center", valign = "middle" })
end

local function edge_hint(g, x, text, f)
  g:text_box(x, 175, 24, 140, text, {
    font = f, align = "center", valign = "middle", wrap = "char", overflow = "visible",
  })
end

function M.key_hints(ctx, g)
  if ctx.input.pointer then return end
  local k = ctx.input.keys
  local tt = function(key) return ctx.i18n:t("keys." .. key) end
  local f = M.font(ctx, 20)
  local w, h = ctx.screen.width, ctx.screen.height
  key_tab(g, 40, h, f, k.back and tt("back") or "", k.ok and tt("ok") or "")
  if k.left or k.right then
    key_tab(g, w - 224, h, f, k.left and tt("left") or "", k.right and tt("right") or "")
  end
  if k.up then edge_hint(g, 0, tt("up"), f) end
  if k.down then edge_hint(g, w - 24, tt("down"), f) end
end

return M
