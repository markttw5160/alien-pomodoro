-- 主页：一只标本孵化罐。桌宠养在罐里，专注过程就是孵化它。
--
-- 图层顺序（从下到上）：罐身轮廓 → 桌宠原图 → 浅灰底色 → 波纹气泡 → 液面线 → 倒计时标签。
-- 液面高度 = 专注进度；液面以下是「浅灰网点 + 横向波纹 + 气泡」，画在桌宠上面把它浸在水里。
-- 动画全部按时间推进（气泡上浮 / 波纹起伏 / 桌宠浮动 / 灯光呼吸 / 倒计时跳动）。
local Game = require("app.game")
local Timer = require("app.timer")
local Cards = require("app.cards")
local Kit = require("app.kit")
local Cfg = require("app.config")
local Pet = require("app.pet")
local Jar = require("app.jar_view")
local Tomato = require("app.tomato_view")
local Btn = require("app.home_buttons")
local Deco = require("app.home_deco")

local M = {}
local router
local focus = 1
local key_mode = false

local function font(ctx, px, sample) return Kit.font(ctx, px, sample) end
local function t(ctx, key, p) return ctx.i18n:t(key, p) end

-- 首帧之前把主页要用的字号一次开好。
-- 真机上每开一个新字号都要从存储卡读一次字体文件，首帧同时开十几个字号
-- 加上画面本身的绘制，很容易超过 on_draw 的 1500 ms——超时和报错一样
-- 会直接结束会话（用户看到的就是闪退）。这里在进入主页时就提前开好。
local warmed = false
local function warm_fonts(ctx)
  if warmed then return end
  warmed = true
  if ctx.budget then pcall(function() ctx.budget:extend() end) end
  local H = ctx.screen.height
  local u = H / 800
  local function sc(v) return math.max(1, math.floor(v * u + 0.5)) end
  -- 普通文字字号（标题 / 名字牌 / 蛋 / 按钮 / 导航 / 水印）
  for _, v in ipairs({ 12, 13, 14, 15, 16, 17, 18, 19, 20, 22, 24 }) do
    pcall(font, ctx, sc(v))
  end
  -- 数字字号（顶栏时钟 / 金币 / 罐里倒计时）
  pcall(font, ctx, math.max(15, math.floor(22 * u)), "0123456789")
  pcall(font, ctx, sc(24), "0123456789:")
  for _, v in ipairs({ 30, 34, 40, 46, 52 }) do
    pcall(font, ctx, sc(v), "0123456789:")
  end
end

-- 键盘可聚焦项：模式胶囊、主按钮、重置、底部四个导航
local function focus_ids(ctx)
  return { "mode", "start", "reset", "home", "store", "album", "settings" }
end

-- 动画状态（本地，不存盘）
local A = {
  t = 0,          -- 累计毫秒，按它算所有周期
  ready = false,
  coin_fly = nil, -- 金币飞出动画 { started, from_x, from_y }
  last_phase = nil,
  knock = nil,    -- 敲罐：{ until }，灯闪两帧
  confirm_reset = false,  -- 重置确认弹窗是否打开
  dialog_focus = 1,       -- 弹窗焦点：1 确认，2 取消
}

-- 前置声明：输入处理里要用到弹窗矩形和重置，实际定义在下面绘制区
local reset_dialog_rects
local do_reset
local do_quit

