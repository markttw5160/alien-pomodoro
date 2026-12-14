-- 主页按钮区：模式胶囊 / 主按钮 / 重置 / 底部四个导航，全部由代码画。
-- 从 home.lua 里搬出来，主页只留版式和事件分发。
local Kit = require("app.kit")
local Cfg = require("app.config")

local M = {}

-- 把当前聚焦项序号和是否键盘模式交给本模块（主页每帧调用前设置）。
function M.set_state(mode, focus)
  M.key_mode, M.focus = mode, focus
end
-- 主按钮：代码画的黑色圆角按钮，文字由代码画
function M.draw_main_button(ctx, g, L, label)
  local b = L.main_btn
  g:rect(b.x, b.y, b.w, b.h, { fill = true, radius = Cfg.S.radius })
  local px = math.max(19, math.floor(24 * ctx.screen.height / 800))
  local f = Kit.fit(ctx, label, px, b.w - 24)
  Kit.text(g, b.x + b.w // 2, b.y + b.h // 2, label,
    { font = f, align = "center", valign = "middle", color = Cfg.PAPER })
end

-- 模式胶囊：描边圆角，左边写当前模式（专注 / 休息），右边画一个上下双箭头
-- （⇅ 的图形化，字体里不一定有这个符号，用代码画两道小箭头），点一下切换。
-- 与旁边两个按钮同高、垂直居中对齐，整体组成一组。
function M.draw_mode_button(ctx, g, L, label)
  local b = L.mode_btn
  g:rect(b.x, b.y, b.w, b.h, { radius = b.h // 2, line_width = Cfg.S.line })

  -- 箭头占位：宽约胶囊高的 0.34，靠右侧内缩
  local aw = math.max(10, math.floor(b.h * 0.34))
  local pad = math.max(6, math.floor(b.h * 0.20))
  local ax = b.x + b.w - pad - aw // 2
  local cy = b.y + b.h // 2
  local ah = math.max(4, math.floor(b.h * 0.13))
  local lw = math.max(2, math.floor(b.h * 0.055))
  -- 上箭头 ▲
  g:polyline({ ax - ah, cy - 3, ax, cy - 3 - ah, ax + ah, cy - 3 },
    { line_width = lw, color = Cfg.INK })
  -- 下箭头 ▼
  g:polyline({ ax - ah, cy + 3, ax, cy + 3 + ah, ax + ah, cy + 3 },
    { line_width = lw, color = Cfg.INK })

  -- 文字左侧对齐到胶囊左边内缩处，给右侧箭头留出宽度
  local tw = b.w - pad * 2 - aw
  local f = Kit.fit(ctx, label, L.mode_px, tw)
  local ok, measured = pcall(function() return f:measure(label) end)
  if not ok or type(measured) ~= "number" then measured = tw end
  local tx = b.x + pad + math.max(0, (tw - measured) // 2)
  Kit.text(g, tx, cy, label, { font = f, align = "left", valign = "middle" })
end

-- 重置按钮：描边圆角按钮，与主按钮同高同宽，文字代码画
function M.draw_reset_button(ctx, g, L, label)
  local b = L.reset_btn
  g:rect(b.x, b.y, b.w, b.h, { radius = Cfg.S.radius, line_width = Cfg.S.line })
  local px = math.max(17, math.floor(22 * ctx.screen.height / 800))
  local f = Kit.fit(ctx, label, px, b.w - 24)
  Kit.text(g, b.x + b.w // 2, b.y + b.h // 2, label,
    { font = f, align = "center", valign = "middle" })
end

-- 主页返回按钮：左上角小描边胶囊，点一下退出应用回设备桌面
function M.draw_back_button(ctx, g, L, label)
  local b = L.back_btn
  local inset = math.max(2, math.floor(b.h * 0.16))
  local f = Kit.fit(ctx, label, L.nav_px, b.w - inset * 2 - 8)
  Kit.text(g, b.x + b.w // 2, b.y + b.h // 2, label,
    { font = f, align = "center", valign = "middle" })
end

-- 底部导航图标：全部用几何图形画，线宽随按钮高度加粗，墨水屏上保持连续实线。
-- 每种图标都装在一个边长 s 的方框里，中心是 (cx, cy)。
function M.draw_nav_icon(g, id, cx, cy, s, lw)
  local h = s // 2
  if id == "home" then
    -- 房子：实心填充（屋顶 + 屋身全黑），中间留一个小白门
    g:polygon({ cx - h, cy, cx, cy - h, cx + h, cy }, { fill = true })
    g:rect(cx - h + 2, cy, s - 4, h - 1, { fill = true })
    local dw = math.max(3, s // 5)
    local dh = math.max(4, (h - 1) // 2 + 2)
    g:rect(cx - dw // 2, cy + (h - 1) - dh, dw, dh, { fill = true, color = Cfg.PAPER })
  elseif id == "store" then
    -- 卡包：圆角卡片，正中一个加号（不画横线、不加顶部小标）
    g:rect(cx - h + 3, cy - h, s - 6, s, { radius = 3, line_width = lw })
    local arm = math.max(5, s // 4)
    local th = math.max(3, lw + 1)
    g:rect(cx - arm, cy - th // 2, arm * 2, th, { fill = true })
    g:rect(cx - th // 2, cy - arm, th, arm * 2, { fill = true })
  elseif id == "album" then
    -- 图鉴：书本外框 + 中缝 + 两行字
    g:rect(cx - h + 1, cy - h, s - 2, s, { radius = 2, line_width = lw })
    g:rect(cx - lw // 2, cy - h + 2, lw, s - 4, { fill = true })
    g:rect(cx + 4, cy - h + 6, 5, lw, { fill = true })
    g:rect(cx + 4, cy - h + 12, 5, lw, { fill = true })
  else
    -- 设置：靶心。总宽约 26px（480 预览）/ 约 40px（720 真机），随图标边长等比；
    -- 十字四臂都伸出圈外，横向比纵向更宽。
    local target_w = math.max(26, math.floor(s * 1.55))  -- 靶心总宽
    local xext = target_w // 2                          -- 横向臂末端到中心的距离
    local r = math.max(3, xext - math.max(4, s // 7))    -- 齿圈半径
    local yext = r + math.max(3, s // 8)                -- 纵向臂只略伸出圈外
    g:circle(cx, cy, r, { line_width = lw })
    local dot = math.max(3, s // 4)
    g:rect(cx - dot // 2, cy - dot // 2, dot, dot, { fill = true })
    local tarm = math.max(3, lw + 1)
    g:rect(cx - xext, cy - tarm // 2, xext - r, tarm, { fill = true })
    g:rect(cx + r, cy - tarm // 2, xext - r, tarm, { fill = true })
    g:rect(cx - tarm // 2, cy - yext, tarm, yext - r + 1, { fill = true })
    g:rect(cx - tarm // 2, cy + r - 1, tarm, yext - r + 1, { fill = true })
  end
end

-- 底部导航：四个按钮一排，连续实线圆角框 + 图标 + 文字，全部由代码画。
-- 键盘模式下给当前聚焦项外套一圈粗框。
function M.draw_nav(ctx, g, L, labels)
  local h = L.nav_h
  local s = math.max(16, math.floor(h * 0.42))        -- 图标边长
  local lw = math.max(2, h // 26)                      -- 线宽随按钮高度加粗
  local radius = math.max(6, h // 6)
  local f = L.nav_font
  local th = f.line_height
  local gap = math.max(2, h // 24)
  local pad = math.max(2, (h - s - gap - th) // 2)
  for i = 4, #L.buttons do
    local b = L.buttons[i]
    g:rect(b.x, b.y, b.w, b.h, { radius = radius, line_width = lw })
    -- 图标中心不动；四个图标边长统一按导航高度的 30%（Pro 720×1280 上 ≈ 26px，参照图 ≈ 25px）
    -- 设置的横向臂在 draw_nav_icon 内部另行伸出加宽
    local icy = b.y + pad + s // 2
    local gi = math.max(14, math.floor(h * 0.30 + 0.5))
    M.draw_nav_icon(g, b.id, b.x + b.w // 2, icy, gi, lw)
    local label = labels[b.id] or ""
    local lf = Kit.fit(ctx, label, L.nav_px, b.w - 10)
    Kit.text(g, b.x + b.w // 2, b.y + pad + s + gap + th // 2, label,
      { font = lf, align = "center" })
    if M.key_mode and M.focus == i then
      g:rect(b.x - 3, b.y - 3, b.w + 6, b.h + 6,
        { radius = radius + 2, line_width = Cfg.S.line_bold })
    end
  end
  -- 主按钮聚焦：反白细框（黑底上画白框）
  if M.key_mode and M.focus == 2 then
    local b = L.main_btn
    g:rect(b.x + 2, b.y - 3, b.w - 4, b.h + 6,
      { radius = Cfg.S.radius + 2, line_width = Cfg.S.line_bold, color = Cfg.PAPER })
  end
  -- 重置按钮聚焦：加粗黑框
  if M.key_mode and M.focus == 3 then
    local b = L.reset_btn
    g:rect(b.x - 3, b.y - 3, b.w + 6, b.h + 6,
      { radius = Cfg.S.radius + 2, line_width = Cfg.S.line_bold })
  end
  -- 模式胶囊聚焦：加粗黑框
  if M.key_mode and M.focus == 1 then
    local b = L.mode_btn
    g:rect(b.x - 3, b.y - 3, b.w + 6, b.h + 6,
      { radius = b.h // 2 + 2, line_width = Cfg.S.line_bold })
  end
end

return M
