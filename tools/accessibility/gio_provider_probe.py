#!/usr/bin/env python3
"""Independent private-bus AT-SPI checks for the Odin GIO provider fixture."""

import os
import sys
import time

import gi

gi.require_version("Atspi", "2.0")
gi.require_version("Gio", "2.0")
from gi.repository import Atspi, Gio, GLib


def call(connection, name, path, interface, method, signature="()", values=()):
    """Invoke one AT-SPI method through an independent GIO client."""
    return connection.call_sync(
        name, path, interface, method, GLib.Variant(signature, values), None,
        Gio.DBusCallFlags.NONE, 2000, None).unpack()

def shell(connection, name):
    """Check accordion, splitter, Settings, GIF and content-free named panes."""
    accessible = "org.a11y.atspi.Accessible"
    properties = "org.freedesktop.DBus.Properties"
    prefix = "/org/a11y/atspi/accessible/n"
    assert call(connection, name, prefix + "2", accessible, "GetRole") == (62,)
    states = call(connection, name, prefix + "2", accessible, "GetState")[0]
    assert states[0] & (1 << 9)
    assert not states[0] & (1 << 10)
    assert call(connection, name, prefix + "3", accessible, "GetRole") == (51,)
    value = call(connection, name, prefix + "3", properties, "Get",
                 "(ss)", ("org.a11y.atspi.Value", "CurrentValue"))[0].unpack()
    assert value == 35.0
    geometry = call(connection, name, prefix + "3", "org.a11y.atspi.Component",
                    "GetExtents", "(u)", (1,))[0]
    assert geometry == (20, 10, 8, 80)
    assert call(connection, name, prefix + "4", accessible, "GetRole") == (7,)
    assert call(connection, name, prefix + "5", accessible, "GetRole") == (54,)
    for number, label in ((6, "Presentation"), (7, "Terminal")):
        path = prefix + str(number)
        assert call(connection, name, path, properties, "Get",
                    "(ss)", (accessible, "Name"))[0].unpack() == label
        interfaces = call(connection, name, path, accessible, "GetInterfaces")[0]
        assert "org.a11y.atspi.Text" not in interfaces
        assert "org.a11y.atspi.Value" not in interfaces


def shell_events(connection, name):
    """Observe distinct native owner intents in their publication order."""
    seen = []
    loop = GLib.MainLoop()
    def received(connection, sender, path, interface, member, parameters, data):
        values = parameters.unpack()
        detail = values[0]
        if member == "ChildrenChanged" and path.endswith("/n6"):
            seen.append(("hierarchy", detail))
        elif member == "PropertyChange" and path.endswith("/n2"):
            seen.append(("name", detail))
        elif member == "StateChanged" and path.endswith("/n2"):
            if detail in ("expanded", "focused"):
                seen.append((detail, values[1]))
        elif member == "SelectionChanged" and path.endswith("/window"):
            seen.append(("selection", detail))
        elif member == "TextCaretMoved" and path.endswith("/n8"):
            seen.append(("caret", values[1]))
        elif member == "Announcement" and path.endswith("/n5"):
            seen.append(("live", values[1]))
    subscription = connection.signal_subscribe(
        name, "org.a11y.atspi.Event.Object", None, None, None,
        Gio.DBusSignalFlags.NONE, received, None)
    connection.flush_sync(None)
    print("R", end="", flush=True)
    GLib.timeout_add(2500, lambda: (loop.quit(), False)[1])
    loop.run()
    connection.signal_unsubscribe(subscription)
    assert seen == [
        ("hierarchy", "add"), ("name", "accessible-name"), ("expanded", 1),
        ("selection", ""), ("focused", 1), ("caret", 2), ("live", 1),
    ], seen
    print("independent shell AT-SPI event checks passed", file=sys.stderr)

