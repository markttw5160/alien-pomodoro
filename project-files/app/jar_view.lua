-- 罐子与桌宠的绘制：圆角长方罐身 + 顶部小黑条盖（全部用代码画）、桌宠原图、
-- 营养液（浅灰底 + 波浪水纹 + 气泡）、液面波浪线、倒计时白标签、罐子皮肤。
-- 主页只负责排版与事件，绘制细节都在这里。
local Game = require("app.game")
local Kit = require("app.kit")
local Cfg = require("app.config")
local Pet = require("app.pet")

local M = {}

-- ---------- 取图：拿不到或尺寸异常都当没有，绝不让算缩放出无穷大 ----------
local function valid_num(v)
  return type(v) == "number" and v == v and v > 0 and v < 1e6
end

function M.image(ctx, key)
  local ok, img = pcall(function() return ctx.package:image(key) end)
  if not ok or not img then return nil end
  if not (valid_num(img.width) and valid_num(img.height)) then return nil end
  return img
end

-- 按容器等比缩放，返回 draw_w, draw_h, off_x, off_y；异常返回 nil。
function M.fit_into(img, box_x, box_y, box_w, box_h)
  if not img or not valid_num(box_w) or not valid_num(box_h) then return nil end
  local sc = math.min(box_w / img.width, box_h / img.height)
  if not valid_num(sc) then return nil end
  local dw = math.floor(img.width * sc)
  local dh = math.floor(img.height * sc)
  if dw < 1 or dh < 1 then return nil end
  if dw > box_w then dw = math.floor(box_w) end
  if dh > box_h then dh = math.floor(box_h) end
  return dw, dh, math.floor(box_x + (box_w - dw) / 2), math.floor(box_y + (box_h - dh) / 2)
end

-- ---------- 罐体几何 ----------
-- j = { x, y, w, h }：最上面 cap_h 是顶部小黑条盖，下面是圆角长方罐身。
-- 返回几何表：cap_h / body / radius / inner / ir
function M.geom(j)
  -- 圆角长方罐身：顶部一小条黑盖，下面是圆角矩形罐身，没有台座、没有圆顶盖。
  local cap_h = math.max(14, math.floor(j.h * 0.055))
  local gap = 2
  local body = {
    x = j.x, y = j.y + cap_h + gap,
    w = j.w, h = math.max(40, j.y + j.h - (j.y + cap_h + gap)),
  }
  local radius = math.max(16, math.floor(j.w * 0.075))
  local inset = math.max(10, math.floor(j.w * 0.03))
  local inner = {
    x = body.x + inset,
    y = body.y + inset,
    w = body.w - inset * 2,
    h = body.h - inset * 2,
  }
  -- 兼容旧字段：base/plate 都置 nil，避免旧代码误用
  return {
    cap_h = cap_h, body = body, radius = radius,
    inner = inner, ir = math.max(6, radius - inset),
    base = nil, plate = nil,
  }
end

-- 罐内可用区（桌宠画在这里面）
function M.box(j)
  return M.geom(j).inner
end

-- 罐内圆角矩形在某一高度上的可用横范围（斜排线靠它裁进罐身里）
local function span_at(inner, r, y)
  local x0, x1 = inner.x, inner.x + inner.w
  local dy = nil
  if y < inner.y + r then
    dy = (inner.y + r) - y
  elseif y > inner.y + inner.h - r then
    dy = y - (inner.y + inner.h - r)
  end
  if dy then
    if dy > r then dy = r end
    local cut = r - math.sqrt(math.max(0, r * r - dy * dy))
    x0 = x0 + cut
    x1 = x1 - cut
  end
  return x0, x1
end

-- 倒计时白标签：贴在罐身下部居中，宽度不超罐内壁。
-- 高度要同时装下“倒计时大字 + 下面一行状态文字（专注中/专注/休息等）”，
-- 所以按“一行状态文字 + 大字”的合计高度算，不再用只装得下大字的旧值，
-- 否则状态文字会被框底边切掉一半。
function M.label_rect(j)
  local g0 = M.geom(j)
  local inner = g0.inner
  local lw = math.min(math.floor(j.w * 0.70), inner.w - 16)
  -- 70 设计像素 ≈ 一行小字 + 大字，再随罐高微调
  local lh = math.max(70, math.floor(j.h * 0.22))
  -- 太高就不合理：不超过罐内高的 42%
  lh = math.min(lh, math.floor(inner.h * 0.42))
  return {
    x = j.x + (j.w - lw) // 2,
    y = inner.y + inner.h - lh - math.max(6, math.floor(j.h * 0.014)),
    w = lw, h = lh,
  }
