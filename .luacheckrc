-- luacheck: the add-on and its tests. WoW addons run Lua 5.1.
std = "lua51"
max_line_length = false
unused_args = false
self = false

files["tests/"] = { std = "+lua51c", globals = { "*" }, ignore = { "1", "2", "4" } }

-- What BiS Path defines.
globals = {
	"BiSPath", "BiSPathDB", "BiSPathChar", "BiSPath_OnCompartmentClick",
	"SLASH_BISPATH1", "SLASH_BISPATH2", "SlashCmdList", "StaticPopupDialogs",
	"BINDING_HEADER_BISPATH", "BINDING_NAME_BISPATH_TOGGLE", "BINDING_NAME_BISPATH_TRACKER", "BINDING_NAME_BISPATH_GUIDEME",
}

-- What it reads: the WoW client, Polestar and Forever Leveling BiS.
read_globals = {
	"Polestar", "ForeverLevelingBiS_API", "ForeverLevelingBiSDB", "ForeverLevelingBiSChar", "Auctionator",
	"C_AddOns", "C_Calendar", "C_QuestLog", "C_DateAndTime", "C_Item", "C_Map", "C_Timer", "Item",
	"ChatEdit_InsertLink", "IsShiftKeyDown", "GameTooltip_ShowCompareItem", "CreateColor", "CreateFrame", "date", "debugprofilestop", "DEFAULT_CHAT_FRAME",
	"GameTooltip", "GetAddOnMetadata", "IsEquippedItem", "GetCoinTextureString", "GetCursorPosition", "geterrorhandler",
	"GetFactionInfoByID", "GetItemCount", "GetItemIcon", "GetItemInfo", "GetItemSpell", "GetItemInfoInstant", "PlaySound", "ChatFontNormal", "GetNumSavedInstances", "GetSavedInstanceInfo", "RequestRaidInfo", "ITEM_CLASSES_ALLOWED", "ITEM_MIN_LEVEL", "ITEM_REQ_SKILL", "SOUNDKIT", "GetItemStats", "GameFontHighlightSmall", "GetMoneyString", "GetNumSkillLines",
	"GetPVPRankInfo", "GetPVPRankProgress", "GetSkillLineInfo", "GetTime", "InCombatLockdown", "IsAltKeyDown", "IsModifiedClick",
	"ITEM_QUALITY_COLORS", "LOCALIZED_CLASS_NAMES_MALE", "STANDARD_TEXT_FONT", "time", "tinsert", "UIParent",
	"UISpecialFrames", "UnitClass", "UnitRace", "C_SpecializationInfo", "C_EquipmentSet", "UnitFactionGroup", "UnitGUID", "UnitIsAFK", "UnitIsPlayer", "UnitLevel", "UnitReaction", "strsplit", "UnitPVPRank", "wipe",
	"C_Container", "GetContainerNumSlots", "GetContainerItemID", "GetContainerItemInfo", "GetInventoryItemID", "GetInventoryItemQuality",
	"GetInventoryItemLink", "GetLootRollItemLink", "GroupLootContainer", "GroupLootFrame1", "GetNumBuybackItems",
	"GetBuybackItemLink", "GetBuybackItemInfo", "BuybackItem", "GetMoney", "StaticPopup_Show", "ReloadUI", "YES", "NO",
	"UnitName", "GetRealmName", "UnitAffectingCombat", "issecretvalue", "C_CurrencyInfo", "C_MerchantFrame", "GetMerchantItemCostInfo", "GetMerchantItemCostItem", "GetMerchantItemID", "GetMerchantItemInfo", "GetMerchantNumItems", "C_Calendar", "C_DateAndTime", "CalendarFrame", "C_TooltipInfo", "ITEM_CLASSES_ALLOWED", "ITEM_SET_BONUS", "ITEM_SET_BONUS_GRAY", "SAVE", "CANCEL", "IsInInstance", "GetSubZoneText", "GetMinimapZoneText", "C_AuctionHouse", "Enum", "ItemRefTooltip", "TooltipDataProcessor", "ChatFrameUtil",
	_G = { other_fields = true },
}