def text(connection, name):
    """Verify Unicode, empty text, selection and granular owner-backed editing."""
    path = "/org/a11y/atspi/accessible/n2"
    tree = "/org/a11y/atspi/accessible/n3"
    accessible = "org.a11y.atspi.Accessible"
    interface = "org.a11y.atspi.Text"
    editable = "org.a11y.atspi.EditableText"
    def get(method, signature="()", values=()):
        return call(connection, name, path, interface, method, signature, values)
    def edit(method, signature="()", values=()):
        return call(connection, name, path, editable, method, signature, values)
    interfaces = call(connection, name, path, accessible, "GetInterfaces")[0]
    assert interface in interfaces and editable in interfaces
    assert call(connection, name, path, accessible, "GetRelationSet") == (
        [(3, [(name, tree)])],)
    assert call(connection, name, tree, accessible, "GetRelationSet") == (
        [(4, [(name, path)])],)
    assert get("GetCharacterCount") == (0,)
    assert get("GetText", "(ii)", (0, -1)) == ("",)
    assert get("GetCaretOffset") == (0,)
    assert get("GetNSelections") == (0,)
    assert get("GetDefaultAttributes") == ({},)
    assert get("GetAttributeRun", "(ib)", (0, True)) == ({}, 0, 0)
    assert get("GetAttributes", "(i)", (0,)) == ({}, 0, 0)
    assert get("GetCharacterExtents", "(iu)", (0, 0)) == (-2147483648, -2147483648, 0, 0)
    assert get("GetRangeExtents", "(iiu)", (0, 0, 0)) == (-2147483648, -2147483648, 0, 0)
    assert get("GetOffsetAtPoint", "(iiu)", (0, 0, 0)) == (-1,)
    assert edit("SetTextContents", "(s)", ("Aé🦉e\u0301",)) == (True,)
    assert get("GetCharacterCount") == (5,)
    assert get("GetText", "(ii)", (1, 4)) == ("é🦉e",)
    assert get("GetCharacterAtOffset", "(i)", (2,)) == (ord("🦉"),)
    assert get("GetStringAtOffset", "(iu)", (2, 0)) == ("🦉", 2, 3)
    assert get("GetCharacterExtents", "(iu)", (1, 1)) == (22, 20, 8, 20)
    assert get("GetRangeExtents", "(iiu)", (1, 3, 1)) == (22, 20, 16, 20)
    assert get("GetOffsetAtPoint", "(iiu)", (22, 25, 1)) == (1,)
    try:
        get("GetText", "(ii)", (0, 6))
    except GLib.Error:
        pass
    else:
        raise AssertionError("invalid Unicode range admitted")
    assert get("SetSelection", "(iii)", (0, 1, 3)) == (True,)
    assert get("GetSelection", "(i)", (0,)) == (1, 3)
    assert get("GetNSelections") == (1,)
    assert edit("InsertText", "(isi)", (2, "界", len("界".encode()))) == (True,)
    assert get("GetText", "(ii)", (0, -1)) == ("Aé界🦉e\u0301",)
    assert edit("DeleteText", "(ii)", (3, 4)) == (True,)
    assert get("GetText", "(ii)", (0, -1)) == ("Aé界e\u0301",)
    assert edit("CopyText", "(ii)", (1, 3)) == (True,)
    assert edit("CutText", "(ii)", (1, 3)) == (True,)
    assert get("GetText", "(ii)", (0, -1)) == ("Ae\u0301",)
    assert edit("PasteText", "(i)", (1,)) == (True,)
    assert get("GetText", "(ii)", (0, -1)) == ("Aé界e\u0301",)
    assert get("SetCaretOffset", "(i)", (2,)) == (True,)
    assert get("GetCaretOffset") == (2,)
    assert get("GetNSelections") == (0,)
    assert edit("SetTextContents", "(s)", ("",)) == (True,)
    assert get("GetCharacterCount") == (0,)
    assert get("GetText", "(ii)", (0, 0)) == ("",)
    assert get("GetAttributeRun", "(ib)", (0, False)) == ({}, 0, 0)
    print("independent Unicode and granular Search AT-SPI checks passed")

