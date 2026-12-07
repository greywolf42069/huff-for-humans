# Huff for Humans

A hands-on study of EVM programming in Huff: readable low-level code, explicit machine-state reasoning, and tests that independently check what the bytecode actually does.

The repository currently contains one worked contract, `SimpleHuffToken.huff`: an ERC-20-style token with owner minting, burning, ownership transfer, and EIP-2612-style permit. It is an educational and self-audit artifact, **not a security-audited production token**.

## Project principles

- **Huff is the implementation language.** Solidity is used for the Foundry harness and may be used as an independent behavioral oracle; it is not the token implementation.
- **Explain the machine state.** Stack order, memory ranges, storage formulas, jump destinations, and call boundaries should be documented explicitly.
- **Test independently.** Expected hashes and ABI behavior should be reconstructed from standards or independent reference implementations, not imported from the implementation's constants.
- **Make claims reproducible.** Compiler provenance, dependency revisions, build settings, bytecode, test output, and measurement conditions are part of the evidence.
- **Separate fact from hypothesis.** Audit notes distinguish observed behavior, derived conclusions, assumptions, open questions, and retracted claims.

## Repository status

The existing implementation and audit suite include fixes for EIP-2612 typehash interoperability, EIP-712 domain-string hashing, permit Approval topic ordering, and rejection of nonzero ETH on nonpayable calls. The CI-verified baseline at CI commit `c4fb6ae82f7c0e4700c7fa2877cfd7e1b6b09e85` is **131 Foundry tests passing**, with a **2,814-byte deployed runtime**. The run used `huffc 0.3.2` and Foundry `1.10.1`; the workflow verified the committed creation bytecode against the source, then ran the suite against that committed artifact. The expanded suite independently verifies Solidity-compatible nested mapping slots for `approve` and `permit`, checks constructor and runtime nonpayability, differentially checks malformed/truncated raw calldata against a minimal Solidity ABI decoder, and compares successful state transitions, exact return bytes, and all emitted event types against an independent Solidity behavioral reference. The void-returning mint and transferOwnership handlers return empty data, and ownership changes emit OwnershipTransferred. The same CI run also passes the structural stack checker (1,091 reachable runtime instruction offsets; maximum stack depth 7) and seven Python mutation tests. These are structural checks, not a third-party audit or formal proof.

All static-argument handlers now enforce minimum calldata lengths, and all address arguments are checked for zero upper 96 bits. Regression tests cover selector-only calls and malformed address words across the dispatched interface. Mint, recipient-credit, and permit-nonce additions also reject uint256 overflow. See [ABI conformance](./docs/ABI_CONFORMANCE.md) and [audit history](./AUDIT.md) for scope and remaining work.

## Quick start

Requirements: Foundry, Huff compiler, and Git.

```sh
git clone https://github.com/greywolf42069/huff-for-humans.git
cd huff-for-humans
git submodule update --init --recursive

huffc --version
forge --version
make verify-bytecode
make stack-check
make stack-check-test
make test
```

To rebuild the committed creation bytecode:

```sh
make build
git diff -- bytecode.txt
```

Do not deploy the example to a network with value or assets at risk. It has not undergone an independent professional audit.

## What's in the repository?

| Path | Purpose |
|---|---|
| `SimpleHuffToken.huff` | Huff implementation |
| `bytecode.txt` | Committed creation bytecode |
| `scripts/evm_stack_check.py` | Structural runtime stack/control-flow analyzer |
| `test/SimpleHuffToken.t.sol` | Functional, fuzz, and state-transition tests |
| `test/SolidityTokenReference.sol` | Independent Solidity behavioral oracle (test-only) |
| `test/SimpleHuffTokenDifferential.t.sol` | Differential state, return-data, and event tests |
| `test/Audit.t.sol` | EIP-712, permit, event, and adversarial tests |
| `test/Debug.t.sol` | Low-level call/debug harness |
| `AUDIT.md` | Historical findings, fixes, and known limitations |
| `docs/THREAT_MODEL.md` | Assets, actors, assumptions, and security goals |
| `docs/ABI_CONFORMANCE.md` | Raw-calldata audit questions and test matrix |
| `docs/RESEARCH_METHOD.md` | Evidence standards and reproduction protocol |
| `docs/STACK_AND_STORAGE.md` | Stack notation, mapping derivations, and storage audit |
| `docs/DIFFERENTIAL_TESTING.md` | Solidity reference design, comparisons, and coverage limits |
| `docs/DEPLOYMENT_CHECKLIST.md` | Deployment invariants and release evidence checklist |
| `docs-old/` | Original tutorial material, retained as historical material |

## Architecture at a glance

The dispatcher checks the selector and routes execution to a handler. Handlers read calldata, derive mapping slots, perform storage transitions, emit logs, and return ABI-encoded values. Permit additionally constructs an EIP-712 digest and calls the `ecrecover` precompile.

Storage layout:

| Slot | Meaning |
|---:|---|
| `0x00` | Total supply |
| `0x01` | Balance mapping base |
| `0x02` | Allowance mapping base |
| `0x03` | Owner |
| `0x04` | Permit nonce mapping base |
| `0x05` | Cached EIP-712 domain separator for deployment chain |
| `0x06` | Chain ID associated with the cached domain separator |

Mapping locations use `keccak256(abi.encode(key, slot))`; nested allowance locations hash the owner with the allowance base, then hash the spender with that result. `DOMAIN_SEPARATOR()` uses the cached separator only when `CHAINID` matches slot `0x06`; otherwise it rebuilds the domain. `permit` always hashes the current chain ID. See [stack and storage audit](./docs/STACK_AND_STORAGE.md) before changing these formulas.

## Scientific documentation

Start with:

1. [Threat model](./docs/THREAT_MODEL.md) — what is protected, who can act, and what is trusted.
2. [ABI conformance audit](./docs/ABI_CONFORMANCE.md) — how raw calldata differs from compiler-decoded arguments.
3. [Research and verification method](./docs/RESEARCH_METHOD.md) — how to reproduce and substantiate claims.
4. [Differential testing](./docs/DIFFERENTIAL_TESTING.md) — how the Solidity reference is used and what it does not prove.
5. [Deployment checklist](./docs/DEPLOYMENT_CHECKLIST.md) — deployment invariants, limitations, and release evidence.
6. [Audit history](./AUDIT.md) — previously identified defects and their regression tests.

Each future contract should have its own engineering journal: design motivation, adversarial scenarios, alternatives considered, stack/storage invariants, tests and toolchain, measured results, limitations, and unresolved questions.

## Toolchain and reproducibility caveat

CI pins the Huff compiler to the commit-addressed release tag `nightly-4c4ae27378224b6a3a1afd35116f0da710ff1418` and verifies `huffc 0.3.2` before building. CI additionally verifies the downloaded compiler archive against SHA-256 `5d007ef99905f0cbcf0b6503d77670ae099293cf8bc3894f408f200c1dc089d3` before extraction. Foundry 1.10.1 is installed through a commit-pinned toolchain action. The test harness uses solc 0.8.28, Cancun EVM semantics, and 256 configured fuzz runs. The forge-std submodule is pinned by gitlink to 81df7a1a97ab719d65013ab6e6369a58835b882c. Checkout and artifact-upload actions are also pinned to full commit SHAs.

## License

The repository currently describes itself as public domain, but a license file should be present in the repository before downstream users rely on that statement. See the open documentation/tooling audit before reuse.
