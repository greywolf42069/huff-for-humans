# ABI conformance audit

## Why this matters

A Huff dispatcher reads raw calldata. The EVM does not automatically apply Solidity's ABI decoder to a Huff function. The implementation must decide what to do with missing arguments, malformed words, and extra trailing bytes.

The existence of a selector match is not evidence that the calldata is a valid encoding of that function.

## Findings and implemented controls

The dispatcher checks for a complete four-byte selector. Every handler with static arguments now checks its complete minimum calldata length before consuming those arguments. The implementation also rejects address words with nonzero upper 96 bits before using them as mapping keys, owners, recipients, or signature fields.

These checks were introduced after reproducing two concrete defects: a truncated `burn(uint256)` call could be interpreted as a zero amount, and a non-canonical `balanceOf(address)` word was accepted. The initial patch used reversed comparison predicates and caused broad test failures; the corrected predicates were then verified by CI. This history is retained because it demonstrates why stack-level and regression validation matter.

The CI-verified regression suite tests selector-only calls and one-byte-short payloads across all static-argument selectors, malformed address words across relevant argument positions, and trailing calldata. A minimal Solidity contract serves as an independent ABI-decoder oracle; the tests compare success/revert behavior and return bytes for these raw-calldata cases. The oracle models ABI decoding only, not token state transitions.

## Remaining test matrix

For every selector, derive the minimum calldata length from its static argument types and test:

- selector only;
- one byte short of the required argument payload;
- exact required length;
- exact length plus trailing bytes;
- each address argument encoded canonically;
- each address argument with one or more nonzero upper bits;
- values at zero and at the uint256 maximum.

For no-argument functions, test selector-only calldata and short selectors separately.

## Reference oracle

Create a minimal Solidity reference interface/contract using the pinned solc version. Call both implementations with identical raw calldata and compare:

- success versus revert;
- return-data bytes;
- emitted logs (topics and data);
- resulting observable state.

Do not assume the Solidity reference is itself the protocol specification. Where ERC-20 or EIP-712 standards impose stronger requirements, cite and test those requirements separately.

## Remediation criteria

Implemented controls are verified by the current CI run, but complete ABI conformance remains open until:

1. Every selector has one-byte-short, exact-length, and trailing-data tests.
2. A minimal Solidity reference is called with identical raw calldata and compared for success/revert, return bytes, logs, and observable state.
3. The committed creation bytecode is regenerated from the pinned compiler and `make verify-bytecode` passes from a clean checkout.
4. All ABI claims are scoped to the exact compiler, EVM target, and reference behavior used.

Do not describe the current regression set as a complete proof of ABI equivalence.