def tree(connection, name):
    """Verify native Tree order, selection, expansion, reveal and retired paths."""
    prefix = "/org/a11y/atspi/accessible/n"
    accessible = "org.a11y.atspi.Accessible"
    component = "org.a11y.atspi.Component"
    action = "org.a11y.atspi.Action"
    selection = "org.a11y.atspi.Selection"
    properties = "org.freedesktop.DBus.Properties"
    def get(path, interface, method, signature="()", values=()):
        return call(connection, name, path, interface, method, signature, values)
    def property(path, interface, key):
        return get(path, properties, "Get", "(ss)", (interface, key))[0].unpack()
    def wait(predicate):
        for _ in range(50):
            try:
                if predicate():
                    return
            except GLib.Error:
                pass
            time.sleep(0.02)
        raise AssertionError("native Tree publication did not settle")
    def actions(path):
        return [item[0] for item in get(path, action, "GetActions")[0]]
    def invoke(path, target):
        index = actions(path).index(target)
        assert get(path, action, "DoAction", "(i)", (index,)) == (True,)
    def ghost(path):
        try:
            get(path, accessible, "GetRole")
        except GLib.Error:
            return True
        return False
    root, branch, leaf, sibling = [prefix + str(index) for index in (2, 3, 4, 5)]
    assert get(root, accessible, "GetRole") == (65,)
    assert get(root, accessible, "GetChildren") == ([(name, branch), (name, sibling)],)
    assert get(branch, accessible, "GetIndexInParent") == (0,)
    assert get(branch, accessible, "GetAttributes")[0]["posinset"] == "1"
    assert get(sibling, accessible, "GetAttributes")[0]["setsize"] == "2"
    assert selection in get(root, accessible, "GetInterfaces")[0]
    assert "org.a11y.atspi.Value" not in get(root, accessible, "GetInterfaces")[0]
    assert property(root, selection, "NSelectedChildren") == 1
    assert get(root, selection, "GetSelectedChild", "(i)", (0,)) == ((name, leaf),)
    assert get(root, selection, "IsChildSelected", "(i)", (0,)) == (False,)
    print("R", end="", flush=True)
    wait(lambda: get(root, accessible, "GetChildren") ==
         ([(name, sibling), (name, branch)],))
    assert get(branch, accessible, "GetIndexInParent") == (1,)
    assert get(branch, accessible, "GetAttributes")[0]["posinset"] == "2"
    assert get(sibling, accessible, "GetAttributes")[0]["posinset"] == "1"
    assert get(root, selection, "GetSelectedChild", "(i)", (0,)) == ((name, leaf),)
    assert "expand" in actions(branch) and "collapse" in actions(branch)
    invoke(branch, "collapse")
    wait(lambda: ghost(leaf))
    assert not get(branch, accessible, "GetState")[0][0] & (1 << 10)
    assert property(root, selection, "NSelectedChildren") == 0
    invoke(branch, "expand")
    new_leaf = prefix + "6"
    wait(lambda: get(branch, accessible, "GetChildren") == ([(name, new_leaf)],))
    assert get(branch, accessible, "GetState")[0][0] & (1 << 10)
    assert ghost(leaf)
    assert get(new_leaf, component, "ScrollTo", "(u)", (6,)) == (True,)
    assert get(new_leaf, component, "EnsureVisible") == (True,)
    assert get(root, selection, "SelectChild", "(i)", (0,)) == (True,)
    wait(lambda: get(sibling, accessible, "GetState")[0][0] & (1 << 23))
    assert get(root, selection, "GetSelectedChild", "(i)", (0,)) == ((name, sibling),)
    assert ghost(leaf)
    print("independent Tree AT-SPI reorder, reveal and retirement checks passed",
          file=sys.stderr)

def menu(connection, name):
    """Verify localized action names, separate shortcuts and confirmation name events."""
    prefix = "/org/a11y/atspi/accessible/n"
    accessible = "org.a11y.atspi.Accessible"
    action = "org.a11y.atspi.Action"
    delete, rename = prefix + "3", prefix + "4"
    assert call(connection, name, delete, action, "GetName", "(i)", (1,)) == ("Delete",)
    assert call(connection, name, delete, action, "GetKeyBinding", "(i)", (1,)) == ("",)
    assert call(connection, name, rename, action, "GetName", "(i)", (1,)) == ("Rename",)
    assert call(connection, name, rename, action, "GetLocalizedName", "(i)", (1,)) == (
        "Rename",)
    assert call(connection, name, rename, action, "GetKeyBinding", "(i)", (1,)) == ("F2",)
    actions = call(connection, name, rename, action, "GetActions")[0]
    assert actions[1] == ("Rename", "", "F2")
    seen = []
    loop = GLib.MainLoop()
    def received(connection, sender, path, interface, member, parameters, data):
        if member == "PropertyChange" and path == delete:
            values = parameters.unpack()
            if values[0] == "accessible-name":
                value = values[3]
                seen.append(value.unpack() if hasattr(value, "unpack") else value)
    subscription = connection.signal_subscribe(
        name, "org.a11y.atspi.Event.Object", "PropertyChange", delete, None,
        Gio.DBusSignalFlags.NONE, received, None)
    connection.flush_sync(None)
    print("R", end="", flush=True)
    GLib.timeout_add(1200, lambda: (loop.quit(), False)[1])
    loop.run()
    connection.signal_unsubscribe(subscription)
    assert seen == ["Confirm Delete?"], seen
    assert call(connection, name, delete, action, "GetName", "(i)", (1,)) == (
        "Confirm Delete?",)
    assert call(connection, name, delete, accessible, "GetRole") == (35,)
    print("independent menu name and shortcut AT-SPI checks passed", file=sys.stderr)

