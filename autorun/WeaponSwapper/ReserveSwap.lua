-- Cached values
local sdk = sdk
local os = os

-- Other required files
local utils = require("WeaponSwapper.Utils")

local reserve_swap = {}

-- Variables related to swapping weapons
local swap_weapon = false
local forced_onto_back = false
local prepare_weapon = false
local current_weapon

local last_swap_time = 0

local weapon_away_delay = 0.01 -- Putting weapon on back delay
local weapon_prepare_cooldown = 0.01 -- Weapon prepare cooldown
local swap_state_control_time = 0

local settings -- Shared settings from WeaponSwapper.lua

--------------------------------------- Functions ------------------------------------

-- Set the shared settings
-- @param shared_settings: The settings table from WeaponSwapper.lua
function reserve_swap.init(shared_settings)
    settings = shared_settings
end

-- Request to swap the main and reserve weapons, or cancel the request if already requested
function reserve_swap.request()
    swap_weapon = not swap_weapon
end

-- Check if a reserve swap is in progress
-- @return: true if busy, false otherwise
function reserve_swap.busy()
    return swap_weapon or forced_onto_back or prepare_weapon
end

-- Get the time the last reserve swap finished
-- @return: The os.clock() time of the last finished swap
function reserve_swap.get_last_finish_time()
    return last_swap_time
end

------------------------------------ REFramework ------------------------------------

-- Update Hook to swap the weapon
sdk.hook(sdk.find_type_definition("app.HunterCharacter"):get_method("update"), function(args)
    local hunter = sdk.to_managed_object(args[2])

    -- Skip unnecessary logic if conditions are not met
    if not hunter or not hunter:get_type_definition():is_a("app.HunterCharacter") then return end
    if not hunter:get_IsMaster() then return end
    local base_action_controller = hunter:get_BaseActionController()
    if not base_action_controller or base_action_controller:get_CurrentAction() == nil then return end

    -- If weapon was just swapped and forced onto back, pull it back out
    if not swap_weapon and forced_onto_back and os.clock() - swap_state_control_time > settings.weapon_out_delay then

        utils.draw_weapon(hunter, settings.SKIP_WEAPON_READY_ANIMATION)

        -- Wait until the weapon is pulled back out
        if hunter:checkWeaponOn() then
            forced_onto_back = false
            prepare_weapon = true
        end
    end

    -- If the weapon needs to be prepared
    if prepare_weapon and os.clock() - swap_state_control_time > weapon_prepare_cooldown then
        prepare_weapon = false
        utils.prepare_weapon(hunter)
    end

    -- If the swap_weapon flag is set, change the weapon
    if swap_weapon then

        -- Check if the weapon is in hand
        local is_weapon_in_hand = hunter:checkWeaponOn()

        if is_weapon_in_hand then

            -- Force the weapon onto the back
            utils.put_weapon_away(hunter)

            forced_onto_back = true
            swap_state_control_time = os.clock()
            return sdk.PreHookResult.CALL_ORIGINAL

        elseif not is_weapon_in_hand and os.clock() - swap_state_control_time > weapon_away_delay then

            -- Make sure the weapon swaps
            if not current_weapon then
                current_weapon = hunter:get_Weapon()
            end

            -- Swap the weapons
            hunter:changeWeaponFromReserve(false) -- True = don't show other players the weapon swap, false = show other players the weapon swap

            -- If the weapon is now different
            if hunter:get_Weapon() ~= current_weapon then
                current_weapon = nil
                swap_weapon = false
                last_swap_time = os.clock()
                swap_state_control_time = os.clock()

                -- If the weapon wasn't forced on the back, prepare the weapon right away
                if not forced_onto_back then
                    prepare_weapon = true
                end
            end
        end
    end
end, function(retval)
end)

return reserve_swap
