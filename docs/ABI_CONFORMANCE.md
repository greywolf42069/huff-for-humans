# ABI conformance audit

## Why this matters

A Huff dispatcher reads raw calldata. The EVM does not automatically apply Solidity's ABI decoder to a Huff function. The implementation must decide what to do with missing arguments, malformed words, and extra trailing bytes.

The existence of a selector match is not evidence that the calldata is a valid encoding of that function.

## Findings and implemented controls

The dispatcher checks for a complete four-byte selector. Every handler with static arguments now checks its complete minimum calldata length before consuming those arguments. The implementation also rejects address words with nonzero upper 96 bits before using them as mapping keys, owners, recipients, or signature fields.

These checks were introduced after reproducing two concrete defects: a truncated `burn(uint256)` call could be interpreted as a zero amount, and a non-canonical `balanceOf(address)` word was accepted. The initial patch used reversed comparison predicates and caused broad test failures; the corrected predicates were then verified by CI. This history is retained because it demonstrates why stack-level and regression validation matter.

The CI-verified regression suite tests selector-only calls and one-byte-short payloads across all static-argument selectors, malformed address words across relevant argument positions, a dirty upper-bit `uint8` permit `v`, and a trailing 32-byte word across all 17 dispatched selectors. A minimal Solidity ABI-decoder contract serves as an independent raw-calldata oracle; tests compare success/revert behavior and return bytes. A separate Solidity behavioral reference mirrors the documented storage layout and independently implements token transitions. Ten differential tests now cover eight successful state-changing flows (approve, mint, transfer, transferFrom, burn, burnFrom, permit, and ownership transfer followed by owner mint) plus unauthorized-mint and insufficient-balance revert paths. They compare successful return bytes, state, and every event type emitted by the current implementation, and compare representative failure atomicity.

## Remaining test matrix

The current suite covers selector-only and one-byte-short inputs for all static-argument selectors; normal functional tests exercise canonical exact-length calls. It also covers dirty address words at relevant positions, a dirty `uint8` permit `v`, and a trailing 32-byte word on all 17 selectors. Remaining coverage work:

- Expand differential comparisons beyond the two representative revert/state-rollback cases to every failure branch.
- Add a systematic boundary table for zero, one, maximum, and maximum-adjacent values for every integer argument.


## Revert-data format

The `REVERT_WITH_REASON` macro writes a single 32-byte reason word at memory offset zero and reverts with exactly 32 bytes of data. This is **not** Solidity's standard `Error(string)` ABI encoding. Integrations must not assume the revert payload can be decoded as a dynamic string. Current differential tests compare success/revert behavior and do not require revert bytes to match the Solidity reference.

## Reference oracle

Extend the existing differential harness to cover the remaining state transitions and adversarial cases. The current behavioral reference is compiled with the pinned solc version. For each covered operation, call both implementations with the appropriate independently constructed calldata and compare:

- success versus revert;
- return-data bytes;
- emitted logs (topics and data);
- resulting observable state.

Do not assume the Solidity reference is itself the protocol specification. Where ERC-20 or EIP-712 standards impose stronger requirements, cite and test those requirements separately.

## Remediation criteria

Implemented controls are verified by the current CI run, but complete ABI conformance remains open until:

1. Expand behavioral differential tests to every revert path and zero/max boundaries; current differential failure coverage has six representative cases, including arithmetic overflow and state rollback.
2. The committed creation bytecode is regenerated from the pinned compiler and `make verify-bytecode` passes from a clean checkout.
3. All ABI claims are scoped to the exact compiler, EVM target, and reference behavior used. Successful-path event coverage includes Transfer, Approval, and OwnershipTransferred.

Do not describe the current regression set as a complete proof of ABI equivalence.
