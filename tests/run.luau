--!strict
-- Runs every rules test under Lune:  lune run tests/run
local process = require("@lune/process")
local Test = require("./Test")

require("./Levels.spec")(Test)
require("./Timers.spec")(Test)
require("./Formation.spec")(Test)
require("./Battle.spec")(Test)
require("./Economy.spec")(Test)
require("./Config.spec")(Test)
require("./Map.spec")(Test)
require("./Profile.spec")(Test)
require("./Social.spec")(Test)
require("./Store.spec")(Test)

if Test.summary() > 0 then
	process.exit(1)
end
