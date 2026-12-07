# EVM stack and storage audit

This document records the stack convention and storage derivations used to review `SimpleHuffToken.huff`. It is intended to make low-level claims independently checkable rather than relying on source comments alone.

## Stack notation

Stacks are written **top-first**: `[top, next, ...]`. An opcode consumes its operands from the top of the EVM stack. For `MSTORE`, the top item is the memory offset and the next item is the 32-byte value. For `SSTORE`, the top item is the storage key and the next item is the value.

A comment that describes the stack after an opcode is a claim to be checked against the opcode semantics and the actual instruction sequence.

## HASH_PAIR macro

```huff
#define macro HASH_PAIR() = takes(2) returns(1) {
    0x00 mstore
    0x20 mstore
    0x40 0x00 sha3
}
```

Precondition: stack `[a, b]`.

1. `0x00 mstore` writes `a` to memory `0x00..0x1f`.
2. `0x20 mstore` writes `b` to memory `0x20..0x3f`.
3. `0x40 0x00 sha3` hashes the 64-byte region beginning at offset zero.

Postcondition: `[keccak256(a || b)]`.

The order is significant. Reversing the two words changes the hash and therefore the storage key.

## Solidity mapping slot derivation

For a mapping declared at storage slot `p`:

```solidity
mapping(address => uint256) balances; // p = 1
```

the slot for key `k` is:

```text
keccak256(abi.encode(k, p))
```

For a nested mapping:

```solidity
mapping(address => mapping(address => uint256)) allowances; // p = 2
```

the derivation is:

```text
inner = keccak256(abi.encode(owner, 2))
slot  = keccak256(abi.encode(spender, inner))
```

Both values are 32-byte ABI words. The outer key (`spender`) is the first word of the second hash.

### Reviewed implementation paths

- `balanceOf`: loads the address and hashes `(address, BALANCE_SLOT)`.
- `allowance`: hashes `(owner, ALLOWANCE_SLOT)`, then `(spender, inner)`.
- `approve`: hashes `(caller, ALLOWANCE_SLOT)`, then `(spender, inner)`.
- `transferFrom`: hashes `(from, ALLOWANCE_SLOT)`, then `(caller, inner)`.
- `burnFrom`: uses the same `(from, slot)`, then `(caller, inner)` derivation.
- `permit`: hashes `(owner, ALLOWANCE_SLOT)`, then `(spender, inner)`.

A previous version swapped the operands in the second hash for nested allowance slots. All contract entry points used that same noncanonical derivation, so ordinary approve/allowance/transferFrom tests agreed with one another and failed to expose the mismatch. The audit added independent `vm.load` checks that calculate the Solidity formula directly. The implementation has been corrected to preserve the key-first order, and tests cover both `approve` and `permit` writes.

## Checked arithmetic

The source uses explicit comparisons after additions:

- Minted balance: after computing `newBalance = oldBalance + amount`, compare `newBalance < amount`; if true, addition wrapped.
- Total supply: apply the same condition to `newSupply`.
- Transfer recipient credit: reject if the new recipient balance is less than the amount added.
- Permit nonce: reject if `nonce + 1` is less than the old nonce.

The tests exercise mint overflow at `uint256.max` and nonce overflow by writing the nonce mapping slot with Foundry's `vm.store`. Failed calls must revert atomically, preserving the prior state.

## Permit memory layout

The permit path constructs the EIP-712 digest using the current `CHAINID`, rebuilding the domain separator rather than trusting the deployment cache. The domain cache at slot `0x05` is paired with the chain ID at slot `0x06`; the public getter reuses it only when the chain ID still matches. The digest is:

```text
keccak256(0x1901 || domainSeparator || structHash)
```

The preimage is assembled in memory beginning at `0x200`; the struct hash is produced from six 32-byte words beginning at `0x100`. The `ecrecover` input is then laid out as four words: digest, v, r, and s. The precompile is invoked using `STATICCALL`, and the recovered address is compared with the signed owner.

The independent test reconstructs the domain separator and struct hash from the canonical EIP-712 type strings rather than importing the contract's constants.

## Verification evidence and limitations

The audit suite now includes direct storage-slot assertions, malformed ABI tests, arithmetic-boundary tests, permit interoperability tests, and state-transition fuzzing. CI verified 108 tests passing at source commit `3a8d3e6285fc46f93baed0b2702a021a70047008`, including direct `vm.load` assertions for `approve` and `permit` mapping writes, Solidity ABI-decoder differential tests, and chain-ID-change permit tests. The current branch CI is verifying the committed bytecode against this source.

This is a manual opcode-level audit plus regression testing, not formal verification. A future improvement is a machine-checked stack-effect/control-flow analysis and differential execution against a separately compiled Solidity reference.
