-- Save to: koreader/patches/2-dpad-l-gestures.lua
-- Anti-ghost-touch firewall + Swipe-only Virtual D-Pad with L-Gestures + Focus Highlight + List Pagination (v5)

-- ============================================================================
-- 1. CONFIGURATION (edit easily on your computer to fine-tune thresholds)
-- ============================================================================
local CFG = {
    ENABLED = true,              -- Set to false to disable without deleting the file
    DEBUG_LOG = false,           -- Set to true to log accepted/rejected gestures to koreader/crash.log
    RAW_SAMPLE_LOGS = 0,         -- Number of raw touch samples to log on startup (for DEAD_ZONES calibration)

    -- Visual focus highlight for D-Pad navigation
    FOCUS_HIGHLIGHT_ENABLED = true,
    FOCUS_STYLE = "invert",      -- "invert" (black bar + white text) or "box" (thick border)
    FOCUS_BORDER_PX = 5,         -- Border thickness in px (used in "box" mode or on already-inverted buttons)

    -- Anti-ghost-touch filters
    MIN_SAMPLES = 4,             -- Minimum continuous points (blocks stationary taps and single-frame noise)
    MAX_JUMP_RATIO = 0.22,       -- Maximum jump between 2 consecutive samples (fraction of screen width)
    MAX_GAP_SEC = 0.8,           -- Maximum time gap between samples before resetting the trace
    MIN_STEP_PX = 2,             -- Ignore micro-jitters smaller than 2 pixels

    -- Straight swipe thresholds (UP, DOWN, LEFT, RIGHT)
    MIN_SWIPE_RATIO = 0.28,      -- Minimum straight swipe length (fraction of screen width)
    STRAIGHT_TOLERANCE = 0.35,   -- Maximum perpendicular drift ratio (0.35 ≈ 19 degrees)
    MAX_SWIPE_PATH_RATIO = 1.35, -- Actual path length / direct distance (rejects erratic scribbles)

    -- L-gesture thresholds (↓ → confirm | ↓ ← back)
    MIN_LEG_RATIO = 0.16,        -- Minimum length for EACH leg of the L (fraction of screen width)
    L_CORNER_TOLERANCE = 0.45,   -- Perpendicular drift tolerance for each leg of the L
    MAX_L_PATH_RATIO = 1.45,     -- Rejects erratic trajectories

    -- Optional dead zones in normalized coordinates (0.0 to 1.0)
    -- Example to ignore a noisy strip along the left edge:
    -- { x1 = 0.0, y1 = 0.0, x2 = 0.12, y2 = 1.0 }
    DEAD_ZONES = {},
}

if not CFG.ENABLED then
    return
end

-- ============================================================================
-- 2. EARLY D-PAD ACTIVATION (must run BEFORE loading any UI modules)
-- ============================================================================
local Device = require("device")
Device.hasDPad = function() return true end
Device.hasKeys = function() return true end

-- ============================================================================
-- 3. LOAD UI AND INPUT MODULES (with D-Pad support already enabled)
-- ============================================================================
local Blitbuffer = require("ffi/blitbuffer")
local FocusManager = require("ui/widget/focusmanager")
local GestureDetector = require("device/gesturedetector")
local Key = require("device/key")
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local logger = require("logger")

local unpack = table.unpack or unpack

local function log(msg, ...)
    if CFG.DEBUG_LOG then
        logger.info("[DPadLGestures] " .. string.format(msg, ...))
    end
end

log("Patch v5 loaded: D-Pad active, focus=%s, key_events=%s.",
    CFG.FOCUS_STYLE, tostring(FocusManager.key_events ~= nil))

