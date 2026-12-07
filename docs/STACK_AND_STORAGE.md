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


## Macro and dispatcher contracts

| Macro / entry point | Declared effect | Operational contract |
|---|---|---|
| `HASH_PAIR()` | `takes(2) returns(1)` | Consumes `[a,b]`, returns `[keccak256(a || b)]`. |
| `BUILD_DOMAIN_SEPARATOR()` | `takes(0) returns(1)` | Preserves any caller stack beneath its result; pushes the domain hash for the current `CHAINID`. |
| `REVERT_WITH_REASON(reason)` | `takes(0) returns(0)` | Writes one 32-byte reason word at memory offset zero and terminates with `REVERT(0, 0x20)`. |
| `MAIN()` | `takes(0) returns(0)` | Rejects value and short selectors, then dispatches. The selector remains beneath handler temporaries after a successful jump; each handler terminates through `RETURN`, `STOP`, or `REVERT`. |
| `CONSTRUCTOR()` | `takes(0) returns(0)` | Initializes owner, domain cache, and cached chain ID; deployment code returns the runtime. |

The EVM does not require the operand stack to be empty when a frame terminates. Therefore, the dispatcher’s retained selector and temporary values left beneath a handler's active operands are acceptable only because every handler terminates the frame and never returns to shared dispatch code. A future refactor that adds internal calls or shared continuations must re-derive these stack contracts rather than assuming a clean stack at each label.

### Opcode-order checklist

- `MSTORE`: top item is the offset; next item is the value.
- `SSTORE`: top item is the key; next item is the value.
- `SLOAD`: consumes the top item as the key and pushes the loaded value.
- `JUMPI`: consumes the destination first and the condition second. Huff source commonly pushes the label after the condition, so visually inspect the resulting stack order.
- `LT`: compares the top item against the next item. For the overflow guard, the stack is arranged so the comparison is `newValue < addend`.
- `SHA3`: consumes offset then size from the top-first stack and hashes that memory slice.

The table is a manual contract, not a machine-checked proof. The remaining audit pass should trace every handler label and every conditional edge with a concrete stack snapshot, including revert branches and the shared selector beneath handler operands.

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




## Ownership-transfer event and void return paths

The transferOwnership(address) ABI declares no return value. Its handler now preserves the previous owner while writing the new owner, then emits OwnershipTransferred(previousOwner, newOwner) with no data:

1. After the owner check, load the previous owner and the calldata new owner: [newOwner, oldOwner, ...].
2. dup1 [OWNER_SLOT] sstore persists the new owner while retaining both values: [newOwner, oldOwner, ...].
3. swap1 orders the indexed arguments as [oldOwner, newOwner, ...].
4. Push OWNERSHIP_TRANSFERRED_TOPIC, then zero data size and zero data offset; LOG3 emits the event with topic1=oldOwner and topic2=newOwner.
5. STOP returns empty data, matching the declared no-return ABI.

mint(address,uint256) is also declared with no return value and now terminates with STOP after its Transfer(0, recipient, amount) event. The differential harness compares exact successful return bytes, so a future accidental 32-byte return from either void handler is caught.

## Permit nonce stack trace

The permit handler deliberately retains the old nonce after writing the incremented nonce, because the EIP-712 Permit struct must sign the pre-increment nonce.

Top-first snapshots (the selector may remain at the bottom of the dispatcher stack):

1. After deriving the nonce slot: `[nonceSlot, ...]`.
2. `dup1 sload swap1`: `[nonceSlot, oldNonce, ...]`.
3. `dup2 0x01 add`: `[newNonce, nonceSlot, oldNonce, ...]`.
4. `dup3 dup2 lt`: compares `newNonce < oldNonce`; the overflow branch reverts. On the continuing path the stack remains `[newNonce, nonceSlot, oldNonce, ...]`.
5. `swap1 sstore`: writes `newNonce` to `nonceSlot`, leaving `[oldNonce, ...]`.
6. The old nonce is written to the Permit struct hash preimage at memory offset `0x180`.

This is an important example of why source comments and stack snapshots must distinguish the nonce persisted to storage from the nonce included in the signed message.

## Permit memory layout

The permit path constructs the EIP-712 digest using the current `CHAINID`, rebuilding the domain separator rather than trusting the deployment cache. The domain cache at slot `0x05` is paired with the chain ID at slot `0x06`; the public getter reuses it only when the chain ID still matches. The digest is:

```text
keccak256(0x1901 || domainSeparator || structHash)
```

The preimage is assembled in memory beginning at `0x200`; the struct hash is produced from six 32-byte words beginning at `0x100`. The `ecrecover` input is then laid out as four words: digest, v, r, and s. The precompile is invoked using `STATICCALL`, and the recovered address is compared with the signed owner.

The independent test reconstructs the domain separator and struct hash from the canonical EIP-712 type strings rather than importing the contract's constants.

## Verification evidence and limitations

The audit suite now includes direct storage-slot assertions, malformed ABI tests, arithmetic-boundary tests, permit interoperability tests, and state-transition fuzzing. CI verified 120 tests passing at source commit `ca1f376a4288e066110e51c905c203c3589105e7`, including direct `vm.load` assertions for `approve` and `permit` mapping writes, Solidity ABI-decoder differential tests, and chain-ID-change permit tests. The current branch CI verified the committed bytecode against this source; the deployed runtime is 2,814 bytes.

This is a manual opcode-level audit plus regression testing, not formal verification. A future improvement is a machine-checked stack-effect/control-flow analysis and differential execution against a separately compiled Solidity reference.
