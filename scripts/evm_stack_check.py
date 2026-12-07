#!/usr/bin/env python3
"""Conservative stack-height/control-flow checker for the Huff creation artifact.

This is a structural bytecode check, not an EVM interpreter or semantic proof.
It resolves statically pushed JUMP/JUMPI destinations, checks stack underflow,
requires equal stack heights at control-flow joins, and reports reachable depth.
"""
from __future__ import annotations

import sys
from collections import deque
from pathlib import Path


class AuditError(Exception):
    pass


def read_creation(path: Path) -> bytes:
    raw = path.read_text(encoding="ascii").strip()
    if not raw.startswith("0x"):
        raise AuditError("creation bytecode must have a 0x prefix")
    try:
        code = bytes.fromhex(raw[2:])
    except ValueError as exc:
        raise AuditError(f"invalid hex bytecode: {exc}") from exc
    if not code:
        raise AuditError("empty creation bytecode")
    return code


def extract_runtime(creation: bytes) -> tuple[int, int, bytes]:
    # Huff's current initcode ends with PUSH2 len; DUP1; PUSH1 offset;
    # RETURNDATASIZE; CODECOPY; RETURNDATASIZE; RETURN.
    for pc in range(len(creation) - 9):
        if creation[pc] != 0x61 or creation[pc + 3] != 0x80:
            continue
        if creation[pc + 4] != 0x60 or creation[pc + 6:pc + 10] != bytes((0x3D, 0x39, 0x3D, 0xF3)):
            continue
        runtime_len = int.from_bytes(creation[pc + 1:pc + 3], "big")
        runtime_offset = creation[pc + 5]
        if runtime_len and runtime_offset + runtime_len == len(creation):
            return runtime_offset, runtime_len, creation[runtime_offset:]
    raise AuditError("could not identify the initcode CODECOPY/RETURN runtime segment")


def decode(code: bytes) -> dict[int, tuple[int, bytes]]:
    instructions: dict[int, tuple[int, bytes]] = {}
    pc = 0
    while pc < len(code):
        op = code[pc]
        immediate_len = op - 0x5F if 0x60 <= op <= 0x7F else 0
        end = pc + 1 + immediate_len
        if end > len(code):
            raise AuditError(f"truncated PUSH at runtime pc 0x{pc:x}")
        supported = (
            op in {
                0x00, 0x01, 0x03, 0x10, 0x11, 0x14, 0x15, 0x16, 0x1B, 0x1C,
                0x20, 0x30, 0x33, 0x34, 0x35, 0x36, 0x42, 0x46, 0x50, 0x51,
                0x52, 0x54, 0x55, 0x56, 0x57, 0x5A, 0x5B, 0x5F, 0xFA, 0xFD,
                0xF3,
            }
            or 0x60 <= op <= 0x9F
            or 0xA0 <= op <= 0xA4
        )
        if not supported:
            raise AuditError(f"unsupported opcode 0x{op:02x} at runtime pc 0x{pc:x}")
        instructions[pc] = (op, code[pc + 1:end])
        pc = end
    return instructions


def is_stack_independent_sink(target: int, instructions: dict[int, tuple[int, bytes]]) -> bool:
    """True when a label reaches a terminal using only locally pushed operands."""
    pc = target
    local_depth = 0
    seen: set[int] = set()
    while pc in instructions and pc not in seen:
        seen.add(pc)
        op, immediate = instructions[pc]
        next_pc = pc + 1 + len(immediate)
        if op == 0x5B:  # JUMPDEST, including adjacent labels
            pass
        elif op == 0x5F or 0x60 <= op <= 0x7F:
            local_depth += 1
        elif op == 0x52:  # MSTORE consumes two locally produced values
            if local_depth < 2:
                return False
            local_depth -= 2
        elif op in (0xFD, 0xF3):  # REVERT / RETURN consume two local values
            return local_depth >= 2
        elif op == 0x00:  # STOP has no stack operands
            return True
        else:
            return False
        pc = next_pc
    return False


def merge_state(
    states: dict[int, tuple[int | None, ...]],
    target: int,
    incoming: list[int | None],
    work: deque[int],
    jumpdests: set[int],
    instructions: dict[int, tuple[int, bytes]],
    require_jumpdest: bool = False,
) -> None:
    if require_jumpdest and target not in jumpdests:
        raise AuditError(f"control flow targets non-JUMPDEST pc 0x{target:x}")
    # Revert/return stubs may be reached with different caller stack heights.
    # If the stub only consumes operands it pushes itself, normalize its entry.
    if is_stack_independent_sink(target, instructions):
        incoming = []
    candidate = tuple(incoming)
    previous = states.get(target)
    if previous is None:
        states[target] = candidate
        work.append(target)
        return
    if len(previous) != len(candidate):
        raise AuditError(
            f"stack-height mismatch at pc 0x{target:x}: {len(previous)} vs {len(candidate)}"
        )
    merged = tuple(a if a == b else None for a, b in zip(previous, candidate))
    if merged != previous:
        states[target] = merged
        work.append(target)