-- ============================================================================
-- 4. VISUAL FOCUS HIGHLIGHT (INVERTED BAR OR THICK BORDER)
-- ============================================================================
if CFG.FOCUS_HIGHLIGHT_ENABLED then
    local function drawFocusHighlight(widget, bb, x, y)
        local dim = (type(widget.getSize) == "function" and widget:getSize()) or widget.dimen
        if not dim or not dim.w or not dim.h or dim.w <= 0 or dim.h <= 0 then
            return
        end

        local already_inverted = (type(widget.frame) == "table" and widget.frame.invert)
            or (type(widget[1]) == "table" and widget[1].invert)
            or widget.invert

        if CFG.FOCUS_STYLE == "invert" and not already_inverted then
            bb:invertRect(x, y, dim.w, dim.h)
        else
            bb:paintBorder(x, y, dim.w, dim.h, CFG.FOCUS_BORDER_PX, Blitbuffer.COLOR_BLACK, 0)
        end
    end

    local function wrapItemPaint(item)
        if type(item) ~= "table" or item._dpad_paint_wrapped then
            return
        end
        if type(item.paintTo) ~= "function" then
            return
        end

        local orig_paint = item.paintTo
        item._dpad_paint_wrapped = true
        item.paintTo = function(self, bb, x, y)
            orig_paint(self, bb, x, y)
            if self._dpad_focused then
                local ok, err = pcall(drawFocusHighlight, self, bb, x, y)
                if not ok then
                    logger.err("[DPadLGestures] Focus highlight error: " .. tostring(err))
                end
            end
        end
    end

    local function syncFocusManager(fm)
        if type(fm) ~= "table" then
            return
        end

        local item = nil
        if type(fm.layout) == "table" and type(fm.selected) == "table" then
            local row = fm.layout[fm.selected.y]
            if type(row) == "table" then
                item = row[fm.selected.x]
            end
        end

        if fm._dpad_last_focused and fm._dpad_last_focused ~= item then
            fm._dpad_last_focused._dpad_focused = false
            fm._dpad_last_focused = nil
        end

        if type(item) == "table" then
            wrapItemPaint(item)
            item._dpad_focused = true
            fm._dpad_last_focused = item
        end
    end

    if type(FocusManager.paintTo) == "function" then
        local orig_fm_paint = FocusManager.paintTo
        FocusManager.paintTo = function(self, bb, x, y)
            local ok, err = pcall(syncFocusManager, self)
            if not ok then
                logger.err("[DPadLGestures] Error syncing focus in paintTo: " .. tostring(err))
            end
            return orig_fm_paint(self, bb, x, y)
        end
    end

    if type(FocusManager.moveFocusTo) == "function" then
        local orig_move_focus = FocusManager.moveFocusTo
        FocusManager.moveFocusTo = function(self, ...)
            local res = orig_move_focus(self, ...)
            local ok, err = pcall(function()
                syncFocusManager(self)
                UIManager:setDirty("all", "ui")
            end)
            if not ok then
                logger.err("[DPadLGestures] Error syncing focus in moveFocusTo: " .. tostring(err))
            end
            return res
        end
    end
end

-- ============================================================================
-- 5. GEOMETRY AND TIME UTILITIES
-- ============================================================================
local function dist(x1, y1, x2, y2)
    local dx = x2 - x1
    local dy = y2 - y1
    return math.sqrt(dx * dx + dy * dy)
end

-- Perpendicular distance from point (px, py) to the line through (x1, y1)-(x2, y2)
local function pointToLineDist(px, py, x1, y1, x2, y2)
    local den = dist(x1, y1, x2, y2)
    if den == 0 then
        return 0
    end
    local num = math.abs((y2 - y1) * px - (x2 - x1) * py + x2 * y1 - y2 * x1)
    return num / den
end

local function extractTimeSec(timev)
    if type(timev) == "table" and timev.sec then
        return timev.sec + (timev.usec or 0) / 1000000.0
    end
    return os.clock()
end

