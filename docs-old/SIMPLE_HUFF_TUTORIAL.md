# Huff for Humans: reading the token implementation

This tutorial introduces the existing `SimpleHuffToken.huff` contract as a way to learn how Huff maps onto the EVM. It is not a deployment guide and does not claim that Huff is inherently cheaper than Solidity.

## 1. The mental model

The EVM is a stack machine. Most instructions consume values from the top of the stack and push results back. Huff lets us write those instructions and compose them into macros. Unlike Solidity, the programmer is responsible for argument validation, stack discipline, memory layout, storage layout, and control flow.

When reading a block of Huff, annotate the stack after each nontrivial instruction. The source comments use a top-first notation; verify the order against the EVM opcode specification rather than relying on a comment alone.

## 2. Start with the dispatcher

Open `SimpleHuffToken.huff` and find `MAIN()`. It:

1. rejects nonzero call value;
2. rejects calldata shorter than a selector;
3. loads the first four calldata bytes as a function selector;
4. compares the selector against the supported function signatures;
5. jumps to the matching handler or reverts.

A selector match does not, by itself, validate the rest of the ABI payload. Continue with [the ABI conformance audit](../docs/ABI_CONFORMANCE.md) to understand why each handler needs explicit calldata validation.

## 3. Understand a mapping lookup

The `HASH_PAIR()` macro computes `keccak256(a || b)` from two 32-byte words in scratch memory. For a Solidity-style mapping at slot `p`, the location for key `k` is:

```text
keccak256(abi.encode(k, p))
```

For the nested allowance mapping, the owner-derived location is hashed again with the spender. Keep the order and 32-byte padding exact: a single swapped operand addresses a different storage slot.

## 4. Follow one state transition

Trace `transfer(address,uint256)` from its handler label. Record:

- where `to` and `amount` are loaded from calldata;
- how the caller's balance slot is derived;
- the balance check before subtraction;
- the debit and recipient credit;
- the event topics and data;
- the ABI return word.

Then inspect the self-transfer case. Because the debit and credit resolve to the same slot, the two writes must leave the balance unchanged. Verify that behavior with the test suite.

## 5. Permit is a multi-layer protocol

The permit handler combines:

- deadline validation;
- nonce lookup and update;
- EIP-712 struct hashing;
- domain separation by name, version, chain ID, and contract address;
- the `ecrecover` precompile;
- signer comparison;
- allowance storage and the Approval event.

The expected digest must be derived independently from the published EIP-712 type strings. The tests in `test/Audit.t.sol` include such an independent reconstruction. Read [AUDIT.md](../AUDIT.md) for the historical typehash, domain-hash, and event-order defects.

## 6. Build and test

From the repository root:

```sh
git submodule update --init --recursive
huffc --version
forge --version
make verify-bytecode
make test
```

`make verify-bytecode` checks that the committed creation bytecode matches the compiler output. `make test` runs the Foundry suites against the committed bytecode. Record the exact compiler and Foundry versions with any result you publish.

## 7. Measuring gas responsibly

Do not compare isolated gas numbers copied from unrelated deployments. A useful comparison requires semantically equivalent contracts, identical initial state, the same EVM fork, controlled compiler settings, and an explicit cold/warm storage and calldata profile. Publish the raw test or benchmark command and the measured output.

The old tutorial contained illustrative gas figures without a reproducible benchmark and outdated deployment instructions. Those figures and instructions have intentionally been removed rather than repeated as facts.

## 8. Continue the audit

Use the [threat model](../docs/THREAT_MODEL.md) to enumerate assets and attacker capabilities. Use the [research method](../docs/RESEARCH_METHOD.md) to distinguish tested facts from assumptions and open questions. The next concrete audit area is raw ABI validation: truncated arguments and non-canonical address words.
