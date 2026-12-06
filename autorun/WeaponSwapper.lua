local version = "1.0.0"

local is_window_open, was_open = false, false

-- Constants
local WINDOW_ROUNDING = 7.5
local FRAME_ROUNDING = 5.0
local WINDOW_ALPHA = 0.9
local ERROR_COLOR = 0xFF0000FF -- Red
local HEADING_COLOR = 0xFFAAAAAA -- Light gray
local FRAME_PADDING_Y = 3 -- ImGui's default frame padding, used to line text up with buttons

-- Cached values
local sdk = sdk
local imgui = imgui
local os = os

-- Other required files
local config = require("WeaponSwapper.Config")
local bindings = require("WeaponSwapper.Bindings")
local utils = require("WeaponSwapper.Utils")
local reserve_swap = require("WeaponSwapper.ReserveSwap")
local box_swap = require("WeaponSwapper.BoxSwap")

-- Cached values
local facilitymenu_types = utils.generate_enum("app.FacilityMenu.TYPE")

-- Settings shared with the reserve and box swaps
local settings = {
    ALLOW_IN_COMBAT = false,
    SKIP_WEAPON_READY_ANIMATION = false,
    cooldown = 0.5, -- Weapon swap cooldown time
    weapon_out_delay = 0.05 -- Pulling weapon out delay
}

reserve_swap.init(settings)
box_swap.init(settings)

--------------------------------------- Utilities ------------------------------------

-- Check if the player has a facility menu open
-- @return: true if a facility menu is open, false otherwise
local function has_facility_menu_open()
    local gui_manager = sdk.get_managed_singleton("app.GUIManager")
    for key, value in pairs(facilitymenu_types) do
        if value > 0 and gui_manager:isActiveMenu(value) then
            return true
        end
    end
    return false
end

-- Check if a swap is allowed right now
-- Ensure the player is in the game, has weapon handling available, is not in battle (unless allowed), has no facility menu open, is not in a tent, no box swap is loading, and the cooldown has elapsed
local function can_swap()
    local character = utils.getMasterCharacter()
    if not character then return false end -- Player is not in the game
    if not character:get_WeaponHandling() then return false end -- No weapon handling available
    if not settings.ALLOW_IN_COMBAT and utils.is_in_battle() then return false end -- Not allowed in combat
    if has_facility_menu_open() then return false end -- Facility menu is open
    if character:get_IsInAllTent() then return false end -- Player is in a tent
    if box_swap.busy() then return false end -- Box weapon is loading
    local last = math.max(reserve_swap.get_last_finish_time(), box_swap.get_last_finish_time())
    if os.clock() - last < settings.cooldown then return false end -- Cooldown not yet elapsed
    return true
end

-- Request to swap the weapon
-- If all conditions are met, request the swap, or cancel it if already requested
local function request_swap_weapon()
    if not can_swap() then return end

    reserve_swap.request()
end

-- Request to equip a weapon from the equipment box
-- Uses the normal swap if the weapon is the reserve weapon, does nothing if it's already the main weapon
-- @param entry: The saved box weapon
local function request_box_weapon(entry)
    if reserve_swap.busy() then return end -- Reserve swap in progress
    if not can_swap() then return end

    local slot = box_swap.get_slot(entry)
    if slot == "reserve" then
        request_swap_weapon()
    elseif slot == "box" then
        box_swap.request(entry)
    end
end

--------------------------------------- Config ------------------------------------
local temp = config.get("Allow in combat")
if temp ~= nil then settings.ALLOW_IN_COMBAT = temp end

temp = config.get("Skip weapon ready animation")
if temp ~= nil then settings.SKIP_WEAPON_READY_ANIMATION = temp end

local binding_config = config.get("swapkey")
if binding_config then

    -- convert previously named hotkeys to keybinds
    if binding_config.hotkeys then 
        binding_config.keybinds = binding_config.hotkeys
        binding_config.hotkeys = nil 
    end

    -- Add the binding
    bindings.add(binding_config.device, binding_config.keybinds, request_swap_weapon)
end

-- Box weapons: {index, type, id, bonus, name, device, keybinds}
local box_entries = config.get("box_weapons") or {}
local box_choices = {} -- Weapons read from the box for the add dropdown
local box_choice = 1
local last_draw_time = 0 -- Used to refresh the box weapons when the window is opened

-- Check if the window was last open
if config.get("Window open") then is_window_open = true end

-- Add the binding for a box weapon
-- @param entry: The saved box weapon
local function add_box_binding(entry)
    if entry.keybinds then
        bindings.add(entry.device, entry.keybinds, function() request_box_weapon(entry) end)
    end
end

for _, entry in ipairs(box_entries) do
    add_box_binding(entry)
end

--------------------------------------- UI helpers ------------------------------------

