"""Tests for the context meter's hook scripts."""

import io
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import record_usage
import warn

SESSION = "3d2c4a3b-1cdf-b7ab-c172-845a81ba9f72"


def read_state(data_dir: Path) -> dict:
    return json.loads((data_dir / f"{SESSION}.json").read_text())


def run_main(module, stdin_text: str, env: dict) -> str:
    """Run a hook script's main() with patched stdin/env; return stdout."""
    with (
        mock.patch("sys.stdin", io.StringIO(stdin_text)),
        mock.patch.dict(os.environ, env, clear=True),
        mock.patch("sys.stdout", io.StringIO()) as out,
    ):
        module.main()
    return out.getvalue()


class RecordUsageTest(unittest.TestCase):
    def test_records_usage_unwarned(self):
        # Arrange
        with tempfile.TemporaryDirectory() as tmp:
            data_dir = Path(tmp)
            payload = {
                "session_id": SESSION,
                "usage": {"input_tokens": 1000, "output_tokens": 50},
            }
            # Act
            record_usage.record(payload, data_dir)
            # Assert
            self.assertEqual(
                read_state(data_dir),
                {"input_tokens": 1000, "output_tokens": 50, "warned": False},
            )

    def test_preserves_warned_across_recordings(self):
        # Arrange
        with tempfile.TemporaryDirectory() as tmp:
            data_dir = Path(tmp)
            record_usage.record(
                {"session_id": SESSION, "usage": {"input_tokens": 1000}}, data_dir
            )
            state_file = data_dir / f"{SESSION}.json"
            state_file.write_text(json.dumps({**read_state(data_dir), "warned": True}))
            # Act
            record_usage.record(
                {"session_id": SESSION, "usage": {"input_tokens": 2000}}, data_dir
            )
            # Assert
            self.assertEqual(
                read_state(data_dir),
                {"input_tokens": 2000, "output_tokens": 0, "warned": True},
            )

    def test_ignores_payload_without_measured_usage(self):
        # Arrange
        with tempfile.TemporaryDirectory() as tmp:
            data_dir = Path(tmp)
            # Act
            for payload in (
                {"session_id": SESSION},
                {"session_id": SESSION, "usage": None},
                {"session_id": SESSION, "usage": {"input_tokens": 0}},
            ):
                with self.subTest(payload=payload):
                    record_usage.record(payload, data_dir)
                    # Assert
                    self.assertEqual(list(data_dir.iterdir()), [])

    def test_overwrites_corrupted_state(self):
        # Arrange
        with tempfile.TemporaryDirectory() as tmp:
            data_dir = Path(tmp)
            (data_dir / f"{SESSION}.json").write_text("not json")
            # Act
            record_usage.record(
                {"session_id": SESSION, "usage": {"input_tokens": 1000}}, data_dir
            )
            # Assert
            self.assertEqual(
                read_state(data_dir),
                {"input_tokens": 1000, "output_tokens": 0, "warned": False},
            )


class WarningTest(unittest.TestCase):
    def test_warns_once_past_the_limit(self):
        # Arrange
        with tempfile.TemporaryDirectory() as tmp:
            data_dir = Path(tmp)
            record_usage.record(
                {
                    "session_id": SESSION,
                    "usage": {"input_tokens": 199_000, "output_tokens": 2000},
                },
                data_dir,
            )
            payload = {"session_id": SESSION, "parent_session_id": None}
            # Act
            note = warn.warning(payload, data_dir)
            # Assert
            self.assertEqual(note, "Context window: 201k tokens used, past 200k.")
            self.assertEqual(
                read_state(data_dir),
                {"input_tokens": 199_000, "output_tokens": 2000, "warned": True},
            )
            # Act: a second tool call in the same session
            # Assert: already warned, stays silent
            self.assertIsNone(warn.warning(payload, data_dir))

    def test_stays_silent(self):
        # Arrange
        with tempfile.TemporaryDirectory() as tmp:
            data_dir = Path(tmp)
            record_usage.record(
                {"session_id": SESSION, "usage": {"input_tokens": 1000}},
                data_dir,
            )
            # Act + Assert
            cases = {
                "no state file": ({"session_id": "other"}, data_dir),
                "under the limit": ({"session_id": SESSION}, data_dir),
                "subagent turn": (
                    {"session_id": SESSION, "parent_session_id": "root"},
                    data_dir,
                ),
                "no session id": ({}, data_dir),
            }
            for name, (payload, dir_) in cases.items():
                with self.subTest(name=name):
                    self.assertIsNone(warn.warning(payload, dir_))

    def test_warns_at_exactly_the_limit(self):
        # Arrange
        with tempfile.TemporaryDirectory() as tmp:
            data_dir = Path(tmp)
            record_usage.record(
                {
                    "session_id": SESSION,
                    "usage": {"input_tokens": 199_000, "output_tokens": 1000},
                },
                data_dir,
            )
            # Act
            note = warn.warning({"session_id": SESSION}, data_dir)
            # Assert
            self.assertEqual(note, "Context window: 200k tokens used, past 200k.")

    def test_stays_silent_on_corrupted_state(self):
        # Arrange
        with tempfile.TemporaryDirectory() as tmp:
            data_dir = Path(tmp)
            (data_dir / f"{SESSION}.json").write_text("not json")
            # Act + Assert
            self.assertIsNone(warn.warning({"session_id": SESSION}, data_dir))


