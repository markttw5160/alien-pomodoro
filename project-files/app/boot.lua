-- 开场加载：把「读卡表 + 打开字体 + 预热少量常用素材」拆成多小段执行，
-- 每段之间让出一帧去画「正在加载…」提示。
--
-- 为什么要拆：真机上 170 张卡图 + 二十来个字号如果一次全开，首帧既会超时，
-- 也会把解码缓存和运存顶满，表现就是白屏一阵然后闪退。
-- 这里只在开场读一次数据、开一次字体，卡图完全不预热——卡图一律等真正要画时才取，
-- 由 Kit.image 缓存，宿主超限时自己回收。
local Kit = require("app.kit")
local Cards = require("app.cards")
local Game = require("app.game")

local M = {}

-- 加载分片：每项是一个函数，按顺序一小段一小段执行。
local steps = {}
local step_i = 0
local done = true

-- 开始：登记步骤。字体在 on_load 里当场全部开好（on_load 的 2000 ms 预算足够开十几档），
-- 只在第一帧之后分片做读卡表、装存档；这样首帧不会再现读字体。
function M.begin(ctx)
  step_i = 0
  steps = {}

  -- ① 字体：只开主页首帧马上要用的那几档（其余由各页面进页时预热）
  -- 每开一个字号都要从存储卡读一次字体文件，一次开太多会拖长 on_load，
  -- 超过 2000 ms 就直接结束会话（闪退）。这里只开最小的必备档，
  -- 大字号（倒计时、标题）由 home.warm_fonts 在进入主页时补。
  do
    local u = ctx.screen.height / 800
    local seen = {}
    local base = { 12, 15, 19, 22 }
    for _, v in ipairs(base) do
      local px = math.max(8, math.min(96, math.floor(v * u + 0.5)))
      if not seen[px] then
        seen[px] = true
        Kit.font(ctx, px)
      end
    end
    -- 数字专用字号（金币数、顶栏时钟）
    for _, v in ipairs({ 22, 24 }) do
      local px = math.max(8, math.min(96, math.floor(v * u + 0.5)))
      Kit.font(ctx, px, "0123456789:")
    end
  end

  -- ② 卡表：读 data/cards.tsv（170 行，一次性读完很快，但只读一次）
  steps[#steps + 1] = function()
    Cards.load(ctx)
  end

  -- ③ 存档与今日数据：进度、金币、皮肤、桌宠一次性装回
  steps[#steps + 1] = function()
    Game.init(ctx)
    Game.refresh_today(ctx)
  end

  -- ④ 番茄钟素材：提前解一次，保证进主页时它已经就绪。
  -- 这样首次打开看到的是开场那句「正在加载中…」，加载完成直接上真番茄钟，
  -- 不会出现「主页已经画出来、番茄钟却还没准备好」的中间态。
  -- 取不到也不在这里报错：主页那边有加载中/兜底两条退路。
  steps[#steps + 1] = function()
    pcall(function() return ctx.package:image("tomato_clock") end)
  end

  done = (#steps == 0)
  return done
end

-- 一次性完成剩下的所有步骤，返回 true 表示全部加载完。
-- 这些步骤很轻（读 170 行卡表 + 装一次存档），耗时远低于一帧预算，
-- 所以不必拆成多帧——多帧期间画面内容一样会被合并，反而停在提示画面。
function M.finish(ctx)
  if done then return true end
  while step_i < #steps do
    step_i = step_i + 1
    local fn = steps[step_i]
    if fn then pcall(fn) end
  end
  steps = {}
  done = true
  return true
end

-- 兼容旧调用名
function M.step(ctx)
  return M.finish(ctx)
end

function M.finished()
  return done
end

-- 画「正在加载中」提示：只用一个字号、一行字，不读图、不排版，绝不会再触发加载。
function M.draw(ctx, g)
  local w, h = g:size()
  g:clear()
  local text = ctx.i18n:t("app.loading")
  local ok, f = pcall(function() return Kit.font(ctx, 24) end)
  if not ok or not f then
    f = ctx.fonts.medium
  end
  Kit.text(g, w // 2, h // 2, text,
    { font = f, align = "center", valign = "middle" })
end

return M