-- Build the text shown in a keybind field
-- @param listen: The listener for this keybind
-- @param binding: The saved binding ({device, keybinds}) or nil
local function get_keybind_string(listen, binding)
    local keybind_string = ""

    if listen:is_listening() then
        -- If listening, and inputs have been started - display the keybinds being pressed
        if #listen:get_inputs() ~= 0 then
            local inputs = listen:get_inputs()
            inputs = bindings.get_names(listen:get_device(), inputs)
            for _, input in ipairs(inputs) do
                keybind_string = keybind_string .. input.name .. " + "
            end
        else
            -- If listening, but no inputs have been started - display listening
            keybind_string = "Listening... "
        end
        -- If not listening, display the keybinds from the config
    elseif binding == nil or binding.keybinds == nil then
        keybind_string = "Not Set"
    else
        local inputs = bindings.get_names(binding.device, binding.keybinds)
        for i, input in ipairs(inputs) do
            keybind_string = keybind_string .. input.name
            if i < #inputs then
                keybind_string = keybind_string .. " + "
            end
        end
    end

    return keybind_string
end

-- Draw a read-only keybind field with a Change Keybind button
-- @param listen: The listener for this keybind
-- @param binding: The saved binding ({device, keybinds}) or nil
local function draw_keybind(listen, binding)
    imgui.begin_disabled()
    imgui.set_next_item_width(125)
    imgui.input_text("", get_keybind_string(listen, binding))
    imgui.end_disabled()
    imgui.same_line()

    -- When the change keybind button is pressed, start listening for a new keybind
    if imgui.button("Change Keybind") then
        listen:start()
    end
    if imgui.is_item_hovered() then
        imgui.set_tooltip("  " .. "Supports both keyboard and controller." .. "  ")
    end
end

-- Move the cursor down so the next text lines up with the buttons and fields in the same row
local function align_row_text()
    local pos = imgui.get_cursor_pos()
    imgui.set_cursor_pos({pos.x, pos.y + FRAME_PADDING_Y})
end

-- Get the weapons in the box that haven't been added yet
-- @return: A list of weapon info
local function get_available_choices()
    local available = {}
    for _, weapon in ipairs(box_choices) do
        local added = false
        for _, entry in ipairs(box_entries) do
            if entry.index == weapon.index and entry.id == weapon.id then added = true end
        end
        if not added then
            table.insert(available, weapon)
        end
    end
    return available
end

-- Draw the reserve weapon row in the swap table
local function draw_reserve_row()
    imgui.push_id("reserve_weapon")

    -- Create the binding listener
    local listen = bindings.listener:create("weaponswapper")

    -- On listener complete set the new keybinds
    listen:on_complete(function()
        -- Remove the old binding
        if binding_config ~= nil then
            bindings.remove(binding_config.device, binding_config.keybinds)
        end

        -- Set the new binding
        binding_config = {
            keybinds = listen:get_inputs(),
            device = listen:get_device()
        }

        -- Add the new binding, and save it to the config
        bindings.add(binding_config.device, binding_config.keybinds, request_swap_weapon)
        config.set("swapkey", binding_config)
    end)

    imgui.table_next_row()
    imgui.table_next_column()
    align_row_text()
    imgui.text("Reserve weapon")
    imgui.table_next_column()
    draw_keybind(listen, binding_config)
    imgui.table_next_column()

    imgui.pop_id()
end

-- Draw a section label in the swap table, with space above it
-- @param label: The section label
local function draw_section_row(label)
    imgui.table_next_row()
    imgui.table_next_column()
    imgui.spacing()
    imgui.spacing()
    imgui.text_colored(label, HEADING_COLOR)
end

-- Draw the box weapon rows in the swap table
local function draw_box_rows()
    local remove_index
    for i, entry in ipairs(box_entries) do
        imgui.push_id("box_weapon_" .. i)

        -- Create the binding listener for this weapon
        local listen = bindings.listener:create("weaponswapper_box_" .. i)

        -- On listener complete replace the old binding, and save it to the config
        listen:on_complete(function()
            if entry.keybinds then
                bindings.remove(entry.device, entry.keybinds)
            end
            entry.keybinds = listen:get_inputs()
            entry.device = listen:get_device()
            add_box_binding(entry)
            config.set("box_weapons", box_entries)
        end)

        imgui.table_next_row()
        imgui.table_next_column()

        -- If the last swap failed, show the weapon and the issue in red
        local error_message = box_swap.get_error(entry)
        align_row_text()
        if error_message then
            -- Show the issue when hovering the weapon name or the ! beside it
            imgui.text_colored(entry.name, ERROR_COLOR)
            local is_hovered = imgui.is_item_hovered()
            imgui.same_line()
            imgui.text_colored("( ! )", ERROR_COLOR)
            if is_hovered or imgui.is_item_hovered() then
                imgui.set_tooltip("  " .. error_message .. "  ")
            end
        else
            imgui.text(entry.name)
        end

        imgui.table_next_column()
        draw_keybind(listen, entry)
        imgui.table_next_column()
        if imgui.button("Remove") then
            remove_index = i
        end
        imgui.same_line()
        imgui.text(" ") -- Keep the button off the window frame

        imgui.pop_id()
    end

    -- Remove the weapon and its binding after drawing the list
    if remove_index then
        local entry = table.remove(box_entries, remove_index)
        if entry.keybinds then
            bindings.remove(entry.device, entry.keybinds)
        end
        config.set("box_weapons", box_entries)
    end
