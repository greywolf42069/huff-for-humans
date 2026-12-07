# SimpleHuffToken engineering journal

## Purpose

A compact teaching implementation for studying how ERC-20-style state transitions and EIP-2612 permit mechanics map to EVM instructions.

## Design record

- **Implementation language:** Huff.
- **Test language:** Solidity / Foundry.
- **Persistent state:** total supply, balances, allowances, owner, permit nonces, and cached domain separator.
- **External behavior:** selector dispatch, ABI return data, revert behavior, and event logs.
- **Cryptographic primitive:** EVM `ecrecover` precompile, called with `STATICCALL`.

## Invariants to preserve

1. A transfer debits and credits the same amount; total supply is unchanged.
2. A burn debits a balance and total supply by the same amount.
3. A mint credits a balance and total supply by the same amount; additions revert if either uint256 addition would overflow.
4. A finite allowance decreases by the amount spent; the maximum uint256 allowance is treated as infinite and is not decremented.
5. Permit binds owner, spender, value, nonce, deadline, chain ID, and verifying contract.
6. A successful permit consumes exactly one nonce and sets exactly the signed allowance.
7. Event topics follow the canonical indexed argument order.

## Adversarial inspiration

The historical audit found that tests can share the same mistaken assumptions as assembly code. The original permit tests reused the implementation's incorrect typehash and therefore passed while standard wallets could not produce accepted signatures. A separate test asserted canonical EIP-712 strings and exposed the defect. The permit Approval event also had reversed indexed arguments despite correct allowance state.

The ABI pass reproduced and fixed truncated `burn(uint256)` acceptance and non-canonical address acceptance. Minimum-length and upper-bit checks now cover every static-argument handler; selector-only and malformed-address regression tests pass in CI.

## Alternatives and trade-offs

- **Cached versus dynamic domain separator:** slot `0x05` caches the deployment-chain domain and slot `0x06` records its chain ID. The getter reuses the cache only on a chain-ID match; `permit` always computes the current-chain domain.
- **Unchecked versus checked arithmetic:** explicit overflow checks cost bytecode and gas. Mint balance/supply additions, transfer recipient credits, and permit nonce increments now reject wraparound. A controlled regression test sets the nonce slot to `uint256.max` and verifies permit reverts without wrapping.
- **EOA versus contract-wallet permit:** the current precompile path supports ECDSA recovery, not EIP-1271 contract signatures.

## Verification record

CI verified 99 tests passing at source commit `d97e5a1b2931ab5f5db3bceac29f223fbcb8eecf`, with a 2,509-byte runtime, `huffc 0.3.2`, and Foundry `1.10.1`. The current source has subsequent documentation/artifact synchronization work; use the latest branch CI run as the authoritative result. The committed bytecode is being synchronized to the CI-generated artifact.

## Open questions

- Complete one-byte-short/exact-length/trailing-data tests for every selector.
- Add a Solidity raw-calldata differential oracle.
- Validate chain-ID transitions against real fork scenarios and ensure the target chain's replay-protection policy matches the EIP-712 domain behavior.
- Add a SHA-256 pin for the Huff compiler asset and pin GitHub Actions to full commit SHAs.
- Add an independent Solidity reference harness for raw-calldata differential tests.
- Add reproducible gas benchmarks before making efficiency claims.

## Change policy

When an open question is resolved, record the chosen design, alternatives rejected, source/test references, and measured consequences. Do not delete prior findings; mark them fixed, superseded, or retracted with evidence.
