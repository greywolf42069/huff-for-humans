# Research and verification method

## Purpose

This document defines how claims about this repository are established. Huff makes the EVM execution model explicit, but handwritten assembly also removes many checks that a Solidity compiler normally inserts. A claim is not considered established merely because a happy-path test passes.

## Evidence classes

Every audit statement should be labelled as one of:

- **Observed** — reproduced by a test, command, or direct bytecode inspection. Record the exact command, tool versions, commit, and result.
- **Derived** — follows from a stated EVM rule or a reviewed sequence of opcodes. Include the stack state and relevant source location.
- **Assumed** — an environmental or design premise not established by this repository.
- **Open** — not yet tested or not sufficiently understood.
- **Retracted** — previously stated but disproved; retain the reason so the error is not repeated.

Do not describe an inferred property as tested. Do not describe a test as proof of a universal property unless its domain is exhaustive or the proof method justifies that conclusion.

## Reproduction protocol

Run from a clean checkout:

```sh
git submodule update --init --recursive
huffc --version
forge --version
make verify-bytecode
make test
```

Record:

1. Git commit SHA and whether the worktree is clean.
2. Huff compiler version and binary provenance.
3. Foundry and solc versions, EVM target, and fuzz-run count.
4. Exact command and exit status.
5. Test count, failures, fuzz seed when relevant, and any skipped tests.
6. Runtime and creation bytecode lengths, measured from the generated artifacts.

A reproducible build requires the same source, compiler build, settings, and dependencies to produce byte-identical output. A version string alone is not sufficient provenance if CI downloads a moving `nightly` artifact.

## Independent oracles

Where possible, derive expected values independently from the implementation:

- EIP-712 hashes must be reconstructed from the published type strings and raw UTF-8 bytes.
- ABI behavior should be compared with a small Solidity reference compiled with the pinned solc version.
- Storage locations should be calculated from the documented slot formula, not read back from the same helper used by the contract.
- Event tests should assert topic order and data independently of the assembly's stack comments.
- Bytecode-size claims should be measured from deployed runtime code, not inferred from source length or creation bytecode.

Avoid common-mode testing: if the test imports the contract's constant or calls its own helper to calculate the expected result, it may reproduce the same defect.

## Stateful and adversarial testing

For each state transition, identify preconditions, postconditions, and failure atomicity. At minimum, exercise:

- zero, one, maximum, and boundary-adjacent integer values;
- zero address, ordinary addresses, and malformed ABI words;
- empty, truncated, exact-length, and overlong calldata;
- caller/owner/spender aliasing and self-transfers;
- insufficient balances and allowances;
- finite and infinite allowances;
- valid, expired, replayed, malformed, and wrong-domain signatures;
- revert paths after any tentative state update.

Fuzz tests should state their input constraints. An assumption such as `amount < type(uint128).max` narrows the claim; it must not be presented as testing the full uint256 domain.

## Gas and performance measurements

Never publish a single gas figure without its measurement conditions. Record compiler versions, EVM fork, optimizer/configuration, cold or warm storage status, calldata, initial storage state, transaction type, and measurement method. Compare equivalent semantics and equivalent state transitions. If those conditions are not controlled, label the numbers illustrative and do not claim a percentage saving.

## Finding format

Each finding should contain:

1. Identifier and severity rationale.
2. Affected source range / function.
3. Preconditions and attacker capability.
4. Minimal reproducer.
5. Expected behavior and actual behavior.
6. Impact, including whether state changes persist on failure.
7. Fix and regression test.
8. Residual risk and evidence status.

Severity should follow demonstrated impact and reachability, not dramatic wording.

## Scope boundary

This is an educational and self-audit repository, not a third-party security certification. Passing its tests does not establish ERC-20 compliance in every integration, formal verification, or production readiness.


## Latest verified CI snapshot

- Source commit: `abe09cd0c24f97d3bb291154106c6e6703d1da56`
- Huff compiler: `huffc 0.3.2` from release tag `nightly-4c4ae27378224b6a3a1afd35116f0da710ff1418`.
- Compiler archive SHA-256: `5d007ef99905f0cbcf0b6503d77670ae099293cf8bc3894f408f200c1dc089d3`.
- Foundry: `1.10.1`, installed through a full-commit-pinned toolchain action.
- Solidity test compiler: `0.8.28`; EVM target: `cancun`; Foundry fuzz runs: `256`.
- forge-std submodule gitlink: `81df7a1a97ab719d65013ab6e6369a58835b882c`.
- GitHub Actions: checkout, Foundry toolchain, and artifact upload are pinned to immutable commit SHAs.
- Test suites: 4 debug + 36 audit + 68 functional/fuzz = 117 passed, 0 failed, 0 skipped.
- Deployed runtime: 2,787 bytes.
- Build: CI compiled the Huff source and tested the freshly generated `bytecode.txt` artifact. Independent `vm.load` tests verified canonical Solidity nested mapping slots after `approve` and `permit`; raw ABI boundary tests were differentially checked against a Solidity ABI-decoder oracle; five behavioral differential tests compare transfer, transferFrom, burnFrom, permit, and owner-transfer/mint behavior with a separate Solidity implementation; chain-ID-change tests verify current EIP-712 domain separation.

This snapshot is an observed CI result. It is not a third-party audit, formal verification, or evidence that the current branch head has identical output until committed-bytecode verification passes on the latest branch head.
