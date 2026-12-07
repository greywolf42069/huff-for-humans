# Verification matrix

This document is an evidence index for the current SimpleHuffToken.huff audit
branch. It separates executable regression evidence from manual review and from
claims that remain open. A passing test suite is not proof that every EVM path
or every possible input has been explored.

## Reproducibility record

| Item | Current branch evidence |
|---|---|
| Branch | audit/scientific-docs-and-abi-hardening |
| Reviewed head before this documentation commit | 67927a5c5e3d5ce47ce2f8367a5f5caf5a1c0d99 |
| Huff compiler | huffc 0.3.2 |
| Foundry | 1.10.1 |
| Solidity reference compiler | solc 0.8.28 |
| EVM target | Cancun |
| Runtime bytecode | 2,814 bytes |
| Creation bytecode | 3,018 bytes |
| Foundry suite | 135 passed, 0 failed, 0 skipped (PR evidence record) |
| Stack analyzer mutations | 7 passed (PR evidence record) |
| CI | PR workflow run #249 completed successfully on the reviewed head |

The bytecode size is an artifact property, not a gas measurement. The stack
analyzer's reachable-instruction count is a structural metric, not branch
coverage or proof of semantic correctness.

## Selector and ABI surface

The dispatcher exposes 17 selectors. Each selector must be considered in four
separate dimensions: selector dispatch, argument shape, successful behavior,
and failure behavior.

| Selector | Arguments | Successful behavior | Important negative/ABI cases |
|---|---|---|---|
| totalSupply() | none | 32-byte supply | nonpayable value; short selector |
| balanceOf(address) | address | 32-byte balance | missing word; dirty upper 96 bits |
| transfer(address,uint256) | address, amount | bool + Transfer | short data; dirty address; zero recipient; insufficient balance; recipient overflow |
| approve(address,uint256) | address, amount | bool + Approval | short data; dirty address; zero spender |
| transferFrom(address,address,uint256) | two addresses, amount | bool + Transfer | short data; dirty addresses; zero endpoint; allowance/balance failure; recipient overflow; rollback |
| allowance(address,address) | two addresses | 32-byte allowance | missing words; dirty address words |
| mint(address,uint256) | address, amount | empty return + Transfer | short data; dirty address; unauthorized caller; zero recipient; balance/supply overflow |
| decimals() | none | 32-byte value | nonpayable value |
| burn(uint256) | amount | empty return + Transfer | short data; insufficient balance |
| burnFrom(address,uint256) | address, amount | empty return + Transfer | short data; dirty address; zero source; allowance/balance failure; rollback |
| permit(address,address,uint256,uint256,uint8,bytes32,bytes32) | two addresses, value, deadline, v/r/s | empty return + Approval | short data; dirty addresses; dirty uint8; zero addresses; expiry; invalid signature; nonce overflow; replay/malleability |
| name() | none | ABI string | nonpayable value |
| symbol() | none | ABI string | nonpayable value |
| transferOwnership(address) | address | empty return + OwnershipTransferred | short data; dirty address; unauthorized caller; zero owner |
| owner() | none | 32-byte address | nonpayable value |
| nonces(address) | address | 32-byte nonce | missing word; dirty address |
| DOMAIN_SEPARATOR() | none | 32-byte current-chain domain | nonpayable value; chain-ID transition |

The ABI decoder oracle compares malformed/truncated argument handling and a
trailing 32-byte word for all 17 dispatched selectors. That is acceptance
parity evidence; it is not a full stateful differential test of every malformed
call.

## Evidence by property

| Property | Executable evidence | Independent/manual evidence | Remaining limitation |
|---|---|---|---|
| Canonical EIP-712 type/domain hashes | typehash/domain tests and wallet-style permit flow | Canonical EIP-712 strings and independently constructed digest | Same-chain-ID forks with same contract address remain indistinguishable |
| Permit replay/nonce | sequential nonce, malleable replay, invalid signature, nonce-overflow tests | Nonce update and rollback path review | Exhaustive malformed ECDSA/precompile return matrix is not claimed |
| Solidity nested mapping layout | vm.load checks for approve and permit | Independent Solidity storage declaration and derivation | Direct slot assertions do not prove every mapping operation independently |
| Arithmetic safety | max-value mint/transfer, exact-max recipient credit, overflow reverts | Handler-level arithmetic and stack review | Not every uint256 argument has a complete adjacent-value matrix |
| ABI canonicality | selector-only/short calldata, dirty address and uint8 checks, trailing-data oracle | Solidity ABI decoder used as oracle | Not all arbitrary calldata byte strings are enumerated |
| Event correctness | Transfer, Approval, OwnershipTransferred assertions and differential log comparison | Topic ordering reviewed against event signatures | No claim of exhaustive log behavior under every revert branch |
| Failure atomicity | representative allowance, balance, overflow, nonce, authorization, and zero-address failures | EVM transaction rollback semantics | Every individual revert edge is not yet paired with a dedicated state-snapshot assertion |
| Stack safety | bytecode analyzer plus seven mutation tests | Handler-by-handler source stack matrix | Static stack-height analysis is not symbolic execution; dynamic semantic invariants remain manual |
| Deployment reproducibility | compiler pin/hash, committed bytecode check, pinned toolchain/actions, CI | Research/reproduction instructions | Independent clean-machine reproduction should be recorded separately |
| Gas economics | no benchmark claim in this audit checkpoint | None | Defer until semantics and storage conditions are controlled |

## Next verification work, in order

1. **Complete the revert-edge inventory.** Derive each conditional failure edge
   from the Huff source, pair it with the corresponding Solidity reference
   condition, and add a focused test that checks success/revert, emitted logs,
   and all state touched before the edge. Do not infer completeness from the
   current grouped failure tests.
2. **Complete uint256 boundary adjacency.** For each amount/value/nonce
   arithmetic site, cover the relevant values around zero, the exact valid
   boundary, and the first invalid value. Include successful max-1/max cases
   where representable and overflow/underflow rollback. Keep fixtures isolated
   so one max-value case cannot contaminate another.
3. **Strengthen the independent oracle.** Review the Solidity reference against
   intended ERC-20/EIP-2612 semantics independently of the Huff source. Record
   deliberate deviations (including zero-address policy and EIP-1271 omission)
   rather than silently treating the reference as a formal specification.
4. **Re-run pinned CI and preserve evidence.** Record the exact tested commit,
   workflow run, test totals, compiler/toolchain versions, artifact hash, and
   runtime/creation sizes together. A PR description's historical result must
   not be presented as a result for a different head.
5. **Only then add controlled gas measurements.** Compare equivalent state,
   calldata, caller/value conditions, compiler settings, and warm/cold access
   assumptions. Publish raw command lines and per-case results; do not use
   isolated opcode intuition as a benchmark.

## Interpretation

The current evidence supports a carefully tested Huff implementation with
specific ABI, storage, arithmetic, and EIP-712 fixes. It does not establish
formal verification, exhaustive path coverage, an independent third-party
audit, or production readiness. Keep those claims distinct in the README,
audit notes, and release materials.
