package content_model

import "core:fmt"
import "core:math"
import "core:unicode/utf8"

UI_FORMAT_OUTPUT_BYTE_CAPACITY :: 536
UI_FORMAT_TEXT_BYTE_CAPACITY :: 512

// Stable authored message IDs, deliberately independent of widgets and row order.
Content_Message_Id :: enum u16 {
    Invalid = 0,
    Navigation_Library = 1001,
    Gif_Save = 1002,
    Navigation_Settings = 1003,
    Animation_Default_Title = 1004,
    Presentation_Accessible_Label = 1005,
    Library_Tree_Accessible_Label = 1006,
    Context_Menu_Label = 1007,
    Context_Copy = 1008,
    Context_Select_All = 1009,
    Context_Paste = 1010,
    Terminal_Accessible_Label = 1011,
    Terminal_History_Query = 1020,
    Terminal_History_Hints = 1021,
    Terminal_History_Compact = 1022,
    Terminal_History_Searching = 1023,
    Terminal_History_Empty = 1024,
    Terminal_History_Unavailable = 1025,
    Terminal_History_Failed = 1026,
    Terminal_History_Capacity = 1027,
    Terminal_History_Ready = 1028,
    Terminal_History_Preview = 1029,
    Terminal_History_Preview_Loading = 1030,
    Terminal_History_Preview_Failed = 1031,
    Terminal_History_Preview_Capacity = 1032,
    Terminal_History_Age_Now = 1033,
    Terminal_History_Age_Seconds = 1034,
    Terminal_History_Age_Minutes = 1035,
    Terminal_History_Age_Hours = 1036,
    Terminal_History_Age_Days = 1037,
    Terminal_History_Help_Short = 1038,
    Terminal_History_Help_Grammar = 1039,
    Terminal_History_Help_Keys = 1040,
    Terminal_History_Help_Hints = 1041,
    Terminal_History_Help_Compact = 1042,
    Terminal_History_Skipped = 1043,
    Terminal_History_Ranges_Failed = 1044,
    Terminal_History_Resource_Failed = 1045,
    Terminal_History_Sql_Failed = 1046,
    Terminal_History_Cancelled = 1047,
    Terminal_History_Invalid_Query = 1048,
    Terminal_History_Help_Label = 1049,
    Terminal_History_Help_Prefixes = 1050,
    Terminal_History_Help_Modes = 1051,
    Terminal_History_Help_Matches = 1052,
    Terminal_History_Help_Usage = 1053,
    Terminal_History_Help_Case = 1054,
    Terminal_History_Help_Escapes = 1055,
    Terminal_History_Help_Skips = 1056,
    Terminal_History_Help_Fuzzy = 1057,
    Terminal_History_Help_Pages = 1058,
    Terminal_History_Help_Scroll = 1059,
    Terminal_History_Help_Limits = 1060,
    Terminal_History_Help_Duplicates = 1061,
    Library_Search_Input = 1101,
    Library_Clear_Search = 1102,
    Library_Search_Status_Label = 1103,
    Library_Suggestion_Prompt = 1104,
    Library_Suggestion_Action_Fallback = 1105,
    Library_Suggestion_Action = 1106,
    Library_Status_Invalid = 1107,
    Library_Status_Searching = 1108,
    Library_Status_No_Matches = 1109,
    Library_Status_Match_Count = 1110,
    Library_Status_Match_Count_More = 1111,
    Library_Actions_For = 1112,
    Library_Move_Up = 1113,
    Library_Move_Down = 1114,
    Library_Unicode_Completion = 1115,
    Library_Entry_Name = 1116,
    Library_New_Collection = 1118,
    Library_Delete_Collection = 1119,
    Library_Confirm_Delete = 1120,
    Library_Edit_Notes = 1121,
    Library_Done_Editing = 1122,
    Library_Notes_On_Top = 1123,
    Library_Collection_Notes_Heading = 1124,
    Library_Notes_Loading = 1125,
    Library_Notes_Unavailable = 1126,
    Board_Edit = 1127,
    Board_Save = 1128,
    Board_Cancel = 1129,
    Library_Context_Open = 1130,
    Library_Context_Remove_Placement = 1131,
    Library_Context_Rename = 1132,
    Library_Shortcut_Move_Up = 1133,
    Library_Shortcut_Move_Down = 1134,
    Library_Shortcut_Rename = 1135,
    Board_Save_Help = 1136,
    Library_Shortcut_New_Collection = 1117,
    Settings_Display_Fps = 1201,
    Settings_Limit_Fps = 1202,
    Settings_Drawing_Sound = 1203,
    Settings_Simd_Available = 1204,
    Settings_Simd_Unavailable = 1205,
    Settings_Gpu_Dust_Available = 1206,
    Settings_Gpu_Dust_Unavailable = 1207,
    Settings_Maximum_Dust = 1208,
    Settings_Stats_Dust = 1209,
    Settings_Stats_Trail = 1210,
    Settings_Stats_Flicker = 1211,
    Settings_Stats_Animation_Entries = 1212,
    Fps_Overlay = 1213,
    Settings_Save_Saved = 1214,
    Settings_Save_Pending = 1215,
    Settings_Save_Saving = 1216,
    Settings_Save_Unavailable = 1217,
    Settings_Save_Failed = 1218,
    Settings_Reduce_Motion = 1219,
    Settings_System_Reduce_Motion = 1220,
    Settings_Stats_Ui_Dust = 1221,
    Settings_Stats_Interval = 1222,
    Settings_Increased_Contrast = 1223,
    Settings_System_Increased_Contrast = 1224,
    Settings_Text_Size = 1225,
    Settings_Section_Accessibility = 1226,
    Settings_Section_Particles = 1227,
    Settings_Section_Other = 1228,
    Settings_Section_History = 1229,
    Settings_Persist_Terminal_History = 1230,
    Settings_Delete_Terminal_History = 1231,
    Settings_Confirm_Delete_Terminal_History = 1232,
    Settings_History_Delete_Confirm_Value = 1233,
    Settings_History_Delete_Pending = 1234,
    Settings_History_Delete_Succeeded = 1235,
    Settings_History_Delete_Failed = 1236,
    Settings_Animation_Scale = 1237,
    Settings_Animation_Scale_Tooltip = 1238,
    Settings_Animation_Scale_Default = 1239,
    Settings_Monochrome = 1240,
    Settings_Hover_Focus = 1241,
    Settings_Hover_Focus_Tooltip = 1242,
    Settings_Control_Size = 1243,
    Settings_Control_Size_Tooltip = 1244,
    Settings_Show_Magnifier = 1245,
    Settings_Show_Magnifier_Tooltip = 1246,
    Settings_Magnifier_Input_Lock = 1247,
    Settings_Magnifier_Input_Lock_Tooltip = 1248,
    Settings_Enable_Particle_Effects = 1249,
    Settings_Open_Completed = 1250,
    Settings_Particle_Effects_Help = 1251,
    Settings_Open_Completed_Help = 1252,
    Settings_Enable_Zoom = 1253,
    Settings_Enable_Zoom_Tooltip = 1254,
    Settings_Reset_Zoom_On_Animation_Change = 1255,
    Settings_Reset_Zoom_On_Animation_Change_Tooltip = 1256,
    Gif_Output_Scale = 1301,
    Gif_Capture_Every = 1302,
    Gif_Playback_Timing = 1303,
    Gif_Timing_Animation = 1304,
    Gif_Timing_Recorded = 1305,
    Gif_Timing_Animation_Description = 1306,
    Gif_Timing_Recorded_Description = 1307,
    Gif_Downsample_Accessible = 1308,
    Gif_Saved_Path_Label = 1309,
    Gif_Saved_Path_Accessible = 1310,
    Gif_Output_Scale_Hundred = 1311,
    Gif_Output_Scale_Fifty = 1312,
    Gif_Output_Scale_Thirty_Three = 1313,
    Gif_Output_Scale_Twenty_Five = 1314,
    Gif_Cadence_Single = 1315,
    Gif_Cadence_Multiple = 1316,
    Gif_Action_Cancel = 1317,
    Gif_Action_Recording = 1318,
    Gif_Action_Saving = 1319,
    Gif_Status_Idle = 1320,
    Gif_Status_Armed = 1321,
    Gif_Status_Recording = 1322,
    Gif_Status_Saving = 1323,
    Gif_Status_Saved = 1324,
    Gif_Status_Error = 1325,
    Gif_Accessibility_Idle = 1326,
    Gif_Accessibility_Armed = 1327,
    Gif_Accessibility_Recording = 1328,
    Gif_Accessibility_Saving = 1329,
    Gif_Accessibility_Saved = 1330,
    Gif_Accessibility_Error = 1331,
    Gif_Error_Begin = 1332,
    Gif_Error_Finalize = 1333,
    Gif_Cancelled_During_Pause = 1334,
    Gif_Error_Submit_Frame = 1335,
    Gif_Cancelled_Window_Resize = 1336,
    Animation_Restart = 1401,
    Animation_Pause = 1402,
    Animation_Resume = 1403,
    Animation_Add_Favorite = 1404,
    Animation_Remove_Favorite = 1405,
    Animation_Add_Collections = 1406,
    Animation_Hide_Controls = 1407,
    Animation_Show_Controls = 1408,
    Animation_Speed_Normal = 1409,
    Animation_Speed_Double = 1410,
    Animation_Speed_Quadruple = 1411,
    Animation_Speed_Capture = 1412,
    Animation_Show_Completed = 1413,
    Animation_Completed = 1414,
    Animation_Play_From_Beginning = 1415,
    Animation_Completion_Failed = 1416,
    Animation_Inspection_View_Top = 1417,
    Animation_Inspection_View_Isometric = 1418,
    Animation_Inspection_View_Returning = 1419,
    Animation_Inspection_View_Capture_Locked = 1420,
    Animation_Zoom = 1421,
    Animation_Confirm_Recording_Delete = 1422,
    Navigation_Sharing = 1501,
    Navigation_View = 1500,
    Png_Save = 1502,
    Png_Description = 1503,
    Png_Status_Idle = 1504,
    Png_Status_Pending = 1505,
    Png_Status_Saved = 1506,
    Png_Status_Error = 1507,
    Png_Status_Gif_Active = 1508,
    Png_Saved_Path_Accessible = 1509,
    Share_Collections_Heading = 1510,
    Share_Export = 1511,
    Share_Import = 1512,
    Share_Import_Selected = 1513,
    Share_Cancel = 1514,
    Share_Missing_Animations = 1515,
    Share_Not_Importable = 1516,
    Share_Reason_Empty = 1517,
    Share_Reason_Invalid = 1518,
    Share_Exported = 1519,
    Share_Imported = 1520,
    Share_Imported_With_Omissions = 1521,
    Share_Error_Read = 1522,
    Share_Error_Unsupported = 1523,
    Share_Error_Write = 1524,
    Builder_Tool_Point = 1525,
    Builder_Tool_Active = 1526,
    Builder_Tool_Inactive = 1527,
    Builder_Palette_Steelblue = 1528,
    Builder_Palette_Palevioletred = 1529,
    Builder_Palette_Khaki = 1530,
    Builder_Palette_Grey = 1531,
    Builder_Brush_Label = 1532,
    Builder_Brush_Value = 1533,
    Builder_Hide = 1534,
    Builder_Show = 1535,
    Builder_Status_Idle = 1536,
    Builder_Status_Armed = 1537,
    Builder_Status_Selected = 1538,
    Builder_Status_Constructing = 1539,
    Builder_Status_Point_Failed = 1540,
    Builder_Status_Hidden = 1541,
    Builder_Status_Queued = 1542,
    Builder_Status_Queue_Full = 1543,
    Builder_Status_Point_Capacity = 1544,
    Builder_Status_Failed = 1545,
    Builder_Tool_Select = 1546,
    Builder_Tool_Line = 1547,
    Builder_Status_Line_Armed = 1548,
    Builder_Status_Line_Selected = 1549,
    Builder_Status_Line_Constructing = 1550,
    Builder_Status_Line_Failed = 1551,
    Builder_Status_Line_Capacity = 1552,
    Builder_Status_Line_Queued = 1553,
    Builder_Tool_Circle = 1554,
    Builder_Status_Circle_Armed = 1555,
    Builder_Status_Circle_Selected = 1556,
    Builder_Status_Circle_Constructing = 1557,
    Builder_Status_Circle_Failed = 1558,
    Builder_Status_Circle_Capacity = 1559,
    Builder_Status_Circle_Queued = 1560,
    Builder_Status_Circle_Infeasible = 1561,
    Context_Open_Exercise_Builder = 1562,
    Context_Open_Exercise_Terminal = 1563,
    Settings_Exercise_Links = 1564,
    Settings_Exercise_Links_Ask = 1565,
    Settings_Exercise_Links_Builder = 1566,
    Settings_Exercise_Links_Terminal = 1567,
    Exercise_Link_Open_Failed = 1568,
    Builder_Record_Start = 1569,
    Builder_Record_Stop = 1570,
    Builder_Record_Save = 1571,
    Library_New_Animation = 1572,
}

