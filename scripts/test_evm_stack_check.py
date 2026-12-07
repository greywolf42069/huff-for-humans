import unittest
from pathlib import Path

from evm_stack_check import AuditError, analyze, extract_runtime, read_creation


class StackCheckerTests(unittest.TestCase):
    def test_committed_creation_bytecode_passes(self):
        repo_root = Path(__file__).resolve().parents[1]
        creation = read_creation(repo_root / "bytecode.txt")
        offset, runtime_len, runtime = extract_runtime(creation)
        reachable, max_depth, state_entries = analyze(runtime)

        self.assertEqual(offset + runtime_len, len(creation))
        self.assertEqual(runtime_len, 2814)
        self.assertEqual(reachable, state_entries)
        self.assertGreater(reachable, 1000)
        self.assertLessEqual(max_depth, 1024)

    def test_rejects_stack_underflow(self):
        with self.assertRaisesRegex(AuditError, "stack underflow"):
            analyze(bytes((0x50, 0x00)))  # POP; STOP

    def test_rejects_dup_underflow(self):
        with self.assertRaisesRegex(AuditError, "DUP1 underflow"):
            analyze(bytes((0x80, 0x00)))  # DUP1; STOP

    def test_rejects_swap_underflow(self):
        with self.assertRaisesRegex(AuditError, "SWAP1 underflow"):
            analyze(bytes((0x90, 0x00)))  # SWAP1; STOP

    def test_rejects_non_jumpdest_target(self):
        with self.assertRaisesRegex(AuditError, "non-JUMPDEST"):
            analyze(bytes((0x60, 0x01, 0x56, 0x00)))  # PUSH1 1; JUMP; STOP

    def test_rejects_incompatible_control_flow_join(self):
        # CALLVALUE makes the branch condition unknown. One edge reaches pc 6
        # with an empty stack; the fallthrough edge reaches it with one word.
        code = bytes((0x34, 0x60, 0x06, 0x57, 0x60, 0xAA, 0x5B, 0x50, 0x00))
        with self.assertRaisesRegex(AuditError, "stack-height mismatch"):
            analyze(code)

    def test_accepts_stack_independent_revert_sink(self):
        # The two paths reach the revert stub with different caller stack
        # heights, but the stub pushes both REVERT operands itself.
        code = bytes((0x34, 0x60, 0x06, 0x57, 0x60, 0xAA, 0x5B, 0x5F, 0x5F, 0xFD))
        reachable, max_depth, _ = analyze(code)
        self.assertGreater(reachable, 0)
        self.assertLessEqual(max_depth, 1024)


if __name__ == "__main__":
    unittest.main()
