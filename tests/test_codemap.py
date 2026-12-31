"""tools/codemap.py on a small made-up addon: python3 tests/test_codemap.py"""
import importlib.util
import tempfile
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location("codemap", Path(__file__).parent.parent / "tools" / "codemap.py")
codemap = importlib.util.module_from_spec(spec)
spec.loader.exec_module(codemap)

CORE = """-- Testbound: a made-up addon. More words.
local addonName, ns = ...
local Bound = LibStub("LibBound-1.0")
ns.disabled = Bound:NewAddon(addonName, ns, {
	db = "TestboundDB", slash = { "/test", "/testbound" },
	commands = { sheep = { fn = function() local x = { inner = 1 } end, help = "sheep" } },
	defaults = { skin = "frost", testPoint = { "CENTER", x = 1 } },
})
--[[ function ns.InAComment() end ]]
local s = "function ns.InAString() end"
"""
BUFFS = """local _, ns = ...
local UI = ns.UI
local function Local(a) end
local function Toggle(page, label) end
local function Slider(page) end
UI.Toggle, UI.Slider = Toggle, Slider
function ns.Cast(spell, ...) ns.db.lastCast = spell end
ns.Named = function(x) end
function GlobalOne() end
local f = CreateFrame("Frame")
for _, e in ipairs({ "BAG_UPDATE", "PLAYER_LOGIN" }) do f:RegisterEvent(e) end
f:RegisterUnitEvent("UNIT_AURA", "player")
pcall(f.RegisterEvent, f, "PLAYER_UNGHOST")
local v = ns.db[f]
v.notAKey = 1
ns.optionPages[1] = function(UI) local p = UI.NewPage("Buffs", "sub") end
ns.MakeBuffTimer({})
"""


class CodeMap(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name) / "Testbound"
        root.mkdir()
        (root / "Testbound.toc").write_text("## SavedVariables: TestboundDB\nLibs\\x.lua\nCore.lua\nBuffs.lua\n")
        (root / "Core.lua").write_text(CORE)
        (root / "Buffs.lua").write_text(BUFFS)
        self.root, self.text = root, codemap.build(root)

    def tearDown(self):
        self.tmp.cleanup()

    def test_functions(self):
        for want in ("Buffs.lua:7 `ns.Cast(spell, ...)`", "Buffs.lua:8 `ns.Named(x)`", "Buffs.lua:9 `GlobalOne()`",
                     "Buffs.lua:4 `ns.UI.Toggle(page, label)`", "Buffs.lua:5 `ns.UI.Slider(page)`"):
            self.assertIn(want, self.text)
        self.assertEqual(self.text.count("ns.UI.Slider("), 1)
        for no in ("Local(", "InAComment", "InAString"):
            self.assertNotIn(no, self.text)

    def test_the_rest(self):
        self.assertIn("Events: BAG_UPDATE, PLAYER_LOGIN, PLAYER_UNGHOST, UNIT_AURA", self.text)
        self.assertIn("Options pages: Buffs (:16)", self.text)
        self.assertIn("`/test`, `/testbound`", self.text)
        self.assertIn("- `sheep`: Core.lua:6", self.text)
        self.assertIn("Defaults: skin, testPoint.", self.text)
        self.assertIn("without a default of its own: lastCast.", self.text)
        self.assertIn("- BuffTimer.lua: `ns.MakeBuffTimer`", self.text)
        self.assertNotIn("inner", self.text)

    def test_libbound_itself(self):
        text = codemap.build(codemap.LIB)
        self.assertIn("`LibBound:NewAddon(", text)
        self.assertIn("- Core.lua: `LibBound.NewAddon`", self.text)

    def test_same_every_time(self):
        self.assertEqual(self.text, codemap.build(self.root))


if __name__ == "__main__":
    unittest.main()
