-- 图鉴：默认只显示已获得的卡；顶部一栏筛选（全部 / R / SR / SSR / NBR / 圣诞）。
-- 未得卡不再占用格子，只显示自己抽到过的；点一格弹出详情弹窗：返回 / 设为桌宠。
local Game = require("app.game")
local Cards = require("app.cards")
local Kit = require("app.kit")
local Cfg = require("app.config")
local Retention = require("app.retention")
local Ach = require("app.achievements")
local Sheet = require("app.album_sheet")
local Fallback = require("app.album_fallback")
local Stats = require("app.album_stats")

local M = {}
local router
local sel = 1
local key_mode = false
local filter = "all"          -- all / R / SR / SSR / NBR / xmas
local query = ""            -- 搜索词：按名字或编号找卡，非空时优先于筛选栏
local editing = nil        -- 停靠输入：正在编辑的搜索框

local function font(ctx, px) return Kit.font(ctx, px) end
local function t(ctx, key, p) return ctx.i18n:t(key, p) end

-- 搜索词归一：去首尾空白、拉丁字母转小写（编号 r01 输 R01 也能找到）。
local function norm_q(q)
  local s = (q or ""):gsub("^%s+", ""):gsub("%s+$", "")
  s = s:gsub("[A-Z]", function(ch) return ch:lower() end)
  return s
end

-- 一个卡是否命中搜索词：名字包含 或 编号包含。
local function matches_query(c, q)
  if q == "" then return true end
  if (c.name or ""):find(q, 1, true) then return true end
  local id = (c.id or ""):gsub("[A-Z]", function(ch) return ch:lower() end)
  return id:find(q, 1, true) ~= nil
end

