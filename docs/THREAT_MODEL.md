# SimpleHuffToken threat model

## System under review

The reviewed artifact is `SimpleHuffToken.huff`, compiled to the committed creation bytecode in `bytecode.txt`. The contract implements ERC-20-style balances and allowances, owner-controlled minting and ownership transfer, burning, and EIP-2612-style permit.

The compiler and test harness are part of the trusted build process. The contract is not assumed to inherit Solidity compiler-generated ABI validation: every dispatcher, calldata, memory, storage, and revert behavior must be established from the Huff source and bytecode.

## Assets

- Correct token balances and total supply.
- Correct allowance and permit nonce state.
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

## Security goals

1. A caller cannot debit another account without the required allowance or owner authority.
2. A failed operation leaves no partial state transition.
3. Transfers conserve total supply; burns reduce it; mints increase it, subject to the explicitly documented arithmetic policy.
4. A permit signature is bound to owner, spender, value, nonce, deadline, chain ID, and verifying contract.
5. A permit cannot be successfully replayed after its nonce has been consumed.
6. Events accurately describe the state transition and use canonical indexed argument ordering.
7. Calls behave consistently with the documented ABI, including malformed calldata handling.
8. Nonpayable calls reject nonzero call value. Forced ETH remains possible under EVM semantics.

## Trust assumptions and limitations

- The owner is trusted not to abuse mint authority. The current unchecked arithmetic means owner-controlled minting can wrap uint256 balances and total supply; this is a material design limitation, not a property to conceal.
- EIP-712 domain separator is cached at deployment. A chain-ID change can make it stale unless the implementation is changed to recompute or otherwise handle the fork.
- Permit currently uses the EVM `ecrecover` precompile. Contract-wallet (EIP-1271) signatures are outside the current feature set.
- The test harness, compiler binary, dependency revisions, and CI artifact sources must be pinned for reproducible results.
- This model does not cover compiler vulnerabilities, consensus failures, malicious RPC infrastructure, or economic token design.

## Current audit questions

These are explicit work items, not claims that the behavior has already been fixed:

- Does each selector enforce the minimum calldata length required by its ABI arguments?
- Are address arguments rejected when their upper 96 bits are nonzero, matching Solidity ABI decoder behavior?
- Are all return values, revert conditions, and event encodings consistent with the published interface?
- Does every macro's declared stack effect match every control-flow path?
- Are arithmetic overflow policies intentional, tested, and accurately represented in the public interface?
- Does CI install the exact compiler release whose version is claimed, rather than a moving nightly artifact?

See [ABI conformance](./ABI_CONFORMANCE.md) and [research method](./RESEARCH_METHOD.md).