// One native ID/key identity shared by admission and runtime lookup.
Content_Required_Message :: struct {
    native_id: u16,
    key: string,
}

CONTENT_SHIPPED_MESSAGE_COUNT :: 276
CONTENT_REQUIRED_MESSAGES :: [CONTENT_SHIPPED_MESSAGE_COUNT]Content_Required_Message{
    {
        native_id = 1001,
        key = "ui.navigation.library",
    },
    {
        native_id = 1002,
        key = "ui.gif.save",
    },
    {
        native_id = 1003,
        key = "ui.navigation.settings",
    },
    {
        native_id = 1004,
        key = "ui.animation.default_title",
    },
    {
        native_id = 1005,
        key = "ui.presentation.accessible_label",
    },
    {
        native_id = 1006,
        key = "ui.library.tree_accessible_label",
    },
    {
        native_id = 1007,
        key = "ui.context_menu.label",
    },
    {
        native_id = 1008,
        key = "ui.context_menu.copy",
    },
    {
        native_id = 1009,
        key = "ui.context_menu.select_all",
    },
    {
        native_id = 1010,
        key = "ui.context_menu.paste",
    },
    {
        native_id = 1011,
        key = "ui.terminal.accessible_label",
    },
    {
        native_id = 1020,
        key = "ui.terminal.history.query",
    },
    {
        native_id = 1021,
        key = "ui.terminal.history.hints",
    },
    {
        native_id = 1022,
        key = "ui.terminal.history.compact",
    },
    {
        native_id = 1023,
        key = "ui.terminal.history.searching",
    },
    {
        native_id = 1024,
        key = "ui.terminal.history.empty",
    },
    {
        native_id = 1025,
        key = "ui.terminal.history.unavailable",
    },
    {
        native_id = 1026,
        key = "ui.terminal.history.failed",
    },
    {
        native_id = 1027,
        key = "ui.terminal.history.capacity",
    },
    {
        native_id = 1028,
        key = "ui.terminal.history.ready",
    },
    {
        native_id = 1029,
        key = "ui.terminal.history.preview",
    },
    {
        native_id = 1030,
        key = "ui.terminal.history.preview_loading",
    },
    {
        native_id = 1031,
        key = "ui.terminal.history.preview_failed",
    },
    {
        native_id = 1032,
        key = "ui.terminal.history.preview_capacity",
    },
    {
        native_id = 1033,
        key = "ui.terminal.history.age_now",
    },
    {
        native_id = 1034,
        key = "ui.terminal.history.age_seconds",
    },
    {
        native_id = 1035,
        key = "ui.terminal.history.age_minutes",
    },
    {
        native_id = 1036,
        key = "ui.terminal.history.age_hours",
    },
    {
        native_id = 1037,
        key = "ui.terminal.history.age_days",
    },
    {
        native_id = 1038,
        key = "ui.terminal.history.help_short",
    },
    {
        native_id = 1039,
        key = "ui.terminal.history.help_grammar",
    },
    {
        native_id = 1040,
        key = "ui.terminal.history.help_keys",
    },
    {
        native_id = 1041,
        key = "ui.terminal.history.help_hints",
    },
    {
        native_id = 1042,
        key = "ui.terminal.history.help_compact",
    },
    {
        native_id = 1043,
        key = "ui.terminal.history.skipped",
    },
    {
        native_id = 1044,
        key = "ui.terminal.history.ranges_failed",
    },
    {
        native_id = 1045,
        key = "ui.terminal.history.resource_failed",
    },
    {
        native_id = 1046,
        key = "ui.terminal.history.sql_failed",
    },
    {
        native_id = 1047,
        key = "ui.terminal.history.cancelled",
    },
    {
        native_id = 1048,
        key = "ui.terminal.history.invalid_query",
    },
    {
        native_id = 1049,
        key = "ui.terminal.history.help_label",
    },
    {
        native_id = 1050,
        key = "ui.terminal.history.help_prefixes",
    },
    {
        native_id = 1051,
        key = "ui.terminal.history.help_modes",
    },
    {
        native_id = 1052,
        key = "ui.terminal.history.help_matches",
    },
    {
        native_id = 1053,
        key = "ui.terminal.history.help_usage",
    },
    {
        native_id = 1054,
        key = "ui.terminal.history.help_case",
    },
    {
        native_id = 1055,
        key = "ui.terminal.history.help_escapes",
    },
    {
        native_id = 1056,
        key = "ui.terminal.history.help_skips",
    },
    {
        native_id = 1057,
        key = "ui.terminal.history.help_fuzzy",
    },
    {
        native_id = 1058,
        key = "ui.terminal.history.help_pages",
    },
    {
        native_id = 1059,
        key = "ui.terminal.history.help_scroll",
    },
    {
        native_id = 1060,
        key = "ui.terminal.history.help_limits",
    },
    {
        native_id = 1061,
        key = "ui.terminal.history.help_duplicates",
    },
    {
        native_id = 1101,
        key = "ui.library.search_input",
    },
    {
        native_id = 1102,
        key = "ui.library.clear_search",
    },
    {
        native_id = 1103,
        key = "ui.library.search_status_label",
    },
    {
        native_id = 1104,
        key = "ui.library.suggestion_prompt",
    },
    {
        native_id = 1105,
        key = "ui.library.suggestion_action_fallback",
    },
    {
        native_id = 1106,
        key = "ui.library.suggestion_action",
    },
    {
        native_id = 1107,
        key = "ui.library.status.invalid",
    },
    {
        native_id = 1108,
        key = "ui.library.status.searching",
    },
    {
        native_id = 1109,
        key = "ui.library.status.no_matches",
    },
    {
        native_id = 1110,
        key = "ui.library.status.match_count",
    },
    {
        native_id = 1111,
        key = "ui.library.status.match_count_more",
    },
    {
        native_id = 1112,
        key = "ui.library.actions_for",
    },
    {
        native_id = 1113,
        key = "ui.library.move_up",
    },
    {
        native_id = 1114,
        key = "ui.library.move_down",
    },
    {
        native_id = 1115,
        key = "ui.library.unicode_completion",
    },
    {
        native_id = 1116,
        key = "ui.library.entry_name",
    },
    {
        native_id = 1117,
        key = "ui.library.shortcut_new_collection",
    },
    {
        native_id = 1118,
        key = "ui.library.new_collection",
    },
    {
        native_id = 1119,
        key = "ui.library.delete_collection",
    },
    {
        native_id = 1120,
        key = "ui.library.confirm_delete",
    },
    {
        native_id = 1121,
        key = "ui.library.edit_notes",
    },
    {
        native_id = 1122,
        key = "ui.library.done_editing",
    },
    {
        native_id = 1123,
        key = "ui.library.notes_on_top",
    },
    {
        native_id = 1124,
        key = "ui.library.collection_notes_heading",
    },
    {
        native_id = 1125,
        key = "ui.library.notes_loading",
    },
    {
        native_id = 1126,
        key = "ui.library.notes_unavailable",
    },
    {
        native_id = 1127,
        key = "ui.library.board_edit",
    },
    {
        native_id = 1128,
        key = "ui.library.board_save",
    },
    {
        native_id = 1129,
        key = "ui.library.board_cancel",
    },
    {
        native_id = 1130,
        key = "ui.library.context_open",
    },
    {
        native_id = 1131,
        key = "ui.library.context_remove_placement",
    },
    {
        native_id = 1132,
        key = "ui.library.context_rename",
    },
    {
        native_id = 1133,
        key = "ui.library.shortcut_move_up",
    },
    {
        native_id = 1134,
        key = "ui.library.shortcut_move_down",
    },
    {
        native_id = 1135,
        key = "ui.library.shortcut_rename",
    },
    {
        native_id = 1136,
        key = "ui.library.board_save_help",
    },
    {
        native_id = 1201,
        key = "ui.settings.display_fps",
    },
    {
        native_id = 1202,
        key = "ui.settings.limit_fps",
    },
    {
        native_id = 1203,
        key = "ui.settings.drawing_sound",
    },
    {
        native_id = 1204,
        key = "ui.settings.simd_available",
    },
    {
        native_id = 1205,
        key = "ui.settings.simd_unavailable",
    },
    {
        native_id = 1206,
        key = "ui.settings.gpu_dust_available",
    },
    {
        native_id = 1207,
        key = "ui.settings.gpu_dust_unavailable",
    },
    {
        native_id = 1208,
        key = "ui.settings.maximum_dust",
    },
    {
        native_id = 1209,
        key = "ui.settings.stats.dust",
    },
    {
        native_id = 1210,
        key = "ui.settings.stats.trail",
    },
    {
        native_id = 1211,
        key = "ui.settings.stats.flicker",
    },
    {
        native_id = 1212,
        key = "ui.settings.stats.animation_entries",
    },
    {
        native_id = 1213,
        key = "ui.fps.overlay",
    },
    {
        native_id = 1214,
        key = "ui.settings.save.saved",
    },
    {
        native_id = 1215,
        key = "ui.settings.save.pending",
    },
    {
        native_id = 1216,
        key = "ui.settings.save.saving",
    },
    {
        native_id = 1217,
        key = "ui.settings.save.unavailable",
    },
    {
        native_id = 1218,
        key = "ui.settings.save.failed",
    },
    {
        native_id = 1219,
        key = "ui.settings.reduce_motion",
    },
    {
        native_id = 1220,
        key = "ui.settings.system_reduce_motion",
    },
    {
        native_id = 1221,
        key = "ui.settings.stats.ui_dust",
    },
    {
        native_id = 1222,
        key = "ui.settings.stats.interval",
    },
    {
        native_id = 1223,
        key = "ui.settings.increased_contrast",
    },
    {
        native_id = 1224,
        key = "ui.settings.system_increased_contrast",
    },
    {
        native_id = 1225,
        key = "ui.settings.text_size",
    },
    {
        native_id = 1226,
        key = "ui.settings.section.accessibility",
    },
    {
        native_id = 1227,
        key = "ui.settings.section.particles",
    },
    {
        native_id = 1228,
        key = "ui.settings.section.other",
    },
    {
        native_id = 1229,
        key = "ui.settings.section.history",
    },
    {
        native_id = 1230,
        key = "ui.settings.persist_terminal_history",
    },
    {
        native_id = 1231,
        key = "ui.settings.delete_terminal_history",
    },
    {
        native_id = 1232,
        key = "ui.settings.confirm_delete_terminal_history",
    },
    {
        native_id = 1233,
        key = "ui.settings.history_delete.confirm_value",
    },
    {
        native_id = 1234,
        key = "ui.settings.history_delete.pending",
    },
    {
        native_id = 1235,
        key = "ui.settings.history_delete.succeeded",
    },
    {
        native_id = 1236,
        key = "ui.settings.history_delete.failed",
    },
    {
        native_id = 1237,
        key = "ui.settings.animation_scale",
    },
    {
        native_id = 1238,
        key = "ui.settings.animation_scale.tooltip",
    },
    {
        native_id = 1239,
        key = "ui.settings.animation_scale.default",
    },
    {
        native_id = 1240,
        key = "ui.settings.monochrome",
    },
    {
        native_id = 1241,
        key = "ui.settings.hover_focus",
    },
    {
        native_id = 1242,
        key = "ui.settings.hover_focus.tooltip",
    },
    {
        native_id = 1243,
        key = "ui.settings.control_size",
    },
    {
        native_id = 1244,
        key = "ui.settings.control_size.tooltip",
    },
    {
        native_id = 1245,
        key = "ui.settings.show_magnifier",
    },
    {
        native_id = 1246,
        key = "ui.settings.show_magnifier.tooltip",
    },
    {
        native_id = 1247,
        key = "ui.settings.magnifier_input_lock",
    },
    {
        native_id = 1248,
        key = "ui.settings.magnifier_input_lock.tooltip",
    },
    {
        native_id = 1249,
        key = "ui.settings.enable_particle_effects",
    },
    {
        native_id = 1250,
        key = "ui.settings.open_completed",
    },
    {
        native_id = 1251,
        key = "ui.settings.particle_effects_help",
    },
    {
        native_id = 1252,
        key = "ui.settings.open_completed_help",
    },
    {
        native_id = 1253,
        key = "ui.settings.enable_zoom",
    },
    {
        native_id = 1254,
        key = "ui.settings.enable_zoom.tooltip",
    },
    {
        native_id = 1255,
        key = "ui.settings.reset_zoom_on_animation_change",
    },
    {
        native_id = 1256,
        key = "ui.settings.reset_zoom_on_animation_change.tooltip",
    },
    {
        native_id = 1301,
        key = "ui.gif.output_scale",
    },
    {
        native_id = 1302,
        key = "ui.gif.capture_every",
    },
    {
        native_id = 1303,
        key = "ui.gif.playback_timing",
    },
    {
        native_id = 1304,
        key = "ui.gif.timing.animation",
    },
    {
        native_id = 1305,
        key = "ui.gif.timing.recorded",
    },
    {
        native_id = 1306,
        key = "ui.gif.timing.animation_description",
    },
    {
        native_id = 1307,
        key = "ui.gif.timing.recorded_description",
    },
    {
        native_id = 1308,
        key = "ui.gif.downsample_accessible",
    },
    {
        native_id = 1309,
        key = "ui.gif.saved_path.label",
    },
    {
        native_id = 1310,
        key = "ui.gif.saved_path.accessible",
    },
    {
        native_id = 1311,
        key = "ui.gif.output_scale.100",
    },
    {
        native_id = 1312,
        key = "ui.gif.output_scale.50",
    },
    {
        native_id = 1313,
        key = "ui.gif.output_scale.33",
    },
    {
        native_id = 1314,
        key = "ui.gif.output_scale.25",
    },
    {
        native_id = 1315,
        key = "ui.gif.cadence.single",
    },
    {
        native_id = 1316,
        key = "ui.gif.cadence.multiple",
    },
    {
        native_id = 1317,
        key = "ui.gif.action.cancel",
    },
    {
        native_id = 1318,
        key = "ui.gif.action.recording",
    },
    {
        native_id = 1319,
        key = "ui.gif.action.saving",
    },
    {
        native_id = 1320,
        key = "ui.gif.status.idle",
    },
    {
        native_id = 1321,
        key = "ui.gif.status.armed",
    },
    {
        native_id = 1322,
        key = "ui.gif.status.recording",
    },
    {
        native_id = 1323,
        key = "ui.gif.status.saving",
    },
    {
        native_id = 1324,
        key = "ui.gif.status.saved",
    },
    {
        native_id = 1325,
        key = "ui.gif.status.error",
    },
    {
        native_id = 1326,
        key = "ui.gif.accessibility.idle",
    },
    {
        native_id = 1327,
        key = "ui.gif.accessibility.armed",
    },
    {
        native_id = 1328,
        key = "ui.gif.accessibility.recording",
    },
    {
        native_id = 1329,
        key = "ui.gif.accessibility.saving",
    },
    {
        native_id = 1330,
        key = "ui.gif.accessibility.saved",
    },
    {
        native_id = 1331,
        key = "ui.gif.accessibility.error",
    },
    {
        native_id = 1332,
        key = "ui.gif.error.begin",
    },
    {
        native_id = 1333,
        key = "ui.gif.error.finalize",
    },
    {
        native_id = 1334,
        key = "ui.gif.cancelled_during_pause",
    },
    {
        native_id = 1335,
        key = "ui.gif.error.submit_frame",
    },
    {
        native_id = 1336,
        key = "ui.gif.cancelled_window_resize",
    },
    {
        native_id = 1401,
        key = "ui.animation.restart",
    },
    {
        native_id = 1402,
        key = "ui.animation.pause",
    },
    {
        native_id = 1403,
        key = "ui.animation.resume",
    },
    {
        native_id = 1404,
        key = "ui.animation.add_favorite",
    },
    {
        native_id = 1405,
        key = "ui.animation.remove_favorite",
    },
    {
        native_id = 1406,
        key = "ui.animation.add_collections",
    },
    {
        native_id = 1407,
        key = "ui.animation.hide_controls",
    },
    {
        native_id = 1408,
        key = "ui.animation.show_controls",
    },
    {
        native_id = 1409,
        key = "ui.animation.speed_normal",
    },
    {
        native_id = 1410,
        key = "ui.animation.speed_double",
    },
    {
        native_id = 1411,
        key = "ui.animation.speed_quadruple",
    },
    {
        native_id = 1412,
        key = "ui.animation.speed_capture",
    },
    {
        native_id = 1413,
        key = "ui.animation.show_completed",
    },
    {
        native_id = 1414,
        key = "ui.animation.completed",
    },
    {
        native_id = 1415,
        key = "ui.animation.play_from_beginning",
    },
    {
        native_id = 1416,
        key = "ui.animation.completion_failed",
    },
    {
        native_id = 1417,
        key = "ui.animation.inspection_view.top",
    },
    {
        native_id = 1418,
        key = "ui.animation.inspection_view.isometric",
    },
    {
        native_id = 1419,
        key = "ui.animation.inspection_view.returning",
    },
    {
        native_id = 1420,
        key = "ui.animation.inspection_view.capture_locked",
    },
    {
        native_id = 1421,
        key = "ui.animation.zoom",
    },
    {
        native_id = 1422,
        key = "ui.animation.confirm_recording_delete",
    },
    {
        native_id = 1500,
        key = "ui.navigation.view",
    },
    {
        native_id = 1501,
        key = "ui.navigation.sharing",
    },
    {
        native_id = 1502,
        key = "ui.png.save",
    },
    {
        native_id = 1503,
        key = "ui.png.description",
    },
    {
        native_id = 1504,
        key = "ui.png.status.idle",
    },
    {
        native_id = 1505,
        key = "ui.png.status.pending",
    },
    {
        native_id = 1506,
        key = "ui.png.status.saved",
    },
    {
        native_id = 1507,
        key = "ui.png.status.error",
    },
    {
        native_id = 1508,
        key = "ui.png.status.gif_active",
    },
    {
        native_id = 1509,
        key = "ui.png.saved_path.accessible",
    },
    {
        native_id = 1510,
        key = "ui.share_collections.heading",
    },
    {
        native_id = 1511,
        key = "ui.share_collections.export",
    },
    {
        native_id = 1512,
        key = "ui.share_collections.import",
    },
    {
        native_id = 1513,
        key = "ui.share_collections.import_selected",
    },
    {
        native_id = 1514,
        key = "ui.share_collections.cancel",
    },
    {
        native_id = 1515,
        key = "ui.share_collections.missing_animations",
    },
    {
        native_id = 1516,
        key = "ui.share_collections.not_importable",
    },
    {
        native_id = 1517,
        key = "ui.share_collections.reason.empty",
    },
    {
        native_id = 1518,
        key = "ui.share_collections.reason.invalid",
    },
    {
        native_id = 1519,
        key = "ui.share_collections.exported",
    },
    {
        native_id = 1520,
        key = "ui.share_collections.imported",
    },
    {
        native_id = 1521,
        key = "ui.share_collections.imported_with_omissions",
    },
    {
        native_id = 1522,
        key = "ui.share_collections.error.read",
    },
    {
        native_id = 1523,
        key = "ui.share_collections.error.unsupported",
    },
    {
        native_id = 1524,
        key = "ui.share_collections.error.write",
    },
    {
        native_id = 1525,
        key = "ui.builder.tool.point",
    },
    {
        native_id = 1526,
        key = "ui.builder.tool.active",
    },
    {
        native_id = 1527,
        key = "ui.builder.tool.inactive",
    },
    {
        native_id = 1528,
        key = "ui.builder.palette.steelblue",
    },
    {
        native_id = 1529,
        key = "ui.builder.palette.palevioletred",
    },
    {
        native_id = 1530,
        key = "ui.builder.palette.khaki",
    },
    {
        native_id = 1531,
        key = "ui.builder.palette.grey",
    },
    {
        native_id = 1532,
        key = "ui.builder.brush.label",
    },
    {
        native_id = 1533,
        key = "ui.builder.brush.value",
    },
    {
        native_id = 1534,
        key = "ui.builder.hide",
    },
    {
        native_id = 1535,
        key = "ui.builder.show",
    },
    {
        native_id = 1536,
        key = "ui.builder.status.idle",
    },
    {
        native_id = 1537,
        key = "ui.builder.status.armed",
    },
    {
        native_id = 1538,
        key = "ui.builder.status.selected",
    },
    {
        native_id = 1539,
        key = "ui.builder.status.constructing",
    },
    {
        native_id = 1540,
        key = "ui.builder.status.point_failed",
    },
    {
        native_id = 1541,
        key = "ui.builder.status.hidden",
    },
    {
        native_id = 1542,
        key = "ui.builder.status.queued",
    },
    {
        native_id = 1543,
        key = "ui.builder.status.queue_full",
    },
    {
        native_id = 1544,
        key = "ui.builder.status.point_capacity",
    },
    {
        native_id = 1545,
        key = "ui.builder.status.failed",
    },
    {
        native_id = 1546,
        key = "ui.builder.tool.select",
    },
    {
        native_id = 1547,
        key = "ui.builder.tool.line",
    },
    {
        native_id = 1548,
        key = "ui.builder.status.line_armed",
    },
    {
        native_id = 1549,
        key = "ui.builder.status.line_selected",
    },
    {
        native_id = 1550,
        key = "ui.builder.status.line_constructing",
    },
    {
        native_id = 1551,
        key = "ui.builder.status.line_failed",
    },
    {
        native_id = 1552,
        key = "ui.builder.status.line_capacity",
    },
    {
        native_id = 1553,
        key = "ui.builder.status.line_queued",
    },
    {
        native_id = 1554,
        key = "ui.builder.tool.circle",
    },
    {
        native_id = 1555,
        key = "ui.builder.status.circle_armed",
    },
    {
        native_id = 1556,
        key = "ui.builder.status.circle_selected",
    },
    {
        native_id = 1557,
        key = "ui.builder.status.circle_constructing",
    },
    {
        native_id = 1558,
        key = "ui.builder.status.circle_failed",
    },
    {
        native_id = 1559,
        key = "ui.builder.status.circle_capacity",
    },
    {
        native_id = 1560,
        key = "ui.builder.status.circle_queued",
    },
    {
        native_id = 1561,
        key = "ui.builder.status.circle_infeasible",
    },
    {
        native_id = 1562,
        key = "ui.context.open_exercise_builder",
    },
    {
        native_id = 1563,
        key = "ui.context.open_exercise_terminal",
    },
    {
        native_id = 1564,
        key = "ui.settings.exercise_links",
    },
    {
        native_id = 1565,
        key = "ui.settings.exercise_links.ask",
    },
    {
        native_id = 1566,
        key = "ui.settings.exercise_links.builder",
    },
    {
        native_id = 1567,
        key = "ui.settings.exercise_links.terminal",
    },
    {
        native_id = 1568,
        key = "ui.exercise_link.open_failed",
    },
    {
        native_id = 1569,
        key = "ui.builder.record.start",
    },
    {
        native_id = 1570,
        key = "ui.builder.record.stop",
    },
    {
        native_id = 1571,
        key = "ui.builder.record.save",
    },
    {
        native_id = 1572,
        key = "ui.library.new_animation",
    },
}

