local font_db = {}
local glyph_id = node.id("glyph")
local discretionary_id = node.id("disc")
local glue_id = node.id("glue")

-- discretionary subtypes thar are interesting to us
local disc_explicit_hyphen = 2
local disc_breakpoint = 3

local fm = require("bionic-fonts")
local stopchars = require("bionic-reader-stopchars")

local bold_font_id = false

local function bionic_split_word(current_word)
  -- 1. Spočítáme skutečné znaky (hyfenaci a jiné uzly ignorujeme)
  local char_count = 0
  for _, nd in ipairs(current_word) do
    if nd.id == glyph_id then
      char_count = char_count + 1
    end
  end

  -- Edge case: prázdné nebo pouze speciální uzly
  if char_count == 0 then
    return {}, current_word
  end

  -- 2. Heuristika pro délku tučné části (Bionic Reading styl)
  local bold_len
  if char_count <= 3 then
    bold_len = 1
  elseif char_count <= 6 then
    bold_len = 2
  elseif char_count <= 9 then
    bold_len = 3
  else
    bold_len = 4  -- pro delší slova stačí 3–4 znaky; lze upravit na math.ceil(char_count * 0.35)
  end

  -- 3. Rozdělíme uzly podle počtu zpracovaných glyphů
  local bold_part   = {}
  local normal_part = {}
  local chars_seen  = 0

  for _, nd in ipairs(current_word) do
    if nd.id == glyph_id then
      chars_seen = chars_seen + 1
      if chars_seen <= bold_len then
        table.insert(bold_part, nd)
      else
        table.insert(normal_part, nd)
      end
    else
      -- Hyfenace, kerny, ligatury, mezery apod. → jdou do normální části
      -- (lze přesunout do bold_part, pokud chcete hyfenaci "přitáhnout" k začátku)
      table.insert(normal_part, nd)
    end
  end

  return bold_part, normal_part
end

local function bionic_split_with_hyphens(current_word)
  -- 1. Spočítat skutečné znaky (ignoruje hyfenace, kerny, ligatury atd.)
  local total_glyphs = 0
  for _, nd in ipairs(current_word) do
    if nd.id == glyph_id then total_glyphs = total_glyphs + 1 end
  end
  -- don't split very short words
  if total_glyphs < 3 then return {}, current_word end

  -- 2. Vypočítat ideální pozici řezu (Bionic Reading heuristika)
  local ideal_pos
  if total_glyphs <= 3 then ideal_pos = 1
  elseif total_glyphs <= 6 then ideal_pos = 2
  elseif total_glyphs <= 9 then ideal_pos = 3
  else ideal_pos = 4 end

  -- 3. Najít hyfenaci nejblíže k ideal_pos
  local hyph_idx = nil
  local min_diff = math.huge
  local g_count  = 0

  for i, nd in ipairs(current_word) do
    if nd.id == glyph_id then
      g_count = g_count + 1
    elseif nd.id == discretionary_id then  -- ⚠️ ZDE uprav, pokud používáš nd.subtype == "hyphen" apod.
      local diff = math.abs(g_count - ideal_pos)
      if diff < min_diff then
        min_diff = diff
        hyph_idx = i
      end
      print("hyphenace", hyph_idx)
    end
  end

  -- 4. Rozdělení tabulky
  local bold_part, normal_part = {}, {}
  local current_g = 0

  if hyph_idx then
    -- Řez na hyfenaci (hyphenace padne do normální části, což je typograficky korektní)
    for i, nd in ipairs(current_word) do
      if i < hyph_idx then table.insert(bold_part, nd)
      else table.insert(normal_part, nd) end
    end
  else
    -- Fallback: řez podle počtu znaků
    for _, nd in ipairs(current_word) do
      if nd.id == glyph_id then
        current_g = current_g + 1
        if current_g <= ideal_pos then table.insert(bold_part, nd)
        else table.insert(normal_part, nd) end
      else
        table.insert(normal_part, nd)
      end
    end
  end

  return bold_part, normal_part
end

local function glyphs_to_char(tbl)
  local chars = {}
  for _, node in ipairs(tbl) do
    if node.id == glyph_id then
      table.insert(chars, utf8.char(node.char))
    else
      table.insert(chars, node.subtype)
    end
  end
  return table.concat(chars)
end

local first = true
local function bionic_reader(head)
  if first then
    fm.list_fonts()
  end
  first = false
  local current_word = {}
  local function close_word()
    if #current_word > 0 then
      local bold_part, normal_part = bionic_split_with_hyphens(current_word)
      print(glyphs_to_char(bold_part) .. "|" .. glyphs_to_char(normal_part))
      for _, node in ipairs(bold_part) do
        if node.id == glyph_id then
          local bold_font_id = fm.make_bold(node.font)
          node.font = bold_font_id or node.font
        end
      end

      -- print(table.concat(chars))
    end
    current_word = {}
  end
  for node in node.traverse(head) do
    if node.id == glyph_id then
      local font = node.font
      local char = node.char
      if stopchars[char] then
        close_word()
      else
        table.insert(current_word, node)
      end
    elseif node.id == discretionary_id then
      if node.subtype == disc_explicit_hyphen then
        -- explicity hyphen in the source
        close_word()
      elseif node.subtype == disc_breakpoint then
        table.insert(current_word, node)
      end
    elseif node.id == glue_id then
      close_word()
    end
  end
  close_word()
  return head
end


local bionic = {
  bionic_reader = bionic_reader
}

return bionic


