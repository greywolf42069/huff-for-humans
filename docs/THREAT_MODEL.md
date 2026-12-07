# SimpleHuffToken threat model

## System under review

The reviewed artifact is `SimpleHuffToken.huff`, compiled to the committed creation bytecode in `bytecode.txt`. The contract implements ERC-20-style balances and allowances, owner-controlled minting and ownership transfer, burning, and EIP-2612-style permit.

The compiler and test harness are part of the trusted build process. The contract is not assumed to inherit Solidity compiler-generated ABI validation: every dispatcher, calldata, memory, storage, and revert behavior must be established from the Huff source and bytecode.

## Assets

- Correct token balances and total supply.
- Correct allowance and permit nonce state, including canonical Solidity-compatible nested mapping slots.
- Integrity of the owner authority.
- Correct EIP-712 domain separation and signature-to-owner binding.
- Correct event topics and event data used by off-chain indexers.
- User funds accidentally sent as native ETH (the contract has no withdrawal path).

## Actors and capabilities

| Actor | Capability |
|---|---|
| Unprivileged caller | Calls every externally dispatched selector with arbitrary calldata and value; chooses caller identity through an ordinary EVM transaction |
| Allowance spender | Calls `transferFrom` and `burnFrom` within the allowance rules |
| Token owner | Calls owner-gated mint and ownership transfer |
| Signature holder | Signs permit messages off-chain; signatures may be submitted by any relayer |
| Chain / execution environment | Supplies chain ID, timestamp, caller, calldata, and EVM execution semantics |

The owner is trusted with mint authority in the current design. Owner compromise is therefore an authority compromise, not an unprivileged exploit.


## External-call and opcode surface

The reviewed Huff source contains one external call site: `STATICCALL` to precompile address `0x01` for ECDSA recovery in `permit`. No source instruction uses `CALL`, `DELEGATECALL`, `CALLCODE`, `CREATE`, `CREATE2`, or `SELFDESTRUCT`. This narrows the reentrancy and arbitrary-code-execution surface, but does not replace checking the exact precompile input/output memory layout and failure handling.

There is no fallback or receive handler. The constructor and ordinary runtime calls reject nonzero `msg.value`; ETH forced into the account by EVM mechanisms cannot be withdrawn by this contract.

## Security goals

1. A caller cannot debit another account without the required allowance or owner authority.
2. A failed operation leaves no partial state transition.
3. Transfers conserve total supply; burns reduce it; mints increase it; checked additions reject uint256 overflow.
4. A permit signature is bound to owner, spender, value, nonce, deadline, chain ID, and verifying contract.
5. A permit cannot be successfully replayed after its nonce has been consumed.
6. Events accurately describe the state transition and use canonical indexed argument ordering.
7. Calls behave consistently with the documented ABI, including malformed calldata handling.
8. Nonpayable calls reject nonzero call value. Forced ETH remains possible under EVM semantics.

## Trust assumptions and limitations

- The owner is trusted with mint authority and can increase supply arbitrarily within uint256 limits. Mint balance and supply additions now reject overflow; transfer credits and permit nonce increments also have explicit overflow guards.
- The EIP-712 domain separator is cached with its deployment chain ID. The getter falls back to recomputation if `CHAINID` changes, and permit always uses the current chain ID. This cannot distinguish two forks that deliberately retain the same chain ID and verifying-contract address; replay separation depends on chain-ID uniqueness.
- Permit currently uses the EVM `ecrecover` precompile. Contract-wallet (EIP-1271) signatures are outside the current feature set.
- The test harness, compiler binary, dependency revisions, and CI artifact sources must be pinned for reproducible results.
- This model does not cover compiler vulnerabilities, consensus failures, malicious RPC infrastructure, or economic token design.

## Verified controls and remaining audit questions

The current CI-verified source checks minimum calldata lengths for every static-argument handler and rejects address words with nonzero upper 96 bits. Regression coverage includes selector-only calls and malformed address words across the dispatched interface. Arithmetic tests cover mint overflow and permit nonce overflow. These tests establish the exercised cases, not universal formal correctness.

Remaining work:

- Differentially compare raw calldata behavior, return data, logs, and state against an independent Solidity ABI reference.
- Keep independent storage-slot derivations for all mappings; current direct checks cover balances, allowances written by `approve` and `permit`, and permit nonces.
- Test one-byte-short and exact-length boundaries for every selector, plus trailing calldata behavior.
- Complete an independent stack-effect review of every macro and every conditional branch.
- Verify all return values, revert conditions, and event encodings against the intended interface.
- Review chain-ID transition behavior against the target chain's fork and replay-protection policy.
- Assess cached EIP-712 domain behavior across chain-ID changes.

See [ABI conformance](./ABI_CONFORMANCE.md) and [research method](./RESEARCH_METHOD.md).
