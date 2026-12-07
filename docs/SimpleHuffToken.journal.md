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
3. A mint credits a balance and total supply by the same amount, subject to the current owner-controlled unchecked arithmetic limitation.
4. A finite allowance decreases by the amount spent; the maximum uint256 allowance is treated as infinite and is not decremented.
5. Permit binds owner, spender, value, nonce, deadline, chain ID, and verifying contract.
6. A successful permit consumes exactly one nonce and sets exactly the signed allowance.
7. Event topics follow the canonical indexed argument order.

## Adversarial inspiration

The historical audit found that tests can share the same mistaken assumptions as assembly code. The original permit tests reused the implementation's incorrect typehash and therefore passed while standard wallets could not produce accepted signatures. A separate test asserted canonical EIP-712 strings and exposed the defect. The permit Approval event also had reversed indexed arguments despite correct allowance state.

The next adversarial pass focuses on ABI decoder behavior that Solidity normally supplies but handwritten dispatchers must implement explicitly: truncated calldata and address words with nonzero upper bits.

## Alternatives and trade-offs

- **Cached versus dynamic domain separator:** caching saves repeated hashing, but a chain-ID change can stale the value. The current implementation caches at deployment; this is a documented limitation.
- **Unchecked versus checked arithmetic:** explicit checks cost bytecode and gas. The current implementation leaves owner mint additions unchecked, which permits owner-triggered uint256 wraparound. This is not silently characterized as safe; it remains a design limitation to revisit.
- **EOA versus contract-wallet permit:** the current precompile path supports ECDSA recovery, not EIP-1271 contract signatures.

## Verification record

The repository's latest committed baseline reports 93 Foundry tests and a 1,829-byte runtime. This journal does not claim a fresh run. Reproduce with `make verify-bytecode` and `make test`, recording compiler and Foundry versions as described in [RESEARCH_METHOD.md](./RESEARCH_METHOD.md).

## Open questions

- Enforce Solidity-compatible calldata length and canonical address-word checks for every selector.
- Decide whether mint arithmetic should revert on overflow and whether that is a compatibility change.
- Decide whether the domain separator should be recomputed when chain ID changes.
- Pin the exact Huff compiler artifact and dependency revisions in CI.
- Add an independent Solidity reference harness for raw-calldata differential tests.
- Add reproducible gas benchmarks before making efficiency claims.

## Change policy

When an open question is resolved, record the chosen design, alternatives rejected, source/test references, and measured consequences. Do not delete prior findings; mark them fixed, superseded, or retracted with evidence.
