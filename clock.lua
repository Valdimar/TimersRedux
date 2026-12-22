-- Wall-clock time with fractions of a second. os.time() only has whole seconds and os.clock()
-- has no date; the largest difference seen between them is the true offset.
local clock = {}
local offset = os.time() - os.clock()
local count = 0

function clock.tick()
    local seen = os.time() - os.clock()
    if seen > offset or offset - seen > 1.5 then
        offset = seen
    end
end

function clock.now()
    return os.clock() + offset
end

-- creation order for sorting
function clock.seq()
    count = count + 1
    return count
end

return clock