// Explicit formatting failure; no error is a successful English fallback.
Content_Message_Status :: enum {
    Ok,
    Missing_Key,
    Missing_Locale,
    Missing_Translation,
    Signature_Mismatch,
    Invalid_Template,
    Invalid_Argument,
    Output_Capacity,
    Invalid_State,
}

Content_Message_Value :: union {string, u32, i64, f32}

// Caller-owned named value; text is borrowed only for the duration of formatting.
Content_Format_Argument :: struct {
    name: string,
    value: Content_Message_Value,
}

// Generation-borrowed lookup result; never retain it past generation retirement.
Content_Message_View :: struct {
    message: ^Content_Message,
    template: string,
    ordinal: int,
}

// Bounded parser result shared by admission and defensive runtime formatting.
Content_Placeholder :: struct {
    name: string,
    next: int,
    closed: bool,
}

// Shared mutable state for one transactional template expansion pass.
Content_Message_Expand_State :: struct {
    arguments: []Content_Format_Argument,
    destination: []u8,
    count: ^int,
    seen: ^[2]bool,
}

// Current native consumer signature; an empty name denotes a static message.
Content_Message_Signature :: struct {
    name: string,
    kind: Content_Argument_Kind,
}

// Freeze native argument names and wire kinds independently of translated prose.
content_message_signature :: proc(id: Content_Message_Id) -> Content_Message_Signature {
    #partial switch id {
    case .Library_Suggestion_Action:
        return {
            name = "query",
            kind = .Text,
        }
    case .Library_Actions_For, .Library_Collection_Notes_Heading:
        return {
            name = "name",
            kind = .Text,
        }
    case .Library_Unicode_Completion:
        return {
            name = "symbol",
            kind = .Text,
        }
    case .Builder_Brush_Value:
        return {
            name = "value",
            kind = .Uint32,
        }
    case .Library_Status_Match_Count, .Library_Status_Match_Count_More,
         .Gif_Cadence_Multiple, .Share_Import_Selected,
         .Share_Missing_Animations, .Share_Exported, .Share_Imported,
         .Share_Imported_With_Omissions:
        return {
            name = "count",
            kind = .Uint32,
        }
    case .Settings_Stats_Dust, .Settings_Stats_Trail, .Settings_Stats_Flicker,
         .Settings_Stats_Ui_Dust, .Settings_Stats_Animation_Entries,
         .Gif_Status_Recording, .Terminal_History_Age_Seconds,
         .Terminal_History_Age_Minutes, .Terminal_History_Age_Hours,
         .Terminal_History_Age_Days:
        return {
            name = "count",
            kind = .Int64,
        }
    case .Fps_Overlay:
        return {
            name = "fps",
            kind = .Float32_One_Decimal,
        }
    }
    return {}
}

