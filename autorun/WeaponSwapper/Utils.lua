local utils = {}

local player_manager = sdk.get_managed_singleton("app.PlayerManager")
local action_id_type = sdk.find_type_definition("ace.ACTION_ID")

-- Get the Master Player
function utils.getMasterPlayerInfo()
    local player = player_manager:getMasterPlayerInfo()
    return player
end

-- Get the Master Chacter from the player info
function utils.getMasterCharacter()
    local player = utils.getMasterPlayerInfo()
    if not player then return nil end
    player = player:get_Character()
    return player
end


-- Check if the player is in battle
function utils.is_in_battle()
    local character = utils.getMasterCharacter()
    if not character then return false end
    return character:get_IsCombat()
end

-- Create a new ActionID object
-- @param category: The category of the action (0 = no weapon out, 1 = weapon out, 2 = weapon in action)
-- @param index: The index of the action (1 = weapon out, 14 =  idle, 15 = moving, 16 = stopping)
-- @return: A new ActionID object with the specified category and index
function utils.get_action_id(category, index)
    local action_id = ValueType.new(action_id_type)
    sdk.set_native_field(action_id, action_id_type, "_Category", category)
    sdk.set_native_field(action_id, action_id_type, "_Index", index)
    return action_id
end

-- Force the weapon onto the back
-- @param hunter: The hunter character
function utils.put_weapon_away(hunter)
    hunter:get_SubActionController():endActionRequest()
    hunter:changeActionRequest(0, utils.get_action_id(0, 1), false)
end

-- Pull the weapon out
-- @param hunter: The hunter character
-- @param skip_animation: true to go straight to the idle stance with the weapon out
function utils.draw_weapon(hunter, skip_animation)
    if not skip_animation then
        hunter:changeActionRequest(0, utils.get_action_id(1, 0), false) -- Pull the weapon out
    else
        hunter:changeActionRequest(0, utils.get_action_id(1, 14), false) -- Idle stance with weapon out
    end
end

-- Prepare the weapon after a swap
-- @param hunter: The hunter character
function utils.prepare_weapon(hunter)
    local weapon_type = hunter:get_WeaponType()

    -- Initialize the kinsect if the weapon is the Insect Glaive
    if weapon_type == 10 and not hunter:get_Wp10Insect():get_field("_IsSetup") then
        hunter:get_Wp10Insect():doStart()
    end
end

-- Generate an enum from a type name
-- @param typename: The name of the type to generate the enum from
-- @return: A table containing the enum values
function utils.generate_enum(typename)
    local t = sdk.find_type_definition(typename)
    if not t then return {} end
    local fields = t:get_fields()
    local enum = {}
    for i, field in ipairs(fields) do
        if field:is_static() then
            local name = field:get_name()
            local raw_value = field:get_data(nil)
            enum[name] = raw_value
        end
    end
    return enum
end

-- Applies a function to each element in a table and returns a new table with the results
-- @param tbl: The input table
-- @param func: The function to apply to each element
-- @return: A new table with the transformed elements
function utils.map(tbl, func)
    local result = {}
    for i, v in ipairs(tbl) do
        result[i] = func(v)
    end
    return result
end

return utils