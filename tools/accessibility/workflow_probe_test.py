#!/usr/bin/env python3
"""Focused, display-independent tests for the headed workflow helpers."""

import unittest
from unittest.mock import patch

import workflow_probe as probe


class WorkflowProbeTests(unittest.TestCase):
    """Verify native target retirement and evidence distinctions without a display."""

    def test_retired_path_rejects_both_lookup_and_action(self):
        """A retired path cannot resolve or execute an action on a replacement."""
        with patch.object(probe, "call", side_effect=probe.GLib.Error("retired")):
            self.assertTrue(probe.unavailable(None, "bus", "/old"))

    def test_reused_path_is_not_reported_retired(self):
        """A live replacement must not be mistaken for a retired target."""
        with patch.object(probe, "call", return_value=(43,)):
            self.assertFalse(probe.unavailable(None, "bus", "/old"))

    def test_action_uses_exact_localized_name(self):
        """Native action selection keeps names and shortcuts separate."""
        with patch.object(probe, "actions", return_value=[
                ("focus", "", ""), ("Rename", "", "F2")]), \
                patch.object(probe, "call", return_value=(True,)) as native:
            self.assertTrue(probe.invoke(None, "bus", "/item", "Rename"))
            native.assert_called_once_with(None, "bus", "/item", probe.ACTION,
                                           "DoAction", "(i)", (1,))

    def test_stale_action_is_not_a_success(self):
        """A missing action must fail explicitly instead of choosing another index."""
        with patch.object(probe, "actions", return_value=[("focus", "", "")]):
            with self.assertRaises(AssertionError):
                probe.invoke(None, "bus", "/item", "Rename")

    def test_property_accepts_native_and_unpacked_values(self):
        """PyGObject versions may return a variant or an already-unpacked string."""
        with patch.object(probe, "call", return_value=("Name",)):
            self.assertEqual(probe.property_value(None, "bus", "/item", "iface", "key"),
                             "Name")

    def test_rollback_requires_exact_process_and_native_root(self):
        """Legacy registration must belong to the launched process and expose a root."""
        replies = [
            ([":1.2"],),
            ([(":1.2", probe.ROOT_PATH)],),
            (42,),
            (75,),
            ([(":1.2", "/child")],),
        ]
        with patch.object(probe, "call", side_effect=replies):
            self.assertEqual(probe.rollback_registered(None, 42), {
                "provider": "accesskit", "pid": 42, "bus": ":1.2",
                "path": probe.ROOT_PATH, "role": 75, "children": 1,
            })


if __name__ == "__main__":
    unittest.main()