// Resolve an ID to its required key and stable cache ordinal, not its database row.
content_message_identity :: proc(
    id: Content_Message_Id) -> (Content_Required_Message, int) {
    required := CONTENT_REQUIRED_MESSAGES
    for identity, ordinal in required {
        if identity.native_id == u16(id) {
            return identity, ordinal
        }
    }
    return {}, -1
}

// Borrow one exact ID/key translation from a complete sealed generation.
content_message_lookup :: proc(
    generation: ^Content_Generation, id: Content_Message_Id,
    locale := "en-US") -> (Content_Message_View, Content_Message_Status) {
    if generation == nil || !generation.initialized || !generation.sealed ||
       generation.generation == 0 || !generation.data.complete {
        return {}, .Invalid_State
    }
    identity, ordinal := content_message_identity(id)
    if ordinal < 0 {
        return {}, .Missing_Key
    }
    locale_index := content_message_locale_index(generation, locale)
    if locale_index < 0 {
        return {}, .Missing_Locale
    }
    for index in 0..<int(generation.data.message_count) {
        message := &generation.data.messages[index]
        key, status := content_generation_text(generation, message.key)
        if status != .Ok {
            return {}, .Invalid_State
        }
        if message.native_id == identity.native_id && key == identity.key {
            return content_message_translation(generation, message, index,
                locale_index, ordinal)
        }
    }
    return {}, .Missing_Key
}

