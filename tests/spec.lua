local th = require("helpers")

th.case("placeholder", function()
  th.eq(1 + 1, 2, "arithmetic still works")
end)

th.report()
print("ACP_SPEC_DONE")
