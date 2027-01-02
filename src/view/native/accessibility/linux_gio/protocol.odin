#+build linux
package linux_gio

PREFIX :: "org.a11y.atspi."
ROOT_PATH :: "/org/a11y/atspi/accessible/root"
WINDOW_PATH :: "/org/a11y/atspi/accessible/window"
CACHE_PATH :: "/org/a11y/atspi/cache"
NULL_PATH :: "/org/a11y/atspi/null"
NODE_PREFIX :: "/org/a11y/atspi/accessible/n"

ACCESSIBLE_XML :: #load("protocol/Accessible.xml", cstring)
APPLICATION_XML :: #load("protocol/Application.xml", cstring)
COMPONENT_XML :: #load("protocol/Component.xml", cstring)
ACTION_XML :: #load("protocol/Action.xml", cstring)
VALUE_XML :: #load("protocol/Value.xml", cstring)
CACHE_XML :: #load("protocol/Cache.xml", cstring)
TEXT_XML :: #load("protocol/Text.xml", cstring)
EDITABLE_TEXT_XML :: #load("protocol/EditableText.xml", cstring)
SELECTION_XML :: #load("protocol/Selection.xml", cstring)
