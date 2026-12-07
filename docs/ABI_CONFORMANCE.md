# ABI conformance audit

## Why this matters

A Huff dispatcher reads raw calldata. The EVM does not automatically apply Solidity's ABI decoder to a Huff function. The implementation must decide what to do with missing arguments, malformed words, and extra trailing bytes.

The existence of a selector match is not evidence that the calldata is a valid encoding of that function.

## Initial source-review observations

The current dispatcher checks that calldata contains at least four bytes before reading the selector. Individual handlers then use `CALLDATALOAD` at fixed offsets. The EVM specifies that bytes beyond the end of calldata are zero-filled for this operation.

Consequently, a selector followed by missing argument bytes can be interpreted as zero-valued arguments unless the handler performs an additional length check. This is a source-level observation; the exact externally observable behavior must be pinned with regression tests against the intended ABI reference.

Address arguments are also loaded as full 256-bit words. Solidity's ABI type `address` represents a 160-bit value; a strict decoder rejects a word with nonzero upper 96 bits. A raw Huff load does not itself perform that validation. This may cause malformed calldata to be treated differently from a Solidity implementation.

## Required test matrix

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

A fix is complete only when:

1. Each handler checks its required calldata length before consuming arguments.
2. Address words are validated as 160-bit values before they are used as mapping keys, compared, stored, or emitted.
3. Regression tests cover every affected selector and boundary.
4. The bytecode artifact is regenerated from the pinned compiler.
5. The full suite and bytecode verification pass from a clean checkout.

No implementation change is recorded as complete in this document until those criteria have been demonstrated.
