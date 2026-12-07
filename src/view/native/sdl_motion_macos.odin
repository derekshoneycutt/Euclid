#+build darwin

package native

import "base:intrinsics"
import foundation "core:sys/darwin/Foundation"
import objc "core:sys/darwin/ObjectiveC"

@(objc_class="NSWorkspace")
Sdl_Motion_Workspace :: struct {
    using _: foundation.Object,
}

// sdl_query_reduced_motion reads NSWorkspace accessibility policy on the display owner.
sdl_query_reduced_motion :: proc() -> (bool, Sdl_Motion_Status) {
    workspace := intrinsics.objc_send(
        ^Sdl_Motion_Workspace, Sdl_Motion_Workspace, "sharedWorkspace")
    if workspace == nil {
        return false, .Failed
    }
    selector := objc.sel_registerName("accessibilityDisplayShouldReduceMotion")
    if !objc.class_respondsToSelector(
        objc.object_getClass(cast(objc.id)workspace), selector) {
        return false, .Unavailable
    }
    requested := intrinsics.objc_send(
        objc.BOOL, workspace, "accessibilityDisplayShouldReduceMotion")
    return bool(requested), .Supported
}
