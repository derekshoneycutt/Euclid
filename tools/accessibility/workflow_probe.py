#!/usr/bin/env python3
"""Run an independent AT-SPI workflow against a real, privately registered debug SDL."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import traceback

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib


ROOT = Path(__file__).resolve().parents[2]
EVIDENCE = ROOT / ".build" / "accessibility" / "workflow"
BINARY = ROOT / ".build" / "debug" / "euclid"
ACCESSIBLE = "org.a11y.atspi.Accessible"
COMPONENT = "org.a11y.atspi.Component"
ACTION = "org.a11y.atspi.Action"
TEXT = "org.a11y.atspi.Text"
EDITABLE = "org.a11y.atspi.EditableText"
PROPERTIES = "org.freedesktop.DBus.Properties"
WINDOW = "/org/a11y/atspi/accessible/window"
ROOT_PATH = "/org/a11y/atspi/accessible/root"


def call(connection, name, path, interface, method, signature="()", values=()):
    """Invoke one AT-SPI method on the private bus."""
    return connection.call_sync(
        name, path, interface, method, GLib.Variant(signature, values), None,
        Gio.DBusCallFlags.NONE, 4000, None).unpack()


def property_value(connection, name, path, interface, key):
    """Read one D-Bus property without retaining a native reference."""
    value = call(connection, name, path, PROPERTIES, "Get", "(ss)",
                 (interface, key))[0]
    return value.unpack() if hasattr(value, "unpack") else value


def node_name(connection, name, path):
    """Read one localized Accessible name."""
    return property_value(connection, name, path, ACCESSIBLE, "Name")


def children(connection, name, path):
    """Read current child references from one Accessible."""
    return call(connection, name, path, ACCESSIBLE, "GetChildren")[0]


def states(connection, name, path):
    """Read the AT-SPI state mask for one current node."""
    return call(connection, name, path, ACCESSIBLE, "GetState")[0][0]


def actions(connection, name, path):
    """Read localized action names and independent shortcut facts."""
    return call(connection, name, path, ACTION, "GetActions")[0]


def invoke(connection, name, path, action):
    """Invoke one advertised action by its exact native name."""
    names = [entry[0] for entry in actions(connection, name, path)]
    if action not in names:
        raise AssertionError(f"{action!r} absent from {names!r}")
    return call(connection, name, path, ACTION, "DoAction", "(i)",
                (names.index(action),))[0]


def wait(predicate, description, timeout=15):
    """Wait for an observable native condition, retaining the latest failure."""
    deadline = time.monotonic() + timeout
    last = None
    while time.monotonic() < deadline:
        while GLib.MainContext.default().iteration(False):
            pass
        try:
            result = predicate()
            if result:
                return result
        except (GLib.Error, AssertionError) as error:
            last = error
        time.sleep(0.05)
    raise AssertionError(f"{description} timed out; last={last}")


def descendants(connection, name, path=WINDOW, depth=12):
    """Walk current children without retaining predecessor generations."""
    yield path
    if depth == 0:
        return
    try:
        current = children(connection, name, path)
    except GLib.Error:
        return
    for bus, child in current:
        if bus == name:
            yield from descendants(connection, name, child, depth - 1)


def find(connection, name, label, role=None):
    """Find one current node by localized name and optional native role."""
    for path in descendants(connection, name):
        try:
            if node_name(connection, name, path) != label:
                continue
            if role is None or call(connection, name, path, ACCESSIBLE, "GetRole")[0] == role:
                return path
        except GLib.Error:
            continue
    return None


def child_named(connection, name, parent, label):
    """Find one direct child by localized name."""
    for bus, path in children(connection, name, parent):
        if bus == name and node_name(connection, name, path) == label:
            return path
    return None


def unavailable(connection, name, path):
    """Prove a retired path cannot resolve or act on a replacement."""
    try:
        call(connection, name, path, ACCESSIBLE, "GetRole")
    except GLib.Error:
        try:
            call(connection, name, path, COMPONENT, "GrabFocus")
        except GLib.Error:
            return True
    return False


def discover(connection):
    """Discover only the Euclid root exported on this private bus."""
    names = call(connection, "org.freedesktop.DBus", "/org/freedesktop/DBus",
                 "org.freedesktop.DBus", "ListNames")[0]
    for name in names:
        if not name.startswith(":"):
            continue
        try:
            if call(connection, name, ROOT_PATH, ACCESSIBLE, "GetRole") != (75,):
                continue
            if call(connection, name, WINDOW, ACCESSIBLE, "GetRole") != (23,):
                continue
            if "Euclid" in node_name(connection, name, WINDOW):
                return name
        except GLib.Error:
            continue
    return None


def private_bus(directory):
    """Start a private dbus-daemon and registry; never touch desktop services."""
    daemon = shutil.which("dbus-daemon")
    if daemon is None:
        raise RuntimeError("dbus-daemon is required")
    registry = next((path for path in ("/usr/libexec/at-spi2-registryd",
                     "/usr/lib/at-spi2-core/at-spi2-registryd")
                     if Path(path).is_file()), None)
    if registry is None:
        raise RuntimeError("at-spi2-registryd is required")
    bus_log = open(directory / "bus.log", "w", encoding="utf-8")
    bus = subprocess.Popen([daemon, "--session", "--nofork", "--print-address=1"],
                           stdout=subprocess.PIPE, stderr=bus_log, text=True)
    address = bus.stdout.readline().strip().split(",guid=")[0]
    if not address:
        raise RuntimeError("private dbus-daemon did not publish an address")
    environment = dict(os.environ, DBUS_SESSION_BUS_ADDRESS=address,
                       AT_SPI_BUS_ADDRESS=address)
    registry_log = open(directory / "registry.log", "w", encoding="utf-8")
    service = subprocess.Popen([registry], env=environment, stdout=registry_log,
                               stderr=registry_log)
    connection = Gio.DBusConnection.new_for_address_sync(
        address, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT |
        Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
    def ready():
        return call(connection, "org.freedesktop.DBus", "/org/freedesktop/DBus",
                    "org.freedesktop.DBus", "NameHasOwner", "(s)",
                    ("org.a11y.atspi.Registry",))[0]
    wait(ready, "private registry")
    return address, environment, connection, bus, service, bus_log, registry_log


def private_launcher(connection, address):
    """Keep launcher discovery on the private bus even for legacy native clients."""
    node = Gio.DBusNodeInfo.new_for_xml(
        '<node><interface name="org.a11y.Bus"><method name="GetAddress">'
        '<arg direction="out" type="s"/></method></interface>'
        '<interface name="org.a11y.Status"><property name="IsEnabled" type="b" '
        'access="readwrite"/></interface></node>')
    def method(connection, sender, path, interface, method, parameters, invocation, data=None):
        invocation.return_value(GLib.Variant("(s)", (address,)))
    def get_property(connection, sender, path, interface, property, data=None):
        return GLib.Variant("b", True)
    def set_property(connection, sender, path, interface, property, value, data=None):
        return True
    registrations = []
    for interface in ("org.a11y.Bus", "org.a11y.Status"):
        registrations.append(connection.register_object(
            "/org/a11y/bus", node.lookup_interface(interface), method, get_property,
            set_property))
    assert call(connection, "org.freedesktop.DBus", "/org/freedesktop/DBus",
                "org.freedesktop.DBus", "RequestName", "(su)", ("org.a11y.Bus", 0))[0] == 1
    return registrations


def stop(process):
    """Terminate only a process created by this workflow."""
    if process is not None and process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait(timeout=5)


def relative(path):
    """Return a safe repository-relative artifact path for Euclid."""
    return str(path.relative_to(ROOT))


def scenario(binary, directory, database, source, name, environment):
    """Run one checked-in setup scenario with an isolated durable database."""
    artifact = directory / name
    artifact.mkdir()
    log = artifact / "process.log"
    with open(log, "w", encoding="utf-8") as output:
        result = subprocess.run([
            str(binary), f"--user-db={database}", f"--scenario={source}",
            f"--scenario-artifacts={relative(artifact)}",
            f"--diagnostics={relative(artifact / 'diagnostics.log')}",
        ], cwd=ROOT, env=environment, stdout=output, stderr=output, timeout=90)
    manifest = artifact / "manifest.json"
    if result.returncode != 0 or not manifest.is_file():
        raise RuntimeError(f"{name} setup failed: {log}")
    evidence = json.loads(manifest.read_text(encoding="utf-8"))
    if evidence.get("result") != "passed" or not evidence.get("trace_complete"):
        raise RuntimeError(f"{name} setup evidence failed: {evidence}")


def compositor(expression):
    """Send one bounded Hyprland dispatcher, explicitly synthetic keyboard delivery."""
    executable = shutil.which("hyprctl")
    if executable is None:
        raise RuntimeError("headed workflow keyboard delivery requires hyprctl")
    result = subprocess.run([executable, "dispatch", expression], cwd=ROOT,
                            capture_output=True, text=True, timeout=5)
    if result.returncode != 0 or "error:" in (result.stdout + result.stderr).lower():
        raise RuntimeError(f"Hyprland dispatch failed: {result.stdout} {result.stderr}")


def focus_window():
    """Focus only the Euclid SDL window before synthetic compositor key delivery."""
    compositor('hl.dsp.focus({ window = "class:^euclid$" })')


def key(key_name, modifiers=""):
    """Send a compositor-synthetic key; this is not physical keyboard evidence."""
    focus_window()
    compositor(f'hl.dsp.send_shortcut({{mods="{modifiers}",key="{key_name}",'
               'window="class:^euclid$"})')


def close_window():
    """Request orderly SDL shutdown through the ordinary window-close dispatcher."""
    focus_window()
    compositor("hl.dsp.window.close()")


def action_wait(connection, name, path, action):
    """Invoke one native action and retain its exact owner outcome."""
    return wait(lambda: invoke(connection, name, path, action),
                f"{action} on {path}")


def expand(connection, name, path):
    """Expand one current branch only when its native state is collapsed."""
    if not states(connection, name, path) & (1 << 10):
        action_wait(connection, name, path, "expand")
        wait(lambda: states(connection, name, path) & (1 << 10), "branch expansion")


def search_tree(connection, name):
    """Exercise Search, controller relations, filtering and non-revival of stale paths."""
    search = wait(lambda: find(connection, name, "Search animations", 79), "Search")
    tree = wait(lambda: find(connection, name, "Animation library", 65), "Tree")
    assert call(connection, name, search, COMPONENT, "GrabFocus") == (True,)
    relations = call(connection, name, search, ACCESSIBLE, "GetRelationSet")[0]
    assert any(kind == 3 and (name, tree) in targets for kind, targets in relations)
    old = wait(lambda: find(connection, name, "Terminal"), "Terminal before filtering")
    assert call(connection, name, search, EDITABLE, "SetTextContents", "(s)",
                ("Point",)) == (True,)
    wait(lambda: unavailable(connection, name, old), "filtered Terminal retirement")
    assert states(connection, name, search) & (1 << 12)
    assert call(connection, name, search, EDITABLE, "SetTextContents", "(s)",
                ("",)) == (True,)
    replacement = wait(lambda: find(connection, name, "Terminal"), "Terminal restoration")
    assert replacement != old
    assert unavailable(connection, name, old)
    return {"search": search, "tree": tree, "retired": old, "replacement": replacement}


def reorder(connection, name):
    """Exercise native expansion and compositor-synthetic Alt+Down/Up reorder."""
    tree = wait(lambda: find(connection, name, "Animation library", 65), "Tree")
    collections = wait(lambda: find(connection, name, "Collections"), "Collections")
    expand(connection, name, collections)
    def heads():
        return [path for bus, path in children(connection, name, collections)
                if bus == name and node_name(connection, name, path) == "New Collection"]
    original = wait(lambda: heads() if len(heads()) == 2 else None, "two collection heads")
    assert call(connection, name, original[0], COMPONENT, "GrabFocus") == (True,)
    key("Down", "ALT")
    wait(lambda: heads() == list(reversed(original)), "Alt+Down reorder")
    assert call(connection, name, original[0], ACCESSIBLE, "GetIndexInParent") == (1,)
    key("Up", "ALT")
    wait(lambda: heads() == original, "Alt+Up restoration")
    stable = [None, 0]
    def settled():
        bounds = call(connection, name, original[0], COMPONENT, "GetExtents",
                      "(u)", (1,))[0]
        if bounds == stable[0]:
            stable[1] += 1
        else:
            stable[0], stable[1] = bounds, 0
        return stable[1] >= 4
    wait(settled, "reordered row geometry")
    return {"tree": tree, "collections": collections, "heads": original,
            "keyboard_delivery": "compositor-synthetic"}


def rename_and_menu(connection, name, collection):
    """Exercise native rename and popup confirmation without deleting a collection."""
    assert action_wait(connection, name, collection, "select")
    wait(lambda: states(connection, name, collection) & (1 << 23), "collection selection")
    action_wait(connection, name, collection, "show-context-menu")
    menu = wait(lambda: find(connection, name, "Context menu", 33), "context menu")
    rename = wait(lambda: child_named(connection, name, menu, "Rename"), "Rename item")
    old_popup = rename
    assert states(connection, name, rename) & (1 << 8), "Rename item disabled"
    assert action_wait(connection, name, rename, "Rename")
    editor = wait(lambda: find(connection, name, "Library name", 79), "rename editor")
    assert call(connection, name, editor, EDITABLE, "SetTextContents", "(s)",
                ("Workflow renamed",)) == (True,)
    wait(lambda: call(connection, name, editor, TEXT, "GetText", "(ii)", (0, -1)) ==
         ("Workflow renamed",), "rename text commit")
    tree = wait(lambda: find(connection, name, "Animation library", 65), "Tree")
    assert call(connection, name, tree, COMPONENT, "GrabFocus") == (True,)
    wait(lambda: node_name(connection, name, collection) == "Workflow renamed",
         "rename commit")
    wait(lambda: unavailable(connection, name, editor), "rename editor retirement")
    action_wait(connection, name, collection, "show-context-menu")
    menu = wait(lambda: find(connection, name, "Context menu", 33), "replacement menu")
    replacement = wait(lambda: child_named(connection, name, menu, "Rename"), "new Rename")
    assert replacement != old_popup and unavailable(connection, name, old_popup)
    delete = wait(lambda: child_named(connection, name, menu, "Delete Collection"),
                  "Delete Collection")
    assert action_wait(connection, name, delete, "Delete Collection")
    wait(lambda: node_name(connection, name, delete) == "Confirm Delete?",
         "confirmation label")
    try:
        invoke(connection, name, delete, "Confirm Delete?")
    except GLib.Error:
        pass
    else:
        raise AssertionError("quiet-period repeat was not rejected")
    assert node_name(connection, name, delete) == "Confirm Delete?"
    key("Escape")
    wait(lambda: unavailable(connection, name, delete), "popup retirement")
    return {"collection": collection, "old_popup": old_popup,
            "replacement_popup": replacement, "confirmation": "Confirm Delete?"}


def board_notes(connection, name, collections):
    """Exercise native Board edit, synthetic Tab handoff, multiline Notes and Save."""
    placement = None
    for _, collection in children(connection, name, collections):
        label = node_name(connection, name, collection)
        if label not in ("New Collection", "Workflow renamed"):
            continue
        expand(connection, name, collection)
        try:
            placement = wait(lambda: child_named(connection, name, collection, "Point"),
                             "Point placement", 3)
        except AssertionError:
            continue
        if placement is not None:
            break
    if placement is None:
        labels = [(path, node_name(connection, name, path))
                  for path in descendants(connection, name, collections)]
        raise AssertionError(f"seeded Point placement absent: {labels}")
    assert action_wait(connection, name, placement, "select")
    wait(lambda: states(connection, name, placement) & (1 << 23), "placement selection")
    try:
        edit = wait(lambda: find(connection, name, "Edit", 43), "Board Edit", 30)
    except AssertionError:
        labels = [(path, node_name(connection, name, path))
                  for path in descendants(connection, name)]
        raise AssertionError(f"Board Edit absent: {labels}")
    assert action_wait(connection, name, edit, "activate")
    try:
        board = wait(lambda: find(connection, name, "Library name", 79), "Board Name")
    except AssertionError:
        labels = [(path, node_name(connection, name, path))
                  for path in descendants(connection, name)]
        raise AssertionError(f"Board Name absent: {labels}")
    wait(lambda: states(connection, name, board) & (1 << 12), "Name-first focus")
    key("Tab")
    notes = wait(lambda: find(connection, name, "Edit notes", 79), "Notes")
    wait(lambda: states(connection, name, notes) & (1 << 12), "Notes Tab focus")
    assert states(connection, name, notes) & (1 << 17)
    assert call(connection, name, notes, EDITABLE, "SetTextContents", "(s)",
                ("workflow note\nsecond line",)) == (True,)
    assert call(connection, name, notes, TEXT, "GetText", "(ii)", (0, -1)) == (
        "workflow note\nsecond line",)
    save = wait(lambda: find(connection, name, "Save", 43), "Board Save")
    assert property_value(connection, name, save, ACCESSIBLE, "HelpText") == (
        "Save applies to both Name and Notes.")
    assert action_wait(connection, name, save, "activate")
    wait(lambda: unavailable(connection, name, board) and unavailable(connection, name, notes),
         "Board editor retirement")
    return {"placement": placement, "name": board, "notes": notes, "save": save}


def run(directory):
    """Run setup and the native workflow on a private bus and real headed debug SDL."""
    if not sys.platform.startswith("linux"):
        raise RuntimeError("accessibility-workflow is supported only on Linux")
    if not BINARY.is_file():
        raise RuntimeError("build the debug application first: julia tools/make.jl build --debug")
    if not (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")):
        raise RuntimeError("a headed graphical session is required")
    directory.mkdir(parents=True, exist_ok=True)
    report = {"protocol": "AT-SPI2/GIO", "provider": "gio", "physical_keyboard": "untested",
              "orca": "untested", "keyboard_delivery": "compositor-synthetic",
              "phases": {}}
    bus = service = process = None
    logs = []
    try:
        address, environment, connection, bus, service, bus_log, registry_log = private_bus(directory)
        logs.extend((bus_log, registry_log))
        environment.pop("EUCLID_ACCESSIBILITY_PROVIDER", None)
        database = directory / "user.sqlite3"
        scenario(BINARY, directory, database,
                 "tools/scenarios/library/collections/empty-collections-acceptance.jsonl",
                 "seed-collections", environment)
        scenario(BINARY, directory, database,
                 "tools/accessibility/workflow-seed.jsonl",
                 "seed-membership", environment)
        app_log = open(directory / "app.log", "w", encoding="utf-8")
        logs.append(app_log)
        process = subprocess.Popen([
            str(BINARY), f"--user-db={database}",
            f"--diagnostics={relative(directory / 'diagnostics.log')}",
        ], cwd=ROOT, env=environment, stdout=app_log, stderr=app_log)
        name = wait(lambda: discover(connection), "Euclid GIO registration", 30)
        report["bus_name"] = name
        report["phases"]["search"] = search_tree(connection, name)
        report["phases"]["reorder"] = reorder(connection, name)
        collection = report["phases"]["reorder"]["heads"][0]
        report["phases"]["rename_menu"] = rename_and_menu(connection, name, collection)
        report["phases"]["board"] = board_notes(
            connection, name, report["phases"]["reorder"]["collections"])
        close_window()
        result = process.wait(timeout=20)
        if result != 0:
            raise RuntimeError(f"Euclid shutdown exited {result}")
        report["shutdown"] = "passed"
        report["result"] = "passed"
    except Exception as error:
        report["result"] = "failed"
        report["error"] = str(error)
        raise
    finally:
        if process is not None and process.poll() is None:
            try:
                close_window()
                process.wait(timeout=10)
            except (RuntimeError, subprocess.TimeoutExpired):
                stop(process)
        stop(service)
        stop(bus)
        for log in logs:
            log.close()
        (directory / "report.json").write_text(
            json.dumps(report, indent=2) + "\n", encoding="utf-8")
    return report


def rollback(directory):
    """Verify explicit AccessKit SDL registration and orderly shutdown on a private bus."""
    directory.mkdir(parents=True, exist_ok=True)
    address, environment, connection, bus, service, bus_log, registry_log = private_bus(directory)
    environment["EUCLID_ACCESSIBILITY_PROVIDER"] = "accesskit"
    artifact = directory / "rollback"
    artifact.mkdir()
    process = None
    registrations = []
    try:
        registrations = private_launcher(connection, address)
        with open(artifact / "process.log", "w", encoding="utf-8") as output:
            process = subprocess.Popen([
                str(BINARY), f"--user-db={directory / 'rollback.sqlite3'}",
                f"--diagnostics={relative(artifact / 'diagnostics.log')}",
            ], cwd=ROOT, env=environment, stdout=output, stderr=output)
            registration = wait(lambda: rollback_registered(connection, process.pid),
                                "AccessKit process registration", 20)
            compositor(f'hl.dsp.window.close({{ window = "pid:{process.pid}" }})')
            result = process.wait(timeout=20)
        if result != 0:
            raise RuntimeError(f"AccessKit rollback shutdown failed: {result}")
        registration["result"] = "passed"
        (artifact / "report.json").write_text(
            json.dumps(registration, indent=2) + "\n", encoding="utf-8")
        return registration
    finally:
        stop(process)
        for registration in registrations:
            connection.unregister_object(registration)
        stop(service)
        stop(bus)
        bus_log.close()
        registry_log.close()


def rollback_registered(connection, pid):
    """Find the explicit AccessKit process and its exported root on the private bus."""
    names = call(connection, "org.freedesktop.DBus", "/org/freedesktop/DBus",
                 "org.freedesktop.DBus", "ListNames")[0]
    registry = call(connection, "org.a11y.atspi.Registry", ROOT_PATH,
                    ACCESSIBLE, "GetChildren")[0]
    for name in names:
        if not name.startswith(":"):
            continue
        try:
            owner = call(connection, "org.freedesktop.DBus", "/org/freedesktop/DBus",
                         "org.freedesktop.DBus", "GetConnectionUnixProcessID",
                         "(s)", (name,))[0]
            if owner != pid:
                continue
            paths = [path for bus, path in registry if bus == name]
            paths.append(ROOT_PATH)
            for path in dict.fromkeys(paths):
                try:
                    role = call(connection, name, path, ACCESSIBLE, "GetRole")[0]
                    children = call(connection, name, path, ACCESSIBLE, "GetChildren")[0]
                    if role == 75 and children:
                        return {"provider": "accesskit", "pid": pid, "bus": name,
                                "path": path, "role": role, "children": len(children)}
                except GLib.Error:
                    continue
        except GLib.Error:
            continue
    return None


def main():
    """Run the headed workflow and retain its explicit evidence path."""
    EVIDENCE.mkdir(parents=True, exist_ok=True)
    directory = Path(tempfile.mkdtemp(prefix="run-", dir=EVIDENCE))
    print(f"Accessibility workflow evidence: {directory}")
    try:
        if sys.argv[1:] == ["--rollback"]:
            rollback(directory)
        elif not sys.argv[1:]:
            run(directory)
        else:
            raise RuntimeError("accessibility workflow accepts only --rollback")
    except (AssertionError, RuntimeError, GLib.Error, subprocess.TimeoutExpired) as error:
        print(str(error), file=sys.stderr)
        traceback.print_exc()
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