class RecordUsageMainTest(unittest.TestCase):
    def test_main_records_usage(self):
        # Arrange
        with tempfile.TemporaryDirectory() as tmp:
            payload = json.dumps(
                {
                    "session_id": SESSION,
                    "usage": {"input_tokens": 1000, "output_tokens": 50},
                }
            )
            # Act
            run_main(record_usage, payload, {"PLUGIN_DATA": tmp})
            # Assert
            self.assertEqual(
                read_state(Path(tmp)),
                {"input_tokens": 1000, "output_tokens": 50, "warned": False},
            )

    def test_main_fails_silent(self):
        # Arrange
        with tempfile.TemporaryDirectory() as tmp:
            cases = {
                "malformed stdin": ("not json", {"PLUGIN_DATA": tmp}),
                "missing PLUGIN_DATA": (
                    json.dumps(
                        {"session_id": SESSION, "usage": {"input_tokens": 1000}}
                    ),
                    {},
                ),
                "missing session_id": (
                    json.dumps({"usage": {"input_tokens": 1000}}),
                    {"PLUGIN_DATA": tmp},
                ),
            }
            for name, (stdin_text, env) in cases.items():
                with self.subTest(name=name):
                    # Act
                    stdout = run_main(record_usage, stdin_text, env)
                    # Assert
                    self.assertEqual(stdout, "")
                    self.assertEqual(list(Path(tmp).iterdir()), [])


class WarnMainTest(unittest.TestCase):
    def test_main_prints_warning_json(self):
        # Arrange
        with tempfile.TemporaryDirectory() as tmp:
            data_dir = Path(tmp)
            record_usage.record(
                {
                    "session_id": SESSION,
                    "usage": {"input_tokens": 199_000, "output_tokens": 2000},
                },
                data_dir,
            )
            # Act
            stdout = run_main(
                warn, json.dumps({"session_id": SESSION}), {"PLUGIN_DATA": tmp}
            )
            # Assert
            note = "Context window: 201k tokens used, past 200k."
            self.assertEqual(
                json.loads(stdout),
                {
                    "system_message": note,
                    "hook_specific_output": {"additional_context": note},
                },
            )
            self.assertEqual(
                read_state(data_dir),
                {"input_tokens": 199_000, "output_tokens": 2000, "warned": True},
            )

    def test_main_prints_nothing_without_a_warning(self):
        # Arrange
        with tempfile.TemporaryDirectory() as tmp:
            data_dir = Path(tmp)
            record_usage.record(
                {"session_id": SESSION, "usage": {"input_tokens": 1000}}, data_dir
            )
            cases = {
                "under the limit": (
                    json.dumps({"session_id": SESSION}),
                    {"PLUGIN_DATA": tmp},
                ),
                "malformed stdin": ("not json", {"PLUGIN_DATA": tmp}),
                "missing PLUGIN_DATA": (json.dumps({"session_id": SESSION}), {}),
                "no state file": (
                    json.dumps({"session_id": "other"}),
                    {"PLUGIN_DATA": tmp},
                ),
            }
            for name, (stdin_text, env) in cases.items():
                with self.subTest(name=name):
                    # Act
                    stdout = run_main(warn, stdin_text, env)
                    # Assert
                    self.assertEqual(stdout, "")


if __name__ == "__main__":
    unittest.main()
