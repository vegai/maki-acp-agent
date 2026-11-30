local M = {}

function M.run(input, _ctx, config, transport)
  transport = transport or require("maki_acp.transport").new()
  if not transport.run then
    return { llm_output = "acp: not implemented", is_error = true }
  end
  return transport:run(input, config)
end

return M