-- 主页版式：顶栏 / 罐子 / 名字 / 蛋 / 主按钮 / 底部导航 全部按参照图的比例排，
-- 其中顶栏、底部导航、主按钮、水印直接用素材图，只有动态内容由代码画。
local function layout(ctx)
  local L = Kit.frame(ctx)
  local md = Cfg.S.md
  -- 所有尺寸按屏高等比：720×1280 与 480×800 算出的是同一套比例，一屏永远装得下
  local H = ctx.screen.height
  local W = ctx.screen.width
  local u = H / 800            -- 纵向缩放基准
  local function sc(v) return math.max(1, math.floor(v * u + 0.5)) end
  local ui = W / 480           -- UI 素材按 480 宽设计，横向按这个比例
  local function us(v) return math.max(1, math.floor(v * ui + 0.5)) end
  local GAP = sc(7)            -- 区块间距

  -- ① 顶栏素材满宽贴顶：中间时间、金币数由代码画在素材上
  L.topbar = { x = 0, y = 0, w = W, h = us(65) }
  L.title_y = L.topbar.h
  L.title_font = font(ctx, sc(19))
  -- 金币框与顶栏时间严格同一高度：框高直接取时间文字的行高，两者中线都落在顶栏中线上；
  -- 金币数字也用时间同一字号，框里不再比时间多出一圈留白（之前框比时间高）。
  L.clock_px = math.max(17, sc(24))
  local clock_font = font(ctx, L.clock_px, "0123456789:")
  local coin_right = us(12)            -- 距右边缘的内缩
  local coin_w = us(88)               -- 宽度按参照图：放下金币图案 + 4 位数字
  local coin_h = clock_font.line_height
  L.coin = { x = W - coin_right - coin_w, y = (L.topbar.h - coin_h) // 2, w = coin_w, h = coin_h }
  L.coin_font = clock_font

  -- 罐下只留一行名字牌（桌宠名字 · 阶段）
  L.name_font = font(ctx, sc(15))
  L.name_lh = L.name_font.line_height
  L.text_h = L.name_lh

  -- 固定区高度（不含罐子）：蛋 / 主按钮 / 底部导航
  local jars_h = sc(40)
  local main_h = us(50)
  local nav_h = us(59)
  L.watermark_h = us(30)

  local jar_top = L.topbar.h + sc(4)
  -- 底部导航底边给水印留出位置
  local nav_bottom = H - L.watermark_h - sc(2)
  local fixed = L.text_h + jars_h + main_h + nav_h + GAP * 5
  local avail = nav_bottom - jar_top - fixed
  -- 罐身宽大于高（参照图约 1.05:1），整只罐子等比放进剩下的空间；
  -- 上限不超屏宽，所以罐子、倒计时、蛋、按钮一屏内完整显示，不会被裁。
  -- 番茄钟视图不画外罐，里面是方图 + 下面一个倒计时框，所以给它更高的版面（w/h 更小），
  -- 这样方图能占满罐区宽度，倒计时框也放得下。
  local skin_id = Game.skin(ctx)
  local JAR_ASPECT = (skin_id == "tomato") and 0.80 or 1.05
  local jar_w = math.floor(math.min(L.w, avail * JAR_ASPECT))
  local jar_h = math.floor(jar_w / JAR_ASPECT)
  -- 双保险：按宽度算出的高度如果超了可用高度，就改成按高度反推，保证一屏装得下
  if jar_h > avail then
    jar_h = math.floor(avail)
    jar_w = math.floor(jar_h * JAR_ASPECT)
  end
  -- 剩下的高度不再均分到各区块（那等于把省下的高度又撑回去），只留固定间距
  L.jar = { x = L.cx - jar_w // 2, y = jar_top, w = jar_w, h = jar_h }

  -- ② 名字牌
  L.text_y = jar_top + jar_h + GAP
  L.text_block_h = L.text_h

  -- ③ 今日进度（蛋）
  L.jars_h = jars_h
  L.jars_y = L.text_y + L.text_h + GAP

  -- ④ 底部导航：先按屏底定位（它永远是页面最下面一排），
  -- 这样下面的按钮组才知道自己可用的高度到底有多少。
  local nav_y = nav_bottom - nav_h
  L.nav_y = nav_y
  L.nav_h = nav_h

  -- ⑤ 按钮组：模式胶囊 / 开始专注 / 重置，当成一整组，
  -- 在「蛋以下、导航以上」的剩余空间里垂直居中；三个按钮同一行、整体左右居中，
  -- 总宽严格不超屏宽（内宽减去左右页边距），所以不会挤出屏幕。
  local group_top = L.jars_y + jars_h + GAP
  local group_bottom = nav_y - GAP
  local area_h = group_bottom - group_top
  local gy = group_top + math.max(0, (area_h - main_h) // 2)

  -- 居中口径：L.w 本身就是“去掉左右页边距后的内容宽”（Kit.frame 已经减过一次），
  -- 直接用内容宽：左起 L.left，右到 L.right，左右页边距相等（与底部导航同一口径）。
  -- 三个按钮等宽、间距相等：448 = 3×138 + 2×17，整排铺满内容区、不留取整偏差，
  -- 中间按钮（开始专注）中心正好落在屏幕中心。
  local inner_w = L.w
  local bw = (inner_w - md * 2) // 3   -- 先按标准间距估按钮宽（448 → 138）
  local gap = (inner_w - bw * 3) // 2  -- 剩下的宽度平均分成两处间距（448-414=34 → 17）
  local total_w = bw * 3 + gap * 2
  local x0 = L.left + (inner_w - total_w) // 2
  L.mode_btn = { id = "mode", x = x0, y = gy, w = bw, h = main_h }
  L.main_btn = { id = "start", x = x0 + bw + gap, y = gy, w = bw, h = main_h }
  L.reset_btn = { id = "reset", x = x0 + (bw + gap) * 2, y = gy, w = bw, h = main_h }
  L.group_y = gy
  L.mode_px = math.max(13, sc(15))

  -- buttons 统一编号：1 模式胶囊、2 主按钮、3 重置、4..7 底部导航
  L.buttons = { L.mode_btn, L.main_btn, L.reset_btn }

  -- ⑥ 底部四个按钮：代码画，命中区按四个等分
  local fourth = (L.w - md * 3) // 4
  L.buttons[4] = { id = "home", x = L.left, y = nav_y, w = fourth, h = nav_h }
  L.buttons[5] = { id = "store", x = L.left + (fourth + md), y = nav_y, w = fourth, h = nav_h }
  L.buttons[6] = { id = "album", x = L.left + (fourth + md) * 2, y = nav_y, w = fourth, h = nav_h }
  L.buttons[7] = { id = "settings", x = L.left + (fourth + md) * 3, y = nav_y,
    w = L.left + L.w - (L.left + (fourth + md) * 3), h = nav_h }
  -- 底部导航改成代码画：字号与图标按同一套比例算，Pro 720 上不会偏小
  L.nav_px = math.max(12, sc(15))
  L.nav_font = font(ctx, L.nav_px)
  -- 顶栏左侧只有标题：主页不再放返回按钮（最外层返回键仍由系统处理）
  L.title_x = L.left
  return L
end

local function game_mode(ctx)
  Game.init(ctx)
  return ctx.state.mode == "break" and "break" or "focus"
end

local function activate(ctx, id)
  if id == "mode" then
    -- 模式胶囊：空闲时点一下在「专注 / 休息」之间切换；
    -- 计时进行中不打断（正在专注就好好专注），只保持当前模式。
    if Timer.phase(ctx) == "idle" then
      ctx.state.mode = (game_mode(ctx) == "break") and "focus" or "break"
      ctx:save_state()
      ctx:invalidate()
    end
  elseif id == "start" then
    if Timer.phase(ctx) ~= "idle" then
      Timer.toggle(ctx)
    elseif game_mode(ctx) == "break" then
      Timer.start_break(ctx)
    else
      Timer.start(ctx, "focus")
    end
  elseif id == "reset" then
    -- 重置：先弹确认，确认后才清空计时
    A.confirm_reset = true
    A.dialog_focus = 1
  elseif id == "home" then
    -- 主页按钮：就在主页，无需跳转，刷新即可
    ctx:invalidate()
  elseif id == "store" then
    router.go(ctx, "store")
  elseif id == "album" then
    router.go(ctx, "album")
  elseif id == "settings" then
    router.go(ctx, "settings")
  end
  ctx:invalidate()
end

function M.enter(ctx, r)
  router = r
  Game.init(ctx)
  Cards.load(ctx)
  key_mode = not ctx.input.pointer
  A.t = 0
  A.ready = false
  A.coin_fly = nil
  A.confirm_reset = false
  A.dialog_focus = 1
  A.last_phase = Timer.phase(ctx)
  A.fresh = true
  warm_fonts(ctx)
end

-- 主页是否需要持续刷新：罐里已经没有液体，只剩桌宠的轻微呼吸浮动，
-- 玻璃罐是静止画面，不需要逐帧重绘（既能减少闪屏，也能避免长期占用运存）。
-- 计时中的每秒时钟刷新由入口层的 active 分支保证，不在这里占用动画帧。
function M.needs_tick(ctx)
  local s = ctx.state.settings or {}
  if s.anim == false then return false end
  if Game.skin(ctx) == "glass" then return false end
  return true
end

-- 阶段变化检测：tick 和 draw 都会调。
local function note_phase(ctx)
  local phase = Timer.phase(ctx)
  if phase == A.last_phase then return phase end
  A.fresh = true
  if phase == "focus" then
    A.coin_fly = nil
  end
  -- 专注完成：金币从罐里飞向金币框
  if A.last_phase == "focus" and (phase == "short" or phase == "long") then
    local L = layout(ctx)
    A.coin_fly = { started = A.t, x = L.jar.x + L.jar.w // 2, y = L.jar.y + L.jar.h // 2 }
  end
  A.last_phase = phase
  return phase
end

-- 主页有倒计时，计时中每秒都要重画（倒计时必须跳秒）。
function M.needs_second(ctx)
  return true
end

function M.tick(ctx, dt_ms)
  local s = ctx.state.settings
  if s and s.anim == false then return end
  A.t = A.t + (dt_ms or 0)
  note_phase(ctx)
  if A.coin_fly and A.t - A.coin_fly.started > 1600 then A.coin_fly = nil end
  ctx:invalidate()
end

-- 敲罐子：翻页键（投递为 up/down）在主页等于敲一下罐子。
-- 两帧静态切换：第一帧灯亮成星，第二帧恢复正常；共两次局部刷新，不做连续动画。
local function knock(ctx)
  A.knock = true
  ctx:after(220, function(ctx)
    A.knock = nil
    ctx:invalidate()
  end)
end

function M.on_key(ctx, ev)
  -- 确认弹窗打开时：只处理弹窗自己的导航，方向键切按钮、OK 确认、返回取消
  if A.confirm_reset then
    if ev.key == "back" then
      if ev.phase ~= "up" then return true end
      A.confirm_reset = false
      ctx:invalidate()
      return true
    end
    if ev.phase ~= "down" then return true end
    key_mode = true
    if ev.key == "left" or ev.key == "right" or ev.key == "up" or ev.key == "down" then
      A.dialog_focus = (A.dialog_focus == 2) and 1 or 2
      ctx:invalidate()
    elseif ev.key == "ok" then
      if A.dialog_focus == 2 then
        A.confirm_reset = false
        ctx:invalidate()
      else
        do_reset(ctx)
      end
    end
    return true
  end

  if ev.key == "back" then
    if ev.phase ~= "up" then return true end
    -- 主页是最外层：有计时先中断，没计时直接退出应用回桌面
    if Timer.phase(ctx) ~= "idle" then
      Timer.abort(ctx)
      A.fresh = true
      ctx:invalidate()
      return true
    end
    return false
  end
  if ev.phase ~= "down" then return true end
  key_mode = true
  local ids = focus_ids(ctx)
  local n = #ids
  if focus > n then focus = n end
  if ev.key == "down" or ev.key == "right" then
    knock(ctx)
    focus = focus % n + 1
    ctx:invalidate()
  elseif ev.key == "up" or ev.key == "left" then
    knock(ctx)
    focus = (focus - 2) % n + 1
    ctx:invalidate()
  elseif ev.key == "ok" then
    activate(ctx, ids[focus])
  end
  return true
end

function M.input(ctx, ev)
  if ev.type == "key" then return M.on_key(ctx, ev) end
  -- 触摸：按下就执行，不等抬手指。墨水屏一帧约 0.7s，
  -- 若等到 up 才动作，用户会感觉“点了半天没反应”。
  -- 只在 down 阶段执行一次，避免按住拖动时重复触发。
  if ev.phase ~= "down" then return true end
  key_mode = false
  local L = layout(ctx)

  -- 确认弹窗打开时：只接受弹窗两个按钮的点击，其余点空不做任何事
  if A.confirm_reset then
    local box, okb, cancelb = reset_dialog_rects(ctx, L)
    if Kit.hit(okb, ev.x, ev.y) then
      do_reset(ctx)
    elseif Kit.hit(cancelb, ev.x, ev.y) then
      A.confirm_reset = false
      ctx:invalidate()
    end
    return true
  end

  -- 重置按钮：先弹确认（触摸命中区就是它的矩形，不会与旁边的按钮重叠）
  if Kit.hit(L.reset_btn, ev.x, ev.y) then
    A.confirm_reset = true
    A.dialog_focus = 1
    ctx:invalidate()
    return true
  end

  -- 模式胶囊：点一下切换专注/休息
  if Kit.hit(L.mode_btn, ev.x, ev.y) then
    focus = 1
    activate(ctx, "mode")
    return true
  end

  if Kit.hit(L.jar, ev.x, ev.y) then
    focus = 2
    activate(ctx, "start")
    return true
  end
  for i, b in ipairs(L.buttons) do
    if Kit.hit(b, ev.x, ev.y) then
      if b.id == "home" then
        ctx:invalidate()
        return true
      end
      focus = i
      activate(ctx, b.id)
      return true
    end
  end
  return true
end
local function progress(ctx)
  local phase = Timer.phase(ctx)
  -- 空闲时罐里也要有营养液：参照图液面就在罐身一半，看得出水纹和气泡
  if phase == "idle" then return 0.5 end
  local total = Timer.total_sec(ctx)
  local left = Timer.remaining(ctx) or total
  if total <= 0 then return 0 end
  -- 液面在「罐身一半」到罐内底之间涨：0% 时罐身一半，100% 时接近罐口
  local p = 0.5 + 0.5 * (1 - left / total)
  if p < 0 then p = 0 end
  if p > 1 then p = 1 end
  return p
end

-- 番茄钟视图的指针进度：本节走了多少（0 = 刚到起点，1 = 本节走完）。
-- 空闲态没有「这一节」，返回 0，指针停在 12 点表示待开始。
local function sec_progress(ctx)
  local phase = Timer.phase(ctx)
  if phase == "idle" then return 0 end
  local total = Timer.total_sec(ctx)
  local left = Timer.remaining(ctx) or total
  if total <= 0 then return 0 end
  local p = 1 - left / total
  if p < 0 then p = 0 end
  if p > 1 then p = 1 end
  return p
end

local function pet_state(ctx)
  local phase = Timer.phase(ctx)
  if phase == "short" or phase == "long" then return "done" end
  if phase == "focus" then
    return progress(ctx) >= 0.5 and "awake" or "sleep"
  end
  return "sleep"
end









-- 完成时一枚金币从罐里飞向顶部金币框。
local function draw_coin_fly(ctx, g, L)
  if not A.coin_fly then return end
  local age = (A.t - A.coin_fly.started) / 1200
  if age < 0 or age > 1 then return end
  local sx, sy = A.coin_fly.x, A.coin_fly.y
  local tx = L.coin.x + 20
  local ty = L.coin.y + L.coin.h // 2
  local x = sx + (tx - sx) * age
  local y = sy + (ty - sy) * age - 40 * math.sin(age * math.pi)
  Kit.coin(g, Kit.px(x), Kit.px(y), 18)
end

-- 今日进度：一排蛋。没做的用整蛋素材，做完的用破壳素材。不写字。
local function draw_jars(ctx, g, L, done, goal)
  local n = math.max(1, math.min(8, goal or 6))
  local cy = L.jars_y + L.jars_h // 2
  local filled = math.min(done, n)
  local step = L.w // n
  local box_h = L.jars_h - 4
  local whole = Kit.image(ctx, "egg4_whole")
  local cracked = Kit.image(ctx, "egg4_cracked")
  -- 素材缺失时的兑底缩放（手绘蛋）
  local fallback_s = math.min(box_h / 32, (step - 8) / 26)
  if fallback_s < 0.45 then fallback_s = 0.45 end
  for i = 1, n do
    local cx = L.left + step * (i - 1) + step // 2
    local hatched = i <= filled
    local img = hatched and cracked or whole
    if img then
      local sc = math.min(box_h / img.height, (step - 8) / img.width)
      if sc > 0 then
        local dw = math.max(1, math.floor(img.width * sc))
        local dh = math.max(1, math.floor(img.height * sc))
        g:image(img, Kit.px(cx - dw / 2), Kit.px(cy - dh / 2), { w = dw, h = dh })
      end
    else
      Deco.egg(g, cx, cy, fallback_s, hatched)
    end
  end
end
-- 罐下名字牌：有桌宠时显示「名字 · 阶段」（如「衔灯蚰 · 幼体」）；
-- 还没有桌宠（首次启动什么都不送）时只显示「无」。
local function pet_plate(ctx)
  local pet = Game.pet(ctx)
  if not pet then return t(ctx, "home.no_pet") end
  local card = Cards.by_id[pet]
  local name = card and card.name or pet
  return name .. " · " .. t(ctx, Pet.stage_key(Game.pet_stage(ctx, pet)))
end

-- 顶栏：全部代码画——左「神也学习」、中间当前时间、右上角金币框（菱形金币 + 数字）、
-- 下面一条分隔线。素材在真机上渲染有缺块，这里不再贴图。
-- 单独成函数，并且在画完所有内容后再画一遍，保证它永远压在画面最上层。
local function draw_top(ctx, g, L)
  local tb = L.topbar
  local W = ctx.screen.width

  -- ① 标题：顶栏左侧（主页没有返回按钮）
  local tf = L.title_font
  Kit.text(g, L.title_x, tb.h // 2, t(ctx, "home.brand"),
    { font = tf, align = "left", valign = "middle" })

  -- ② 居中的当前时间（12/24 小时制跟随系统）
  -- 格式化统一走 Kit.clock_label，与锁屏用同一份代码，两边不可能再显示不同时间。
  local label = Kit.clock_label(ctx.clock:now())
  if label then
    local nf = font(ctx, L.clock_px, "0123456789:")
    Kit.text(g, W // 2, tb.h // 2, label, { font = nf, align = "center", valign = "middle", tabular = true })
  end

  -- ③ 金币框：代码画的圆角框 + 菱形金币图案 + 数字（不留缺块）
  local cb = L.coin
  local radius = math.max(6, cb.h // 4)
  g:rect(cb.x, cb.y, cb.w, cb.h, { fill = true, color = Cfg.PAPER, radius = radius })
  g:rect(cb.x, cb.y, cb.w, cb.h, { radius = radius, line_width = 2 })

  -- 金币图案：菱形 + 内圈小菱形，尺寸随框高
  local d = math.max(9, math.floor(cb.h * 0.46))
  local icx = cb.x + 6 + d // 2
  local icy = cb.y + cb.h // 2
  Kit.coin(g, icx, icy, d)

  -- 数字：画在图案右侧，居中对齐，永远在框内
  local v = Game.infinite_coins(ctx) and math.huge or Game.today_coins(ctx)
  local label = Kit.money(v)
  local tx = icx + d // 2 + 4
  local avail_w = cb.x + cb.w - 6 - tx
  local cf = Kit.fit(ctx, label, L.coin_font.px or 22, avail_w)
  Kit.text(g, tx + avail_w // 2, icy, label,
    { font = cf, align = "center", valign = "middle", tabular = true })

  -- ④ 分隔线：只画一条，满宽，紧贴顶栏底部
  g:rect(0, tb.h - 2, W, 2, { fill = true })
end

-- 重置确认弹窗：白底黑框卡片 + 标题 + 说明 + 两个并排按钮。
-- 返回两个按钮的矩形，供输入命中与聚焦框使用。
function reset_dialog_rects(ctx, L)
  local W, H = ctx.screen.width, ctx.screen.height
  local dw = math.min(math.floor(W * 0.78), 520)
  local dh = math.max(160, math.floor(H * 0.26))
  local dx = (W - dw) // 2
  local dy = (H - dh) // 2
  local bw = (dw - 48) // 2
  local bh = math.max(38, math.floor(dh * 0.26))
  local by = dy + dh - bh - 20
  return { x = dx, y = dy, w = dw, h = dh },
    { id = "reset_ok", x = dx + 16, y = by, w = bw, h = bh },
    { id = "reset_cancel", x = dx + 16 + bw + 16, y = by, w = bw, h = bh }
end

local function draw_reset_dialog(ctx, g, L)
  if not A.confirm_reset then return end
  local W, H = ctx.screen.width, ctx.screen.height
  -- 背景先白一层，弹窗才看得清
  g:rect(0, 0, W, H, { fill = true, color = Cfg.PAPER })
  local box, okb, cancelb = reset_dialog_rects(ctx, L)
  g:rect(box.x, box.y, box.w, box.h, { fill = true, color = Cfg.PAPER, radius = Cfg.S.radius_lg })
  g:rect(box.x, box.y, box.w, box.h, { radius = Cfg.S.radius_lg, line_width = 3 })

  -- 标题
  local tf = Kit.fit(ctx, t(ctx, "home.reset_title"), math.max(18, math.floor(box.w * 0.075)), box.w - 40)
  Kit.text(g, box.x + box.w // 2, box.y + 22 + tf.line_height // 2,
    t(ctx, "home.reset_title"), { font = tf, align = "center" })
  -- 说明：按字断行，不超出卡片
  local bf = Kit.font(ctx, math.max(14, math.floor(box.w * 0.05)))
  g:text_box(box.x + 20, box.y + 30 + tf.line_height, box.w - 40, bf.line_height * 2,
    t(ctx, "home.reset_body"),
    { font = bf, align = "center", valign = "top", wrap = "char", overflow = "visible" })

  -- 两个按钮：确认（黑底反白）+ 取消（描边）
  g:rect(okb.x, okb.y, okb.w, okb.h, { fill = true, radius = Cfg.S.radius })
  local of = Kit.fit(ctx, t(ctx, "home.reset_ok"), math.max(15, math.floor(okb.h * 0.5)), okb.w - 16)
  Kit.text(g, okb.x + okb.w // 2, okb.y + okb.h // 2, t(ctx, "home.reset_ok"),
    { font = of, align = "center", valign = "middle", color = Cfg.PAPER })

  g:rect(cancelb.x, cancelb.y, cancelb.w, cancelb.h, { radius = Cfg.S.radius, line_width = 2 })
  local cf2 = Kit.fit(ctx, t(ctx, "home.reset_cancel"), math.max(15, math.floor(cancelb.h * 0.5)), cancelb.w - 16)
  Kit.text(g, cancelb.x + cancelb.w // 2, cancelb.y + cancelb.h // 2, t(ctx, "home.reset_cancel"),
    { font = cf2, align = "center", valign = "middle" })

  -- 键盘模式：给当前聚焦按钮加粗框（1 = 确认，2 = 取消）
  if key_mode then
    local b = (A.dialog_focus == 2) and cancelb or okb
    g:rect(b.x - 3, b.y - 3, b.w + 6, b.h + 6,
      { radius = Cfg.S.radius + 2, line_width = Cfg.S.line_bold })
  end
end

-- 把倒计时重置回空闲态（回到设置的专注时长，如 05:00）
function do_reset(ctx)
  Timer.finish(ctx)
  Game.init(ctx)
  ctx.state.mode = "focus"
  A.confirm_reset = false
  A.fresh = true
  A.coin_fly = nil
  A.last_phase = Timer.phase(ctx)
  ctx:save_state()
  ctx:invalidate()
end

-- 返回键：主页左上角按钮，点一下退出应用、回设备桌面
function do_quit(ctx)
  ctx:quit()
end

function M.draw(ctx, g)
  g:clear()
  if ctx.budget then ctx.budget:extend() end
  Game.refresh_today(ctx)
  Cards.load(ctx)
  note_phase(ctx)
  local L = layout(ctx)
  local phase = Timer.phase(ctx)
  local active = phase ~= "idle"
  local remaining = Timer.remaining(ctx)

  local anim_on = (ctx.state.settings or {}).anim ~= false
  local t_ms = anim_on and A.t or 0

  -- 顶栏挪到本帧最后再画（见下方）：它永远是最上层，任何填充都不可能盖住标题与金币框。

  -- 倒计时数值与状态文字
  local settings = ctx.state.settings
  local show_sec
  if active then
    show_sec = remaining or 0
  elseif game_mode(ctx) == "break" then
    local brk = Timer.next_break_phase(ctx)
    show_sec = ((brk == "long") and settings.long or settings.short) * 60
  else
    show_sec = settings.focus * 60
  end
  local phase_text
  if active then
    phase_text = t(ctx, "home.phase." .. phase)
  else
    phase_text = t(ctx, "home.mode." .. game_mode(ctx))
  end

  local j = L.jar
  local stage = Game.pet_stage(ctx)
  local dim = Game.pet_idle_days(ctx) > 0
  -- 罐里不再有液体，不再算液面高度

  -- 挖子整场景单独隔离绘制：素材没准备好或其中某处异常时，只影响罐子这一块，不会连累标题、金币框。
  -- 番茄钟视图：不画外罐、不画桌宠，只显示番茄钟素材 + 代码画的指针 + 下面倒计时框。
  local skin = Game.skin(ctx)
  local ok_scene = pcall(function()
    if skin == "tomato" then
      -- 三种情况分开处理，绝不退回玻璃罐：
      --   ready  → 真番茄钟（素材已解码）
      --   loading→ “正在加载中”，并排一次稍后重画，解码完就换成真番茄钟
      --   failed → 代码兜底的干番茄钟（只给素材真丢失/损坏时用）
      local st = Tomato.load_state(ctx)
      if st == "loading" then
        Tomato.loading(ctx, g, L)
        Tomato.arm_retry(ctx)
        return
      end
      if st == "ready" then
        local drew = Tomato.draw(ctx, g, L, {
          progress = sec_progress(ctx),
          sec = show_sec,
          phase_text = phase_text,
          stage = stage,
        })
        if drew then return end
        -- 刚取到时又丢了（缓存回收）：当作还在加载，下一帧再来
        Tomato.loading(ctx, g, L)
        Tomato.arm_retry(ctx)
        return
      end
      Tomato.fallback(ctx, g, L, {
        progress = sec_progress(ctx),
        sec = show_sec,
        phase_text = phase_text,
        stage = stage,
      })
      return
    end
    Jar.scene(ctx, g, L, {
      skin = skin,
      -- 罐子视图里永远显示当前桌宠；只有真的没有桌宠时才用占位图
      pet_id = Game.pet(ctx),
      placeholder = "tomato_clock",
      state = pet_state(ctx),
      t_ms = t_ms,
      stage = stage,
      dim = dim,
      knock = A.knock,
      sec = show_sec,
      phase_text = phase_text,
    })
  end)
  if not ok_scene then
    -- 兑底：番茄钟皮肤下也不能退回玻璃罐，只画加载提示（异常时不当成素材彻底失败，
    -- 免得把代码兜底的假表盘画出来）
    if skin == "tomato" then
      pcall(Tomato.loading, ctx, g, L)
      pcall(Tomato.arm_retry, ctx)
    else
      pcall(Jar.fallback, ctx, g, L, show_sec, phase_text)
    end
  end

  -- 金币飞出动画
  draw_coin_fly(ctx, g, L)

  -- 罐下只留一行名字牌（阶段）：图鉴口吻的小字介绍已删掉
  local plate = pet_plate(ctx)
  if plate then
    Kit.text(g, L.cx, L.text_y + L.name_lh // 2, plate,
      { font = L.name_font, align = "center" })
  end

  local done, goal = Game.goal(ctx)
  draw_jars(ctx, g, L, done, goal)

  -- 按钮
  local start_label
  if active then
    start_label = Timer.paused(ctx) and t(ctx, "home.resume") or t(ctx, "home.pause")
  elseif game_mode(ctx) == "break" then
    start_label = t(ctx, "home.start_break")
  else
    start_label = t(ctx, "home.start_focus")
  end
  local labels = {
    start = start_label,
    home = t(ctx, "home.home"),
    store = t(ctx, "home.store"),
    album = t(ctx, "home.album"),
    settings = t(ctx, "home.settings"),
  }
  -- 主按钮：黑底白字（底部四个导航按钮统一由 draw_nav 画）
  Btn.draw_mode_button(ctx, g, L, t(ctx, "home.mode." .. game_mode(ctx)))
  Btn.draw_main_button(ctx, g, L, labels.start)
  -- 重置按钮：描边，点一下弹确认后把倒计时重置回空闲态
  Btn.draw_reset_button(ctx, g, L, t(ctx, "home.reset"))
  -- 底部导航：代码画的四个按钮（连续实线框 + 图标 + 文字 + 聚焦框）
  Btn.set_state(key_mode, focus)
  Btn.draw_nav(ctx, g, L, labels)

  -- 顶栏最后再画一遍：任何后续填充都不可能盖住标题与金币框
  draw_top(ctx, g, L)

  -- 重置确认弹窗盖在最上面
  draw_reset_dialog(ctx, g, L)

  Kit.key_hints(ctx, g)
end

return M