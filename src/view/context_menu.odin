package view

import core "../core"
import input "input"
import terminalview "terminal"
import termemulator "../terminal/emulator"
import log "core:log"
import viewmodel "ui/model"
import uioverlay "ui/overlay"
import uipresentation "ui/presentation"
import exerciseheader "../core/exercise_header"

// execute_context_menu_paste uses the same bounded owner paths as keyboard paste.
execute_context_menu_paste :: proc(
    state: ^core.Euclid_General_State, runtime: ^input.Input_Runtime) {
    if !uioverlay.context_menu_paste_available(state) {
        log.warn("context_menu_paste_rejected reason=input_unavailable")
        return
    }
    text, read := input.input_read_clipboard_text()
    if !read || len(text) == 0 {
        return
    }
    accepted := false
    if state^.shell.phase == .Running && runtime != nil {
        _ = input.input_runtime_set_owner(runtime, {
            kind = .Terminal_Session,
            id = u64(state^.shell.operation_id.slot),
            generation = state^.shell.operation_id.generation,
        })
        mode := termemulator.interpreter_input_mode(&state^.terminal.output_interpreter)
        accepted = input.input_terminal_enqueue_paste(runtime, text, mode.bracketed_paste)
    } else if state^.shell.phase == .Inactive {
        accepted = terminalview.terminal_insert_clipboard_text(&state^.terminal, text)
    }
    if !accepted {
        log.warn("context_menu_paste_rejected reason=admission")
    }
}

// execute_context_menu_command revalidates the retained target before owner mutation.
execute_context_menu_command :: proc(
    state: ^core.Euclid_General_State, runtime: ^input.Input_Runtime) {
    menu := &state^.ui_runtime.context_menu
    command := menu^.pending
    menu^.pending = .None
    if command == .None {
        return
    }
    if !uioverlay.context_menu_target_valid(state) {
        log.warn("context_menu_command_rejected reason=stale_target")
        return
    }
    if menu^.target.domain == .Presentation {
        execute_context_menu_presentation(state, menu^.target, command)
        return
    }

    if command == viewmodel.Ui_Context_Command.Paste {
        execute_context_menu_paste(state, runtime)
    } else if command == .Copy {
        if !terminalview.terminal_copy_view_selection(&state^.terminal) {
            log.warn("context_menu_copy_rejected")
        }
    }

}

// Exercise commands bypass the primary-link preference without changing it.
execute_context_menu_presentation :: proc(
    state: ^core.Euclid_General_State, id: viewmodel.Ui_Node_Id,
    command: viewmodel.Ui_Context_Command) {
    if command != .Open_In_Builder && command != .Open_In_Terminal {
        uioverlay.context_menu_execute_presentation(state, command)
        return
    }
    link, visible := uipresentation.presentation_current_link(state, id)
    if !visible {
        log.warn("context_menu_command_rejected reason=stale_target")
        return
    }
    destination := exerciseheader.Link_Destination.Builder if
        command == .Open_In_Builder else exerciseheader.Link_Destination.Terminal
    uipresentation.presentation_launch_link(state, link.target, destination)
}