// Locate an exact admitted locale without language detection or fallback.
content_message_locale_index :: proc(
    generation: ^Content_Generation, locale: string) -> int {
    for entry, index in generation.data.locales[:generation.data.locale_count] {
        tag, status := content_generation_text(generation, entry.tag)
        if status == .Ok && tag == locale {
            return index
        }
    }
    return -1
}

// Resolve a translation by admitted row references and preserve the native ordinal.
content_message_translation :: proc(
    generation: ^Content_Generation, message: ^Content_Message,
    index, locale_index: int,
    ordinal: int) -> (Content_Message_View, Content_Message_Status) {
    for translation in generation.data.translations[:generation.data.translation_count] {
        if int(translation.message_index) != index ||
           int(translation.locale_index) != locale_index {
            continue
        }
        template, status := content_generation_text(generation, translation.template)
        if status != .Ok {
            return {}, .Invalid_State
        }
        return {
            message = message,
            template = template,
            ordinal = ordinal,
        }, .Ok
    }
    return {}, .Missing_Translation
}

// Recognize the frozen ASCII identifier grammar used in named substitutions.
content_message_argument_name_valid :: proc(name: string) -> bool {
    if len(name) == 0 || len(name) > 32 || name[0] < 'a' || name[0] > 'z' {
        return false
    }
    for byte in transmute([]u8)name {
        if !(byte >= 'a' && byte <= 'z') && !(byte >= '0' && byte <= '9') &&
           byte != '_' {
            return false
        }
    }
    return true
}