def analyze(runtime: bytes) -> tuple[int, int, int]:
    instructions = decode(runtime)
    jumpdests = {pc for pc, (op, _) in instructions.items() if op == 0x5B}
    states: dict[int, tuple[int | None, ...]] = {0: ()}
    work: deque[int] = deque([0])
    max_depth = 0
    visited_pcs: set[int] = set()

    def pop(stack: list[int | None], pc: int, count: int) -> None:
        if len(stack) < count:
            raise AuditError(
                f"stack underflow at pc 0x{pc:x}: need {count}, have {len(stack)}"
            )
        if count:
            del stack[-count:]

    while work:
        pc = work.popleft()
        if pc not in instructions:
            raise AuditError(f"control flow reaches non-instruction pc 0x{pc:x}")
        stack = list(states[pc])
        op, immediate = instructions[pc]
        next_pc = pc + 1 + len(immediate)
        visited_pcs.add(pc)
        max_depth = max(max_depth, len(stack))

        if 0x60 <= op <= 0x7F:
            stack.append(int.from_bytes(immediate, "big"))
        elif op == 0x5F:  # PUSH0
            stack.append(0)
        elif 0x80 <= op <= 0x8F:  # DUP1..DUP16
            depth = op - 0x7F
            if len(stack) < depth:
                raise AuditError(f"DUP{depth} underflow at pc 0x{pc:x}")
            stack.append(stack[-depth])
        elif 0x90 <= op <= 0x9F:  # SWAP1..SWAP16
            depth = op - 0x8F
            if len(stack) < depth + 1:
                raise AuditError(f"SWAP{depth} underflow at pc 0x{pc:x}")
            stack[-1], stack[-1 - depth] = stack[-1 - depth], stack[-1]
        elif op in (0x00, 0xF3, 0xFD):  # STOP / RETURN / REVERT
            if op in (0xF3, 0xFD):
                pop(stack, pc, 2)
            continue
        elif op == 0x56:  # JUMP
            target = stack[-1] if stack else None
            pop(stack, pc, 1)
            if target is None:
                raise AuditError(f"dynamic JUMP destination at pc 0x{pc:x}")
            merge_state(
                states, target, stack, work, jumpdests, instructions, require_jumpdest=True
            )
            continue
        elif op == 0x57:  # JUMPI: destination is top, condition is next
            if len(stack) < 2:
                raise AuditError(f"JUMPI underflow at pc 0x{pc:x}")
            target = stack[-1]
            condition = stack[-2]
            pop(stack, pc, 2)
            if target is None:
                raise AuditError(f"dynamic JUMPI destination at pc 0x{pc:x}")
            if condition is None or condition != 0:
                merge_state(
                    states, target, stack, work, jumpdests, instructions,
                    require_jumpdest=True,
                )
            if condition is None or condition == 0:
                if next_pc < len(runtime):
                    merge_state(states, next_pc, stack, work, jumpdests, instructions)
            continue
        elif op == 0x5B:  # JUMPDEST
            pass
        elif op in (0x01, 0x03, 0x10, 0x11, 0x14, 0x16, 0x1B, 0x1C, 0x20):
            pop(stack, pc, 2)
            stack.append(None)
        elif op == 0x15:  # ISZERO
            pop(stack, pc, 1)
            stack.append(None)
        elif op in (0x30, 0x33, 0x34, 0x36, 0x42, 0x46, 0x5A):
            stack.append(None)
        elif op in (0x35, 0x51, 0x54):  # CALLDATALOAD / MLOAD / SLOAD
            pop(stack, pc, 1)
            stack.append(None)
        elif op in (0x52, 0x55):  # MSTORE / SSTORE
            pop(stack, pc, 2)
        elif op == 0x50:  # POP
            pop(stack, pc, 1)
        elif op == 0xFA:  # STATICCALL: six arguments, one success result
            pop(stack, pc, 6)
            stack.append(None)
        elif 0xA0 <= op <= 0xA4:  # LOG0..LOG4
            pop(stack, pc, 2 + op - 0xA0)
        else:
            raise AuditError(f"unsupported opcode 0x{op:02x} at runtime pc 0x{pc:x}")

        max_depth = max(max_depth, len(stack))
        if len(stack) > 1024:
            raise AuditError(f"EVM stack limit exceeded at pc 0x{pc:x}")
        if next_pc < len(runtime):
            merge_state(states, next_pc, stack, work, jumpdests, instructions)

    return len(visited_pcs), max_depth, len(states)


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: evm_stack_check.py bytecode.txt", file=sys.stderr)
        return 2
    try:
        creation = read_creation(Path(sys.argv[1]))
        offset, runtime_len, runtime = extract_runtime(creation)
        visited, max_depth, reachable = analyze(runtime)
    except (OSError, AuditError) as exc:
        print(f"STACK CHECK FAILED: {exc}", file=sys.stderr)
        return 1
    print(
        "STACK CHECK PASSED: "
        f"creation={len(creation)} bytes runtime_offset={offset} "
        f"runtime={runtime_len} bytes reachable_instructions={visited} "
        f"reachable_state_entries={reachable} max_stack_depth={max_depth}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
