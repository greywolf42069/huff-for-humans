# Differential testing

## Purpose

The Huff contract is the implementation under review. Solidity code under `test/` is test-only reference material used to compare observable behavior. It is not imported into the Huff build and is not a production alternative.

Two references serve different purposes:

- `SolidityAbiReference` in `test/Audit.t.sol` exercises Solidity's generated ABI decoder. It is used for malformed and truncated raw-calldata comparisons.
- `SolidityTokenReference` in `test/SolidityTokenReference.sol` independently implements the token's documented state transitions and EIP-712 permit behavior.

## Storage layout

The Solidity reference deliberately declares state in the same documented slot order:

| Slot | State |
|---:|---|
| 0 | total supply |
| 1 | balances mapping |
| 2 | nested allowances mapping |
| 3 | owner |
| 4 | permit nonces mapping |
| 5 | cached domain separator |
| 6 | cached deployment chain ID |

This permits direct storage-slot comparison and gives an independent compiler-derived mapping layout. It does not mean the Huff contract depends on Solidity at runtime.

## Current differential cases

| Test | Inputs | Compared observations |
|---|---|---|
| `testFuzz_approveParity` | Fuzzed allowance amount | Success/revert, return bytes, Approval log, stored allowance |
| `testFuzz_mintParity` | Fuzzed amount and nonzero recipient | Success/revert, empty return data, Transfer log, supply and recipient balance |
| `testFuzz_burnParity` | Fuzzed minted and burned amounts | Success/revert, empty return data, Transfer log, supply and holder balance |
| `testFuzz_transferParity` | Fuzzed mint amount, transfer amount, recipient | Success/revert, return bytes, Transfer log topics/data, supply, sender and recipient balances |
| `testFuzz_transferFromAllowanceParity` | Fuzzed mint, approved, and spent amounts | Approve/transferFrom result, Transfer log, supply, balances, remaining allowance |
| `testFuzz_burnFromParity` | Fuzzed mint and burn amounts | Success/revert, Transfer log, supply, balance, remaining allowance |
| `test_permitParity` | Fixed ECDSA key, independently signed digests | Success/revert, Approval log, nonce, allowance |
| `test_transferOwnershipAndOwnerMintParity` | Ownership handoff and subsequent owner mint | Empty return data, OwnershipTransferred and Transfer logs, owner, supply, recipient balance |
| `test_boundaryParity_zeroAmountOperations` | Zero-value mint, transfer, approve, transferFrom, burn, burnFrom | Return/log parity; no supply or balance changes |
| `test_boundaryParity_maxUintExactRecipientCredit` | max-1 transfer into recipient balance 1 | Exact-max supply and recipient credit, finite allowance fully consumed |
| `test_boundaryParity_maxUintInfiniteAllowance` | Mint and transferFrom max uint256 with infinite allowance | Success bytes/logs/state parity; full debit/credit and max allowance retained |
| `test_revertParity_unauthorizedMint` | Non-owner mint attempt | Revert parity, no logs, unchanged supply and recipient balance |
| `test_revertParity_insufficientBalanceRestoresAllowance` | Approved spend exceeds source balance | Revert parity, no logs, unchanged balances/supply, allowance rollback |
| `test_revertParity_mintRecipientBalanceOverflow` | Recipient balance is max uint256 | Revert parity, no logs, unchanged recipient balance and supply |
| `test_revertParity_mintTotalSupplyOverflow` | Total supply is max uint256 | Revert parity, no logs, unchanged supply and recipient balance |
| `test_revertParity_transferRecipientBalanceOverflow` | Transfer credit overflows recipient balance | Revert parity, no logs, sender debit rolled back |
| `test_revertParity_transferFromRecipientOverflow` | transferFrom credit overflows recipient balance | Revert parity, no logs, source debit and allowance decrement rolled back |
| `test_revertParity_permitNonceOverflow` | Permit nonce is max uint256 | Revert parity, no logs, nonce remains max for both contracts |
| `test_revertParity_zeroAddressGuards` | Zero owner/spender/recipient/source across guarded methods | Revert parity, no logs, supply/owner/balances unchanged |
| `test_revertParity_insufficientTransferAndBurnPaths` | Empty-balance transfer/burn; burnFrom allowance and balance failures | Revert parity, no logs, allowance decrement rolled back |
| `test_revertParity_insufficientTransferFromAllowanceAndUnauthorizedOwnership` | transferFrom with zero allowance; non-owner ownership handoff | Revert parity, no logs, balances, allowance, owner, and supply unchanged |
| `test_revertParity_permitExpiredAndInvalidSignature` | Expired permit and invalid ECDSA signature | Revert parity, no logs, nonce and allowance unchanged |

Permit signatures are generated separately for each contract address. This is required: EIP-712 binds the verifying contract into the domain separator, so a signature valid for the Huff deployment must not be reused for the Solidity reference deployment.

The fuzz runner is configured for 256 runs. The exact toolchain and submodule revisions are recorded in [the research method](./RESEARCH_METHOD.md).

## What is not yet proven

- The Solidity reference is independently written but is not a formal specification. A shared misunderstanding of ERC-20 or EIP-2612 semantics can still exist in both implementations.
- Differential tests cover every state-changing function's successful path plus eleven representative failure-path groups. They do not yet compare every revert branch or every malformed calldata variant.
- The ABI-decoder suite checks a trailing 32-byte word on all 17 selectors; it compares acceptance, not stateful return bytes, against the decoder oracle.
- Successful-path event comparison now covers every event-producing function: Transfer, Approval, and OwnershipTransferred.
- Revert data is not required to match byte-for-byte. The primary comparison is success/revert and resulting state.
- This is regression evidence, not formal verification or an independent third-party audit.

## Reproduction

From a clean checkout:

```sh
git submodule update --init --recursive
make verify-bytecode
make test
```

Record the commit SHA, compiler versions, EVM target, fuzz-run count, test totals, and runtime bytecode size with any published result.