local function isInDeadZone(x, y, sw, sh)
    if #CFG.DEAD_ZONES == 0 or sw <= 0 or sh <= 0 then
        return false
    end
    local nx = x / sw
    local ny = y / sh
    for _, z in ipairs(CFG.DEAD_ZONES) do
        if nx >= z.x1 and nx <= z.x2 and ny >= z.y1 and ny <= z.y2 then
            return true
        end
    end
    return false
end

-- ============================================================================
-- 6. TRACE STATE AND GESTURE CLASSIFIER (STRAIGHT SWIPES + L-GESTURES)
-- ============================================================================
local trace = {
    active = false,
    invalid = false,
    tracking_id = nil,
    last_x = nil,
    last_y = nil,
    last_t = nil,
    path_len = 0,
    pts = {},
}

local function resetTrace()
    trace.active = false
    trace.invalid = false
    trace.tracking_id = nil
    trace.last_x = nil
    trace.last_y = nil
    trace.last_t = nil
    trace.path_len = 0
    trace.pts = {}
end

local function recordSample(x, y, t, sw, sh)
    local max_jump_px = sw * CFG.MAX_JUMP_RATIO

    if not trace.active then
        trace.active = true
        trace.invalid = isInDeadZone(x, y, sw, sh)
        trace.last_x = x
        trace.last_y = y
        trace.last_t = t
        trace.path_len = 0
        trace.pts = { { x = x, y = y } }
        if trace.invalid then
            log("Trace discarded: started inside dead zone (x=%.0f, y=%.0f)", x, y)
        end
        return
    end

    if trace.last_t and (t - trace.last_t) > CFG.MAX_GAP_SEC then
        log("Trace reset due to timeout (gap=%.2fs)", t - trace.last_t)
        resetTrace()
        recordSample(x, y, t, sw, sh)
        return
    end

    trace.last_t = t
    if trace.invalid then
        return
    end

    local step = dist(trace.last_x, trace.last_y, x, y)
    if step < CFG.MIN_STEP_PX then
        return
    end

    if step > max_jump_px then
        trace.invalid = true
        log("Trace discarded: sudden jump (%.0fpx > %.0fpx) from (%.0f,%.0f) to (%.0f,%.0f)",
            step, max_jump_px, trace.last_x, trace.last_y, x, y)
        return
    end

    trace.path_len = trace.path_len + step
    trace.last_x = x
    trace.last_y = y
    table.insert(trace.pts, { x = x, y = y })
end

local function classifyTrace(sw)
    local pts = trace.pts
    local n = #pts

    if trace.invalid then
        return nil, "invalid"
    end
    if n < CFG.MIN_SAMPLES then
        return nil, string.format("too_few_points(%d)", n)
    end

    local p1 = pts[1]
    local pN = pts[n]
    local dx = pN.x - p1.x
    local dy = pN.y - p1.y
    local direct_len = dist(p1.x, p1.y, pN.x, pN.y)

    -- A) Try to recognize L-Gesture (↓ → confirm | ↓ ← back)
    local min_leg = sw * CFG.MIN_LEG_RATIO
    if n >= 5 then
        local best_k = nil
        local best_d = -1
        for k = 2, n - 1 do
            local d = pointToLineDist(pts[k].x, pts[k].y, p1.x, p1.y, pN.x, pN.y)
            if d > best_d then
                best_d = d
                best_k = k
            end
        end

        if best_k then
            local pk = pts[best_k]
            local leg1_dx = pk.x - p1.x
            local leg1_dy = pk.y - p1.y
            local leg2_dx = pN.x - pk.x
            local leg2_dy = pN.y - pk.y

            -- Leg 1 must go down (↓); Leg 2 must go right (→) or left (←)
            local leg1_ok = (leg1_dy >= min_leg)
                and (math.abs(leg1_dx) <= leg1_dy * CFG.L_CORNER_TOLERANCE)
            local leg2_ok = (math.abs(leg2_dx) >= min_leg)
                and (math.abs(leg2_dy) <= math.abs(leg2_dx) * CFG.L_CORNER_TOLERANCE)

            if leg1_ok and leg2_ok then
                local ideal_len = dist(p1.x, p1.y, pk.x, pk.y) + dist(pk.x, pk.y, pN.x, pN.y)
                if ideal_len > 0 and trace.path_len <= ideal_len * CFG.MAX_L_PATH_RATIO then
                    if leg2_dx > 0 then
                        return "L_RIGHT", "ok"
                    else
                        return "L_LEFT", "ok"
                    end
                end
            end
        end
    end

    -- B) Try to recognize Straight Swipe (UP, DOWN, LEFT, RIGHT)
    local min_swipe = sw * CFG.MIN_SWIPE_RATIO
    if direct_len < min_swipe then
        return nil, string.format("too_short(%.0fpx)", direct_len)
    end
    if trace.path_len > direct_len * CFG.MAX_SWIPE_PATH_RATIO then
        return nil, "irregular_path"
    end

    local abs_dx = math.abs(dx)
    local abs_dy = math.abs(dy)

    if abs_dx >= min_swipe and abs_dy <= abs_dx * CFG.STRAIGHT_TOLERANCE then
        return (dx > 0) and "RIGHT" or "LEFT", "ok"
    elseif abs_dy >= min_swipe and abs_dx <= abs_dy * CFG.STRAIGHT_TOLERANCE then
        return (dy > 0) and "DOWN" or "UP", "ok"
    end

    return nil, "off_axis_angle"