def board(connection, name):
    """Verify scoped multiline Notes, focus, and localized Board Save facts."""
    prefix = "/org/a11y/atspi/accessible/n"
    accessible = "org.a11y.atspi.Accessible"
    component = "org.a11y.atspi.Component"
    text = "org.a11y.atspi.Text"
    editable = "org.a11y.atspi.EditableText"
    properties = "org.freedesktop.DBus.Properties"
    name_path, notes, save = [prefix + str(index) for index in (2, 3, 4)]
    assert call(connection, name, name_path, accessible, "GetState")[0][0] & (1 << 12)
    assert call(connection, name, notes, accessible, "GetState")[0][0] & (1 << 6)
    assert call(connection, name, notes, accessible, "GetState")[0][0] & (1 << 17)
    interfaces = call(connection, name, notes, accessible, "GetInterfaces")[0]
    assert text in interfaces and editable in interfaces
    assert call(connection, name, save, properties, "Get", "(ss)",
                (accessible, "HelpText"))[0].unpack() == (
                    "Save applies to both Name and Notes.")
    assert call(connection, name, notes, component, "GrabFocus") == (True,)
    assert call(connection, name, notes, accessible, "GetState")[0][0] & (1 << 12)
    assert call(connection, name, notes, editable, "SetTextContents", "(s)",
                ("first\nsecond",)) == (True,)
    assert call(connection, name, notes, text, "GetText", "(ii)", (0, -1)) == (
        "first\nsecond",)
    print("independent Board Notes handoff and Save AT-SPI checks passed",
          file=sys.stderr)

def sharing(connection, name):
    """Verify Sharing hierarchy, locked controls, status and modal membership facts."""
    prefix = "/org/a11y/atspi/accessible/n"
    accessible = "org.a11y.atspi.Accessible"
    properties = "org.freedesktop.DBus.Properties"
    def path(number):
        return prefix + str(number)
    def states(number):
        return call(connection, name, path(number), accessible, "GetState")[0]
    def parent(number):
        return call(connection, name, path(number), properties, "Get",
                    "(ss)", (accessible, "Parent"))[0].unpack()
    assert states(2)[0] & (1 << 8)
    assert states(2)[0] & (1 << 11)
    assert parent(3) == (name, path(2))
    assert states(3)[0] & (1 << 4)
    assert not states(4)[0] & (1 << 8)
    assert states(4)[1] & (1 << 11)
    assert call(connection, name, path(5), accessible, "GetRole") == (54,)
    assert call(connection, name, path(5), properties, "Get",
                "(ss)", (accessible, "Name"))[0].unpack() == "Could not read file"
    assert states(6)[0] & (1 << 16)
    assert parent(7) == (name, path(6))
    assert states(7)[0] & (1 << 12)
    assert call(connection, name, path(3), "org.a11y.atspi.Component",
                "EnsureVisible") == (True,)
    print("independent Sharing and membership AT-SPI checks passed", file=sys.stderr)

def status(connection, name):
    """Verify copied completion/error announcements and no repeat on a redraw."""
    path = "/org/a11y/atspi/accessible/n2"
    accessible = "org.a11y.atspi.Accessible"
    seen = []
    loop = GLib.MainLoop()
    def received(connection, sender, path, interface, member, parameters, data):
        if member == "Announcement" and path.endswith("/n2"):
            values = parameters.unpack()
            seen.append((values[1], values[3].unpack()))
    subscription = connection.signal_subscribe(
        name, "org.a11y.atspi.Event.Object", "Announcement", path, None,
        Gio.DBusSignalFlags.NONE, received, None)
    connection.flush_sync(None)
    print("R", end="", flush=True)
    GLib.timeout_add(1800, lambda: (loop.quit(), False)[1])
    loop.run()
    connection.signal_unsubscribe(subscription)
    assert seen == [(1, "Recording"), (1, "Saved"), (1, "Error")], seen
    states = call(connection, name, path, accessible, "GetState")[0]
    assert not states[0] & (1 << 3)
    assert call(connection, name, path, "org.freedesktop.DBus.Properties", "Get",
                "(ss)", (accessible, "Description"))[0].unpack() == "Error detail"
    print("independent completion, error and redraw AT-SPI checks passed", file=sys.stderr)