// Parse one simple placeholder; escaped and nested braces are intentionally invalid.
content_message_placeholder :: proc(
    template: string, opening: int) -> Content_Placeholder {
    closing := opening + 1
    for closing < len(template) && template[closing] != '}' {
        if template[closing] == '{' {
            return {
                next = closing,
            }
        }
        closing += 1
    }
    if closing == len(template) {
        return {
            next = closing,
        }
    }
    name := template[opening + 1:closing]
    return {
        name = name,
        next = closing + 1,
        closed = content_message_argument_name_valid(name),
    }
}

// Check caller names and types against the generation-owned declared signature.
content_message_validate_arguments :: proc(
    generation: ^Content_Generation, message: ^Content_Message,
    arguments: []Content_Format_Argument) -> Content_Message_Status {
    if len(arguments) != int(message.argument_count) || len(arguments) > 2 {
        return .Signature_Mismatch
    }
    for declared in message.arguments[:message.argument_count] {
        name, status := content_generation_text(generation, declared.name)
        if status != .Ok {
            return .Invalid_State
        }
        matches := 0
        for argument in arguments {
            if argument.name != name {
                continue
            }
            matches += 1
            validation := content_message_validate_value(declared.kind, argument.value)
            if validation != .Ok {
                return validation
            }
        }
        if matches != 1 {
            return .Signature_Mismatch
        }
    }
    return .Ok
}

