kpse.set_program_name("luatex")

local unicode_data = kpse.find_file("UnicodeData.txt")

local codes = {}

local categories = {
  P = true, -- punctuation
  Z = true, -- separator (space)
  S = true, -- symbol
  N = true, -- number
  M = true, -- mark (accents)
  C = true, -- other (control characters)
}

-- we want to get list of all unicode punctuation characters
for line in io.lines(unicode_data) do
  local fields = {}
  for field in line:gmatch("([^;]*)") do
    table.insert(fields, field)
  end
  local codepoint = tonumber(fields[1], 16)
  local category = fields[3]
  -- we should handle also spaces and other non letter codepoints
  local first_letter = category:sub(1,1)
  if categories[first_letter] then
    table.insert(codes, codepoint)
  end
end

print(table.concat(codes, ","))
