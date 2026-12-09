"""Protocol-boundary regression tests for the SYNAPSE Python runtime."""

import json
import unittest

from synapse_engine.runtime_adapter import ResearchSessionRuntimeAdapter


class RuntimeAdapterJsonBoundaryTests(unittest.TestCase):
    def setUp(self):
        self.adapter = ResearchSessionRuntimeAdapter()

    def test_rejects_duplicate_json_object_keys(self):
        response = json.loads(self.adapter.handle_json(
            '{"protocol_version":1,"request_id":"r1","request_id":"r2",'
            '"operation":"research.session.advance","payload":{"session_id":"s1"}}'
        ))

        self.assertFalse(response["success"])
        self.assertEqual(response["error"]["code"], "INVALID_REQUEST")
        self.assertIn("duplicate JSON object key", response["error"]["message"])

    def test_rejects_non_finite_json_constants(self):
        response = json.loads(self.adapter.handle_json(
            '{"protocol_version":1,"request_id":"r1",'
            '"operation":"research.session.advance",'
            '"payload":{"session_id":"s1","value":NaN}}'
        ))

        self.assertFalse(response["success"])
        self.assertEqual(response["error"]["code"], "INVALID_REQUEST")
        self.assertIn("non-finite JSON number", response["error"]["message"])

    def test_rejects_duplicate_nested_payload_keys(self):
        response = json.loads(self.adapter.handle_json(
            '{"protocol_version":1,"request_id":"r1",'
            '"operation":"research.session.advance",'
            '"payload":{"session_id":"s1","metadata":{"x":1,"x":2}}}'
        ))

        self.assertFalse(response["success"])
        self.assertEqual(response["error"]["code"], "INVALID_REQUEST")


if __name__ == "__main__":
    unittest.main()
