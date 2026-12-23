local wow = require("spec.helpers.wow")

describe("Core", function()
	local ns
	before_each(function()
		ns = wow.boot()
	end)
	after_each(function()
		wow.restore()
	end)

	describe("InitDB", function()
		it("fills the defaults into nil, non-table and partial values", function()
			_G.MasterAnglerDB = nil
			ns.InitDB()
			assert.equals(1, _G.MasterAnglerDB.version)
			assert.is_false(_G.MasterAnglerDB.minimap.hide)
			assert.is_table(_G.MasterAnglerDB.settings)
			assert.is_table(_G.MasterAnglerDB.chars)

			_G.MasterAnglerDB = "broken"
			ns.InitDB()
			assert.is_table(_G.MasterAnglerDB)
			assert.is_false(_G.MasterAnglerDB.minimap.hide)

			_G.MasterAnglerDB = { minimap = { minimapPos = 10 }, chars = "bad" }
			ns.InitDB()
			assert.equals(10, _G.MasterAnglerDB.minimap.minimapPos)
			assert.is_false(_G.MasterAnglerDB.minimap.hide)
			assert.is_table(_G.MasterAnglerDB.chars)
		end)

		it("stamps the current version over a non-number version", function()
			_G.MasterAnglerDB = { version = "2" }
			ns.InitDB()
			assert.is_false(ns.readOnly)
			assert.equals(1, _G.MasterAnglerDB.version)
		end)

		it("keeps stored values", function()
			_G.MasterAnglerDB = { minimap = { hide = true } }
			ns.InitDB()
			assert.is_true(_G.MasterAnglerDB.minimap.hide)
		end)

		it("leaves a newer DB unchanged, sets read-only and warns once", function()
			_G.MasterAnglerDB = { version = 2 }
			ns.InitDB()
			ns.InitDB()
			assert.is_true(ns.readOnly)
			assert.is_nil(_G.MasterAnglerDB.minimap)
			assert.equals(2, _G.MasterAnglerDB.version)
			assert.equals(1, #_G.DEFAULT_CHAT_FRAME.lines)
		end)

		it("runs on ADDON_LOADED for this addon only", function()
			_G.MasterAnglerDB = nil
			ns.events.scripts.OnEvent(ns.events, "ADDON_LOADED", "Other")
			assert.is_nil(_G.MasterAnglerDB)
			ns.events.scripts.OnEvent(ns.events, "ADDON_LOADED", "MasterAngler")
			assert.is_table(_G.MasterAnglerDB)
		end)
	end)

	describe("CharKey", function()
		local GUID = "Player-1-0000000A"

		it("is the player GUID", function()
			assert.equals(GUID, ns.CharKey())
		end)

		it("does not need the realm name", function()
			wow.player.realm = ""
			assert.equals(GUID, ns.CharKey())
		end)

		it("returns nil for a nil, empty, secret or non-player GUID", function()
			wow.player.guid = nil
			assert.is_nil(ns.CharKey())
			wow.player.guid = ""
			assert.is_nil(ns.CharKey())
			wow.player.guid = "Creature-0-1-2-3-4-5"
			assert.is_nil(ns.CharKey())
			wow.player.guid = wow.markSecret("Player-1-0000000B")
			assert.is_nil(ns.CharKey())
		end)
	end)

	describe("Char", function()
		local GUID = "Player-1-0000000A"

		before_each(function()
			_G.MasterAnglerDB = nil
			ns.InitDB()
		end)

		it("creates the table with defaults and returns the same table again", function()
			local char = ns.Char()
			assert.is_table(char.catches)
			assert.equals(char, ns.Char())
			assert.equals(char, _G.MasterAnglerDB.chars[GUID])
		end)

		it("completes a partial character table", function()
			_G.MasterAnglerDB.chars[GUID] = { catches = "bad" }
			local char = ns.Char()
			assert.is_table(char.catches)
		end)

		it("returns nil without a key or without a DB", function()
			wow.player.guid = nil
			assert.is_nil(ns.Char())
			wow.player.guid = GUID
			_G.MasterAnglerDB = nil
			assert.is_nil(ns.Char())
		end)

		it("repairs a missing chars table", function()
			_G.MasterAnglerDB.chars = nil
			assert.is_table(ns.Char())
		end)

		it("returns nil and does not write in read-only mode", function()
			_G.MasterAnglerDB = { version = 2 }
			ns.InitDB()
			assert.is_nil(ns.Char())
			assert.is_nil(_G.MasterAnglerDB.chars)
			_G.MasterAnglerDB.chars = { [GUID] = { future = true } }
			assert.is_nil(ns.Char())
			assert.same({ future = true }, _G.MasterAnglerDB.chars[GUID])
		end)
	end)

	describe("AdoptLegacyChar", function()
		local GUID = "Player-1-0000000A"
		local chars

		before_each(function()
			_G.MasterAnglerDB = nil
			ns.InitDB()
			chars = _G.MasterAnglerDB.chars
		end)

		it("moves the catches of the exact Name-Realm key to the GUID key", function()
			chars["Tester-Realm"] = { catches = { { 1 }, { 2 } }, gear = {} }
			chars["Tester-OtherRealm"] = { catches = { { 3 } } }
			assert.is_true(ns.AdoptLegacyChar())
			assert.is_nil(chars["Tester-Realm"])
			assert.same({ catches = { { 1 }, { 2 } } }, chars[GUID])
			assert.same({ catches = { { 3 } } }, chars["Tester-OtherRealm"])
		end)

		it("puts the old catches before the catches of the GUID key", function()
			chars["Tester-Realm"] = { catches = { { 1 } } }
			chars[GUID] = { catches = { { 2 } } }
			assert.is_true(ns.AdoptLegacyChar())
			assert.same({ { 1 }, { 2 } }, chars[GUID].catches)
		end)

		it("does not match by the name alone when the realm is empty", function()
			wow.player.realm = ""
			chars["Tester-Realm"] = { catches = { { 1 } } }
			assert.is_false(ns.AdoptLegacyChar())
			assert.is_table(chars["Tester-Realm"])
			assert.is_nil(chars[GUID])
		end)

		it("does nothing without an exact key", function()
			chars["Tester-OtherRealm"] = { catches = { { 2 } } }
			chars["TesterTwo-Realm"] = { catches = { { 3 } } }
			assert.is_false(ns.AdoptLegacyChar())
		end)

		it("drops a legacy key with bad catches", function()
			chars["Tester-Realm"] = { catches = "bad" }
			assert.is_true(ns.AdoptLegacyChar())
			assert.same({}, chars[GUID].catches)
			assert.is_nil(chars["Tester-Realm"])
		end)

		it("does nothing without a GUID, a name, a DB or in read-only mode", function()
			chars["Tester-Realm"] = { catches = { { 1 } } }
			wow.player.guid = nil
			assert.is_false(ns.AdoptLegacyChar())
			wow.player.guid = GUID
			wow.player.name = nil
			assert.is_false(ns.AdoptLegacyChar())
			wow.player.name = "Tester"
			ns.readOnly = true
			assert.is_false(ns.AdoptLegacyChar())
			ns.readOnly = false
			_G.MasterAnglerDB = nil
			assert.is_false(ns.AdoptLegacyChar())
		end)

		it("runs on PLAYER_LOGIN", function()
			chars["Tester-Realm"] = { catches = { { 1 } } }
			ns.events.scripts.OnEvent(ns.events, "PLAYER_LOGIN")
			assert.same({ { 1 } }, chars[GUID].catches)
		end)
	end)

	describe("Safe", function()
		it("returns the results of a good call", function()
			local a, b = ns.Safe(function(x, y)
				return x, y
			end, 1, 2)
			assert.equals(1, a)
			assert.equals(2, b)
		end)

		it("returns nil on an error", function()
			assert.is_nil(ns.Safe(function()
				error("boom")
			end))
		end)

		it("returns nil on a secret result", function()
			local secret = wow.markSecret({})
			assert.is_nil(ns.Safe(function()
				return 1, secret
			end))
		end)

		it("returns nil for a missing function", function()
			assert.is_nil(ns.Safe(nil))
		end)

		it("works without issecretvalue", function()
			_G.issecretvalue = nil
			assert.equals(
				5,
				ns.Safe(function()
					return 5
				end)
			)
		end)
	end)

	describe("On", function()
		it("calls all handlers of an event with the event and its arguments", function()
			local seen = {}
			ns.On("TEST_EVENT", function(event, arg)
				seen[#seen + 1] = "a:" .. event .. ":" .. arg
			end)
			ns.On("TEST_EVENT", function(_, arg)
				seen[#seen + 1] = "b:" .. arg
			end)
			ns.events.scripts.OnEvent(ns.events, "TEST_EVENT", "x")
			assert.same({ "a:TEST_EVENT:x", "b:x" }, seen)
			assert.is_true(ns.events.events.TEST_EVENT)
		end)

		it("keeps later handlers running after one fails, and reports once", function()
			local ran = false
			ns.On("TEST_EVENT", function()
				error("boom")
			end)
			ns.On("TEST_EVENT", function()
				ran = true
			end)
			ns.events.scripts.OnEvent(ns.events, "TEST_EVENT")
			ns.events.scripts.OnEvent(ns.events, "TEST_EVENT")
			assert.is_true(ran)
			assert.equals(1, #_G.DEFAULT_CHAT_FRAME.lines)
		end)
	end)

	describe("On with an unknown event", function()
		it("reports once and still keeps the handler", function()
			ns.events.RegisterEvent = function()
				error("unknown event")
			end
			local ran = false
			ns.On("NO_SUCH_EVENT", function()
				ran = true
			end)
			ns.On("NO_SUCH_EVENT", function() end)
			ns.events.scripts.OnEvent(ns.events, "NO_SUCH_EVENT")
			assert.is_true(ran)
			assert.equals(1, #_G.DEFAULT_CHAT_FRAME.lines)
		end)
	end)

	describe("startup", function()
		it("runs each function on PLAYER_LOGIN and survives an error", function()
			local ran = 0
			ns.startup[#ns.startup + 1] = function()
				error("boom")
			end
			ns.startup[#ns.startup + 1] = function()
				ran = ran + 1
			end
			ns.events.scripts.OnEvent(ns.events, "PLAYER_LOGIN")
			assert.equals(1, ran)
		end)
	end)

	describe("Print and ReportOnce", function()
		it("reports a key one time", function()
			assert.is_true(ns.ReportOnce("k", "msg"))
			assert.is_false(ns.ReportOnce("k", "msg"))
			assert.equals(1, #_G.DEFAULT_CHAT_FRAME.lines)
			assert.is_truthy(_G.DEFAULT_CHAT_FRAME.lines[1]:find("MasterAngler", 1, true))
		end)

		it("does not fail without a chat frame", function()
			_G.DEFAULT_CHAT_FRAME = nil
			assert.has_no.errors(function()
				ns.Print("x")
			end)
		end)
	end)
end)