// Enforce wire widths, bounded UTF-8 text, nonnegative counts, and finite FPS.
content_message_validate_value :: proc(
    kind: Content_Argument_Kind,
    value: Content_Message_Value) -> Content_Message_Status {
    if !content_message_kind_matches_value(kind, value) {
        return .Signature_Mismatch
    }
    switch item in value {
    case string:
        if len(item) > UI_FORMAT_TEXT_BYTE_CAPACITY || !utf8.valid_string(item) {
            return .Invalid_Argument
        }
    case i64:
        if item < 0 {
            return .Invalid_Argument
        }
    case f32:
        if math.is_nan(item) || math.is_inf(item) {
            return .Invalid_Argument
        }
    case u32:
    case:
        return .Invalid_Argument
    }
    return .Ok
}

// Enforce exact wire-kind compatibility before deeper value-specific checks.
content_message_kind_matches_value :: proc(
    kind: Content_Argument_Kind, value: Content_Message_Value) -> bool {
    switch item in value {
    case string:
        return kind == .Text
    case u32:
        return kind == .Uint32
    case i64:
        return kind == .Int64
    case f32:
        return kind == .Float32_One_Decimal
    }
    return false
}

// Render one already validated value into bounded scratch without an allocator.
content_message_value_text :: proc(
    value: Content_Message_Value, storage: []u8) -> string {
    switch item in value {
    case string:
        return item
    case u32:
        return fmt.bprintf(storage, "%d", item)
    case i64:
        return fmt.bprintf(storage, "%d", item)
    case f32:
        return fmt.bprintf(storage, "%.1f", item)
    }
    return ""
}