end

-- ---------- 罐身（含皮肤）+ 顶部小黑条盖 ----------
-- glass 玻璃 / clay 陶罐 / night 夜罐（黑底，桌宠与液体反白）/ snow 雪罐
function M.shell(ctx, g, L, skin)
  local j = L.jar
  local geo = M.geom(j)
  local body, radius, inner = geo.body, geo.radius, geo.inner
  local cap_h = geo.cap_h
  local gap = 4
  local night = (skin == "night")
  local paper_c = night and Cfg.INK or Cfg.PAPER
  local ink_c = night and Cfg.PAPER or Cfg.INK

  -- 罐身：先底色再描边（线条干净、粗一点）
  g:rect(body.x, body.y, body.w, body.h,
    { fill = true, color = paper_c, radius = radius })
  g:rect(body.x, body.y, body.w, body.h, { radius = radius, line_width = 4, color = ink_c })

  if skin == "clay" then
    -- 陶罐：罐身中段三道拉坯旋纹
    for k = 1, 3 do
      local y = body.y + math.floor(body.h * (0.28 + 0.18 * k))
      local x0, x1 = inner.x + 6, inner.x + inner.w - 6
      local pts = {}
      local x = x0
      while x <= x1 do
        pts[#pts + 1] = Kit.px(x)
        pts[#pts + 1] = Kit.px(y + math.sin((x - x0) / 46) * 2)
        x = x + 6
      end
      if #pts >= 4 then g:polyline(pts, { line_width = 1, color = ink_c }) end
    end
  elseif skin == "snow" then
    -- 雪罐：罐内上半部落几片雪花（位置固定，静态）
    local seeds = {
      { 0.20, 0.16 }, { 0.62, 0.10 }, { 0.84, 0.24 }, { 0.36, 0.30 },
      { 0.72, 0.36 }, { 0.14, 0.42 }, { 0.52, 0.44 }, { 0.88, 0.48 },
    }
    for _, s in ipairs(seeds) do
      local cx = inner.x + inner.w * s[1]
      local cy = inner.y + inner.h * s[2]
      local r = 6
      for k = 0, 2 do
        local a = k * math.pi / 3
        local dx, dy = math.cos(a) * r, math.sin(a) * r
        g:line(Kit.px(cx - dx), Kit.px(cy - dy), Kit.px(cx + dx), Kit.px(cy + dy),
          { line_width = 1, color = ink_c })
      end
    end
  end

  -- 顶部小黑条盖：贴在罐身上沿中间，宽度约占罐宽一半
  local cap_w = math.floor(j.w * 0.46)
  local cap_x = j.x + (j.w - cap_w) // 2
  g:rect(cap_x, j.y, cap_w, cap_h + 2,
    { fill = true, color = ink_c, radius = math.max(2, cap_h // 4) })
end

-- 铭牌上的桌宠名字（在 shell 之后单独画，保证不被其他图层盖住）
-- 字号只用预加载过的固定档，并先量宽：放不下就降档，绝不允许文字溢出铭牌或最后一个字被裁。
-- 台座铭牌已随台座一起移除（不再绘制）
function M.plate_text(ctx, g, L, text)
end

-- ---------- 罐内阴影 ----------
-- 参考图的罐内液面以上是纯白：桌宠白底与罐壁同色，不会看出方框，
-- 所以这里不再铺任何网点。保留函数名供 scene 调用（空实现）。
function M.shade(ctx, g, L)
end

-- ---------- 桌宠：整张原图等比缩放，完整居中显示在罐内 ----------
-- 不再用固定比例去裁中间一块：卡图里生物的位置和大小每张都不一样，
-- 写死的裁剪窗口会把越出窗口的部分切掉，表现就是“残缺、被切一块”。
-- 这里直接用整张原图，按罐内可用区域等比缩放（宽高同一个比例，不变形）；
-- 卡图是白底，白底与罐壁同色，看起来仍然只有生物在里面。

function M.pet(ctx, g, L, pet_id, state, t_ms, p, stage, dim, knock, placeholder)
  local j = L.jar
  local geo = M.geom(j)
  local inner = geo.inner
  local pet = pet_id and M.image(ctx, pet_id) or nil
  -- 还没有桌宠（首次启动什么都不送）时，罐里放占位图（番茄钟），
  -- 尺寸跟着罐内可用区域等比缩放，和桌宠同一套逻辑。
  local is_ph = false
  if not pet and placeholder then
    pet = M.image(ctx, placeholder)
    is_ph = true
  end
  if not pet then return end
  if inner.w <= 8 or inner.h <= 8 then return end
  if not (pet.width and pet.height and pet.width > 0 and pet.height > 0) then return end

  local lb = M.label_rect(j)
  -- 可画区：罐内壁以内，上方到罐内上壁，下方到倒计时标签上沿
  local reg_top = inner.y + 4
  local reg_bot = lb.y - 6
  local reg_h = reg_bot - reg_top
  local reg_w = inner.w - 8
  if reg_h < 12 or reg_w < 12 then return end

  -- 阶段越大显示越大：幼体 0.86 / 成体 0.93 / 完全体 1.00（只是上限系数，不是拉伸）
  local stage_f = is_ph and 0.93 or ({ 0.86, 0.93, 1.0 })[math.max(1, math.min(3, stage or 1))]

  -- 等比缩放：宽、高各算一个比例，取小的那个——两轴同比例，绝不拉伸变形
  local sc = math.min(reg_w * stage_f / pet.width, reg_h * stage_f / pet.height)
  if not (sc == sc) or sc <= 0 then return end
  local dw = math.floor(pet.width * sc)
  local dh = math.floor(pet.height * sc)
  -- 向下取整后再钳一次，保证一定不越出罐内壁与标签
  if dw > reg_w then
    dw = reg_w
    dh = math.floor(pet.height * dw / pet.width)
  end
  if dh > reg_h then
    dh = reg_h
    dw = math.floor(pet.width * dh / pet.height)
  end
  if dw < 4 or dh < 4 then return end

  -- 水平居中；“竖直居中”于标签以上的整块空间，上下留白均匀
  local bx = inner.x + (inner.w - dw) // 2
  local by = reg_top + (reg_h - dh) // 2
  -- 轻微呼吸浮动只做 1px，且浮动后仍在罐内、不压标签
  if t_ms and t_ms > 0 then
    local bob = math.sin(t_ms / 2600 * 2 * math.pi) * 1
    by = by + Kit.px(bob)
    if by < inner.y + 2 then by = inner.y + 2 end
    if by + dh > lb.y - 2 then by = lb.y - 2 - dh end
  end

  local night = Game.skin(ctx) == "night"
  local star_color = night and Cfg.PAPER or Cfg.INK
  -- 整张原图，不传 src 就是不裁剪；w/h 同比例，完整显示
  g:image(pet, bx, by, {
    w = dw, h = dh,
    invert = night or nil,
  })

  -- 占位图不是生物，不画灯光星光
  local bright = 0
  if not is_ph then
    if state == "awake" then
      bright = 0.55 + 0.45 * math.sin((t_ms or 0) / 900 * 2 * math.pi)
    elseif state == "done" then
      bright = 1
    elseif state == "sleep" then
      bright = 0.2
    end
  end
  if dim then bright = bright * 0.45 end
  if knock then bright = 1 end
  if bright > 0.3 then
    local stx = bx + math.floor(dw * 0.78)
    local sty = by + math.floor(dh * 0.20)
    local R = 4 + math.floor(bright * 3)
    if knock then R = R + 3 end
    local rr = math.max(1, R // 3)
    local pts = {}
    for k = 0, 9 do
      local a = -math.pi / 2 + k * math.pi / 5
      local rad = (k % 2 == 0) and R or rr
      pts[#pts + 1] = Kit.px(stx + math.cos(a) * rad)
      pts[#pts + 1] = Kit.px(sty + math.sin(a) * rad)
    end
    g:polygon(pts, { fill = true, color = star_color })
  end
end

-- 字号阶梯：倒计时与状态文字只从这组固定档里取（档值 × 屏高/800），
-- 所以开机时能把它们全部开好，首帧不再现读字体。
local PX_BIG = { 30, 34, 40, 46, 52, 60, 68, 76, 84 }
local PX_SMALL = { 12, 13, 14, 15, 16, 17, 18, 20 }

-- 把 wished 字号吸附到阶梯上（已按屏高缩放过），保证只会用到开机预热过的那几档。
local function snap(wished, ladder, u)
  local best, best_d = nil, math.huge
  for _, v in ipairs(ladder) do
    local px = math.max(8, math.min(96, math.floor(v * u + 0.5)))
    local d = math.abs(px - wished)
    if d < best_d then best, best_d = px, d end
  end
  return best or math.max(8, math.min(96, wished))
end

-- ---------- 倒计时白标签 ----------
-- label_at：按给定矩形画（番茄钟视图要用自己的框位置，样式与罐上标签完全一致）
function M.label_at(ctx, g, lb, sec, phase_text, stage)
  local radius = math.max(6, math.floor(lb.h * 0.14))
  g:rect(lb.x, lb.y, lb.w, lb.h, { fill = true, color = Cfg.PAPER, radius = radius })
  g:rect(lb.x, lb.y, lb.w, lb.h, { radius = radius, line_width = 3 })

  local label = string.format("%02d:%02d", math.floor((sec or 0) / 60), (sec or 0) % 60)
  local u = ctx.screen.height / 800

  -- 先给底部状态文字留出它真正需要的那一行高度，剩下的才是大字的空间。
  -- 这样无论哪台机、哪个字号，两行都不会互相压住、也不会被框底边切掉。
  local pad = math.max(3, math.floor(lb.h * 0.05))
  local pf = Kit.font(ctx, snap(math.max(12, math.floor(lb.h * 0.17)), PX_SMALL, u))
  local ph = pf.line_height
  local num_h = lb.h - ph - pad * 3
  if num_h < 12 then num_h = 12 end

  -- 大字：从大到小找第一个“高度放得下、宽度也放得下”的档位
  local maxw = lb.w - math.floor(lb.h * 0.18)
  local tf = Kit.font(ctx, snap(PX_BIG[1], PX_BIG, u), "0123456789:")
  for k = #PX_BIG, 1, -1 do
    local f = Kit.font(ctx, snap(PX_BIG[k], PX_BIG, u), "0123456789:")
    if f.line_height <= num_h and f:measure(label) <= maxw then
      tf = f
      break
    end
    tf = f
  end

  -- 大字垂直居中在“状态行以上”的那块空间里
  local num_cy = lb.y + pad + num_h // 2
  g:text(lb.x + lb.w // 2, num_cy, label, {
    font = tf, align = "center", valign = "middle", tabular = true,
  })
  -- 状态文字紧贴框底，完整落在框内
  if phase_text then
    g:text(lb.x + lb.w // 2, lb.y + lb.h - pad - ph // 2, phase_text, {
      font = pf, align = "center", valign = "middle",
    })
  end
  -- 完全体：标签右上角一颗星徽章
  if (stage or 1) >= 3 then
    Pet.badge_star(g, lb.x + lb.w - 14, lb.y + 13, 8, Cfg.INK)
  end
end

function M.label(ctx, g, L, sec, phase_text, stage)
  M.label_at(ctx, g, M.label_rect(L.jar), sec, phase_text, stage)
end

-- ---------- 营养液（方案 5：稀点子底纹 + 波浪线 + 小气泡）----------
-- 只在罐子视图里画：液面以上是纸色，以下先铺一层很稀的点子当作浅灰底，
-- 再画 6 条平滑波浪线（横向、均匀排布）和 5 个小气泡，最后压一条液面线。
-- 全部按罐内圆角矩形裁剪，左右不透、不出罐壁。

-- 罐内圆角矩形在某一高度上的可用横范围：直接复用上面的 span_at。

-- 稀点子底纹：density 很小的点，远看是均匀浅灰，近看也数不出网格。
-- 支持 pattern 能力时用 g.pattern；不支持时退回自己摆点（间距放大、点很稀）。
local function liquid_tint(ctx, g, inner, r, top, bot, ink)
  if bot <= top then return end
  local step = 26                      -- 点间距：很稀，看不出网格
  local has_pattern = ctx.capabilities and ctx.capabilities.pattern and g.pattern
  if has_pattern then
    -- 分段铺：每一行按圆角裁剪后的横范围铺一个小方块
    local y = top
    while y < bot do
      local x0, x1 = span_at(inner, r, y)
      if x1 > x0 then
        g:pattern(x0, y, x1 - x0, math.min(step, bot - y), { kind = "dot", density = 5, color = ink })
      end
      y = y + step
    end
    return
  end
  local y = top + step // 2
  local row = 0
  while y < bot do
    local x0, x1 = span_at(inner, r, y)
    local x = x0 + (row % 2 == 0 and step // 2 or 0)
    while x < x1 do
      g:rect(x, y, 1, 1, { fill = true, color = ink })
      x = x + step
    end
    y = y + step
    row = row + 1
  end
end

-- 波浪线：6 条横贯罐内的平滑波浪，相位不同、上下均匀错开。
-- 不左右晃动：只随液面高度整体上移，线条本身相位固定（静态，不抖）。
local function liquid_waves(g, inner, r, top, bot, ink)
  if bot <= top then return end
  local n = 6
  local amp = 5
  local wave = 90
  for k = 1, n do
    local base_y = top + math.floor((bot - top) * (k - 0.5) / n)
    local pts = {}
    local x = inner.x
    while x <= inner.x + inner.w do
      local x0, x1 = span_at(inner, r, base_y)
      if x < x0 then x = x0 end
      if x > x1 then break end
      local yy = base_y + math.sin((x - inner.x) / wave * 2 * math.pi + k * 0.7) * amp
      pts[#pts + 1] = Kit.px(x)
      pts[#pts + 1] = Kit.px(yy)
      x = x + 8
    end
    if #pts >= 4 then
      g:polyline(pts, { line_width = 1, color = ink })
    end
  end
end

-- 气泡：5 个固定位置的小圆（黑边白心），不浮动，不闪烁。
local BUBBLES = {
  { 0.18, 0.72, 7 }, { 0.44, 0.88, 5 }, { 0.66, 0.62, 6 },
  { 0.80, 0.90, 4 }, { 0.30, 0.60, 4 },
}

local function liquid_bubbles(g, inner, top, bot, ink, paper)
  for _, b in ipairs(BUBBLES) do
    local cy = top + (bot - top) * b[2]
    if cy < bot - b[3] then
      local cx = inner.x + inner.w * b[1]
      g:circle(Kit.px(cx), Kit.px(cy), b[3], { line_width = 1, color = ink })
    end
  end
end

-- 液面：与液身波纹同一套参数（amp 5 / 波长 90），只是线更粗一点，
-- 一眼还能看出液面高低。所有皮肤（玻璃/陶/夜/雪）都走这一处，形状完全统一。
local SURF_AMP = 5
local SURF_WAVE = 90

local function liquid_surface(g, inner, r, surface, bot, ink)
  -- 振幅不超出罐内上下边，液面接近罐底/罐顶时自动变缓，不会画出罐外
  local amp = math.min(SURF_AMP, math.max(1, surface - inner.y), math.max(1, bot - surface))
  local pts = {}
  local x = inner.x
  local x_end = inner.x + inner.w
  while x <= x_end do
    local x0, x1 = span_at(inner, r, surface)
    if x < x0 then x = x0 end
    if x > x1 then break end
    local yy = surface + math.sin((x - inner.x) / SURF_WAVE * 2 * math.pi) * amp
    pts[#pts + 1] = Kit.px(x)
    pts[#pts + 1] = Kit.px(yy)
    x = x + 8
  end
  if #pts >= 4 then
    g:polyline(pts, { line_width = 3, color = ink })
  end
end

-- 营养液总入口：p = 液面高度（0 = 罐底，1 = 罐内顶）
function M.liquid(ctx, g, L, p)
  local j = L.jar
  local geo = M.geom(j)
  local inner, radius = geo.inner, geo.ir
  if inner.w < 16 or inner.h < 16 then return end
  p = p or 0.5
  if p < 0 then p = 0 end
  if p > 1 then p = 1 end
  local night = Game.skin(ctx) == "night"
  local ink = night and Cfg.PAPER or Cfg.INK
  local paper = night and Cfg.INK or Cfg.PAPER
  local bot = inner.y + inner.h
  local surface = bot - math.floor(inner.h * p)
  -- 液面以下：稀点子 + 波浪 + 气泡（起点与之前一致，只换了液面形状）
  liquid_tint(ctx, g, inner, radius, surface, bot, ink)
  liquid_waves(g, inner, radius, surface + 6, bot - 2, ink)
  liquid_bubbles(g, inner, surface + 8, bot - 4, ink, paper)
  -- 液面：平滑波浪曲线（不再是一条笔直横线），波形与下面液身波纹一致
  liquid_surface(g, inner, radius, surface, bot, ink)
end

-- ---------- 整只罐子：一次画完（主页用小段 pcall 包起来，永不连累整页）----------
-- 图层顺序（从下到上）：罐身 → 桌宠原图 → 营养液（稀灰点 + 波浪 + 气泡 + 液面线）→ 倒计时白标签。
-- 液体画在桌宠上面，下半身浸在液里；液面在罐身一半左右（空闲）到罐口（专注完成）。
-- 番茄钟视图没有罐子，不调这里，所以番茄钟不会出现液体。
function M.scene(ctx, g, L, o)
  M.shell(ctx, g, L, o.skin)
  M.pet(ctx, g, L, o.pet_id, o.state, o.t_ms, o.progress, o.stage, o.dim, o.knock, o.placeholder)
  M.liquid(ctx, g, L, o.progress)
  M.label(ctx, g, L, o.sec, o.phase_text, o.stage)
end

-- 兜底：万一上面哪一步出错，至少把罐子和时间画出来，绝不留空白
function M.fallback(ctx, g, L, sec, phase_text)
  pcall(M.shell, ctx, g, L, Game.skin(ctx))
  pcall(M.label, ctx, g, L, sec, phase_text)
end

return M