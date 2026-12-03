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
    {"terminal", .Terminal, 0},
    {"presentation", .Presentation, 0},
    {"context_menu", .Context_Menu, 0},
    {"context_menu_copy", .Context_Menu, 1},
    {"context_menu_secondary", .Context_Menu, 2},
    {"animation_restart", .Animation_Control, uianimation.ANIMATION_REFRESH_BUTTON_ID},
    {"animation_pause", .Animation_Control, uianimation.ANIMATION_PAUSE_BUTTON_ID},
    {"animation_speed", .Animation_Control, uianimation.ANIMATION_SPEED_BUTTON_ID},
    {"animation_visibility", .Animation_Control,
        uianimation.ANIMATION_VISIBILITY_BUTTON_ID},
    {"animation_inspection_view", .Animation_Control,
        uianimation.ANIMATION_INSPECTION_VIEW_BUTTON_ID},
    {"animation_favorite", .Animation_Control, uianimation.ANIMATION_FAVORITE_BUTTON_ID},
    {"accordion_view", .Accordion, u64(viewmodel.Ui_Accordion_Section.View) + 1},
    {"accordion_library", .Accordion,
        u64(viewmodel.Ui_Accordion_Section.Library) + 1},
    {"accordion_save_gif", .Accordion,
        u64(viewmodel.Ui_Accordion_Section.Save_Gif) + 1},
    {"accordion_sharing", .Accordion,
        u64(viewmodel.Ui_Accordion_Section.Save_Gif) + 1},
    {"sharing_save_png", .Gif_Control, uisharing.PNG_SAVE_BUTTON_ID},
    {"sharing_start_gif", .Gif_Control, uigif.GIF_SAVE_BUTTON_ID},
    {"sharing_png_path", .Gif_Control, uisharing.PNG_PATH_INPUT_ID},
    {"sharing_scroll", .Gif_Control, uisharing.SHARING_SCROLL_ID},
    {"share_collections_list", .Sharing_Control,
        uisharing.SHARE_COLLECTION_LIST_ID},
    {"share_export", .Sharing_Control, uisharing.SHARE_EXPORT_BUTTON_ID},
    {"share_import", .Sharing_Control, uisharing.SHARE_IMPORT_BUTTON_ID},
    {"share_import_list", .Sharing_Control, uisharing.SHARE_IMPORT_LIST_ID},
    {"share_import_confirm", .Sharing_Control,
        uisharing.SHARE_IMPORT_CONFIRM_ID},
    {"share_import_cancel", .Sharing_Control,
        uisharing.SHARE_IMPORT_CANCEL_ID},
    {"accordion_settings", .Accordion,
        u64(viewmodel.Ui_Accordion_Section.Settings) + 1},
    {"library_search", .Library_Control, uilibrary.LIBRARY_SEARCH_INPUT_ID},
    {"library_tree", .Animation_Tree, uilibrary.TREE_SEMANTIC_LOCAL_ID},
    {"library_actions", .Library_Action, uilibrary.TREE_ACTION_TOGGLE},
    {"library_create_collection", .Library_Action, uilibrary.TREE_COLLECTION_CREATE},
    {"library_move_up", .Library_Action, uilibrary.TREE_ACTION_UP},
    {"library_move_down", .Library_Action, uilibrary.TREE_ACTION_DOWN},
    {"library_delete_collection", .Library_Action, uilibrary.TREE_COLLECTION_DELETE},
    {"settings_max_dust", .Settings_Control,
        uisettings.SETTINGS_MAX_PARTICLES_SLIDER_PRESS_ID},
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
