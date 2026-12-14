-- 锁屏：简化版主页 —— 罐子里养着桌宠（营养液按专注进度），下面是今日标本（卡图 + 简介）。
-- 锁屏是独立会话：每次只画一帧，字体在 on_load 里一次性打开。
local Game = require("app.game")
local Timer = require("app.timer")
local Cfg = require("app.config")
local Cards = require("app.cards")

local Kit = require("app.kit")

local F   -- 本会话用到的字体，on_load 里建好

-- 任意字号（8–96）：用用户选的字体；没有可用的 TTF 时退回系统字体
local function font_px(ctx, px, sample)
  local f = ctx.fonts.size and ctx.fonts:size(px, sample)
  if f and f.px then return f end
  return px >= 28 and ctx.fonts.large or ctx.fonts.medium
end

local function coin(g, cx, cy, d)
  -- 与全应用同一个金币图案（外圈 + 内环 + 中心菱形），尺寸统一
  Kit.coin(g, cx, cy, d or Kit.COIN_D)
end

-- 小菱形装饰（今日标本的标头用）
local function diamond(g, cx, cy, r, fill)
  g:polygon({ cx, cy - r, cx + r, cy, cx, cy + r, cx - r, cy }, { fill = fill and true or false })
end

-- 按字折行：中文没有空格，不能交给按词断行；按行宽实测逐字排。
local function wrap_lines(text, f, max_w, max_lines)
  local out, cur = {}, ""
  local px = f.px or 15
  local function width(s)
    if f.px and f.measure then return f:measure(s) end
    return #s * px * 0.95
  end
  for _, cp in utf8.codes(text) do
    local ch = utf8.char(cp)
    if ch == "\n" then
      out[#out + 1] = cur
      cur = ""
    else
      local trial = cur .. ch
      if #cur > 0 and width(trial) > max_w then
        out[#out + 1] = cur
        cur = ch
      else
        cur = trial
      end
    end
    if #out >= max_lines then break end
  end
  if #out < max_lines and #cur > 0 then out[#out + 1] = cur end
  return out
end

-- 营养液：罐内液面以下铺 45° 斜排线，液面是一条平滑波浪曲线（与主页罐子同一形状，不画直线）
local function draw_liquid(g, il, ir, it, ib, surface_y, ink)
  if surface_y >= ib then return end
  local hgt = ib - surface_y
  local step = 11
  local x0 = il - hgt
  while x0 < ir do
    local xs = math.max(il, x0)
    local xe = math.min(ir, x0 + hgt)
    if xe > xs then
      g:line(xs, surface_y + (xs - x0), xe, surface_y + (xe - x0), { line_width = 1, color = ink })
    end
    x0 = x0 + step
  end
  -- 液面：平滑波浪曲线（幅度不超出罐内上下边）
  local amp = math.min(5, math.max(1, surface_y - it), math.max(1, ib - surface_y))
  local pts = {}
  local x = il
  while x <= ir do
    pts[#pts + 1] = Kit.px(x)
    pts[#pts + 1] = Kit.px(surface_y + math.sin((x - il) / 90 * 2 * math.pi) * amp)
    x = x + 8
  end
  if #pts >= 4 then
    g:polyline(pts, { line_width = 3, color = ink })
  end
end

-- 简化版罐子：黑盖、圆角罐身；罐里是桌宠原图 + 营养液。
local function draw_jar(ctx, g, x, y, w, h, pet_id, level, stage, ink, paper)
  local r = Cfg.S.radius_lg
  local cap_w, cap_h = math.floor(w * 0.34), 14
  g:rect(x + (w - cap_w) // 2, y - cap_h, cap_w, cap_h, { fill = true, color = ink, radius = 4 })
  g:rect(x + (w - cap_w) // 2 - 4, y - 4, cap_w + 8, 8, { fill = true, color = ink, radius = 3 })

  -- 罐内：纸色底 + 粗轮廓
  g:rect(x, y, w, h, { fill = true, color = paper, radius = r })

  local pad = 10
  local il, ir = x + pad, x + w - pad
  local it, ib = y + pad, y + h - pad
  local iw, ih = ir - il, ib - it

  -- 桌宠原图：占罐内宽度的八成，脚踩罐底，一眼能看见
  if pet_id then
    local img = ctx.package:image(pet_id)  -- 锁屏是独立单帧会话，直接取图即可
    if img and iw > 12 and ih > 12 then
      local factor = ({ 1, 1.12, 1.24 })[math.max(1, math.min(3, stage or 1))]
      local target_w = math.min(iw * 0.80 * factor, iw)
      local sc = math.min(target_w / img.width, (ih * 0.96) / img.height)
      local dw, dh = math.floor(img.width * sc), math.floor(img.height * sc)
      g:image(img, il + (iw - dw) // 2, ib - dh, { w = dw, h = dh })
    end
  end

  -- 营养液：液面高度跟专注进度走（底部留一层，罐子不会看着空）
  local p = math.max(0, math.min(1, level or 0))
  local surface_y = ib - math.floor(ih * p)
  draw_liquid(g, il, ir, it, ib, surface_y, ink)

  -- 罐身线稿最后压一层，保证轮廓不被液体盖断
  g:rect(x, y, w, h, { radius = r, line_width = Cfg.S.line_bold, color = ink })
end

function on_load(ctx)
  Cards.load(ctx)   -- 锁屏是独立会话，卡表也要先载入，否则「今日标本」拿不到名字与简介
  Game.init(ctx)
  -- 字体一次建好，绘制时不再新开字号
  F = {
    time = font_px(ctx, 46, "0123456789:"),
    phase = font_px(ctx, 22),
    label = font_px(ctx, 16),
    name = font_px(ctx, 24),
    body = font_px(ctx, 15),
    meta = font_px(ctx, 17),
    tiny = font_px(ctx, 13),
  }
end

function on_draw(ctx, g)
  g:clear(Cfg.PAPER)
  Game.refresh_today(ctx)
  local ink, paper = Cfg.INK, Cfg.PAPER
  local w, h = ctx.screen.width, ctx.screen.height
  local o = ctx.screen.occlusion
  local x1, x2 = o.left + 16, w - o.right - 16
  local top, bottom = o.top, h - o.bottom
  local cx = (x1 + x2) // 2
  local now = ctx.clock:now()

  -- 顶部时间：与主页顶栏用同一个格式化函数（Kit.clock_label），
  -- 两边读的都是 ctx.clock:now() 的同一份快照，不会再出现差几分钟。
  local time_y = top + 46
  local label = Kit.clock_label(now)
  if label then
    g:text(cx, time_y, label,
      { font = F.time, align = "center", valign = "middle", color = ink })
  end

  -- 阶段与剩余：暂停时文案要说“已暂停”，不能还写“专注中”
  local phase = Timer.phase(ctx)
  local rest = Timer.remaining(ctx)
  local is_paused = Timer.paused(ctx)
  local line
  if (phase == "focus" or phase == "short" or phase == "long") and rest then
    local key
    if phase == "focus" then
      key = is_paused and "lock.focus_paused" or "lock.focus"
    else
      key = is_paused and "lock.rest_paused" or "lock.rest"
    end
    line = ctx.i18n:t(key, { n = math.max(1, math.ceil(rest / 60)) })
  else
    line = ctx.i18n:t("lock.idle")
  end
  local phase_y = time_y + 44
  g:text(cx, phase_y, line, { font = F.phase, align = "center", valign = "middle", color = ink })

  -- 底栏位置先算好，罐子和标本块用剩下的空间
  local foot_y = bottom - 56
  local date_y = bottom - 24
  local spec_h = 236          -- 今日标本块：标头 + 卡图 + 名字 + 三行简介
  local jar_y = phase_y + 30
  local jar_w = math.min(math.floor((x2 - x1) * 0.56), 240)
  local jar_h = math.floor(jar_w * 1.3)
  local room = (foot_y - 22) - jar_y - spec_h
  if jar_h > room then
    jar_h = math.max(140, room)
    jar_w = math.floor(jar_h / 1.3)
  end
  local jx = cx - jar_w // 2

  -- 营养液液面 = 专注进度（未开始时留 15% 的一层）
  local p = 0
  if phase == "focus" or phase == "short" or phase == "long" then
    local total = Timer.total_sec(ctx)
    local left = rest or total
    if total > 0 then p = 1 - left / total end
    p = math.max(0, math.min(1, p))
  end
  local level = 0.15 + 0.85 * p

  local pet = Game.pet(ctx) or "sr01"
  local stage = Game.pet_stage(ctx, pet)
  draw_jar(ctx, g, jx, jar_y, jar_w, jar_h, pet, level, stage, ink, paper)

  -- 今日标本：小菱形标头 + 卡图 + 名字 + 简介
  local spec = Game.daily_specimen(ctx)
  local sy = jar_y + jar_h + 18
  diamond(g, cx - 42, sy, 5, true)
  g:text(cx - 30, sy, ctx.i18n:t("lock.specimen"),
    { font = F.label, valign = "middle", color = ink })

  if spec then
    -- 卡图（已拥有的那张标本的原图，绝不重画）
    local img = ctx.package:image(spec.id)
    if img then
      local side = 96
      local ix = cx - side // 2
      local iy = sy + 20
      g:rect(ix - 3, iy - 3, side + 6, side + 6, { line_width = 2, color = ink })
      local sc = math.min(side / img.width, side / img.height)
      local dw, dh = math.floor(img.width * sc), math.floor(img.height * sc)
      g:image(img, ix + (side - dw) // 2, iy + (side - dh) // 2, { w = dw, h = dh })
      sy = iy + side + 22
    end
    -- 名字
    g:text(cx, sy, spec.name, { font = F.name, align = "center", valign = "middle", color = ink })
    sy = sy + 26

    -- 简介：按字折行，最多三行，左右留边距
    local desc = spec.desc or ""
    if desc ~= "" then
      local max_w = (x2 - x1) - 32
      for _, s in ipairs(wrap_lines(desc, F.body, max_w, 3)) do
        g:text(cx, sy, s, { font = F.body, align = "center", valign = "middle", color = ink })
        sy = sy + 20
      end
    end
  else
    g:text(cx, sy + 26, ctx.i18n:t("lock.no_specimen"),
      { font = F.meta, align = "center", valign = "middle", color = ink })
  end

  -- 今日番茄数 + 金币余额（与主页同一个格式化函数，四舍五入方式保持一致）
  local focus_n = Game.today_focus(ctx)
  local coins = Game.today_coins(ctx)
  local ntext = ctx.i18n:t("lock.today_pomos", { n = focus_n })
  local nw = F.meta.px and F.meta:measure(ntext) or (#ntext * 17)
  local ctext = Game.infinite_coins(ctx) and "∞" or Kit.money(coins)
  local cw = F.meta.px and F.meta:measure(ctext) or (#ctext * 17)
  local cd = Kit.COIN_D
  local total_w = nw + 12 + cd + 6 + cw
  local start_x = cx - total_w // 2
  g:text(start_x, foot_y, ntext, { font = F.meta, valign = "middle", color = ink })
  coin(g, start_x + nw + 12 + cd // 2, foot_y, cd)
  g:text(start_x + nw + 12 + cd + 6, foot_y, ctext,
    { font = F.meta, valign = "middle", color = ink, tabular = true })

  -- 日期
  if now and now.valid then
    local date = ctx.i18n:t("lock.date", {
      month = now.month, month_name = ctx.i18n:t("month." .. now.month),
      day = now.day, weekday = ctx.i18n:t("weekday." .. now.weekday),
    })
    g:text(cx, date_y, date, { font = F.meta, align = "center", valign = "middle", color = ink })
  end

  -- 品牌水印（右下角，不遮挡日期与进度）
  g:text(w - o.right - 16, date_y, ctx.i18n:t("settings.watermark"),
    { font = F.tiny, align = "right", valign = "middle", color = ink })
end
