-- luacheck config: run "luacheck ." from this folder (Lua 5.1, like the WoW client).
std = "lua51"
max_line_length = false
ignore = { "212", "432" }
exclude_files = { "Libs/" }
read_globals = {
	"AddonCompartmentFrame", "SecureHandlerWrapScript", "IsLoggedIn", "Enum", "GetComboPoints", "UnitPower", "UnitPowerMax", "C_AddOns", "ClearOverrideBindings", "GetNumGroupMembers", "GetRaidRosterInfo", "IsInRaid", "SetOverrideBindingClick", "UnitCanAssist", "UnitCanAttack", "C_SpellBook", "C_StringUtil", "UnitIsDead", "UnitExists", "UnitInRange", "UnitIsConnected", "UnitIsUnit", "GetRaidTargetIndex", "UnitIsVisible", "C_Item", "GameMenuFrame", "GetBindLocation", "GetCVarBool", "C_Spell", "C_Timer", "C_UnitAuras", "ChatTypeInfo", "CreateColor",
	"CreateFrame", "date", "GameTooltip", "geterrorhandler", "GetCursorPosition", "GetTime", "HideUIPanel", "InCombatLockdown",
	"IsAltKeyDown", "IsControlKeyDown", "IsMouseButtonDown", "IsPlayerSpell", "IsShiftKeyDown", "LibStub", "Minimap", "PlaySound", "RaidNotice_AddMessage",
	"RaidWarningFrame", "RegisterStateDriver", "UnregisterStateDriver", "ReloadUI", "Screenshot", "ShowUIPanel", "Settings", "SettingsPanel", "SOUNDKIT", "strlower",
	"strsplit", "strtrim", "tinsert", "UIParent", "UISpecialFrames", "UnitAffectingCombat", "UnitClass",
	"UnitIsDeadOrGhost", "UnitName", "issecretvalue", "canaccessvalue", "hooksecurefunc", "CooldownViewerSettings", "UnitGUID", "GetCVar", "SetCVar",
	"IsMounted", "IsResting", "IsInInstance", "GetInventoryItemID", "GetWeaponEnchantInfo", "C_TooltipInfo", "EquipItemByName", "C_Container", "PickupInventoryItem", "PutItemInBackpack",
	"PutItemInBag", "ContainerIDToInventoryID", "CursorHasItem", "NUM_BAG_SLOTS", "GetRealmName", "GetItemCount",
	"GetZoneText", "UnitLevel", "C_ChatInfo", "LE_PARTY_CATEGORY_HOME", "LE_PARTY_CATEGORY_INSTANCE", "GetUnitName", "UNKNOWNOBJECT", "GetServerTime", "IsInGroup", "C_CurveUtil", "C_Secrets", "GetNumSubgroupMembers", "RAID_CLASS_COLORS", "wipe", "C_PartyInfo", "GetChannelList", "DEFAULT_CHAT_FRAME", "ChatFrame_OpenChat",
}
globals = { "SlashCmdList", "_G" }