// Resolve a named caller value; absent or unknown substitutions remain errors.
content_message_substitution :: proc(
    name: string, arguments: []Content_Format_Argument,
    storage: []u8) -> (string, int) {
    for argument, index in arguments {
        if argument.name == name {
            return content_message_value_text(argument.value, storage), index
        }
    }
    return "", -1
}

// Append a whole literal/value or reject it without truncating the fixed scratch.
content_message_append :: proc(
    destination: []u8, count: ^int, text: string) -> bool {
    if len(text) > len(destination) - count^ {
        return false
    }
    copy(destination[count^:], text)
    count^ += len(text)
    return true
}

// Expand the frozen grammar transactionally, requiring every declared argument.
content_message_expand :: proc(
    template: string, arguments: []Content_Format_Argument,
    destination: []u8) -> (int, Content_Message_Status) {
    seen: [2]bool
    count, index := 0, 0
    state: Content_Message_Expand_State = {
        arguments = arguments,
        destination = destination,
        count = &count,
        seen = &seen,
    }
    for index < len(template) {
        status, next := content_message_expand_segment(template, index, &state)
        if status != .Ok {
            return 0, status
        }
        index = next
        if index == len(template) {
            break
        }
    }
    for used in seen[:len(arguments)] {
        if !used {
            return 0, .Invalid_Template
        }
    }
    return count, .Ok
}

// Expand one template segment and optional following placeholder from the current index.
content_message_expand_segment :: proc(
    template: string, cursor: int,
    state: ^Content_Message_Expand_State) -> (Content_Message_Status, int) {
    index := cursor
    if template[index] == '}' {
        return .Invalid_Template, index
    }
    start := index
    for index < len(template) && template[index] != '{' && template[index] != '}' {
        index += 1
    }
    if !content_message_append(
        state.destination, state.count, template[start:index]) {
        return .Output_Capacity, index
    }
    if index == len(template) {
        return .Ok, index
    }
    if template[index] == '}' {
        return .Invalid_Template, index
    }
    return content_message_expand_placeholder(template, index, state)
}

// Expand one validated placeholder and record the matched named argument.
content_message_expand_placeholder :: proc(
    template: string, opening: int,
    state: ^Content_Message_Expand_State) -> (Content_Message_Status, int) {
    placeholder := content_message_placeholder(template, opening)
    numeric_storage: [64]u8
    value, argument_index := content_message_substitution(
        placeholder.name, state.arguments, numeric_storage[:])
    if !placeholder.closed || argument_index < 0 {
        return .Invalid_Template, opening
    }
    if !content_message_append(state.destination, state.count, value) {
        return .Output_Capacity, opening
    }
    state.seen[argument_index] = true
    return .Ok, placeholder.next
}

// Format into caller-owned storage only on success; failed calls preserve its bytes.
content_message_format :: proc(
    generation: ^Content_Generation, id: Content_Message_Id,
    arguments: []Content_Format_Argument, destination: []u8,
    locale := "en-US") -> (string, Content_Message_Status) {
    view, status := content_message_lookup(generation, id, locale)
    if status != .Ok {
        return "", status
    }
    status = content_message_validate_arguments(generation, view.message, arguments)
    if status != .Ok {
        return "", status
    }
    scratch: [UI_FORMAT_OUTPUT_BYTE_CAPACITY]u8
    count, expanded := content_message_expand(view.template, arguments, scratch[:])
    if expanded != .Ok {
        return "", expanded
    }
    if count > len(destination) {
        return "", .Output_Capacity
    }
    copy(destination, scratch[:count])
    return string(destination[:count]), .Ok
}
