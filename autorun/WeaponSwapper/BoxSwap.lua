-- Cached values
local sdk = sdk
local os = os

-- Other required files
local utils = require("WeaponSwapper.Utils")

local box_swap = {}

-- Cached values
local option_type = "ace.Bitset`1<app.HunterDef.CREATE_HUNTER_OPTION>"
local reload_signature = "requestStartReload(app.cHunterCreateInfo, " .. option_type .. ")"
local get_weapon_data_method = sdk.find_type_definition("app.WeaponUtil"):get_method("getWeaponData(app.savedata.cEquipWork)")
local get_weapon_type_name_method = sdk.find_type_definition("app.WeaponUtil"):get_method("getWeaponTypeName(app.WeaponDef.TYPE)")
local get_message_method = sdk.find_type_definition("via.gui.message"):get_method("get(System.Guid)")

local MAIN_SLOT = 0 -- Equip index of the main weapon
local RESERVE_SLOT = 7 -- Equip index of the reserve weapon

-- Variables related to swapping box weapons
local pending -- Entry requested by a keybind, applied on the next update
local waiting -- Reload in progress
local drawing -- Pulling the new weapon out after the reload

local timeout = 10 -- Time to wait for the reload, or for the weapon to be pulled out
local last_finish_time = 0

-- Last error for each box weapon, kept out of the saved entries so it isn't written to the config
local errors = setmetatable({}, { __mode = "k" })

local settings -- Shared settings from WeaponSwapper.lua

--------------------------------------- Utilities ------------------------------------

-- Get the equipment save data
-- @return: The equipment save data, or nil if no save is loaded
local function get_equip()
    local save_manager = sdk.get_managed_singleton("app.SaveDataManager")
    if not save_manager then return nil end
    local user = save_manager:getCurrentUserSaveData()
    if not user then return nil end
    return user:get_Equip()
end

-- Get the equip index list (0 = main weapon, 7 = reserve weapon)
-- @param equip: The equipment save data
-- @return: The equip index list
local function get_indices(equip)
    return equip:get_field("_EquipIndex"):get_field("Index")
end

-- Get the local player's controller, which handles reloading the hunter
-- @param player_manager: The player manager
-- @return: The local player's controller, or nil if not found
local function get_local_control(player_manager)
    local player = player_manager:getMasterPlayer()
    local list = player_manager:get_field("_PlayerList")
    if not player or not list then return nil end

    for i = 0, list:get_size() - 1 do
        local control = list:get_element(i)
        local info = control and control:get_PlayerInfo()
        if info and info:get_address() == player:get_address() then
            return control
        end
    end
    return nil
end

-- Check if the hunter is not loading
-- @param control: The local player's controller
-- @return: true if no reload is in progress, false otherwise
local function is_idle(control)
    if control:get_field("_ReloadPhase") ~= 0 then return false end -- Reload in progress
    if control:get_field("_InstantiatePhase") ~= 6 then return false end -- Hunter not fully created
    if control:get_field("_IsRequestedReloadCreating") then return false end -- Reload requested
    return true
end

-- Ask the game to rebuild the hunter from the current equipment save data
-- @return: The references used by the reload, or nil and the reason if the reload couldn't be requested
local function request_reload()
    local player_manager = sdk.get_managed_singleton("app.PlayerManager")
    if not player_manager then return nil, "Player manager not available." end

    local control = get_local_control(player_manager)
    if not control then return nil, "Local player not found." end
    if not is_idle(control) then return nil, "The hunter is already loading." end

    local method = control:get_type_definition():get_method(reload_signature)
    if not method then return nil, "Reload method not found on this game version." end

    local info = player_manager:getHunterCreateInfo()
    local options = sdk.create_instance(option_type)
    if not info or not options then return nil, "Couldn't create the reload info." end
    options:call(".ctor()")

    -- Keep references alive while the reload is queued
    local refs = {
        control = control:add_ref(),
        info = info:add_ref(),
        options = options:add_ref()
    }

    -- Reload the hunter
    method:call(refs.control, refs.info, refs.options)
    return refs
end

-- Get the weapon info of an item in the equipment box
-- @param work: The equipment box item
-- @param index: The index of the item in the equipment box
-- @return: The weapon info, or nil if the item is not a weapon
local function get_weapon_info(work, index)
    if not work or work:get_Category() ~= 1 then return nil end -- Not a weapon

    local weapon_type = work:get_field("FreeVal0")
    local weapon_id = work:get_field("FreeVal1")
    local type_name = get_message_method:call(nil, get_weapon_type_name_method:call(nil, weapon_type))
    if not type_name or type_name == "" then return nil end -- Unknown weapon type
    type_name = tostring(type_name)

    -- Use the in-game weapon name if available
    local name = type_name .. " #" .. tostring(weapon_id)
    local weapon_data = get_weapon_data_method:call(nil, work)
    if weapon_data then
        local localized = get_message_method:call(nil, weapon_data:get_field("_Name"))
        if localized and localized ~= "" then name = tostring(localized) end
    end

    return {
        index = index,
        type = weapon_type,
        id = weapon_id,
        bonus = work:get_field("BonusByCreating"),
        name = name .. " (" .. type_name .. ")"
    }
end

-- Check if the entry still points to the same weapon in the equipment box
-- @param equip: The equipment save data
-- @param entry: The saved box weapon
-- @return: true if the weapon is still at the same index, false otherwise
local function is_entry_valid(equip, entry)
    local box = equip:get_field("_EquipBox")
    if entry.index < 0 or entry.index >= box:get_Count() then return false end

    local info = get_weapon_info(box:get_Item(entry.index), entry.index)
    return info ~= nil and info.type == entry.type and info.id == entry.id and info.bonus == entry.bonus
