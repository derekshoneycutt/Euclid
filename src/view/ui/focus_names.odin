package ui

import viewmodel "model"
import uisemantics "semantics"
import uianimation "animation"
import uilibrary "library"
import uisettings "settings"
import uisharing "sharing"
import uigif "gif"

// Scenario_Focus_Name maps stable test vocabulary to generation-free identity.
Scenario_Focus_Name :: struct {
    name: string,
    domain: viewmodel.Ui_Node_Domain,
    local_id: u64,
}

SCENARIO_FOCUS_NAMES :: [?]Scenario_Focus_Name{
    {
        name = "terminal",
        domain = .Terminal,
        local_id = 0,
    },
    {
        name = "presentation",
        domain = .Presentation,
        local_id = 0,
    },
    {
        name = "context_menu",
        domain = .Context_Menu,
        local_id = 0,
    },
    {
        name = "context_menu_copy",
        domain = .Context_Menu,
        local_id = 1,
    },
    {
        name = "context_menu_secondary",
        domain = .Context_Menu,
        local_id = 2,
    },
    {
        name = "animation_restart",
        domain = .Animation_Control,
        local_id = uianimation.ANIMATION_REFRESH_BUTTON_ID,
    },
    {
        name = "animation_pause",
        domain = .Animation_Control,
        local_id = uianimation.ANIMATION_PAUSE_BUTTON_ID,
    },
    {
        name = "animation_speed",
        domain = .Animation_Control,
        local_id = uianimation.ANIMATION_SPEED_BUTTON_ID,
    },
    {
        name = "animation_visibility",
        domain = .Animation_Control,
        local_id = uianimation.ANIMATION_VISIBILITY_BUTTON_ID,
    },
    {
        name = "animation_inspection_view",
        domain = .Animation_Control,
        local_id = uianimation.ANIMATION_INSPECTION_VIEW_BUTTON_ID,
    },
    {
        name = "animation_zoom",
        domain = .Animation_Control,
        local_id = uianimation.ANIMATION_ZOOM_SLIDER_ID,
    },
    {
        name = "animation_favorite",
        domain = .Animation_Control,
        local_id = uianimation.ANIMATION_FAVORITE_BUTTON_ID,
    },
    {
        name = "animation_edit",
        domain = .Animation_Control,
        local_id = uianimation.ANIMATION_EDIT_BUTTON_ID,
    },
    {
        name = "animation_edit_save",
        domain = .Animation_Control,
        local_id = uianimation.ANIMATION_EDIT_SAVE_BUTTON_ID,
    },
    {
        name = "animation_edit_cancel",
        domain = .Animation_Control,
        local_id = uianimation.ANIMATION_EDIT_CANCEL_BUTTON_ID,
    },
    {
        name = "animation_edit_name",
        domain = .Animation_Control,
        local_id = uianimation.ANIMATION_EDIT_NAME_INPUT_ID,
    },
    {
        name = "builder_record",
        domain = .Animation_Control,
        local_id = uianimation.BUILDER_RECORD_BUTTON_ID,
    },
    {
        name = "builder_save",
        domain = .Animation_Control,
        local_id = uianimation.BUILDER_SAVE_BUTTON_ID,
    },
    {
        name = "accordion_view",
        domain = .Accordion,
        local_id = u64(viewmodel.Ui_Accordion_Section.View) + 1,
    },
    {
        name = "accordion_library",
        domain = .Accordion,
        local_id = u64(viewmodel.Ui_Accordion_Section.Library) + 1,
    },
    {
        name = "accordion_save_gif",
        domain = .Accordion,
        local_id = u64(viewmodel.Ui_Accordion_Section.Save_Gif) + 1,
    },
    {
        name = "accordion_sharing",
        domain = .Accordion,
        local_id = u64(viewmodel.Ui_Accordion_Section.Save_Gif) + 1,
    },
    {
        name = "sharing_save_png",
        domain = .Gif_Control,
        local_id = uisharing.PNG_SAVE_BUTTON_ID,
    },
    {
        name = "sharing_start_gif",
        domain = .Gif_Control,
        local_id = uigif.GIF_SAVE_BUTTON_ID,
    },
    {
        name = "sharing_png_path",
        domain = .Gif_Control,
        local_id = uisharing.PNG_PATH_INPUT_ID,
    },
    {
        name = "sharing_scroll",
        domain = .Gif_Control,
        local_id = uisharing.SHARING_SCROLL_ID,
    },
    {
        name = "share_collections_list",
        domain = .Sharing_Control,
        local_id = uisharing.SHARE_COLLECTION_LIST_ID,
    },
    {
        name = "share_export",
        domain = .Sharing_Control,
        local_id = uisharing.SHARE_EXPORT_BUTTON_ID,
    },
    {
        name = "share_import",
        domain = .Sharing_Control,
        local_id = uisharing.SHARE_IMPORT_BUTTON_ID,
    },
    {
        name = "share_import_list",
        domain = .Sharing_Control,
        local_id = uisharing.SHARE_IMPORT_LIST_ID,
    },
    {
        name = "share_import_confirm",
        domain = .Sharing_Control,
        local_id = uisharing.SHARE_IMPORT_CONFIRM_ID,
    },
    {
        name = "share_import_cancel",
        domain = .Sharing_Control,
        local_id = uisharing.SHARE_IMPORT_CANCEL_ID,
    },
    {
        name = "accordion_settings",
        domain = .Accordion,
        local_id = u64(viewmodel.Ui_Accordion_Section.Settings) + 1,
    },
    {
        name = "library_search",
        domain = .Library_Control,
        local_id = uilibrary.LIBRARY_SEARCH_INPUT_ID,
    },
    {
        name = "library_tree",
        domain = .Animation_Tree,
        local_id = uilibrary.TREE_SEMANTIC_LOCAL_ID,
    },
    {
        name = "library_actions",
        domain = .Library_Action,
        local_id = uilibrary.TREE_ACTION_TOGGLE,
    },
    {
        name = "library_create_collection",
        domain = .Library_Action,
        local_id = uilibrary.TREE_COLLECTION_CREATE,
    },
    {
        name = "library_move_up",
        domain = .Library_Action,
        local_id = uilibrary.TREE_ACTION_UP,
    },
    {
        name = "library_move_down",
        domain = .Library_Action,
        local_id = uilibrary.TREE_ACTION_DOWN,
    },
    {
        name = "library_delete_collection",
        domain = .Library_Action,
        local_id = uilibrary.TREE_COLLECTION_DELETE,
    },
    {
        name = "settings_max_dust",
        domain = .Settings_Control,
        local_id = uisettings.SETTINGS_MAX_PARTICLES_SLIDER_PRESS_ID,
    },
}

