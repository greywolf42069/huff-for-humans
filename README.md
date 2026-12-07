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

The existing implementation and audit suite include fixes for EIP-2612 typehash interoperability, EIP-712 domain-string hashing, permit Approval topic ordering, and rejection of nonzero ETH on nonpayable calls. The current documented baseline is 93 Foundry tests and a 1,829-byte deployed runtime.

Those are repository-reported baseline claims, not a fresh test run performed by every reader. Reproduce them locally using the commands below. The current audit work also identifies ABI-boundary questions around truncated calldata and non-canonical address words; see [ABI conformance](./docs/ABI_CONFORMANCE.md). Those questions must not be treated as fixed until regression tests and implementation changes demonstrate it.

## Quick start

Requirements: Foundry, Huff compiler, and Git.

```sh
git clone https://github.com/greywolf42069/huff-for-humans.git
cd huff-for-humans
git submodule update --init --recursive

huffc --version
forge --version
make verify-bytecode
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
| `test/SimpleHuffToken.t.sol` | Functional, fuzz, and state-transition tests |
| `test/Audit.t.sol` | EIP-712, permit, event, and adversarial tests |
| `test/Debug.t.sol` | Low-level call/debug harness |
| `AUDIT.md` | Historical findings, fixes, and known limitations |
| `docs/THREAT_MODEL.md` | Assets, actors, assumptions, and security goals |
| `docs/ABI_CONFORMANCE.md` | Raw-calldata audit questions and test matrix |
| `docs/RESEARCH_METHOD.md` | Evidence standards and reproduction protocol |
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
| `0x05` | Cached EIP-712 domain separator |

Mapping locations use `keccak256(abi.encode(key, slot))`; nested allowance locations hash the owner with the allowance base, then hash the spender with that result. See the source comments and audit notes before changing these formulas.

## Scientific documentation

Start with:

1. [Threat model](./docs/THREAT_MODEL.md) — what is protected, who can act, and what is trusted.
2. [ABI conformance audit](./docs/ABI_CONFORMANCE.md) — how raw calldata differs from compiler-decoded arguments.
3. [Research and verification method](./docs/RESEARCH_METHOD.md) — how to reproduce and substantiate claims.
4. [Audit history](./AUDIT.md) — previously identified defects and their regression tests.

Each future contract should have its own engineering journal: design motivation, adversarial scenarios, alternatives considered, stack/storage invariants, tests and toolchain, measured results, limitations, and unresolved questions.

## Toolchain and reproducibility caveat

The repository currently documents Huff 0.3.2, while the CI workflow downloads an artifact from a `nightly` release URL. A moving release channel is not sufficient compiler pinning. Until CI installs a verified immutable release or checksum-pinned binary, treat compiler reproducibility as an open item and record the exact binary used for each build.

## License

The repository currently describes itself as public domain, but a license file should be present in the repository before downstream users rely on that statement. See the open documentation/tooling audit before reuse.