end

-- ============================================================================
-- 7. CONTEXTUAL DISPATCHER (READING VS. PAGINATED LISTS VS. GENERAL D-PAD)
-- ============================================================================
local function getTopWidget()
    local stack = UIManager._window_stack
    if not stack or #stack == 0 then
        return nil
    end
    local top_entry = stack[#stack]
    return top_entry and top_entry.widget or nil
end

local function isReadingScreen(top)
    return top ~= nil and top.name == "ReaderUI"
end

local function getPaginatedTarget(top)
    if type(top) ~= "table" then
        return nil
    end
    -- FileManager stores its folder/book list in top.file_chooser
    local fc = top.file_chooser
    if type(fc) == "table"
        and type(fc.onNextPage) == "function"
        and type(fc.onPrevPage) == "function"
        and (tonumber(fc.page_num) or 1) > 1
    then
        return fc
    end
    -- Direct paginated menus (History, TOC, Bookmarks, Submenus)
    if type(top.onNextPage) == "function"
        and type(top.onPrevPage) == "function"
        and (tonumber(top.page_num) or 1) > 1
    then
        return top
    end
    return nil
end

local function isCurrentRowSingleColumn(widget)
    local layout = widget and widget.layout
    if type(layout) ~= "table" or #layout == 0 then
        return true
    end
    local sel_y = (type(widget.selected) == "table" and widget.selected.y) or 1
    local row = layout[sel_y] or layout[1]
    if type(row) ~= "table" then
        return true
    end
    return #row <= 1
end

local function turnListPage(target, direction)
    UIManager:nextTick(function()
        local ok, err = pcall(function()
            if direction > 0 then
                target:onNextPage()
            else
                target:onPrevPage()
            end
            UIManager:setDirty("all", "ui")
        end)
        if not ok then
            logger.err("[DPadLGestures] Error paginating list: " .. tostring(err))
        end
    end)
end

local function sendKey(key_name)
    UIManager:nextTick(function()
        local key = Key:new(key_name, {})
        UIManager:sendEvent(Event:new("KeyPress", key))
    end)
end

local function sendAppEvent(event_name, ...)
    local args = { ... }
    UIManager:nextTick(function()
        UIManager:sendEvent(Event:new(event_name, unpack(args)))
    end)
end

local function dispatchGesture(gesture)
    local top = getTopWidget()
    local reading = isReadingScreen(top)
    log("Gesture accepted: %s (reading=%s, top=%s)", gesture, tostring(reading), tostring(top and top.name))

    if reading then
        if gesture == "LEFT" then
            sendAppEvent("GotoViewRel", 1)      -- Next book page
        elseif gesture == "RIGHT" then
            sendAppEvent("GotoViewRel", -1)     -- Previous book page
        elseif gesture == "DOWN" then
            sendAppEvent("ShowMenu")            -- Top menu
        elseif gesture == "UP" then
            sendAppEvent("ShowConfigMenu")      -- Bottom menu
        elseif gesture == "L_RIGHT" then
            sendKey("Press")                    -- Confirm
        elseif gesture == "L_LEFT" then
            sendKey("Back")                     -- Back
        end
    else
        if gesture == "LEFT" or gesture == "RIGHT" then
            local target = getPaginatedTarget(top)
            if target and isCurrentRowSingleColumn(target) then
                log("Paginating list (%s): dir=%d", tostring(target.name or "menu"), (gesture == "LEFT") and 1 or -1)
                turnListPage(target, (gesture == "LEFT") and 1 or -1)
                return
            end
        end

        if gesture == "UP" then
            sendKey("Up")
        elseif gesture == "DOWN" then
            sendKey("Down")
        elseif gesture == "LEFT" then
            sendKey("Left")
        elseif gesture == "RIGHT" then
            sendKey("Right")
        elseif gesture == "L_RIGHT" then
            sendKey("Press")
        elseif gesture == "L_LEFT" then
            sendKey("Back")
        end
    end
end

-- ============================================================================
-- 8. DEFENSIVE ITERATOR + PROTECTED HOOK (always returns an empty table {})
-- ============================================================================
local raw_log_count = 0

local function iterTevs(tevs, callback)
    if type(tevs) ~= "table" then
        return
    end
    if #tevs > 0 then
        for _, tev in ipairs(tevs) do
            if type(tev) == "table" then
                callback(tev, tev.slot or 0)
            end
        end
        return
    end
    if type(tevs[0]) == "table" then
        for k, tev in pairs(tevs) do
            if type(tev) == "table" then
                callback(tev, tev.slot or (type(k) == "number" and k or 0))
            end
        end
        return
    end
    if tevs.x ~= nil or tevs.y ~= nil or tevs.id ~= nil then
        callback(tevs, tevs.slot or 0)
    end
end

local function processTevs(tevs)
    local sw = Device.screen:getWidth()
    local sh = Device.screen:getHeight()

    iterTevs(tevs, function(tev, slot)
        if CFG.DEBUG_LOG and raw_log_count < CFG.RAW_SAMPLE_LOGS then
            raw_log_count = raw_log_count + 1
            log("Raw sample #%d: slot=%s id=%s x=%s y=%s",
                raw_log_count, tostring(slot), tostring(tev.id), tostring(tev.x), tostring(tev.y))
        end

        if slot ~= 0 then
            return
        end

        local t = extractTimeSec(tev.timev)

        if tev.id == -1 then
            if trace.active then
                local gesture, reason = classifyTrace(sw)
                resetTrace()
                if gesture then
                    dispatchGesture(gesture)
                else
                    log("Blocked (%s)", tostring(reason))
                end
            end
        else
            if trace.tracking_id ~= nil and tev.id ~= nil and tev.id ~= trace.tracking_id then
                resetTrace()
            end
            trace.tracking_id = tev.id

            local x = tev.x or trace.last_x
            local y = tev.y or trace.last_y
            if x ~= nil and y ~= nil then
                recordSample(x, y, t, sw, sh)
            end
        end
    end)
end

GestureDetector.feedEvent = function(self, tevs)
    local ok, err = pcall(processTevs, tevs)
    if not ok then
        logger.err("[DPadLGestures] Error processing touch event: " .. tostring(err))
        resetTrace()
    end
    -- Returning an empty table satisfies ipairs() in frontend/device/input.lua
    return {}
end