// semantic_focus_matches_name resolves stable scenario names without exposing IDs.
semantic_focus_matches_name :: proc(
    state: ^viewmodel.Ui_Semantic_Focus_State, name: string) -> bool {
    snapshot := uisemantics.semantic_snapshot(state)
    if snapshot == nil {
        return false
    }
    index := uisemantics.semantic_node_index(snapshot, state^.logical_focus)
    if index < 0 {
        return false
    }
    node := snapshot^.nodes[index]
    id := node.id
    if name == "presentation_link" {
        return id.domain == .Presentation &&
            node.parent.domain == .Presentation && node.parent.local_id == 0 &&
            node.role == .Button && .Activate in node.actions
    }
    if name == "exercise_menu_builder" || name == "exercise_menu_terminal" {
        row := u64(1) if name == "exercise_menu_builder" else u64(2)
        menu := uisemantics.semantic_node_index(snapshot, node.parent)
        if menu < 0 {
            return false
        }
        target := snapshot^.nodes[menu].parent
        return id.domain == .Context_Menu && id.local_id == row &&
            node.role == .Menu_Item && target.domain == .Presentation &&
            target.local_id != 0
    }
    for entry in SCENARIO_FOCUS_NAMES {
        if entry.name == name {
            return id.domain == entry.domain && id.local_id == entry.local_id
        }
    }
    return false
}