end

-- Set the entry as the main weapon, and reload the hunter
-- @param entry: The saved box weapon
local function start_swap(entry)
    local equip = get_equip()
    if not equip then return end -- No save loaded

    errors[entry] = nil
    if not is_entry_valid(equip, entry) then
        errors[entry] = "Weapon moved or is no longer in the box. Remove it and add it again."
        return
    end

    -- Remember if the weapon was out, so the new weapon can be pulled back out
    local hunter = utils.getMasterCharacter()
    local was_drawn = hunter ~= nil and hunter:checkWeaponOn()

    -- Set the new main weapon, and restore the old one if the reload couldn't be requested
    local indices = get_indices(equip)
    local old_index = indices:get_Item(MAIN_SLOT)
    indices:set_Item(MAIN_SLOT, entry.index)

    local refs, reason = request_reload()
    if not refs then
        indices:set_Item(MAIN_SLOT, old_index)
        errors[entry] = "Couldn't reload the hunter. " .. reason
        return
    end

    waiting = {
        entry = entry,
        old_index = old_index,
        refs = refs,
        was_drawn = was_drawn,
        started = os.clock()
    }
end

-- Finish the box swap, and start the cooldown
local function finish_swap()
    waiting = nil
    drawing = nil
    last_finish_time = os.clock()
end

-- Check if the reload has finished, or restore the previous weapon if it took too long
local function check_swap()
    local hunter = utils.getMasterCharacter()
    local elapsed = os.clock() - waiting.started
    local entry = waiting.entry

    if not is_idle(waiting.refs.control) then return end -- Still loading

    -- If the hunter has finished loading with the new weapon
    local is_loaded = hunter and elapsed > 0.5 and hunter:isEquipBuildEnd()
    if is_loaded and hunter:get_WeaponType() == entry.type and hunter:get_WeaponID() == entry.id then

        -- If the weapon was out, pull the new weapon out, otherwise prepare it right away
        if waiting.was_drawn then
            drawing = {
                started = os.clock()
            }
            waiting = nil
        else
            utils.prepare_weapon(hunter)
            finish_swap()
        end
        return
    end

    if elapsed < timeout then return end -- Still waiting

    -- Took too long, work out why it failed
    local message = "Timed out waiting for the weapon to load."
    if is_loaded then
        message = "Switched to the wrong weapon."
    end

    -- Restore the previous main weapon
    local equip = get_equip()
    if equip and get_indices(equip):get_Item(MAIN_SLOT) == entry.index then
        get_indices(equip):set_Item(MAIN_SLOT, waiting.old_index)
        request_reload()
        message = message .. " Restored the previous weapon."
    end

    errors[entry] = message
    finish_swap()
end

-- Pull the new weapon out after the reload, then prepare it
local function check_draw()
    local hunter = utils.getMasterCharacter()
    if not hunter then return end -- Hunter not loaded
    local base_action_controller = hunter:get_BaseActionController()
    if not base_action_controller or base_action_controller:get_CurrentAction() == nil then return end -- No action yet
    if os.clock() - drawing.started < settings.weapon_out_delay then return end -- Pulling weapon out delay

    utils.draw_weapon(hunter, settings.SKIP_WEAPON_READY_ANIMATION)

    -- Wait until the weapon is pulled out, or stop trying if it took too long
    if hunter:checkWeaponOn() or os.clock() - drawing.started > timeout then
        utils.prepare_weapon(hunter)
        finish_swap()
    end
end

--------------------------------------- Functions ------------------------------------

-- Set the shared settings
-- @param shared_settings: The settings table from WeaponSwapper.lua
function box_swap.init(shared_settings)
    settings = shared_settings
end

-- Get all weapons in the equipment box
-- @return: A list of weapon info
function box_swap.list_weapons()
    local equip = get_equip()
    if not equip then return {} end

    local weapons = {}
    local box = equip:get_field("_EquipBox")
    for i = 0, box:get_Count() - 1 do
        local info = get_weapon_info(box:get_Item(i), i)
        if info then table.insert(weapons, info) end
    end
    return weapons
end

-- Get where the entry is currently equipped
-- @param entry: The saved box weapon
-- @return: "main", "reserve", "box", or nil if no save is loaded
function box_swap.get_slot(entry)
    local equip = get_equip()
    if not equip then return nil end

    local indices = get_indices(equip)
    if indices:get_Item(MAIN_SLOT) == entry.index then return "main" end
    if indices:get_Item(RESERVE_SLOT) == entry.index then return "reserve" end
    return "box"
end

-- Request to equip the entry as the main weapon on the next update
-- @param entry: The saved box weapon
function box_swap.request(entry)
    if box_swap.busy() then return end
    pending = entry
end

-- Check if a box swap is requested, loading, or pulling the weapon out
-- @return: true if busy, false otherwise
function box_swap.busy()
    return pending ~= nil or waiting ~= nil or drawing ~= nil
end

-- Get the error from the entry's last swap attempt
-- @param entry: The saved box weapon
-- @return: The error message, or nil if the last swap didn't fail
function box_swap.get_error(entry)
    return errors[entry]
end

-- Get the time the last box swap finished
-- @return: The os.clock() time of the last finished swap
function box_swap.get_last_finish_time()
    return last_finish_time
end

-- Update the box swap, call from the game's update thread
function box_swap.update()
    if pending then
        local entry = pending
        pending = nil
        start_swap(entry)
    elseif waiting then
        check_swap()
    elseif drawing then
        check_draw()
    end
end

return box_swap
