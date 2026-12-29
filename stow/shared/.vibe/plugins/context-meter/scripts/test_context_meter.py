"""Tests for the context meter's hook scripts."""

import json
import tempfile
import unittest
from pathlib import Path

import record_usage
import warn

SESSION = "3d2c4a3b-1cdf-b7ab-c172-845a81ba9f72"


def read_state(data_dir: Path) -> dict:
    return json.loads((data_dir / f"{SESSION}.json").read_text())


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


if __name__ == "__main__":
    unittest.main()