-- 按 UTF-8 字符切分；按字数硬切行（最多 max_lines 行，超出并入末行）
local function wrap_chars(s, per, max_lines)
  local cs = {}
  local i, n = 1, #s
  while i <= n do
    local b = s:byte(i)
    local len = 1
    if b >= 0xF0 then len = 4
    elseif b >= 0xE0 then len = 3
    elseif b >= 0xC0 then len = 2 end
    if i + len - 1 > n then len = n - i + 1 end
    cs[#cs + 1] = s:sub(i, i + len - 1)
    i = i + len
  end
  local out = {}
  local line = {}
  for _, ch in ipairs(cs) do
    line[#line + 1] = ch
    if #line >= per then
      out[#out + 1] = table.concat(line)
      line = {}
    end
  end
  if #line > 0 then out[#out + 1] = table.concat(line) end
  if #out == 0 then out[1] = "" end
  -- 最多 max_lines 行，多余的并入最后一行
  if max_lines and #out > max_lines then
    local keep = {}
    for k = 1, max_lines - 1 do keep[k] = out[k] end
    keep[max_lines] = table.concat(out, "", max_lines)
    return keep
  end
  return out
end

-- 碎片小菱形（代码画，不用素材）。
local function shard_icon(g, cx, cy, d, color)
  local h = d // 2
  g:polygon({ cx, cy - h, cx + h, cy, cx, cy + h, cx - h, cy },
    { fill = true, color = color or Cfg.INK })
end
M.shard_icon = shard_icon

local COLS = 3
local PP = 9                   -- 一页 9 格

-- 筛选后的已获得列表（只含已拥有的卡）。
-- 顺序按章节：第一至四章按等级（R/SR/SSR/NBR），第五章圣诞限定。
local function chapter_of(c)
  if c.series == "xmas" then return 5 end
  if c.rarity == "R" then return 1 end
  if c.rarity == "SR" then return 2 end
  if c.rarity == "SSR" then return 3 end
  if c.rarity == "NBR" then return 4 end
  return 1
end

local function filtered_list(ctx)
  local out = {}
  -- 取不到获得顺序（旧存档/数据异常）就用空表：卡照样全部列出来，
  -- 只是顺序退回按编号排，不让一个字段把整页拖成空白。
  local order_map = {}
  do
    local ok, om = pcall(Game.order_map, ctx)
    if ok and type(om) == "table" then order_map = om end
  end
  local q = norm_q(query)
  for _, c in ipairs(Cards.list) do
    local owned = Game.owned(ctx, c.id)
    local match
    if q ~= "" then
      -- 搜索优先：名字或编号命中就列出来（已得与未得都列，方便找到再兑换）
      match = matches_query(c, q)
    elseif filter == "unowned" then
      -- 「未得」：列还没拥有的卡
      match = not owned
    elseif filter == "wish" then
      -- 「许愿」：只显示当前许愿卡（一次一张）
      match = Game.wish(ctx) == c.id
    elseif owned then
      match = filter == "all"
        or (filter == "xmas" and c.series == "xmas")
        or (filter ~= "xmas" and c.rarity == filter)
    end
    if match then out[#out + 1] = c end
  end
  table.sort(out, function(a, b)
    local ca, cb = chapter_of(a), chapter_of(b)
    if ca ~= cb then return ca < cb end
    local oa, ob = order_map[a.id] or 1e9, order_map[b.id] or 1e9
    if oa ~= ob then return oa < ob end
    return a.id < b.id
  end)
  return out
end

local function page_of(i) return math.floor((i - 1) // PP) + 1 end

-- 按章节分组：返回 { chap, list, pages } 的章节块列表；每个章节自己分页。
local function chapter_blocks(ctx)
  local list = filtered_list(ctx)
  local blocks = {}
  local cur = nil
  for _, c in ipairs(list) do
    local ch = chapter_of(c)
    if not cur or cur.chap ~= ch then
      cur = { chap = ch, list = {} }
      blocks[#blocks + 1] = cur
    end
    cur.list[#cur.list + 1] = c
  end
  for _, b in ipairs(blocks) do
    b.pages = math.max(1, math.ceil(#b.list / PP))
  end
  return blocks
end

-- 把全局下标 sel 换算成 (章节块, 块内页码)
local function locate(blocks, sel)
  local acc = 0
  for bi, b in ipairs(blocks) do
    if sel <= acc + #b.list then
      local off = sel - acc
      return bi, math.floor((off - 1) // PP) + 1
    end
    acc = acc + #b.list
  end
  return #blocks, 1
end

-- 某章节已拥有 / 总数（主线按等级，第五章圣诞）
local function chapter_stats(ctx, chap)
  local cfg = Cfg.CHAPTERS[chap]
  local got, need = 0, 0
  for _, c in ipairs(Cards.list) do
    local in_chap = (cfg.series == "xmas" and c.series == "xmas")
      or (cfg.series == "main" and c.series == "main" and c.rarity == cfg.rarity)
    if in_chap then
      need = need + 1
      if Game.owned(ctx, c.id) then got = got + 1 end
    end
  end
  return got, need
end

-- 章节标题带：用代码画的粗横线 + 黑底白字编号 + 章节名，不用新图。
local function draw_chapter_band(ctx, g, L, chap, got, need)
  local y = L.grid_top - 30
  local f = font(ctx, 17)
  local label = t(ctx, Cfg.CHAPTERS[chap].key)
  -- 左侧黑方块写章号（1–5，与章节顺序一致）
  local num = tostring(chap)
  local nf = font(ctx, 13)
  local bx, bw2 = L.left, 24
  g:rect(bx, y - bw2 // 2, bw2, bw2, { fill = true, radius = 4 })
  Kit.text(g, bx + bw2 // 2, y, num, { font = nf, align = "center", color = Cfg.PAPER })
  -- 章节名
  local nx = bx + bw2 + 8
  local cnt = string.format("%d/%d", got, need)
  local cf = font(ctx, 13, "0123456789/")
  local maxw = L.w - bw2 - 8 - cf:measure(cnt) - 12
  Kit.text(g, nx, y, label, { font = Kit.fit(ctx, label, 17, maxw) })
  Kit.text(g, L.right, y, cnt, { font = cf, align = "right", tabular = true })
  -- 章末双线分隔：像图鉴的印刷分节
  Kit.rule(g, L.left, y + 13, L.w)
  return y + 24
end

local function layout(ctx)
  local L = Kit.frame(ctx)
  local gap = Cfg.S.md          -- 宫格间距加大，格子之间留出呼吸
  L.title_y = L.top + 26
  -- 左上角箭头返回按钮：44x44 的点按区，点一下回主页
  L.back = { x = L.left, y = L.top + 2, w = 44, h = 44 }
  -- 顶部两个按钮：加高到 44，点按区域够大（宽度 96 已够放下「标本柜 / 成就」）
  local bw2, bh2 = 96, 44
  L.ach = { x = L.right - bw2, y = L.top + 2, w = bw2, h = bh2 }
  L.cab = { x = L.right - bw2 * 2 - 8, y = L.top + 2, w = bw2, h = bh2 }
  -- 标题跟在箭头后面，右端不压到「标本柜」
  L.title_x = L.left + 52
  L.title_maxw = math.max(80, L.cab.x - 10 - L.title_x)

  -- 筛选栏：一排 8 枚胶囊（全部 / R / SR / SSR / NBR / 圣诞 / 许愿 / 未得），字号与高度都加大
  L.filter_y = L.top + 58
  L.filter_h = 44
  local filters = { "all", "R", "SR", "SSR", "NBR", "xmas", "wish", "unowned" }
  local gap2 = 6
  local fw = (L.w - gap2 * (#filters - 1)) // #filters
  L.filters = {}
  local x = L.left
  for i, fid in ipairs(filters) do
    L.filters[i] = { id = fid, x = x, y = L.filter_y, w = fw, h = L.filter_h }
    x = x + fw + gap2
  end

  -- 搜索框：整宽一条，点一下弹出输入键盘，按名字或编号找卡
  L.search = { x = L.left, y = L.filter_y + L.filter_h + 8, w = L.w, h = 38 }
  -- 有搜索词时右端出现清除按钮，点按区独立且够大
  L.clear = { x = L.search.x + L.search.w - 40, y = L.search.y, w = 40, h = L.search.h }

  -- 收集度小瓶 + 两系列进度（碎片行由 draw_collection_stat 自己排）
  L.stat_y = L.search.y + L.search.h + 12
  L.bar_label_y = L.stat_y + 52
  L.bar_y = L.bar_label_y + 17

  L.grid_top = L.bar_y + 58
  L.grid_bottom = L.bottom - 74      -- 给底部翻页器和品牌水印带留出空间
  L.cell_w = (L.w - gap * (COLS - 1)) // COLS
  local rows = 3
  L.cell_h = math.max(96, (L.grid_bottom - L.grid_top - gap * (rows - 1)) // rows)

  -- 底部：翻页（左/右）+ 页码，按钮加大；上方留一条给品牌水印带
  local aw, ah = 60, 44
  L.page_y = L.bottom - ah - 24
  L.prev = { x = L.left, y = L.page_y, w = aw, h = ah }
  L.next = { x = L.right - aw, y = L.page_y, w = aw, h = ah }

  -- 详情弹窗：更大，卡图放顶部
  local sw2 = math.min(432, ctx.screen.width - 48)
  local sh2 = math.min(560, ctx.screen.height - 96)
  L.sheet = {
    x = (ctx.screen.width - sw2) // 2,
    y = (ctx.screen.height - sh2) // 2,
    w = sw2, h = sh2,
  }
  return L
end

function M.enter(ctx, r, param)
  router = r
  sel = 1
  key_mode = not ctx.input.pointer
  Sheet.close()
  -- 进图鉴一律从干净状态开始：把可能残留的全屏弹层收掉，
  -- 否则上一层留下的遮罩会把整个图鉴页盖成一片空白。
  if Ach.is_open() then Ach.close(ctx) end
  filter = "all"
  query = ""
  editing = nil
end

-- 离开页面时收掉键盘，避免回主页还挂着输入条
function M.leave(ctx)
  if editing then
    editing:close()
    editing = nil
  end
end

-- 打开搜索：停靠输入，边打边筛（打字时就更新列表）
local function start_search(ctx)
  if editing then return end
  local L = layout(ctx)
  local r = L.search
  editing = ctx.input:edit({
    rect = { x = r.x + 12, y = r.y + 5, w = r.w - 56, h = r.h - 10 },
    text = query,
    placeholder = t(ctx, "album.search_ph"),
    max_chars = 24,
    enter = "done",
    on_change = function(c, text)
      query = text or ""
      sel = 1
      c:invalidate()
    end,
    on_end = function(c, text, how)
      query = text or query
      editing = nil
      sel = 1
      c:invalidate()
    end,
  })
end

-- 卡片格：已得显示完整卡图 + 等级徽章 + 名字；未得显示剪影占位（黑底白轮廓+问号）。
local function draw_slot(ctx, g, r, c, focused, chosen)
  local owned = Game.owned(ctx, c.id)
  -- 统一标本框：外框 + 内衬细框；聚焦时外套加粗圈
  Kit.specimen_box(g, r, {
    line_width = chosen and Cfg.S.line_bold or Cfg.S.line,
    focused = focused,
  })

  local name_h = 22
  local pad = 5
  local img_area = { x = r.x + pad, y = r.y + pad, w = r.w - pad * 2, h = r.h - name_h - pad * 2 }

  local img = owned and Kit.image(ctx, c.id)
  if img then
    local s = math.min(img_area.w / img.width, img_area.h / img.height, 1)
    local dw, dh = math.floor(img.width * s), math.floor(img.height * s)
    g:image(img, img_area.x + (img_area.w - dw) // 2,
      img_area.y + (img_area.h - dh) // 2, { w = dw, h = dh })
    Kit.rarity_badge(g, r.x + 3, r.y + 3, c.rarity, font(ctx, 10), false)
  else
    -- 未得卡：黑色剪影占位 + 问号（等级徽章用黑底白字，黑底上也读得清）
    local inner = { x = img_area.x + 4, y = img_area.y + 4, w = img_area.w - 8, h = img_area.h - 8 }
    g:rect(r.x + 2, r.y + 2, r.w - 4, r.h - name_h - 4, { fill = true, color = Cfg.INK, radius = Cfg.S.radius - 2 })
    Kit.text(g, inner.x + inner.w // 2, inner.y + inner.h // 2, "?",
      { font = font(ctx, 30), align = "center", color = Cfg.PAPER })
    Kit.rarity_badge(g, r.x + 3, r.y + 3, c.rarity, font(ctx, 10), true)
  end

  -- 心愿卡标记：右上角一颗实心星，不写字
  if Game.wish(ctx) == c.id then
    local sx, sy, R = r.x + r.w - 15, r.y + 15, 8
    local pts = {}
    for k = 0, 9 do
      local a = -math.pi / 2 + k * math.pi / 5
      local rad = (k % 2 == 0) and R or math.max(2, R // 3)
      pts[#pts + 1] = sx + math.cos(a) * rad
      pts[#pts + 1] = sy + math.sin(a) * rad
    end
    g:polygon(pts, { fill = true })
  end

  g:text(r.x + r.w // 2, r.y + r.h - name_h // 2 - 4, c.name,
    { font = Kit.fit(ctx, c.name, 13, r.w - 10), align = "center", valign = "middle" })
end

-- 详情弹窗：卡图 + 名字 + 等级 + 简介 + 两按钮（返回 / 设为桌宠）。


-- 翻一页（d=1 下一页，d=-1 上一页），按章节分块，走完一章接下一章。
local function turn_page(ctx, d)
  local list = filtered_list(ctx)
  if #list == 0 then return end
  local blocks = chapter_blocks(ctx)
  local bi, page = locate(blocks, sel)
  local b = blocks[bi]
  if not b then return end
  local pages = b.pages
  if d > 0 then
    if page < pages then
      local acc = 0
      for k = 1, bi - 1 do acc = acc + #blocks[k].list end
      sel = acc + page * PP + 1
      if sel > acc + #b.list then sel = acc + #b.list end
    elseif bi < #blocks then
      local acc = 0
      for k = 1, bi do acc = acc + #blocks[k].list end
      sel = acc + 1
    else
      sel = 1
    end
  else
    if page > 1 then
      local acc = 0
      for k = 1, bi - 1 do acc = acc + #blocks[k].list end
      sel = acc + (page - 2) * PP + 1
    elseif bi > 1 then
      local acc = 0
      for k = 1, bi - 2 do acc = acc + #blocks[k].list end
      local pb = blocks[bi - 1]
      sel = acc + (pb.pages - 1) * PP + 1
    else
      local acc = 0
      for k = 1, #blocks - 1 do acc = acc + #blocks[k].list end
      local lb = blocks[#blocks]
      sel = acc + (lb.pages - 1) * PP + 1
    end
  end
  ctx:invalidate()
end

function M.on_key(ctx, ev)
  if ev.key == "back" then
    if ev.phase ~= "up" then return true end
    if Sheet.is_open() then
      Sheet.close()
      ctx:invalidate()
      return true
    end
    router.go(ctx, "home")
    return true
  end
  if ev.phase ~= "down" then return true end
  key_mode = true

  if Sheet.is_open() then return Sheet.on_key(ctx, ev) end

  local list = filtered_list(ctx)
  if #list == 0 then
    -- 搜不到结果时，左键仍能回到搜索框改关键词
    if ev.key == "left" then start_search(ctx) end
    return true
  end
  -- 左右：切换筛选；上下：翻宫格
  if ev.key == "left" or ev.key == "right" then
    local fids = { "all", "R", "SR", "SSR", "NBR", "xmas", "wish", "unowned" }
    local idx = 1
    for i, fid in ipairs(fids) do if fid == filter then idx = i end end
    if ev.key == "left" then idx = idx - 1 else idx = idx + 1 end
    -- 已在第一个筛选（全部）再按左：打开搜索输入（键盘机也能按名字/编号找卡）
    if ev.key == "left" and filter == "all" then
      start_search(ctx)
      return true
    end
    if idx < 1 then idx = 1 elseif idx > #fids then idx = #fids end
    if fids[idx] ~= filter then
      filter = fids[idx]
      sel = 1
      ctx:invalidate()
    end
    return true
  end
  local d = 0
  if ev.key == "up" then d = -COLS
  elseif ev.key == "down" then d = COLS end
  -- 已是最上面一行再按上：打开成就（键盘也能进，设备只有上下、返回两键）
  if ev.key == "up" and sel <= COLS then
    Ach.open_panel(ctx)
    return true
  end
  -- 翻页键：翻页器投递为 up/down。在最后一页的最后一行再按下 = 下一页；
  -- 在列表末尾按下 = 回到第一页。这样翻页键不用额外按键就能翻。
  if ev.key == "down" and sel >= #list then
    turn_page(ctx, 1)
    return true
  end
  if d ~= 0 then
    local pos = sel + d
    if pos < 1 then pos = 1 elseif pos > #list then pos = #list end
    sel = pos
    ctx:invalidate()
    return true
  end
  if ev.key == "ok" then
    local c = list[sel]
    if c then
      Sheet.open(ctx, c)
      ctx:invalidate()
    end
  end
  return true
end


function M.input(ctx, ev)
  if ev.type == "key" then
    if Ach.is_open() then return Ach.on_key(ctx, ev) end
    return M.on_key(ctx, ev)
  end
  -- 触摸与主页一致：按下就执行（墨水屏一帧约 0.7s，等抬手会显得没反应）。
  -- 只在 down 阶段执行一次，随后抬手的 up 阶段在这里被吃掉，不会重复触发。
  if ev.phase ~= "down" then return true end
  if Ach.is_open() then return Ach.input(ctx, ev) end
  key_mode = false
  local L = layout(ctx)

  if Sheet.is_open() then return Sheet.tap(ctx, ev, L) end

  -- 左上角箭头：回主页
  if Kit.hit(L.back, ev.x, ev.y) then
    router.go(ctx, "home")
    return true
  end

  -- 搜索框：右端清除，其余位置打开输入
  if Kit.hit(L.search, ev.x, ev.y) then
    if norm_q(query) ~= "" and Kit.hit(L.clear, ev.x, ev.y) then
      query = ""
      sel = 1
      ctx:invalidate()
      return true
    end
    start_search(ctx)
    return true
  end

  -- 「标本柜」入口
  if Kit.hit(L.cab, ev.x, ev.y) then
    router.go(ctx, "cabinet")
    return true
  end

  -- 「成就」按钮
  if Kit.hit(L.ach, ev.x, ev.y) then
    Ach.open_panel(ctx)
    return true
  end

  -- 筛选栏
  for _, b in ipairs(L.filters) do
    if Kit.hit(b, ev.x, ev.y) then
      if filter ~= b.id then
        filter = b.id
        sel = 1
        ctx:invalidate()
      end
      return true
    end
  end

  local list = filtered_list(ctx)
  local blocks = chapter_blocks(ctx)
  local bi, page = locate(blocks, sel)
  local b = blocks[bi]
  local pages = b and b.pages or 1
  if Kit.hit(L.prev, ev.x, ev.y) and (#blocks > 1 or pages > 1) then
    if page > 1 then
      -- 上一页（同一章内）
      local acc = 0
      for k = 1, bi - 1 do acc = acc + #blocks[k].list end
      sel = acc + (page - 2) * PP + 1
    elseif bi > 1 then
      -- 跳到上一章末页
      local acc = 0
      for k = 1, bi - 2 do acc = acc + #blocks[k].list end
      local pb = blocks[bi - 1]
      sel = acc + (pb.pages - 1) * PP + 1
    else
      -- 已在最前：循环到最后一章末页
      local acc = 0
      for k = 1, #blocks - 1 do acc = acc + #blocks[k].list end
      local lb = blocks[#blocks]
      sel = acc + (lb.pages - 1) * PP + 1
    end
    ctx:invalidate()
    return true
  end
  if Kit.hit(L.next, ev.x, ev.y) and (#blocks > 1 or pages > 1) then
    if page < pages then
      local acc = 0
      for k = 1, bi - 1 do acc = acc + #blocks[k].list end
      sel = acc + page * PP + 1
      if sel > acc + #b.list then sel = acc + #b.list end
    elseif bi < #blocks then
      -- 下一章首页
      local acc = 0
      for k = 1, bi do acc = acc + #blocks[k].list end
      sel = acc + 1
    else
      sel = 1
    end
    ctx:invalidate()
    return true
  end

  -- 宫格命中（章节带下方起排）
  local band_bottom = L.grid_top - 30 + 22
  for i = 1, PP do
    local idx = (page - 1) * PP + i
    if idx > #list then break end
    local col = (i - 1) % COLS
    local row = (i - 1) // COLS
    local x = L.left + col * (L.cell_w + Cfg.S.sm)
    local y = band_bottom + row * (L.cell_h + Cfg.S.sm)
    local acc = 0
    for k = 1, bi - 1 do acc = acc + #blocks[k].list end
    if idx <= #b.list and Kit.hit({ x = x, y = y, w = L.cell_w, h = L.cell_h }, ev.x, ev.y) then
      sel = acc + idx
      Sheet.open(ctx, b.list[idx])
      ctx:invalidate()
      return true
    end
  end
  return true
end

local FILTER_LABELS = { all = "album.filter.all", R = "album.filter.R", SR = "album.filter.SR", SSR = "album.filter.SSR", NBR = "album.filter.NBR", xmas = "album.filter.xmas", wish = "album.filter.wish", unowned = "album.filter.unowned" }

-- 分段绘制的容错：某一块（角标、徽章、格子）出错时只跳过那一块，
-- 不让一个异常把整页拖成只剩水印的空白。返回第一个返回值，失败时返回 nil。
local function try(fn, ...)
  local ok, a = pcall(fn, ...)
  if ok then return a end
  return nil
end

-- 图鉴页主体：M.draw 把它包在 pcall 里跑，出错时换骨架兜底。
-- 必须声明在 M.draw 之前，否则 M.draw 里的引用会是 nil。
local draw_page

function M.draw(ctx, g)
  g:clear()
  -- 整页保护：图鉴页任何一块数据出错都不允许留下白屏。
  -- 先在 pcall 里画完主体；真出错时用骨架兜底重画一遍，
  -- 保证标题、筛选、搜索框这些固定部分一定在。
  local ok = pcall(draw_page, ctx, g)
  if not ok then
    pcall(Fallback.draw, ctx, g)
  end
end

draw_page = function(ctx, g)
  if ctx.budget then ctx.budget:extend() end
  Game.refresh_today(ctx)
  local L = layout(ctx)
  local list = filtered_list(ctx)
  local owned_n = Game.owned_count(ctx)
  local total_n = Cards.total()

  -- 页头 + 双线分隔
  -- ① 左上角箭头返回按钮（回主页）：统一用描边框加左箭头，不写文字
  Kit.back_arrow(g, L.back)

  local title = t(ctx, "album.title")
  Kit.text(g, L.title_x, L.title_y, title,
    { font = Kit.fit(ctx, title, 30, L.title_maxw) })
  Kit.rule(g, L.left, L.title_y + 24, L.w)

  -- 「标本柜」入口（统一胶囊）
  local cab_label = t(ctx, "cab.entry")
  local cab_f = Kit.fit(ctx, cab_label, 17, L.cab.w - 10)
  Kit.pill(g, L.cab, cab_label, false, { font = cab_f, radius = Cfg.S.radius })

  -- 「成就」按钮：统一胶囊，有可领取项时涂黑（带数量）
  local ready = try(Retention.ready_count, ctx) or 0
  local ach_label = t(ctx, "ach.entry")
  if ready > 0 then ach_label = string.format("%s %d", t(ctx, "ach.entry"), ready) end
  local ach_f = Kit.fit(ctx, ach_label, 17, L.ach.w - 10)
  Kit.pill(g, L.ach, ach_label, ready > 0, { font = ach_f, radius = Cfg.S.radius })

  -- 筛选栏：7 个大胶囊（统一标本馆胶囊）
  for _, b in ipairs(L.filters) do
    local active = filter == b.id
    local label = t(ctx, FILTER_LABELS[b.id])
    Kit.pill(g, b, label, active, {
      font = Kit.fit(ctx, label, 18, b.w - 8),
      radius = Cfg.S.radius,
    })
  end

  -- 搜索框：放大镜 + 搜索词/占位文字；有词时右端一个清除叉
  local sb = L.search
  g:rect(sb.x, sb.y, sb.w, sb.h, { radius = Cfg.S.radius, line_width = Cfg.S.line })
  local my = sb.y + sb.h // 2
  local mx = sb.x + 20
  g:circle(mx, my - 2, 6, { line_width = Cfg.S.line })
  g:line(mx + 4, my + 2, mx + 10, my + 8, { line_width = Cfg.S.line })
  local qtxt = norm_q(query)
  local qlabel = (qtxt ~= "" and query) or t(ctx, "album.search_ph")
  Kit.text(g, sb.x + 40, my, qlabel,
    { font = Kit.fit(ctx, qlabel, 17, sb.w - 96) })
  if qtxt ~= "" then
    local nx = L.clear.x + L.clear.w // 2
    g:line(nx - 7, my - 7, nx + 7, my + 7, { line_width = Cfg.S.line })
    g:line(nx + 7, my - 7, nx - 7, my + 7, { line_width = Cfg.S.line })
  end

  -- 收集度 + 两系列进度（其中主题组徽章等属于附加信息，出错不影响主体）
  try(Stats.collection_stat, ctx, g, L, owned_n, total_n)
  try(Stats.series_bars, ctx, g, L)

  if #list == 0 then
    Kit.text(g, L.cx, L.grid_top + 90, t(ctx, "album.filter.empty"),
      { font = font(ctx, 18), align = "center" })
  else
    -- 整个宫格块容错：即使某张卡的数据异常，也只少画一个格子，
    -- 不留空白页（标题、筛选、搜索、进度条已经画好了）。
    try(function()
      local blocks = chapter_blocks(ctx)
      local bi, page = locate(blocks, sel)
      local b = blocks[bi] or blocks[#blocks]
      if not b then return end
      -- 章节带
      local got, need = chapter_stats(ctx, b.chap)
      local band_bottom = draw_chapter_band(ctx, g, L, b.chap, got, need)
      local first = (page - 1) * PP
      -- 宫格（章节带下方重新排起）
      local gy = band_bottom
      local pet_id = try(Game.pet, ctx)
      for i = 1, PP do
        local idx = first + i
        if idx > #b.list then break end
        local col = (i - 1) % COLS
        local row = (i - 1) // COLS
        local x = L.left + col * (L.cell_w + Cfg.S.sm)
        local y = gy + row * (L.cell_h + Cfg.S.sm)
        if y + L.cell_h <= L.grid_bottom then
          local r = { x = x, y = y, w = L.cell_w, h = L.cell_h }
          local c = b.list[idx]
          if c then
            try(draw_slot, ctx, g, r, c,
              key_mode and sel == (page - 1) * PP + idx, pet_id == c.id)
          end
        end
      end
      -- 翻页：章内页 + 章间（左右切换章节）
      if #blocks > 1 or b.pages > 1 then
        g:rect(L.prev.x, L.prev.y, L.prev.w, L.prev.h, { radius = Cfg.S.radius, line_width = Cfg.S.line })
        g:rect(L.next.x, L.next.y, L.next.w, L.next.h, { radius = Cfg.S.radius, line_width = Cfg.S.line })
        local cy = L.page_y + L.prev.h // 2
        g:polygon({ L.prev.x + 20, cy, L.prev.x + 40, cy - 11, L.prev.x + 40, cy + 11 }, { fill = true })
        g:polygon({ L.next.x + 40, cy, L.next.x + 20, cy - 11, L.next.x + 20, cy + 11 }, { fill = true })
        local label = string.format("%d/%d", page, b.pages)
        Kit.text(g, L.cx, cy, label, { font = font(ctx, 18, "0123456789/"), align = "center", tabular = true })
      else
        Kit.text(g, L.cx, L.page_y + L.prev.h // 2, t(ctx, "album.hint.touch"),
          { font = font(ctx, 16), align = "center" })
      end
    end)
  end

  Sheet.draw(ctx, g, L)
  Sheet.draw_toast(ctx, g, L)
  -- 弹层只在真的打开时画：残留状态会变成一层全屏遮罩
  if Ach.is_open() then try(Ach.draw, ctx, g) end
end

return M