end

-- Draw the dropdown to add a weapon from the box
local function draw_add_weapon()
    local available = get_available_choices()
    if box_choice > #available then box_choice = 1 end

    -- Weapon dropdown, the hidden ##index keeps duplicate weapon names unique
    local changed
    local names = {}
    for _, weapon in ipairs(available) do
        table.insert(names, weapon.name .. "##" .. weapon.index)
    end
    imgui.set_next_item_width(250)
    changed, box_choice = imgui.combo("##box_choice", box_choice, names)
    imgui.same_line()

    -- Add the selected weapon
    if imgui.button("Add") and available[box_choice] then
        table.insert(box_entries, available[box_choice])
        config.set("box_weapons", box_entries)
        box_choice = 1
    end
    imgui.same_line()

    -- Refresh the list of weapons in the box
    if imgui.button("Refresh") then
        box_choices = box_swap.list_weapons()
    end
end

-- Draw the window's menu bar
local function draw_menu_bar()
    if not imgui.begin_menu_bar() then return end

    if imgui.begin_menu("Settings") then
        imgui.spacing()
        local changed

        -- Allow in combat checkbox
        changed, settings.ALLOW_IN_COMBAT = imgui.checkbox("Allow in combat", settings.ALLOW_IN_COMBAT)
        if changed then
            config.set("Allow in combat", settings.ALLOW_IN_COMBAT)
        end

        -- Skip weapon ready animation checkbox
        changed, settings.SKIP_WEAPON_READY_ANIMATION = imgui.checkbox("Skip weapon ready animation", settings.SKIP_WEAPON_READY_ANIMATION)
        if changed then
            config.set("Skip weapon ready animation", settings.SKIP_WEAPON_READY_ANIMATION)
        end

        imgui.spacing()
        imgui.end_menu()
    end

    if imgui.begin_menu("About") then
        imgui.spacing()
        imgui.text("   Author: Bimmr   ")
        imgui.text("   Version: " .. version .. "   ")
        imgui.spacing()
        imgui.end_menu()
    end

    imgui.end_menu_bar()
end

------------------------------------ REFramework ------------------------------------

-- On REFramework draw UI
re.on_draw_ui(function()

    -- Draw button to toggle window state
    imgui.indent(2)
    if imgui.button("Toggle Weapon Swapper GUI") then
        is_window_open = not is_window_open
        config.set("Window open", is_window_open)
    end
    imgui.unindent(2)

    if is_window_open then
        was_open = true

        imgui.push_style_var(imgui.ImGuiStyleVar.WindowRounding, WINDOW_ROUNDING) -- Rounded window
        imgui.push_style_var(imgui.ImGuiStyleVar.FrameRounding, FRAME_ROUNDING) -- Rounded elements
        imgui.push_style_var(imgui.ImGuiStyleVar.Alpha, WINDOW_ALPHA) -- Window transparency

        is_window_open = imgui.begin_window("[Weapon Swapper]", is_window_open, 1024 + 64) -- Window with a menu bar, sized to fit its content
        draw_menu_bar()
        imgui.separator()
        imgui.spacing()
        imgui.indent(5) -- Keep the content off the window frame

        -- Refresh the box weapons when the window is opened
        if os.clock() - last_draw_time > 0.5 then
            box_choices = box_swap.list_weapons()
        end
        last_draw_time = os.clock()

        -- Swap table, one row per keybind
        if imgui.begin_table("swap_table", 3, 8192) then -- Size columns to fit their contents
            draw_reserve_row()
            draw_section_row("Box Weapons")
            draw_box_rows()
            imgui.end_table()
        end

        imgui.spacing()
        draw_add_weapon()
        imgui.spacing()
        imgui.spacing() -- Keep the dropdown off the bottom of the window frame

        imgui.unindent(5)
        imgui.end_window()
        imgui.pop_style_var(3)

        -- If the window is closed, but was just open.
        -- This is needed because of the close icon on the window not triggering a save to the config
    elseif was_open then
        was_open = false
        config.set("Window open", is_window_open)
    end
end)

-- On REFramework update
re.on_frame(function()
    -- Update the bindings
    bindings.update()
end)

-- Apply and track box weapon swaps on the game's update thread
re.on_application_entry("UpdateBehavior", function()
    box_swap.update()
end)
