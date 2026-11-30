local M = {}

function M.encode(message)
  return maki.json.encode(message)
end

function M.decode(line)
  if type(line) ~= "string" or line == "" then
    return nil, "empty message"
  end
  local message, err = maki.json.decode(line)
  if not message then
    return nil, "invalid JSON: " .. tostring(err)
  end
  if type(message) ~= "table" then
    return nil, "message is not an object"
  end
  return message
end

return M
