-- font_meta.lua
local M = {}
local cache = {}

local function is_math_font(name)
  if not name then return false end
  return name:match("^cmmi") ~= nil
      or name:match("^cmsy") ~= nil
      or name:match("^cmex") ~= nil
      or name:match("[Mm]ath") ~= nil
end

local function detect_from_name(name, slant)
  if not name then return false, false end
  local is_bold = (
    name:match("bx%d")    ~= nil or  -- cmbx10, lmbx10
    name:match("^cmb%a")  ~= nil or  -- cmbsy
    name:match("[Bb]old") ~= nil or
    name:match("[Hh]eavy") ~= nil or
    name:match("[Bb]lack") ~= nil
  )
  local is_italic = false
  if not is_math_font(name) then
    is_italic = (
      name:match("[Ii]talic")  ~= nil or
      name:match("[Oo]blique") ~= nil or
      name:match("[Ss]lant")   ~= nil or
      name:match("ti%d")       ~= nil or  -- cmti10
      name:match("sl%d")       ~= nil or  -- cmsl10
      name:match("ssi%d")      ~= nil or  -- cmssi10
      (slant ~= nil and slant > 0)
    )
  end
  return is_bold, is_italic
end

function M.get(font_id)
  if cache[font_id] then return cache[font_id] end

  local f = font.getfont(font_id)
  if not f then
    local empty = { valid=false, is_bold=false, is_italic=false,
                    is_math=false, weight=400, size_pt=0, name="" }
    cache[font_id] = empty
    return empty
  end

  local slant = f.parameters and f.parameters.slant or 0
  local info = {
    valid      = true,
    id         = font_id,
    name       = f.name or "",
    size_pt    = (f.size or 0) / 65536,
    is_bold    = false,
    is_italic  = false,
    is_math    = is_math_font(f.name),
    weight     = 400,       -- číselná hodnota, jen u OTF
    familyname = nil,       -- jen u OTF
    fullname   = f.fullname,
    filename   = f.filename,
    source     = "name-heuristic",
  }

  if f.filename and f.filename ~= "" then
    -- OTF/TTF: metadata přímo z fontového souboru
    local ok, ft = pcall(fontloader.open, f.filename)
    if ok and ft then
      local ok2, meta = pcall(fontloader.to_table, ft)
      pcall(fontloader.close, ft)
      if ok2 and meta then
        local w = meta.pfminfo and meta.pfminfo.weight or 0
        local a = tonumber(meta.italicangle) or 0
        info.weight     = w > 0 and w or 400
        info.is_bold    = w >= 600
        info.is_italic  = a ~= 0
        info.familyname = meta.familyname
        info.fullname   = meta.fullname or f.fullname
        info.source     = "fontloader"
      end
    end
    if info.source ~= "fontloader" then
      info.is_bold, info.is_italic = detect_from_name(f.filename, nil)
      info.source = "filename-heuristic"
    end
  else
    -- TFM/PFB: heuristika ze jména + slant parametr
    info.is_bold, info.is_italic = detect_from_name(f.name, slant)
  end

  cache[font_id] = info
  return info
end

function M.load_bold_font(info, size_sp)
  -- we assume taht the bold variant has the same name as the original font, but with "Bold" suffix
  -- local font_name =  info.familyname .. " Bold"
  local font_name =  info.fullname .. " Bold"
  print("loading font", font_name, "size", size_pt, "pt =", size_sp, "sp")
  local font_file = fonts.names.resolve(font_name)
  if font_file then
    -- returns number if font already exists, or tfmtable
    -- replace name of the original font with the found filename
    local base_name = font_file:match("([^/\\]+)%.%w+$") or font_file
    -- try to read the font data, if it returns a table, we need to define it as a new font and register it
    local tfmdata = fonts.definers.read(base_name, size_sp)
    if type(tfmdata) == "table" then
      for k,v in pairs(tfmdata.properties) do 
        print("tfmdata", k, v)
      end
      -- LuaTeX function font.define loads a font and retursn font id
      local new_id = font.define(tfmdata)
      -- we need to register the new font in Luaotfload
      fonts.definers.register(tfmdata, new_id)
      print("Bold name", base_name, "->", new_id)
      return new_id
    end
    -- 
    return tfmdata
  end
  return nil
end

function M.print_font_info(id)
    local f = M.get(id)
    print("font id", id, "name", f and f.name or "nil")
    if f then
      local size_pt = string.format("%.1fpt", (f.size or 0) / 65536)
      texio.write_nl(string.format(
        "  [%d] name=%-30s size=%s file=%s ",
         id, f.name or "?", size_pt, f.filename or "?" 
      ))
      local info = M.get(id)
      if info.is_bold then
        if not bold_font_id then
          bold_font_id = id
        end
      end
      for k,v in pairs(info) do
        texio.write_nl(string.format("    %s: %s", k, tostring(v)))
      end

    end
end

function M.list_fonts()
  for id = 1, font.max() do
    M.print_font_info(id)
  end
end


local font_cache = {}

function M.make_bold(font_id)
  if font_cache[font_id] then
    return font_cache[font_id]  -- vrátíme z cache, pokud už jsme hledali tento font
  end
  -- local info = M.get(font_id)
  -- font_cache[font_id] = font_cache[font_id] or font_id  -- uložíme původní font do cache
  -- if not info.valid then return font_id end
  -- if info.is_bold then return font_id end
  -- Zkusíme najít tu samou rodinu, ale s bold variantou
  local cached_info = fonts.hashes.identifiers[font_id]
  local is_bold = detect_from_name(cached_info.fullname)
  if is_bold then
    font_cache[font_id] = font_id  -- už je to bold, uložíme do cache
    return font_id
  end
  -- for k,v in pairs(fonts.hashes.shapes) do print("hashes", k,v) end
  -- for k,v in pairs(cached_info.parameters) do
  --   print("cached_info", k, v)
  -- end
  local new_id = M.load_bold_font(cached_info, cached_info.size)
  if new_id and new_id ~= font_id then
    font_cache[font_id] = new_id  -- uložíme do cache pro rychlejší přístup příště
    return new_id
  end
  -- Pokud nenajdeme vhodný bold, vrátíme původní font
  font_cache[font_id] = font_id  -- uložíme původní font do cache, aby příště už nehledal
  return font_id
end

function M.clear_cache() cache = {} end

return M