def main():
    """Verify registry, roles, cache, Value, and pyatspi discovery."""
    address, name = sys.argv[1:3]
    os.environ["AT_SPI_BUS_ADDRESS"] = address
    os.environ["DBUS_SESSION_BUS_ADDRESS"] = address
    connection = Gio.DBusConnection.new_for_address_sync(
        address, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT |
        Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
    if len(sys.argv) > 3 and sys.argv[3] == "shell":
        shell(connection, name)
        shell_events(connection, name)
        return
    if len(sys.argv) > 3 and sys.argv[3] == "text":
        text(connection, name)
        return
    if len(sys.argv) > 3 and sys.argv[3] == "tree":
        tree(connection, name)
        return
    if len(sys.argv) > 3 and sys.argv[3] == "menu":
        menu(connection, name)
        return
    if len(sys.argv) > 3 and sys.argv[3] == "board":
        board(connection, name)
        return
    if len(sys.argv) > 3 and sys.argv[3] == "sharing":
        sharing(connection, name)
        return
    if len(sys.argv) > 3 and sys.argv[3] == "status":
        status(connection, name)
        return
    root = "/org/a11y/atspi/accessible/root"
    window = "/org/a11y/atspi/accessible/window"
    accessible = "org.a11y.atspi.Accessible"
    assert call(connection, name, root, accessible, "GetRole") == (75,)
    assert call(connection, name, window, accessible, "GetRole") == (23,)
    assert call(connection, name, window, "org.freedesktop.DBus.Properties",
                "Get", "(ss)", (accessible, "Name"))[0].unpack() == "Euclid GIO fixture"
    button = "/org/a11y/atspi/accessible/n2"
    component = "org.a11y.atspi.Component"
    assert call(connection, name, button, component, "GetExtents", "(u)", (0,))[0] == (
        -2147483648, -2147483648, 0, 0)
    assert call(connection, name, button, component, "GetPosition", "(u)", (0,)) == (
        -2147483648, -2147483648)
    assert call(connection, name, button, component, "GetExtents", "(u)", (1,))[0] == (
        10, 10, 20, 20)
    assert call(connection, name, button, component, "Contains", "(iiu)", (10, 10, 0)) == (
        False,)
    assert call(connection, name, button, component, "GetAccessibleAtPoint", "(iiu)",
                (10, 10, 0)) == (("", "/org/a11y/atspi/null"),)
    assert "org.a11y.atspi.Action" in call(connection, name, button, accessible,
                                            "GetInterfaces")[0]
    assert call(connection, name, button, "org.a11y.atspi.Action", "GetActions")[0] == [
        ("focus", "", ""), ("activate", "", "")]
    assert call(connection, name, button, "org.a11y.atspi.Action", "GetName",
                "(i)", (1,)) == ("activate",)
    assert call(connection, name, button, "org.a11y.atspi.Action", "DoAction",
                "(i)", (1,)) == (True,)
    cache = call(connection, name, "/org/a11y/atspi/cache",
                 "org.a11y.atspi.Cache", "GetItems")[0]
    assert len(cache) >= 4
    assert any(item[6] == "Euclid GIO fixture" for item in cache)
    value = call(connection, name, "/org/a11y/atspi/accessible/n3",
                 "org.freedesktop.DBus.Properties", "Get",
                 "(ss)", ("org.a11y.atspi.Value", "CurrentValue"))[0].unpack()
    assert value == 4.0
    assert Atspi.init() == 0
    desktop = Atspi.get_desktop(0)
    assert any(desktop.get_child_at_index(index).get_name() == "Euclid GIO fixture"
               for index in range(desktop.get_child_count()))
    print("independent AT-SPI D-Bus and pyatspi checks passed")


if __name__ == "__main__":
    main()
